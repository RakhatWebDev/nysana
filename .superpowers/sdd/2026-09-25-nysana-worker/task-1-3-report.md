# Report: Tasks 1-3 (subproject 3, NysanaLive worker)

Working directory: `/home/user/nysana` (git worktree, branch `feat/worker`).
Commits (in order): `fbc29e2`, `b4dbf26`, `755da85`.

## Task 1: `coreVersion` in the core

**What:** Added `const String coreVersion = '1.0.0'` in a new file, exported
from the package's public library.

**Files:**
- `packages/core/lib/src/version.dart` (new) — the constant and its doc
  comment (bumps on any change to fold results; golden digests are the
  signal).
- `packages/core/lib/nysana_core.dart` (modified) — added
  `export 'src/version.dart';`.
- `packages/core/test/version_test.dart` (new).

**TDD:**
- RED: `dart test test/version_test.dart -p vm` →
  `Error: Undefined name 'coreVersion'` (file didn't exist yet).
- GREEN: after adding the constant and export,
  `dart test -p vm,chrome` in `packages/core` → `All tests passed!`
  (341 tests, vm + chrome).

**Checks:** `dart format --output=none --set-exit-if-changed .` → 0 changes;
`dart analyze --fatal-infos` → no issues.

**Deviations:** none.

**Concerns:** none.

---

## Task 2: worker migration

**What:** New migration `20260925000100_worker.sql`:
- `nysana_worker_login` role: `login noinherit`, created only if missing,
  member of `nysana_worker` (no password — set at deploy, per the brief).
- `platform_setting('schema_version') = '"3.1"'` via
  `insert ... on conflict (key) do update`.
- A defensive loop granting `select` + a `worker_read using (true)` policy
  to `nysana_worker` for any `public` table it can't already read.
- `grant execute on function nysana_private.admitted(public.event_log)
  to nysana_worker`.

**Schema check (`сверить`) before writing it:**
- `public.platform_setting(key text primary key, value jsonb not null)`
  (from `20260924000100_util.sql`) — the brief's insert statement matches
  as written.
- `nysana_private.admitted(l public.event_log) returns boolean`
  (`20260924001600_ingest_rules_quarantine.sql`), already
  `revoke ... from public`, but **not yet granted to `nysana_worker`** —
  confirmed with `has_function_privilege('nysana_worker', ...)` = `f`
  against the reset local DB before this migration.
- `nysana_worker` role: created `nologin` in `20260924000400_journal.sql`.
  `20260924002300_final_review_fixes.sql` (subproject 2's task 22) already
  loops over every `public` table that existed at that point and grants it
  `select` + `worker_read` to `nysana_worker`. I queried the reset DB
  (`has_table_privilege('nysana_worker', ..., 'select')`) and confirmed
  **zero** current tables lack that grant — so the brief's per-table grant
  loop, written generically as instructed ("для новых таблиц ... не
  дублировать"), currently produces zero grants/policies; it is there for
  tables a later migration adds without their own grant.

**TDD:**
- New test `supabase/tests/worker_role.test.sql` (6 assertions: login role
  exists + can log in; membership in `nysana_worker`; `schema_version`
  value; every `public` table selectable by `nysana_worker`; `nysana_worker`
  can call `nysana_private.admitted`; `nysana_worker` cannot insert into
  `event_log`, `42501`).
- RED: ran it against the DB *before* adding the migration file:
  `psql ... -f worker_role.test.sql` →
  `ERROR: role "nysana_worker_login" does not exist` (test 1 failed, rest
  aborted in the same transaction).
- GREEN: after `npx supabase db reset` (applies the new migration cleanly
  after all prior ones) and re-running the same file directly:
  `1..6` / all `ok 1`..`ok 6`.
- Full suite: `npx supabase test db` → `Files=25, Tests=865` →
  `Result: PASS`.
- `server/db_it`: `dart test` (includes `migration_labels_test.dart`,
  which checks every migration starts with the `-- nysana:migration`
  label) → all 14 tests pass.

**Files:**
- `supabase/migrations/20260925000100_worker.sql` (new).
- `supabase/tests/worker_role.test.sql` (new).

**Deviations:** none from the brief's contract; the "check against the
real schema" items above confirmed the brief's SQL as given needed no
mechanical fixes.

**Concerns:** none.

---

## Task 3: worker package scaffold, config, logs, CI

**What:**
- New Dart package `server/worker` (`nysana_core` path dependency,
  `postgres: ^3.5.0` per the subproject's fixed dependency list, `sdk:
  ^3.10.0`).
- `WorkerConfig` (`lib/src/config.dart`): `WorkerConfig.fromEnv(Map<String,
  String> env)` reads `NYSANA_DB_URL` (required — throws
  `ConfigError('NYSANA_DB_URL')` if missing or empty),
  `NYSANA_WORKER_HOLDER`, `NYSANA_HTTP_PORT`, `NYSANA_POLL_MS` (default
  1000, per spec §2), `NYSANA_RECOMPUTE_BUDGET_MS` (default 200, per spec
  §2), `NYSANA_SELF_CHECK_EVERY`. A non-numeric value for any integer
  variable throws `ConfigError(name, 'not an integer: ...')`.
- `Log` (`lib/src/log.dart`): `info`/`warn`/`error`/`alarm`, each writing
  one JSON line (`ts`, `level`, `msg`, optional `tournament_id`,
  `stage_id`, `seq`, `epoch`, and — when given — `error`/`stack`) to a
  `StringSink` (production: `stdout`; tests: a `StringBuffer`, matching the
  brief's "IOSink in prod, buffer in tests"). Null fields are omitted, not
  written as `null`. `epoch` is a mutable property of the `Log` instance,
  set once when the worker learns its lease epoch, and is then attached to
  every later line — the log methods themselves take no `epoch` parameter,
  since the brief lists `epoch` among the JSON fields but not among the
  method's named parameters.
- CI: new `.github/workflows/worker.yml` job (mirrors `core.yml`: `pub
  get`, `format --set-exit-if-changed`, `analyze --fatal-infos`, `dart test
  test/unit`) on every push. `.github/workflows/db.yml` gets a new
  `worker_it` step next to the existing `db_it` step, in the same
  Supabase-backed `db` job, running `dart test test/it`.

**TDD:**
- `test/unit/config_test.dart` and `test/unit/log_test.dart` were written
  before `lib/src/config.dart` / `lib/src/log.dart` existed.
- RED: `dart test test/unit` →
  `Error: Error when reading 'lib/src/config.dart': No such file or
  directory` / `'Log' isn't a type.` (both files failed to load).
- GREEN: after implementing both modules, `dart test test/unit` → `All
  tests passed!` (11 tests: 5 config, 6 log).
- `dart format --output=none --set-exit-if-changed .` → 1 pass needed
  reformatting to tall style (as expected per the environment notes), then
  0 changes; `dart analyze --fatal-infos` → no issues.
- `dart test test/it` → 1 test passes (see deviation below).

**Files:**
- `server/worker/pubspec.yaml`, `analysis_options.yaml`, `dart_test.yaml`
  (new).
- `server/worker/lib/src/config.dart`, `lib/src/log.dart` (new).
- `server/worker/test/unit/config_test.dart`,
  `test/unit/log_test.dart` (new).
- `server/worker/test/it/placeholder_test.dart` (new, see deviation).
- `.github/workflows/worker.yml` (new), `.github/workflows/db.yml`
  (modified: added the `worker_it` step).

**Deviations from the brief, and why:**
1. **`test/it/placeholder_test.dart` added, not in the brief's file list.**
   The brief asks for a CI step `dart test test/it` in the Supabase job
   "now", but Task 3's own file list only creates `test/unit` — no
   integration tests exist yet (those come from a later task not in this
   dispatch's scope). `dart test test/it` errors on a non-existent
   directory (exit 1, "Does not exist") and *also* errors on an empty
   existing directory (exit 79, "No tests were found"), verified locally.
   Wiring the CI step as instructed while leaving `test/it` absent/empty
   would make `db.yml` red on the next push. I added one trivial,
   always-passing test as a placeholder so the new step is green today; a
   later task adding real worker integration tests will add files
   alongside (or instead of) it. This is the one place I extended past the
   brief's literal file list; flagging it explicitly as requested.
2. **Numeric/string defaults not given in the spec.** Spec §2 gives
   `NYSANA_POLL_MS (1000)` and `NYSANA_RECOMPUTE_BUDGET_MS (200)`
   explicitly; it does not give numbers for `NYSANA_HTTP_PORT`,
   `NYSANA_SELF_CHECK_EVERY`, or a default for `NYSANA_WORKER_HOLDER`. I
   picked `httpPort = 8080`, `selfCheckEvery = 500`, `holder = 'worker'` as
   this task's own reasonable defaults (documented in the doc comments),
   since the brief's own test list ("fromEnv с минимумом → значения по
   умолчанию") only requires *some* fixed default per field, not a
   specific number, and there was no other source in the spec to check
   against.
3. **`error`/`stack` included as extra JSON fields when present**, even
   though the brief's field list for the log line only names `ts, level,
   msg, tournament_id, stage_id, seq, epoch`. The method signatures do
   take `Object? error, StackTrace? stack`, and dropping them silently
   would make those parameters pointless. Treated the field list as the
   always-present/optional-scalar fields, with `error`/`stack` as
   additional fields present only when passed (also omitted when null, so
   this doesn't conflict with "null fields are omitted").
4. **Postgres dependency added even though Task 3's code doesn't use it
   yet.** Global constraints fix the package's dependency list
   (`nysana_core`, `postgres: ^3.5.0`) for the whole subproject/package,
   not per-task; included it now so the pubspec matches that contract from
   the package's first commit, per the brief's own "Files" line listing
   `pubspec.yaml` as this task's to create.

**Self-review:** re-ran `dart format --output=none --set-exit-if-changed
.`, `dart analyze --fatal-infos`, and `dart test test/unit test/it` in
`server/worker` after the formatter's tall-style reflow — all clean/green.
Confirmed `pubspec.lock` is untracked repo-wide (matches `packages/core`
and `server/db_it`, per `.gitignore`), so it was not committed.

**Concerns:**
- `test/it/placeholder_test.dart` (deviation 1) should be removed or
  folded into real content by whichever later task adds worker/DB
  integration tests, so it doesn't linger as dead weight.
- The three invented defaults (deviation 2) are implementation choices,
  not values sourced from the spec — worth a quick owner sign-off if they
  matter operationally (e.g. a different default HTTP port already used
  elsewhere in the stack).

---

## Final verification (run after all three commits)

- `packages/core`: `dart format --output=none --set-exit-if-changed .` → 0
  changes; `dart analyze --fatal-infos` → no issues; `dart test -p
  vm,chrome` → `All tests passed!` (341 tests).
- `npx supabase db reset && npx supabase test db` →
  `Files=25, Tests=865` → `Result: PASS`.
- `server/db_it`: `dart test` → all 14 tests pass (includes
  `migration_labels_test.dart` and `catalog_parity_test.dart`).
- `server/worker`: `dart format --output=none --set-exit-if-changed .` → 0
  changes; `dart analyze --fatal-infos` → no issues; `dart test test/unit
  test/it` → all 12 tests pass.

Environment note: Docker/dockerd was not running at the start of this
session (`Cannot connect to the Docker daemon`, then a stale
`/var/run/docker.pid` from an earlier boot); started it manually
(`sudo dockerd &`, after removing the stale pidfile) before Supabase would
come up. Not a code change, just a one-time environment fix, noted here in
case it recurs for the next task's session.
