# Final fix wave — report

| item | commit | RED | GREEN | tests |
|---|---|---|---|---|
| 1 Critical worker privilege (uuid_v7 security definer, migration 20260930000100) | 5353a46 | pgTAP worker_role: 3/9 fail `42501 permission denied for schema extensions` (uuid_v7 as nysana_worker, as nysana_import, enqueue); worker IT core_version_test: worker exits "worker failed … 42501" at PgStore.enqueueRecomputeJob ← checkCoreVersion ← runWorker | worker_role 9/9; core_version_test passes (cursor → coreVersion, core_version job queued, worker stays active, exit 0) | pgTAP PASS 31 files/946; worker IT 51/51; db_it 14/14; sync IT 15/15; `has_schema_privilege(nysana_worker, extensions, usage)` = f after the Dart ITs (installers revoke helpers.psql's grant) |
| 2 Important duplicate of a rejected event (session.dart original_status) | 91f51a2 | IT 'final review probe 1' fails at `expect(second.clean, isFalse)` (re-run without reset: every event duplicate → clean) | passes: duplicates of the planted-rejected protest.filed are not ok, report row `duplicate \| original rejected protest_exists` | atyrau unit 219/219, IT 14/14 |
| 3 Important failed stage fold / stale core / behind journal (stage_health.dart) | b044a60 | IT 'final review probe 2': compare exit 0 (Expected 2, Actual 0) with error/core_version/computed_at_seq planted on three stages | compare exit 2 and import re-run not clean, both reports list the three lines (no error text) | atyrau unit 220/220, IT 15/15 |
| 4 Important runbook step 8 / step order / spec §7 command (docs only) | 188ede1 | n/a (docs) | n/a | text review: absolute `~/atyrau-work/atyrau-2026.7z`, working directory on every step, decrypt (3) before transcribe/reconcile (4), spec §7 + root README aligned |
| 5 Important first real run: missing --corrections = empty set; run pre-flight | 958c217 | run_test: pre-flight test exit 0 (Expected 1) and probe-7 test without the note; compare IT 'probe 7': exit 1 `PathNotFoundException` | run pre-flight exits 1 before any step with one line per path; missing corrections → note, all 4 steps run; compare exit 2 with report + note | atyrau unit 222/222, compare IT 9/9 |
| 6 missing unreconciled.csv → compare exit 1 (+ run pre-flight) | 4ddb50e | compare IT 'probe 5': exit 0 (Expected 1); run_test pre-flight: no unreconciled.csv line | compare exit 1 `unreconciled.csv not found: …`, no report written; run pre-flight lists it | atyrau unit 222/222, compare IT 10/10 |
| 7 carried minors: mask pinned values, data_error→manual, bracket_config_missing needs format_param, bracket_size elsewhere = error | 15d76e4 | 8 unit tests fail (5 decisions-file rejects, evaluate throws `format_param is only for format_param items` on the documented bracket_config_missing decision — a pre-existing bug, data_error on manual refused, free-text pinned value printed in the report) | all pass | atyrau unit 230/230, IT 17/17 |

## Final verification (HEAD 15d76e4, one fresh `db reset`, db.yml order)

| suite | result |
|---|---|
| `dart format` / `dart analyze --fatal-infos` — core, atyrau, worker, sync, db_it | all clean |
| packages/core `dart test -p vm` | 253/253 |
| server/worker `test/unit` | 94/94 |
| packages/sync `test/unit` | 140/140 |
| tools/atyrau `-x it` | 230/230 |
| `db reset` → `supabase test db` | PASS, 31 files / 946 tests |
| server/db_it | 14/14 |
| server/worker `test/it` | 51/51 (incl. new core_version_test) |
| packages/sync `test/it` | 15/15 |
| tools/atyrau `-t it` | 17/17 (2:34) |
| privileges after all Dart ITs | `has_schema_privilege(nysana_worker / nysana_import, extensions, usage)` = f / f (no leak) |
| synth `--seed 1` → reconcile copy_a/copy_b_checked → `run --reset` | synth 0; reconcile 0 (214 qualification, 352 bracket rows); **run exit 0**: precheck 10 decided / 6 info; import 7537 events, 0 not accepted, 0 flagged stages, 0 core projection problems; recompute 1 pass, 0 jobs; compare 2922 items, 15 discrepancies, 0 undescribed |

Re-review extras on the same DB:
- worker binary, stale cursor: `update worker_cursor set core_version='1.1.0'`, `dart run bin/worker.dart` (connects as postgres, `set role nysana_worker`; no USAGE on extensions) → "lease acquired", no failure, still running at the 30 s timeout; cursor → 1.2.0, 4 `core_version` jobs `done`.
- probe 7 for real: `run --corrections /nonexistent.yaml` (no reset) → note on stdout, all four steps run, compare 15 undescribed, compare_report.md written, **exit 2**; `run --export /nonexistent-export` → "cannot start, nothing was touched: export folder not found …", **exit 1**.

Notes / deviations:
- Item 1: besides the pgTAP revoke, the Dart IT installers (worker, db_it, sync) revoke helpers.psql's `grant usage on schema extensions` right after installing it; worker_role.test.sql re-grants after the uuid_v7 checks because its later assertions call pgTAP as nysana_worker. No schema_version bump (the migration changes no API the worker checks).
- Item 3: a started stage with no proj_stage_status row is also reported; the fold's error text is never printed.
- Item 4 (docs) describes the pre-flight and unreconciled.csv behaviour committed in items 5–6.
- Item 7 found a pre-existing bug: precheck's `evaluate` refused `format_param` on a `bracket_config_missing` item, so the documented decision `{decision: format_param, bracket_size: N}` made precheck exit 1; fixed. `format_param/bracket_size/…` ids now refuse `bracket_size` (the size is the bracket_config's). Pinned-value masking also applies to the corrections-file category error message. Spec §4.1 table updated (data_error: firestore_error, manual).
- Not pushed.
