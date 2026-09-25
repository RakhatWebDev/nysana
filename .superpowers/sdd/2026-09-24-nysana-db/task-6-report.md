# Task 6 report: Генерация каталога из ядра

## What was implemented

Four new files generate the event-type catalog (schemas + access rules) from `nysana_core` into SQL, and a golden test keeps the generated SQL files in sync with the core:

- `packages/core/lib/src/export/sql_literal.dart` — `sqlText`, `sqlJsonb`, `sqlTextArray`, `generatedHeader`.
- `packages/core/lib/src/export/catalog_sql.dart` — `catalogMigrationFile`, `catalogTestFile` (paths from repo root), `catalogMigrationSql()`, `catalogTestSql()`. Reads `eventCatalog`, `legacyImportTypes`, `eventTypeRules`, `Permission` from the core.
- `packages/core/tool/export_sql.dart` — `dart run tool/export_sql.dart [repoRoot]` (default `../..`), writes both generated files.
- `packages/core/test/export/generated_files_test.dart` — golden test (byte match after CRLF normalization) + label/content spot checks + `sqlText`/`sqlJsonb` escaping tests.

Generated (by the tool, not hand-edited):
- `supabase/migrations/20260924000600_core_catalog_v1.sql` — inserts all 32 event types into `public.event_payload_schema` and `public.event_type_rule`, upserting on conflict; first line is `-- nysana:migration expand`.
- `supabase/tests/generated/catalog.test.sql` — pgTAP test (`plan(3)`) comparing the DB rows and `public.permission` enum against the values embedded from the core.

## TDD evidence

**RED** — `cd packages/core && dart test test/export/generated_files_test.dart`, before creating the `lib/src/export` sources:
```
test/export/generated_files_test.dart:6:8: Error: Error when reading 'lib/src/export/catalog_sql.dart': Не удается найти указанный файл
  import 'package:nysana_core/src/export/catalog_sql.dart';
...
Failing tests:
  test/export/generated_files_test.dart: loading test/export/generated_files_test.dart
```
Matches the brief's expected failure (unresolved import / undefined names).

**GREEN** — after implementing the sources and running `dart run tool/export_sql.dart`:
```
wrote supabase/migrations/20260924000600_core_catalog_v1.sql
wrote supabase/tests/generated/catalog.test.sql
```
`dart test test/export/generated_files_test.dart -p vm,chrome`:
```
00:00 +0: [VM, Kernel] catalog migration is up to date (dart run tool/export_sql.dart)
00:00 +1: [VM, Kernel] catalog pgTAP test is up to date (dart run tool/export_sql.dart)
00:00 +2: [VM, Kernel] catalog migration carries the expand label and every type
00:00 +3: [VM, Kernel] sql literals escape quotes
00:00 +4: All tests passed!
```
(The golden tests are `@TestOn('vm')`, so they don't run on chrome — expected.)

## Full verification run

1. `cd packages/core && dart run tool/export_sql.dart && dart format . && dart analyze --fatal-infos && dart test -p vm,chrome`
   - `dart format .` reformatted `catalog_sql.dart` (1 file changed) — expected tall-style reflow.
   - `dart analyze --fatal-infos` → `No issues found!` (after the export-directive fix below).
   - `dart test -p vm,chrome` → `+326: All tests passed!` — every existing suite still green plus the 4 new export tests.
2. `npx supabase db reset && npx supabase test db` (repo root):
   ```
   Applying migration 20260924000600_core_catalog_v1.sql...
   ...
   /Users/rzhus/nysana-wt/db/supabase/tests/generated/catalog.test.sql .. ok
   /Users/rzhus/nysana-wt/db/supabase/tests/journal.test.sql ............ ok
   /Users/rzhus/nysana-wt/db/supabase/tests/platform.test.sql ........... ok
   /Users/rzhus/nysana-wt/db/supabase/tests/structure.test.sql .......... ok
   /Users/rzhus/nysana-wt/db/supabase/tests/util.test.sql ............... ok
   All tests successful.
   Files=5, Tests=102, ...
   Result: PASS
   ```
3. `cd server/db_it && dart test`:
   ```
   00:00 +1: test\migration_labels_test.dart: every migration starts with a nysana:migration label
   All tests passed!
   ```

## Files changed (all new, no earlier migration/file touched)

- `packages/core/lib/src/export/sql_literal.dart`
- `packages/core/lib/src/export/catalog_sql.dart`
- `packages/core/tool/export_sql.dart`
- `packages/core/test/export/generated_files_test.dart`
- `supabase/migrations/20260924000600_core_catalog_v1.sql` (generated)
- `supabase/tests/generated/catalog.test.sql` (generated)

## Deviations from the brief

1. **`catalog_sql.dart`: added `export 'sql_literal.dart';` alongside the brief's `import 'sql_literal.dart';`.**
   The brief's test file (`generated_files_test.dart`) imports only `package:nysana_core/src/export/catalog_sql.dart` and calls `sqlText`/`sqlJsonb` directly. With a plain `import` (no `export`), those symbols are not visible to code that only imports `catalog_sql.dart` — `dart analyze` failed with `undefined_function` for `sqlText`/`sqlJsonb` in the test file. This is the exact "Produces" contract stated in the brief's Interfaces section (both files' symbols reachable from one import). Fix: keep the `import` (needed for local use inside `catalog_sql.dart`) and add an `export` of the same file. Purely mechanical, no behavior/content change to the generated SQL.

No other deviations — all column names/types, migration label, upsert clauses, pgTAP plan count (3), and `\ir` path (`../_support/helpers.psql`, one level up from `supabase/tests/generated/`) matched the brief and the Task 5 table definitions in `supabase/migrations/20260924000400_journal.sql` exactly.

## Self-review

- Verified `eventCatalog` (32 types from `payloadSpecs`) and `eventTypeRules` (32 types) have exactly the same key set, so `eventTypeRules[type]!` in `_ruleRow` never throws.
- Verified DB column names/types (`event_payload_schema`, `event_type_rule`) against the Task 5 migration — match exactly (including the `lock_class`/`level` check-constraint value sets).
- Generated migration's first line is `-- nysana:migration expand`, matching the `server/db_it` label regex and required by the brief.
- No hand-edits made to either generated file — both were produced solely by `dart run tool/export_sql.dart` and left as written.
- No `dart:io`, `.sort(`, `DateTime.now`, `Random`, or `hashCode` used in `lib/` logic; `dart:io` is confined to the `tool/export_sql.dart` script, consistent with the existing `tool/export_schemas.dart` and `tool/gen_golden_digests.dart` scripts.
- No modification to any earlier committed migration or test file.

## Concerns

None. All required verification commands pass cleanly.
