#!/usr/bin/env python3
"""Read-only static checks and explicit local RC preparation/verification.

No remote deployments, database resets or migrations. Run at repository root
(or from anywhere using the absolute path to this script). Requires Python 3.9+.
"""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[1]
PACKAGES = ("packages/ui", "apps/nysana", "apps/admin")
MODULES = {"home", "tournaments", "league", "training", "judge", "profile"}
SDK = "3.38.6"


def read_json(path):
    def unique(pairs):
        result = {}
        for k, v in pairs:
            if k in result:
                raise ValueError(f"{path}: duplicate key {k}")
            result[k] = v
        return result
    return json.loads(path.read_text(encoding="utf-8"), object_pairs_hook=unique)


def static():
    errors = []
    stats = {"arb_catalogues": 0, "dart_files": 0, "migration_files": 0}
    for pkg in PACKAGES:
        lib = ROOT / pkg / "lib"
        prefix = "ui" if pkg == "packages/ui" else "app"
        catalogs = {}
        for loc in ("en", "kk", "ru"):
            path = lib / "l10n" / f"{prefix}_{loc}.arb"
            try:
                data = read_json(path)
                catalogs[loc] = {k for k in data if not k.startswith("@")}
                stats["arb_catalogues"] += 1
            except (OSError, ValueError) as err:
                errors.append(str(err))
        en = catalogs.get("en", set())
        for loc, keys in catalogs.items():
            if keys != en:
                errors.append(f"{pkg}/{loc}: missing {sorted(en-keys)} / extra {sorted(keys-en)}")
        # Lightweight declaration presence check, not Flutter's ICU validator.
        generated = lib / "l10n" / "generated"
        for loc, keys in catalogs.items():
            files = list(generated.glob(f"*_{loc}.dart"))
            if len(files) != 1:
                errors.append(f"{pkg}/{loc}: expected one generated Dart catalogue")
                continue
            source = files[0].read_text(encoding="utf-8")
            for key in keys:
                if not re.search(r"\b(?:get\s+" + re.escape(key) + r"\b|" + re.escape(key) + r"\s*\()", source):
                    errors.append(f"{files[0].relative_to(ROOT)}: missing declaration {key}")
        for file in lib.rglob("*.dart"):
            stats["dart_files"] += 1
            rel = file.relative_to(lib).as_posix()
            source = file.read_text(encoding="utf-8")
            for uri in re.findall(r"(?m)^\s*(?:import|export|part)\s+['\"]([^'\"]+)['\"]", source):
                if uri.startswith("package:nysana/") and pkg == "apps/nysana":
                    target = lib / uri.removeprefix("package:nysana/")
                elif ":" not in uri:
                    target = (file.parent / uri).resolve()
                else:
                    continue
                if not target.is_file():
                    errors.append(f"{pkg}/{rel}: missing {uri}")
                    continue
                if pkg == "apps/nysana":
                    try:
                        dest = target.relative_to(lib).as_posix()
                    except ValueError:
                        errors.append(f"{pkg}/{rel}: import outside lib: {uri}")
                        continue
                    if rel.startswith("features/"):
                        module = rel.split("/")[1]
                        if not dest.startswith((f"features/{module}/", "shared/", "l10n/")):
                            errors.append(f"{rel}: forbidden {uri}")
                    elif rel.startswith(("shared/", "l10n/")) and dest.startswith(("features/", "app/", "main.dart")):
                        errors.append(f"{rel}: forbidden {uri}")
    features = ROOT / "apps/nysana/lib/features"
    if {p.name for p in features.iterdir() if p.is_dir()} != MODULES:
        errors.append("Unexpected feature module set")
    migrations = list((ROOT / "supabase/migrations").glob("*.sql"))
    stats["migration_files"] = len(migrations)
    stamps = [p.name.split("_")[0] for p in migrations]
    if len(set(stamps)) != len(stamps) or not all(re.fullmatch(r"\d{14}", s) for s in stamps):
        errors.append("Duplicate or malformed migration timestamp")
    required = (
        "packages/ui/assets/brand/identity.webp",
        "apps/nysana/lib/features/training/journey/journey_screen.dart",
        "apps/nysana/lib/features/tournaments/arena/arena_screen.dart",
        "supabase/migrations/20270111000100_published_program_protocol.sql",
        "supabase/migrations/20270112000100_live_arena.sql",
        "supabase/tests/published_program_protocol.test.sql",
        "supabase/tests/live_arena.test.sql",
    )
    for name in required:
        if not (ROOT / name).is_file():
            errors.append(f"Missing {name}")
    # Check the local SQL test plan count for the two new suites only.
    for name in required[-2:]:
        path = ROOT / name
        if not path.is_file():
            continue
        source = path.read_text(encoding="utf-8")
        plan = re.search(r"select\s+plan\((\d+)\)", source, re.I)
        count = len(re.findall(r"(?im)^\s*select\s+(?:ok|is|isnt|throws_ok|lives_ok|results_eq|has_function|cmp_ok|is_empty)\s*\(", source))
        if not plan or int(plan.group(1)) != count:
            errors.append(f"{name}: plan does not match {count} recognizable assertions")
    return {"status": "FAIL" if errors else "PASS", "checks": stats, "errors": errors,
            "scope": "JSON/catalogue keys, declaration presence, imports, modules, migration names, SQL plan counts and required files; no compilation or database execution"}


