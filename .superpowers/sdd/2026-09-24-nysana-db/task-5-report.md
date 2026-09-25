# Task 5 report: Журнал событий, служебные таблицы приёма, проекции, воркер, роли БД

## Status
DONE

## What was implemented

- `supabase/migrations/20260924000400_journal.sql` — new migration:
  - DB roles `nysana_import`, `nysana_worker` (`NOLOGIN`), `postgres` granted membership in both, `usage` on schemas `public` and `nysana_private`.
  - Enums `public.ingest_status` (`accepted|quarantined|rejected`), `public.event_source` (`device|paper|manual_import|legacy_import`).
  - Catalog tables: `public.event_payload_schema`, `public.event_type_rule` (FK to `event_payload_schema`, `lock_class`/`level` check constraints).
  - `public.event_log` per §3.6 plus `side`, `level`, `uploaded_by`; `tx_id xid8 default pg_current_xact_id()`; `unique (device_id, client_seq)`; 5 indexes (tournament order, stage order, unit order, not-accepted partial, supersedes partial); append-only via `event_log_append_only` trigger calling `nysana_private.deny_mutation()`.
  - Ingest bookkeeping tables: `quarantine_outcome` (append-only, deferred FKs to `event_log` on both `event_id` and `resolution_event_id` as specified), `live_timer`, `protest_case` (deferred FKs on `filed_event_id`/`decided_event_id`), `ingest_rate`, `draw_ticket`.
  - Projections: `proj_stage_status`, `proj_unit_score`, `proj_standing` (with `seed`, unique per stage), `proj_match`, `proj_bracket_slot` (with `kind`), `proj_final_ranking`, `proj_team_standing`, `proj_protest` — each carrying `tournament_id`, `org_id`, `computed_at_seq`, `core_version`.
  - Worker tables: `worker_cursor`, `worker_lease` (singleton row seeded with `epoch = 0`), `recompute_job`.
  - `broadcast_state` with `aa_set_org` and `audit('values')` triggers (matching the pattern used for other tables in the structure migration).
  - RLS enabled on all 20 new tables via a `do $$ ... $$` loop (no policies added — out of scope for this task; consistent with brief).
- `supabase/tests/journal.test.sql` — new pgTAP test file per the brief: 20 `has_table` + 6 `has_column` + `worker_lease.epoch = 0` + append-only insert/update/delete checks on `event_log` = 29 assertions (`plan(29)`).

## Deviations from the brief
None. Both files were transcribed verbatim from the brief; no typos, off-by-one counts, or syntax issues were found that needed correction.

## TDD evidence

