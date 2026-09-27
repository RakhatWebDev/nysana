# Task 22 report — Роли `nysana_worker` и `nysana_import`, fencing `proj_begin`, таймауты

## Fix report — review round 1

Findings addressed, all in `supabase/migrations/20260924002200_roles_worker.sql` and
`supabase/tests/roles_worker.test.sql`:

1. **`import_mode` one-way exit (important, verified live).** Added
   `nysana_private.import_mode_one_way()` — a `before update on public.tournament` trigger
   function (`revoke ... from public` right after creation, matching the controller's
   convention) that raises `P0001 import_mode_one_way` when `current_user = 'nysana_import'`
   and `old.settings->>'import_mode'` was false/absent while `new.settings->>'import_mode'`
   is `'true'`. This runs independently of RLS (RLS's `import_tournament_update` policy only
   checks `import_owned`, which stays true, so without this trigger the UPDATE would have
   gone through and reopened write access via `import_tournament()`). Added two assertions to
   `roles_worker.test.sql`: turning `import_mode` back to `true` as `nysana_import` throws
   `P0001 import_mode_one_way`, and a subsequent config insert on the same tournament still
   throws `42501` (plan bumped from 13 to 15).
2. **Fencing comments (folded).** Added a short note above both `proj_begin` and
   `proj_guard` clarifying that the `nysana.proj_tx` GUC is settable by the worker's own
   session without going through `proj_begin` — the mechanism fences against a zombie worker
   holding a stale epoch, not against a compromised/malicious worker session forging the GUC.
   No behavior change.
3. **`worker_lease` DELETE (folded).** Removed `worker_lease` from the `foreach` loop that
   grants `insert, update, delete`; it now gets its own `grant insert, update on
   public.worker_lease to nysana_worker` (kept the same `worker_write` `for all` policy —
   harmless since `DELETE` now fails on the table-privilege check before RLS is reached).
   Verified directly: `has_table_privilege('nysana_worker', 'public.worker_lease', 'DELETE')`
   → `f`; `INSERT`/`UPDATE` → `t`/`t`.

### Re-run

- `npx supabase db reset && npx supabase test db` (whole-directory pgTAP):
  ```
  Files=23, Tests=841,  6 wallclock secs
  All tests successful.
  Result: PASS
  ```
  (`roles_worker.test.sql` alone: `ok 1`..`ok 15`, all passing — the two new assertions are
  11 and 12: "import cannot turn import_mode back on (§2.2: the exit is one-way)" and
  "config write stays refused after the reversal attempt".)
- `cd server/db_it && dart test`:
  ```
  +1: All tests passed!
  ```

No other files touched; no deviation from the coordinator's findings.

## Implemented