def run(cmd, pkg=".", quiet=False, env=None):
    print(f"[{pkg}] {' '.join(cmd)}", flush=True)
    # Windows: flutter/npx are .bat/.cmd shims that CreateProcess cannot find by bare name.
    cmd = [shutil.which(cmd[0]) or cmd[0], *cmd[1:]]
    result = subprocess.run(cmd, cwd=ROOT / pkg, env=env,
                            stdout=subprocess.DEVNULL if quiet else None,
                            stderr=subprocess.DEVNULL if quiet else None)
    if result.returncode:
        raise RuntimeError(f"{pkg}: {cmd[0]} returned {result.returncode}")


def require(*names):
    missing = [name for name in names if not shutil.which(name)]
    if missing:
        raise FileNotFoundError("Missing tools: " + ", ".join(missing))


def flutter_version():
    require("flutter", "dart")
    version = json.loads(subprocess.check_output(
        [shutil.which("flutter"), "--version", "--machine"], cwd=ROOT, text=True))
    if version.get("frameworkVersion") != SDK:
        raise RuntimeError(f"Use Flutter {SDK} (CI), found {version.get('frameworkVersion')}")


def snapshot(pkg):
    root = ROOT / pkg
    paths = list((root / "lib/l10n/generated").glob("*.dart"))
    if (root / "pubspec.lock").is_file():
        paths.append(root / "pubspec.lock")
    return {p.relative_to(root).as_posix(): hashlib.sha256(p.read_bytes()).hexdigest() for p in paths}


def runtime(mode, android):
    flutter_version()
    for pkg in PACKAGES:
        before = snapshot(pkg)
        run(["flutter", "pub", "get"], pkg)
        run(["flutter", "gen-l10n"], pkg)
        if mode == "prepare":
            run(["dart", "format", "."], pkg)
            continue
        if before != snapshot(pkg):
            raise RuntimeError(f"{pkg}: generated localization or lock changed; run prepare, review and commit first")
        run(["dart", "format", "--output=none", "--set-exit-if-changed", "."], pkg)
        run(["flutter", "analyze", "--fatal-infos"], pkg)
        run(["flutter", "test"], pkg)
        if pkg.startswith("apps/"):
            run(["flutter", "build", "web", "--release"], pkg)
    if mode == "verify":
        run(["flutter", "pub", "get"], "packages/ui/example")
        run(["flutter", "test"], "packages/ui/example")
        run(["flutter", "build", "web"], "packages/ui/example")
        if android:
            run(["flutter", "build", "apk", "--release"], "apps/nysana")


