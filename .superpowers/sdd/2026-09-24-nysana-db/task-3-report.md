# Task 3 report: Платформа — организации, люди, пользователи, устройства, роли, аудит конфигурации

## Fix report — review round 1

Controller ruling: fix in this task's own migration `20260924000200_platform.sql` (pre-merge review fix, new commit, no history rewrite). Commit: `3e41c93` — `fix(db): lock merge target, guard inserts, fix person_identifier audit row_id`.

### Changes

1. **Merge guard race (important).** `nysana_private.person_merge_guard()` previously checked the merge target with an unlocked `exists (... where p.merged_into is not null)`. Changed to lock the target row and re-check under the lock:
   ```sql
   select p.merged_into into v_target from public.person p
     where p.id = new.merged_into for share;
   if v_target is not null then
     raise exception 'merge_into_merged' using errcode = 'P0001';
   end if;
   ```
   `SELECT ... FOR SHARE` blocks a concurrent transaction from also merging something into that same target's target (or changing the target's `merged_into`) until this transaction commits, closing the TOCTOU window the unlocked `exists` left open.

2. **Guard didn't run on INSERT (important).** Trigger changed from `before update of merged_into on public.person` to `before insert or update of merged_into on public.person`. Since `OLD` is not a valid record on `INSERT` (referencing it directly would error), the old value is now captured via a declared `v_old_merged_into uuid` that's only assigned `old.merged_into` when `tg_op = 'UPDATE'` (stays `NULL` on insert), preserving the original `is distinct from old.merged_into` semantics for both insert and update paths.

3. **New pgTAP cases**, `supabase/tests/platform.test.sql`, plan bumped `18` → `20`:
   - "insert with merged_into pointing at an already-merged person is refused" — inserts a new person with `merged_into` set to `b` (already merged into `c` from the earlier test block), expects `P0001`/`merge_into_merged`.
   - "merging B into A when A is already merged into B (cycle) is refused" — fresh pair `e`,`f`: sets `e.merged_into = f`, then attempts `f.merged_into = e`, expects `P0001`/`merge_into_merged`.

4. **`person_identifier` audit `row_id` (folded minor).** `person_identifier`'s key is `(person_id, kind)`, but the old `row_id` derivation only picked up columns matching `%_id` (i.e. just `person_id`), silently dropping `kind` and conflating distinct identifier rows for the same person in the audit trail. Fixed:
   ```sql
   v_row_id := coalesce(
     v_row ->> 'id',
     (select string_agg(value #>> '{}', ':' order by key)
        from jsonb_each(v_row) where key like '%\_id') ||
       case when v_row ? 'kind' then ':' || (v_row ->> 'kind') else '' end);
   ```
   Verified manually (not covered by a pgTAP assertion, per controller's fix list which didn't request one): inserted a `person_identifier` row `(person_id=01a0d3c1-…, kind='wa_id', value='WA123')` and confirmed the resulting `config_audit` row has `row_id = '01a0d3c1-0d6e-7341-b0ee-60cbbcb26fc8:wa_id'` (was previously just the bare `person_id`).

### Commands and output

RED not applicable (fix round, not new-feature TDD) — went straight to implementing the 4 fixes, then:

```
npx supabase db reset
npx supabase test db
```
```
Connecting to local database...
/Users/rzhus/nysana-wt/db/supabase/tests/platform.test.sql .. ok
/Users/rzhus/nysana-wt/db/supabase/tests/util.test.sql ...... ok
All tests successful.
Files=2, Tests=25,  0 wallclock secs
Result: PASS
```
(20 platform + 5 util = 25, up from 23 before this round, matching the 2 added pgTAP cases.)

Verbose per-subtest check on `platform.test.sql` (`npx supabase test db supabase/tests/platform.test.sql --debug`) confirmed all 20 subtests individually `ok`, including the 2 new ones (`ok 19`, `ok 20`).

### Self-review

