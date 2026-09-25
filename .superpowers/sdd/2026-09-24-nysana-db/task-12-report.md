# Task 12 report — locks, counters, per-side scores/confirmations, auto-protest

Status: DONE
Commit: 2af31b3 feat(db): locks, counters, per-side scoring state, confirmations and automatic protest

## Implemented
`supabase/migrations/20260924001200_ingest_scores.sql` (brief's SQL, plus the deviations below):
- Stubs for other tasks: `recompute_unit_deadlines(uuid)`, `recompute_match_deadlines(uuid)`, `lock_quarantine(event_log)`, `after_protests(event_log)`, `after_broadcast(event_log)`; `cond_/apply_` stubs for groups protests, stage_decisions, lifecycle, rules_quarantine, timer (signatures exactly as in the brief).
- `ensure_unit(uuid, uuid, jsonb)`: race-safe `insert … on conflict do nothing` against `result_unit_end_key` / `result_unit_match_key`, then a select.
- `ingest_lock`: lock classes unit / match_units / stage_exclusive / timer / discipline_row / discipline_stages / quarantine. by_target is resolved from ctx level. Locks go stage first, then units, with units ordered by id. The unit is created here.
- `ingest_counters`: unit_event_no + stage_event_no_seen for unit/match level, stage_event_no for stage level. The side row (`result_unit_side`) is created here. This step runs only after all rejection checks, so side rows only come from accepted or quarantined events.
- `authority_ok`, `refresh_unit` (addendum §5.2 rules), `cond_scores`, `apply_scores`, and the `ingest_conditions` / `ingest_apply` group dispatchers.
- `ingest_after`: pg_notify + after_broadcast for non-rejected events, and after_protests for accepted ones. For an accepted `confirmation.recorded(disputed)` it inserts an internal `protest.filed` from the same author. That insert happens at depth > 1 (set_result is a no-op there), and the GUC is also saved and restored around it.

## Deviations from the brief
1. A `revoke execute … from public` follows every nysana_private function, including the stubs generated in the DO loop (controller ruling).
2. `ingest_lock` calls `ensure_unit` only when `ctx ? 'unit_kind'`. For unit-class events without a subject (e.g. `protest.decision_signed` whose protest_case has no unit), the brief would try to insert a unit with kind NULL. That raises a not-null error and fails the whole batch. With the guard, the unit id just stays null. Defensive only; no behavior the brief specifies changes.
3. Test plan 26 → 30. Four extra assertions follow the controller's instruction that rejected events must not create side rows:
   - a confirmation of an unsubmitted end is rejected (side_not_submitted, after the lock already created the unit) and leaves no side row;
   - the rejected side-2 round entry (no_permission) leaves no side row;
   - the scoring_closed rejection leaves no side row.

## TDD evidence
RED: `npx supabase db reset && npx supabase test db` with only the test file present:
```
ingest_scores.test.sql: ERROR: more than one row returned by a subquery used as an expression (line 94)
Failed test 3: "unit_event_no counts events of the unit"  have: {NULL,NULL} want: {1,2}
Failed test 4: "the side row exists in entered"  have: NULL
Failed test 6/7/9/11/13 ...
Failed 19/26 subtests; Result: FAIL
```
This failure was expected: the counters, units and side rows came from the stubs. The subquery error happened because the stub dispatch accepted both voids, so the `score.voided accepted` query returned 2 rows.

GREEN: `npx supabase db reset && npx supabase test db` → all 12 files ok, `Files=12, Tests=455`, `Result: PASS` (includes generated/conformance and ingest_identity).
`cd server/db_it && dart test` → All tests passed.

## Files
- supabase/migrations/20260924001200_ingest_scores.sql (new)
- supabase/tests/ingest_scores.test.sql (new)

## Self-review / concerns
- A unit row created in the lock step stays in place when the same event is later rejected in conditions. The event row itself is also kept, and it references the unit. This is what the brief specifies (the unit is created in the lock step). Such a unit has no side rows and stays `entered`. Authorization trusts only side rows and proj_match, so it gains no rights from this.
- A `protest.filed` with a subject (including the auto-protest) also creates a side row in counters, because it is unit level and has ctx entry_id. That fits "sides only from accepted/quarantined events". Task 13 may want to revisit it.
- The auto-protest copies the outer event's lease_id. If that lease has expired, the auto-protest goes to quarantine as lease_expired, which fits plan ruling 9 (no rights or window checks, but quarantine candidates still apply).

---

## Fix round 1 (commit 08a68ae)

Changes, all in migration 20260924001200_ingest_scores.sql and its test. History was not rewritten.
1. **Timer lock:** the `timer` lock class now takes the stage `FOR UPDATE` first, then live_timer `FOR UPDATE`. Before, it took the stage `FOR SHARE` and ingest_counters later updated the same row, and that upgrade could deadlock two concurrent timer events. No pgTAP test for this: it needs two concurrent sessions.
2. **Side rows only from scores:** `ingest_counters` creates `result_unit_side` rows only for `score.entered` and `score.submitted`. Test: u_tm1 files `protest.filed` on round 1, side 2 of m11, claiming e1. It is accepted (cond_protests is still a stub) and creates no side row.
3. **Deadlock retry:** `submit_one` is redefined with `create or replace`. The only change from Task 8 is one new handler: `when deadlock_detected` returns `{"status": "retry", "reason": "deadlock", "retry_after_ms": 500}`. The revoke from public and the grant to authenticated and nysana_import are re-issued. Test: a temporary BEFORE INSERT trigger raises 40P01. The answer is retry:deadlock and no unit is left behind.
4. **`side_entry_mismatch`:** checked in `ingest_conditions` (under the unit lock) before the group dispatch. A unit-level event whose side row already exists with a different entry_id than ctx.entry_id is rejected. Test: a judge with targets [1, 2] enters round side 1 claiming e2 while side 1 is e1. Answer: rejected:side_entry_mismatch, and side 1 keeps its entry and state.
   - No reason-code list exists in code: `coreReasonCodes` was not touched, and there is no DB list or check constraint.
   - The only lists are the plan document and global-constraints.md (step 16 row). I did not edit those; the controller should add `side_entry_mismatch` there.
5. **`unit_required`:** `ingest_lock` raises P0001 'unit_required' when a unit or match_units event ends up without a unit. Tests: throws_ok on direct `ingest_lock` calls (protest.decision_signed with level unit; shootoff.judged with level match).

plan(30) → plan(37).

RED: fixes 2, 3, 4 and 5 were temporarily reverted in the migration, then `npx supabase db reset && npx supabase test db` was run:
- the deadlock test aborted the file (`ERROR: simulated deadlock`, uncaught);
- test 24 "a protest (accepted) creates no side row" had 1, wanted 0;
- tests 26 and 29–31 failed because the planted side 2 → e1 made j2's events fail (confirmation rejected:no_permission, round stayed entered). This reproduces the review probe;
- test 27 had rejected:side_submitted, wanted side_entry_mismatch;
- tests 34 and 35 got no exception.

GREEN: `npx supabase db reset && npx supabase test db` gives Files=12, Tests=462, Result: PASS. `server/db_it` `dart test` passes.