def local_db():
    require("docker", "npx", "dart")
    # Strictly local endpoints. Local stack must be started with the current
    # migrations on a disposable DB by the operator; never reset it here.
    # Drop every external endpoint/key override (a cloud API URL or service
    # key in the shell must never reach the tests); the IT suites then read
    # the local keys from `supabase status` themselves.
    env = {k: v for k, v in os.environ.items()
           if not k.startswith(("NYSANA_", "SUPABASE_", "PG"))}
    env.update(NYSANA_DB_HOST="127.0.0.1", NYSANA_DB_PORT="54322",
               NYSANA_DB_PASSWORD="postgres",
               NYSANA_DB_URL="postgres://postgres:postgres@127.0.0.1:54322/postgres")
    run(["npx", "--no-install", "supabase", "status"], quiet=True, env=env)
    # Hand the local stack's own test keys to the IT suites (on Windows they
    # cannot spawn `npx` themselves). Loopback only; values are never printed.
    status = subprocess.run([shutil.which("npx"), "--no-install", "supabase", "status", "-o", "env"],
                            cwd=ROOT, env=env, capture_output=True, text=True, check=True).stdout
    local = dict(line.split("=", 1) for line in status.splitlines() if "=" in line)
    local = {k: v.strip().strip('"') for k, v in local.items()}
    for key in ("API_URL", "MAILPIT_URL"):
        if not re.fullmatch(r"http://(127\.0\.0\.1|localhost):\d+", local.get(key, "")):
            raise RuntimeError(f"supabase status {key} is not a loopback URL; refusing to run DB tests")
    env.update(NYSANA_API_URL=local["API_URL"], NYSANA_ANON_KEY=local["ANON_KEY"],
               NYSANA_SERVICE_ROLE_KEY=local["SERVICE_ROLE_KEY"],
               NYSANA_MAILPIT_URL=local["MAILPIT_URL"])
    run(["npx", "--no-install", "supabase", "test", "db"], env=env)
    for pkg, tests in (("server/db_it", []), ("server/worker", ["test/it"]),
                       ("packages/sync", ["test/it"]), ("tools/atyrau", ["-t", "it"])):
        run(["dart", "pub", "get"], pkg, env=env)
        run(["dart", "test", *tests], pkg, env=env)
    # Same as db.yml: these two are Flutter packages with tagged IT suites.
    for pkg in ("packages/id", "packages/competitions"):
        run(["flutter", "pub", "get"], pkg, env=env)
        run(["flutter", "test", "-t", "it", "--run-skipped"], pkg, env=env)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("phase", choices=["static", "prepare", "verify", "local-db"])
    parser.add_argument("--android", action="store_true", help="also build Android APK during verify")
    parser.add_argument("--report", type=Path, help="optional JSON report")
    args = parser.parse_args()
    if args.android and args.phase != "verify":
        parser.error("--android requires verify")
    result = {"phase": args.phase}
    try:
        if args.phase == "static":
            result.update(static())
        elif args.phase == "local-db":
            local_db()
            result.update(status="PASS", scope="local pgTAP and selected Dart integration tests")
        else:
            runtime(args.phase, args.android)
            result.update(status="PASS", scope="preparation only" if args.phase == "prepare" else "selected Flutter checks and builds")
    except FileNotFoundError as err:
        result.update(status="BLOCKED", error=str(err))
    except (OSError, ValueError, RuntimeError, subprocess.CalledProcessError) as err:
        result.update(status="FAIL", error=str(err))
    print(json.dumps(result, ensure_ascii=False, indent=2))
    if args.report:
        args.report.write_text(json.dumps(result, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    return {"PASS": 0, "FAIL": 1, "BLOCKED": 2}[result["status"]]


if __name__ == "__main__":
    sys.exit(main())