- All 4 controller-requested fixes applied exactly as specified (locking pattern, trigger event list, plan bump + 2 cases, row_id concat expression all match the ruling's given snippets).
- Confirmed `FOR SHARE` (not `FOR UPDATE`) as specified — appropriate here since the guard only needs to prevent the target's `merged_into` from changing under it, not exclude all access.
- Re-ran the *entire* `npx supabase test db` suite, not just `platform.test.sql` — `util.test.sql` (5 tests, including the nysana_private-not-executable-by-PUBLIC check from the original fix round) still passes unaffected.
- Did not touch `util.sql` (already-committed earlier task's migration) or any other file outside the 2 touched by this fix round.
- New commit only (`3e41c93`), did not amend or rewrite `9a5fd30`.

### Concerns

None new. The Task 1 `alter default privileges` concern from the original report still stands (unrelated to this fix round).

## What was implemented

Per the brief, verbatim except for one mechanical deviation (see below):

- `supabase/tests/_support/helpers.psql` — appended `tests.new_user`, `tests.person_of`, `tests.new_org` helpers.
- `supabase/tests/platform.test.sql` — new pgTAP test file, plan(18): 9 `has_table` checks, permission enum ordering check, scope-required system roles check, judge preset permissions check, unique system role key check, organization-insert audit check, person-update audit (columns-only, no values) check, no-op-update-not-audited check, and two `merged_into` chain-collapse checks.
- `supabase/migrations/20260924000200_platform.sql` — new migration:
  - Enums: `org_kind`, `permission` (28 values, order verified identical to `packages/core/lib/src/access/permissions.dart` `Permission.wire` — see verification below), `device_platform`, `consent_status`, `consent_source`, `identifier_kind`.
  - Tables: `config_audit` (append-only via `nysana_private.deny_mutation()`), `organization`, `person`, `person_identifier`, `app_user`, `platform_staff`, `org_membership`, `device`, `role`. RLS enabled on all except `config_audit` which is also RLS-enabled.
  - `nysana_private.audit()` trigger function — `'values'` mode logs full old/new rows, `'columns'` mode (used for PII tables `person`, `person_identifier`) logs only changed column names; no-op UPDATEs are skipped (returns null when `changed_columns` is empty).
  - `nysana_private.person_merge_guard()` (BEFORE trigger, rejects merging into an already-merged person, `P0001`/`merge_into_merged`) and `nysana_private.person_merge_collapse()` (AFTER trigger, rewrites existing incoming edges A→B to A→C when B is merged into C, preventing merge chains).
  - `nysana_private.resolve_person(uuid)` and `public.person_resolved` view.
  - 11 system role presets (`org_id is null`): `director`, `technical_delegate`, `head_judge`, `judge`, `jury`, `chief_secretary`, `secretary`, `credentials_chair`, `timekeeper`, `broadcast`, `team_manager`, with `judge`/`timekeeper`/`team_manager` having `scope_required = true`.

## Permission enum order verification

Compared `public.permission` enum values (migration lines 5–13) against `packages/core/lib/src/access/permissions.dart` `Permission` enum `.wire` values in declaration order — identical, 28 entries, same order (`tournament.configure` … `protocol.export`).

## TDD evidence

**RED** — before the migration existed:
```
npx supabase db reset
npx supabase test db supabase/tests/platform.test.sql
```
```
Connecting to local database...
psql:/Users/rzhus/nysana-wt/db/supabase/tests/_support/helpers.psql:48: ERROR:  relation "public.app_user" does not exist
LINE 2: language sql as $$ select person_id from public.app_user whe...
                                                 ^
/Users/rzhus/nysana-wt/db/supabase/tests/platform.test.sql ..
Dubious, test returned 3 (wstat 768, 0x300)
No subtests run
Result: FAIL
```
This fails during helper-function creation (`tests.person_of` references `public.app_user`, which doesn't exist yet) rather than exactly at `public.org_kind does not exist` as the brief predicted — helpers.psql is sourced before the enum-order assertion in the test body, so the first missing object it hits is `app_user`, not `org_kind`. Same root cause (schema not yet migrated); accepted as valid RED evidence.

**GREEN** — after the migration (and the deviation fix below):
```
npx supabase db reset
npx supabase test db
```
```
Connecting to local database...
/Users/rzhus/nysana-wt/db/supabase/tests/platform.test.sql .. ok
/Users/rzhus/nysana-wt/db/supabase/tests/util.test.sql ...... ok
All tests successful.
Files=2, Tests=23,  0 wallclock secs
Result: PASS
```
util (5) + platform (18) = 23, all passing.

## Files changed

- `supabase/migrations/20260924000200_platform.sql` (new)
- `supabase/tests/platform.test.sql` (new)
- `supabase/tests/_support/helpers.psql` (appended)

Commit: `9a5fd30` — `feat(db): platform, people, devices, roles and config audit`

## Deviation from the brief

The brief's migration text created four new `nysana_private` functions (`audit`, `person_merge_guard`, `person_merge_collapse`, `resolve_person`) without explicit `revoke execute on function ... from public`, apparently relying on the `alter default privileges in schema nysana_private revoke execute on functions from public;` statement from Task 1's `util.sql`.

I verified empirically that this `alter default privileges` statement does **not** persist across migration files in this local Supabase stack: querying `pg_default_acl` immediately after running the statement (via `npx supabase db query`, and independently against a throwaway `zz_test` schema) shows no catalog row is created, and a function created afterwards still gets `EXECUTE` granted to `PUBLIC` by Postgres's ordinary default. This is why `util.sql`'s own `uuid_v7()` and `deny_mutation()` are *not* publicly executable — they each have an explicit `revoke execute ... from public` right after their `create function`, not because of the `alter default privileges` line.

Running the migration as written from the brief caused the pre-existing (previously-passing) `util.test.sql` subtest 5, "nysana_private functions are not executable by PUBLIC", to fail, because the 4 new functions showed up with `grantee = 'PUBLIC'`.

Fix applied (mechanical, no behavior change to what's specified — the established, already-tested project convention is "no `nysana_private` function is executable by PUBLIC"): added an explicit `revoke execute on function ... from public;` immediately after each of the 4 new function definitions, matching the pattern already used for `uuid_v7()`/`deny_mutation()` in `util.sql`. `resolve_person(uuid)` keeps its `grant execute ... to authenticated` immediately after its new revoke line.

I did not touch the `alter default privileges` statement in the already-committed `util.sql` (per instructions, earlier tasks' migrations are not to be edited).

## Self-review

- Diff scope matches the brief: only the 3 listed files touched, no other files modified.
- All SQL matches the brief verbatim aside from the 4 added `revoke` lines.
- Verified enum order against `packages/core` Permission enum (28/28 match).
- Verified RLS enabled on all 8 new tables plus `config_audit`.
- Verified system role scope_required set (`judge`, `timekeeper`, `team_manager`) and `unique nulls not distinct (org_id, key)` constraint enforced (test 5's `throws_ok` for duplicate system role key, `23505`).
- No Dart files touched by this task, so `dart format`/`dart analyze` not applicable.
- Ran the full `npx supabase test db` suite (not just the new file) before committing — all previously-passing tests (`util.test.sql`) still pass.

## Concerns

- The `alter default privileges` statement in Task 1's `util.sql` appears to be dead code in this environment (doesn't actually take effect for later migrations, or possibly even within its own migration beyond the explicitly-revoked functions). Future tasks adding functions to `nysana_private` will need the same explicit `revoke execute ... from public` pattern — worth flagging to the plan owner in case Task 1's helper/utility conventions doc assumes the default-privileges statement works as intended.