**RED** — migration file temporarily moved aside, then:
```
npx supabase db reset
npx supabase test db supabase/tests/journal.test.sql
```
Output (tail):
```
psql:/Users/rzhus/nysana-wt/db/supabase/tests/journal.test.sql:18: ERROR:  relation "public.worker_lease" does not exist
...
# Failed test 1: "table event_log"
...
# Failed test 26: "proj_standing.seed"
Dubious, test returned 3 (wstat 768, 0x300)
Failed 29/29 subtests
Test Summary Report
-------------------
.../journal.test.sql (Wstat: 768 (exited 3) Tests: 26 Failed: 26)
  Parse errors: Bad plan.  You planned 29 tests but ran 26.
Result: FAIL
```
This is exactly the expected failure mode (relations don't exist yet; the run aborts partway through the plan because a bare `select epoch from public.worker_lease` errors out before pgTAP can wrap it, so only 26 of 29 planned subtests even execute). Confirms the test exercises the new schema and fails without the migration.

**GREEN** — migration restored, then:
```
npx supabase db reset
npx supabase test db
```
Output:
```
/Users/rzhus/nysana-wt/db/supabase/tests/journal.test.sql .... ok
/Users/rzhus/nysana-wt/db/supabase/tests/platform.test.sql ... ok
/Users/rzhus/nysana-wt/db/supabase/tests/structure.test.sql .. ok
/Users/rzhus/nysana-wt/db/supabase/tests/util.test.sql ....... ok
All tests successful.
Files=4, Tests=97,  1 wallclock secs
Result: PASS
```
All 4 test files pass (97 assertions total), including the 3 previously-existing suites (util, platform, structure) — no regressions.

## Files changed
- `C:\Users\rzhus\nysana-wt\db\supabase\migrations\20260924000400_journal.sql` (new)
- `C:\Users\rzhus\nysana-wt\db\supabase\tests\journal.test.sql` (new)

## Self-review
- Verified every FK target referenced in the new migration exists in earlier migrations (`tournament`, `organization`, `app_user`, `person`, `device`, `scoring_lease`, `stage`, `result_unit`, `entry`, `match`, `competition`, `event_log` self-refs).
- Verified `nysana_private.deny_mutation()`, `nysana_private.set_org_from_tournament()`, `nysana_private.audit(mode)`, and `nysana_private.uuid_v7()` all exist from earlier migrations and are called with the same argument conventions used elsewhere (e.g. `audit('values')` via `tg_argv`).
- Confirmed `quarantine_outcome.event_id`/`resolution_event_id` and `protest_case.filed_event_id`/`decided_event_id` FKs are `deferrable initially deferred` exactly as required by the dispatch note for later tasks' BEFORE-trigger inserts.
- Confirmed `worker_lease` is seeded as a single row with `epoch = 0` (checked by the `singleton boolean primary key default true check (singleton)` pattern, enforcing at most one row).
- No new `nysana_private` functions were added in this task, so the "explicit revoke on public" controller rule doesn't apply here — noted per instructions but nothing to add.
- RLS is enabled on all 20 new tables per the brief; no policies were added, consistent with the brief's scope (roles/tables only, not RLS policies — those likely land in a later task alongside the ingest trigger).
- No Dart code touched; `dart format`/`dart analyze` not applicable to this task.

## Concerns
None.

---

## Fix round 1 (review findings)

Controller ruling: fix in this task's own migration `20260924000400_journal.sql` with a NEW commit (pre-merge review fix, no history rewrite). Commit `b2e01ea`.

### Findings addressed

1. **(Important) Tenant boundary — composite FKs.** Replaced single-column parent FKs with composite `(x_id, tournament_id) references public.<parent> (id, tournament_id)` for:
   - `live_timer.stage_id` → `stage (id, tournament_id)`
   - `protest_case.stage_id` → `stage (id, tournament_id)`, `protest_case.unit_id` → `result_unit (id, tournament_id)`
   - `proj_stage_status.stage_id` → `stage (id, tournament_id)`
   - `proj_unit_score.unit_id` → `result_unit (id, tournament_id)`
   - `proj_standing.stage_id` → `stage (id, tournament_id)`, `proj_standing.entry_id` → `entry (id, tournament_id)`
   - `proj_match.match_id` → `match (id, tournament_id)`
   - `proj_bracket_slot.stage_id` → `stage (id, tournament_id)`
   - `proj_final_ranking.competition_id` → `competition (id, tournament_id)`, `proj_final_ranking.entry_id` → `entry (id, tournament_id)`
   - `proj_team_standing.stage_id` → `stage (id, tournament_id)`
   - `proj_protest.unit_id` → `result_unit (id, tournament_id)` (nullable column; default MATCH SIMPLE, no explicit keyword needed since that's Postgres's default FK match type)

   All parent tables (`stage`, `result_unit`, `entry`, `match`, `competition`) already carry `unique (id, tournament_id)` from the structure migration, so no parent-side changes were needed. `proj_bracket_slot.entry_id` and other columns not named in the review list were left as plain columns (not in scope).

2. **(Important) `aa_set_org` trigger.** Attached `create trigger aa_set_org before insert or update on public.<t> for each row execute function nysana_private.set_org_from_tournament()` to `live_timer`, `protest_case`, and all 8 `proj_*` tables. Left `event_log` and `quarantine_outcome` untouched, per the ruling (their `org_id` is set by the ingest trigger, which runs before the event row/journal entry exists — `aa_set_org` there would fire too early and break the identity-first path). `broadcast_state` already had this trigger from the original implementation.

3. **(folded minor) `proj_standing.unique (stage_id, seed)`** changed to `deferrable initially immediate`.

4. **(folded minor) `protest_case`** gets `unique (filed_event_id)`.

5. **pgTAP coverage added**, `journal.test.sql` plan bumped from 29 to 31:
   - `throws_ok` — a `proj_standing` row naming a `stage_id` from world `'a'` while `tournament_id`/`org_id`/`entry_id` are world `'b'`'s fails with SQLSTATE `23503` (isolates the composite-FK check to the stage/tournament mismatch specifically, since `entry_id` matches its own tournament `'b'`).
   - `is()` — inserting a `proj_standing` row with `org_id = null` (all other FKs consistent for world `'b'`) ends up with `org_id` backfilled to the tournament's org via `aa_set_org`.

### Verification

```
npx supabase db reset
npx supabase test db
```
Output:
```
/Users/rzhus/nysana-wt/db/supabase/tests/journal.test.sql .... ok
/Users/rzhus/nysana-wt/db/supabase/tests/platform.test.sql ... ok
/Users/rzhus/nysana-wt/db/supabase/tests/structure.test.sql .. ok
/Users/rzhus/nysana-wt/db/supabase/tests/util.test.sql ....... ok
All tests successful.
Files=4, Tests=99,  0 wallclock secs
Result: PASS
```
Also ran the journal file alone to confirm plan count and pass status: `npx supabase test db supabase/tests/journal.test.sql` → `Files=1, Tests=31, ... Result: PASS`. All 4 suites still pass (99 assertions total, up from 97); no regressions in util/platform/structure.

### Files changed (this round)
- `C:\Users\rzhus\nysana-wt\db\supabase\migrations\20260924000400_journal.sql` (edited)
- `C:\Users\rzhus\nysana-wt\db\supabase\tests\journal.test.sql` (edited)

### Concerns
None. All five review items were mechanical and did not conflict with any existing invariant; `set_org_from_tournament()`'s immutability check (raises `P0001` if `tournament_id`/`org_id` change on UPDATE) is unaffected since projection upserts are not expected to change those columns.