- `supabase/migrations/20260924002200_roles_worker.sql`:
  - `nysana_private.proj_begin(p_epoch bigint)` — `security definer`, takes `worker_lease` `FOR SHARE`, raises `P0001 stale_epoch` on epoch mismatch, else stamps the current transaction into the local GUC `nysana.proj_tx` (`set_config(..., is_local => true)`), so the mark clears automatically at transaction end.
  - `nysana_private.proj_guard()` trigger function — for `current_user = 'nysana_worker'`, requires the GUC to match the current `pg_current_xact_id()`; otherwise raises `P0001 proj_begin_required`. Attached `before insert or update or delete` to the 8 `proj_*` tables and `worker_cursor` (not `worker_lease`, which the worker must be able to touch to bump its own epoch/heartbeat before any `proj_begin`).
  - `nysana_worker` grants: `SELECT` on every `public` base table plus a permissive `worker_read using (true)` policy on each (§5.1 — this intentionally bypasses the normal RLS matrix, noted below); `INSERT/UPDATE/DELETE` + a permissive `worker_write` policy on `proj_*`, `worker_cursor`, `worker_lease`, `recompute_job`, `claim_candidates`; column-restricted `UPDATE (params_validated_hash, params_errors)` on `tournament_discipline` with its own `worker_validate` policy; `USAGE` on schema `realtime` and `EXECUTE` on `realtime.send(jsonb,text,text,boolean)`. No grant touches `event_log`, so the worker cannot write it.
  - `nysana_import` grants (§2.2): `organization`/`discipline` insert (table-wide, matching the existing RLS matrix which doesn't column-restrict these for `authenticated` either); `tournament` insert/update/select with `import_tournament_insert` (check true), `import_tournament_own` (select using `import_owned`) and `import_tournament_update` (using/check `import_owned`) policies; `category`/`competition`/`delegation`/`entry`/`entry_member`/`target_assignment`/`tournament_discipline`/`stage` gated by `import_config` policies using `nysana_private.import_tournament(tournament_id)` (existing helper from Task 8: requires `import_owned` and `settings->>'import_mode' = true`).
  - Timeouts (§9): `authenticated` → `statement_timeout=5s`, `idle_in_transaction_session_timeout=10s`, `lock_timeout=3s`; `anon` → `statement_timeout=5s`; `nysana_worker` → `lock_timeout=2s`.
- `supabase/tests/roles_worker.test.sql` — the brief's 13-assertion pgTAP file, unmodified from the brief text (it was already syntactically correct; the only issue on first run was the missing implementation).

## Deviation from the brief (carry-over from Task 20 ruling)

The brief's migration text grants `nysana_import` `insert, update` **table-wide** on `tournament`, `stage` and `tournament_discipline`. Per the Task 20 carry-over instruction, I narrowed these to the same column lists Task 20 gave `authenticated` (`20260924002000_rls.sql`), since the pipeline/rules-approval-owned columns on these three tables must not be forgeable by the import role either:

- `tournament`: insert `(id, org_id, slug, name, starts_on, ends_on, venue, timezone, visibility, status, settings)`, update `(slug, name, starts_on, ends_on, venue, timezone, visibility, status, settings)` — no `id`/`org_id`/`import_owned` (the `tournament_bi` trigger sets `import_owned` from `current_user`, and `org_id`/`id` stay immutable/server-set as for `authenticated`).
- `stage`: insert `(id, competition_id, tournament_id, org_id, kind, seq, params, protest_window)`, update `(params, protest_window, seq)` — excludes `lifecycle`, `started_at`, `scoring_closed_at`, `stage_event_no`, `bracket_size` (pipeline-owned).
- `tournament_discipline`: insert `(id, tournament_id, org_id, discipline_id, params, format_version)`, update `(params)` — excludes `rules_hash`, `params_validated_hash`, `params_errors`, `approved_event_id` (owned by `rules.approve`/`reapproval_signed`/the worker's own narrow grant).

`category`, `competition`, `delegation`, `entry`, `entry_member`, `target_assignment` were left table-wide (matching `authenticated`'s own unrestricted grant on these tables in Task 20 — their only trigger-owned column, `org_id`, is already unforgeable via `set_org_from_tournament`).

I also added `revoke execute on function nysana_private.proj_guard() from public;` right after creating it (the brief's text only had the revoke for `proj_begin`), per the controller ruling that every new `nysana_private` function gets an explicit `revoke ... from public`. This mirrors the existing convention for other trigger functions in the codebase (e.g. `nysana_private.person_merge_guard()` in `20260924000200_platform.sql`).

No other deviation: table/column names, error codes (`P0001`/`42501`), and the fencing mechanics match the brief and background docs exactly.

## TDD evidence

RED — `cd supabase/tests && PGPASSWORD=postgres psql -h 127.0.0.1 -p 54322 -U postgres -f roles_worker.test.sql` (before the migration existed):
```
not ok 1 - projections are written only after proj_begin
#       caught: 42501: permission denied for table proj_standing
#       wanted: P0001: proj_begin_required
not ok 2 - a zombie epoch is refused
#       caught: 42883: function nysana_private.proj_begin(integer) does not exist
#       wanted: P0001: stale_epoch
ERROR:  permission denied for table worker_lease
... (remaining assertions abort in the same failed transaction)
```
This matches the brief's expected RED exactly (`function nysana_private.proj_begin(integer) does not exist` / `permission denied`).

GREEN — after writing `20260924002200_roles_worker.sql` and `npx supabase db reset`:
```
cd supabase/tests && PGPASSWORD=postgres psql -h 127.0.0.1 -p 54322 -U postgres -f roles_worker.test.sql
 ok 1 - projections are written only after proj_begin
 ok 2 - a zombie epoch is refused
 ok 3 - the worker reads its lease
 ok 4 - current epoch begins a write
 ok 5 - worker writes projections after proj_begin
 ok 6 - worker records parameter validation
 ok 7 - worker does not change parameters
 ok 8 - worker never writes the event log
 ok 9 - import writes the configuration of its tournament
 ok 10 - after import mode is off the role loses write access
 ok 11 - import never writes other tournaments
 ok 12 - a tournament created by the import role is import-owned
 ok 13 - application role timeouts are set
```

Full suite — `npx supabase db reset && npx supabase test db`:
```
Files=23, Tests=839,  6 wallclock secs
All tests successful.
Result: PASS
```

Dart — `export PATH=/opt/dart-sdk/bin:$PATH && export CHROME_EXECUTABLE=/opt/chrome-nosandbox && cd server/db_it && dart test`:
```
+1: All tests passed!
```
(`server/db_it` currently holds only the migration-label smoke test; no Dart source touched by this task.)

## Ad hoc verification (carry-over checks not covered by the brief's own test file)

Ran a scratch pgTAP block (not committed — the brief's own file already covers the required behavior; this was extra verification of the carry-over ruling):
```
ok 1 - import cannot forge rules_hash            (insert tournament_discipline ... rules_hash => 42501)
ok 2 - sanity: category insert works             (import still writes unrestricted config columns)
ok 3 - import cannot forge stage.lifecycle on insert (insert stage ... lifecycle 'certified' => 42501)
```
Confirms `nysana_import` cannot insert a `stage` with `lifecycle = 'certified'` nor a `tournament_discipline` with `rules_hash` set, both failing with `42501` as required.

## Files changed

- `supabase/migrations/20260924002200_roles_worker.sql` (new)
- `supabase/tests/roles_worker.test.sql` (new)

## Self-review

- Diff is additive only — no earlier migration edited.
- Checked for pre-existing/duplicate grants before writing new ones: `nysana_private.import_tournament(uuid)` (Task 8) and `nysana_private.current_uid()` (Task 8) were already granted to `nysana_import` and are reused, not re-granted. `nysana_private.uuid_v7()` was previously granted only to `authenticated`, so the new `grant ... to nysana_import` here is required (verified: without it, `nysana_import`'s inserts relying on the `id` column default fail on `EXECUTE` privilege, not silently).
- Verified the `nysana_worker` "read everything" loop only targets `relkind = 'r'` tables in `public` (excludes views, and `auth`/`storage`/`extensions` schemas), and that it does not collide with the narrower `worker_write`/`worker_validate` grants added afterward (multiple permissive RLS policies on the same table/role simply OR together; Postgres allows repeated overlapping `GRANT`s without error).
- Confirmed trigger firing order between the pre-existing `aa_set_org` (alphabetically before `proj_guard`) doesn't matter here, since `proj_guard` only inspects the GUC/`current_user`, not `org_id`.
- Ran the full pgTAP suite and the Dart suite once more after finishing, both green.

## Concerns

- Per the carry-over note: the worker's `UPDATE (params_validated_hash, params_errors)` grant on `tournament_discipline` cannot, by itself, prove the worker validated the exact `params` currently stored — a malicious/buggy worker could write a hash for parameters it never actually saw. This is not enforceable at the SQL/RLS layer with the primitives available in this task (would need e.g. a generated/stored hash of `params` compared against the submitted value, which is out of this task's scope) — flagging for awareness, no code change made.
- The `nysana_worker` "read everything" grant is a deliberate, spec-mandated (§5.1) RLS bypass; it means any future table added to `public` automatically becomes worker-readable once this migration's loop runs (at `db reset`/initial deploy time only — the loop does not run again for tables added by later migrations, so later tasks that add new `public` tables must remember to grant `nysana_worker` read access explicitly, the same way Task 20/21 had to do for RLS policies on new tables). Noting this for the controller/future tasks, not a defect in this task.
