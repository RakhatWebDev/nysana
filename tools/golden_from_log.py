#!/usr/bin/env python3
"""Writes the goldens printed by the ui workflow's failure step.

Usage: python3 tools/golden_from_log.py <job-log.txt>

Each `GOLDEN <name>_testImage.png <base64>` line becomes
packages/ui/test/goldens/png/<name>.png. Review the PNGs before committing.
"""
import base64
import pathlib
import re
import sys

out = pathlib.Path(__file__).resolve().parent.parent / "packages/ui/test/goldens/png"
pattern = re.compile(r"GOLDEN (\S+)_testImage\.png ([A-Za-z0-9+/=]+)")
count = 0
for line in open(sys.argv[1], encoding="utf-8", errors="replace"):
    m = pattern.search(line)
    if not m:
        continue
    (out / f"{m.group(1)}.png").write_bytes(base64.b64decode(m.group(2)))
    count += 1
print(f"wrote {count} goldens to {out}")
