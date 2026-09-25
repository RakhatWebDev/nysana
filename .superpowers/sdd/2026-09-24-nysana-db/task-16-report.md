# Task 16 report — rules approval / reapproval, quarantine resolution

Status: DONE_WITH_CONCERNS
Commit: 06f2a97 feat(db): rules approval and reapproval, bulk quarantine resolution with re-checked conditions

## What was implemented
Migration `supabase/migrations/20260924001600_ingest_rules_quarantine.sql`:
- `nysana_private.admitted(l)`: accepted, or quarantined with a `quarantine_outcome` of accept. This is the single helper predicate for carry-over (a).
- `nysana_private.in_force(l)`: redefined through `admitted`. Behaviour is unchanged.
- `quarantine_selection(e)`: as in the brief. It filters by `tournament_id`, so event_ids of another tournament give `nothing_to_resolve` (carry-over d).
- `reapproval_stages(td)`: as in the brief.
- `lock_quarantine(e)`: locks the selected events' stages FOR UPDATE in stage_id order, then their units FOR UPDATE in id order (ruling 12/17). Two additions:
  - For a selected `rules.*` event, it first locks the tournament_discipline row, and the discipline's stages go into the same ordered stage lock. This matches the discipline_stages order: discipline, then stages.
  - For a selected match-level event, all units of the match go into the same ordered unit lock, because a release runs recompute_match_deadlines.
- `quarantine_recheck(l)` (new): re-checks an event on accept (ruling 2):
  - It runs `ingest_resolve`, then `ingest_conditions`.
  - A non-lifecycle event of a stage that is not `open` gives reject `stage_not_open`. This check runs before the conditions, so a release never re-opens a closed stage (carry-over c).
  - Lifecycle events (`stage.*`, `certification.revoked`) are checked by `cond_lifecycle` itself.
  - A `stage.certified` signature from an earlier certification cycle (stage_event_no <= cert_cycle_start) gives reject `stage_not_validated`.
  - If the re-check returns a quarantine verdict, it is ignored: the head judge's release is the authority (spec §2.6 table, "решение коллегии или quarantine.resolved"). The exception is `certification.revoked`, which gives reject `authority_required`, because only a final-instance decision re-opens a certified stage.
- `cond_rules_quarantine` / `apply_rules_quarantine`: follow the brief. Signature counting and duplicate_signature use `admitted` and are scoped to the tournament. On a release, the outcome row is written before `ingest_apply` + `after_protests`, so the released event already counts in `in_force`/`admitted` queries. A released `confirmation.recorded(disputed)` files the automatic protest (details under deviations).
- create or replace of earlier functions (see the carry-over list below).

Test file `supabase/tests/rules_quarantine.test.sql`: the brief's 24 tests plus 13 more (37 in total). The extra tests cover:
- `rules_not_approved` and `not_signer`
- event_ids of another tournament give `nothing_to_resolve`
- releasing an event of a validated stage gives `reject:stage_not_open`, and the stage stays validated
- releasing a `certification.revoked` gives `reject:authority_required`, and the stage stays certified
- a released disputed confirmation files the automatic protest
- a released board signature does not decide the protest alone; it counts for duplicate_signature, and a later live signature's tally counts it and decides the protest
- stage_fresh is false while the release is above the projection cursor, and true once the cursor passes it
- a quarantined match.completed opens no protest window; its release recomputes the match deadlines

## Carry-over (a): every "accepted only" query changed
All were changed via create or replace in this migration. The bodies are copied byte-for-byte from the latest definition except for the lines noted.
1. `authority_ok` (Task 12): the authority event must be `admitted(a)`.
2. `apply_scores` (Task 12): the check for "another score.submitted of the side still in force" now uses `in_force(l)`.
3. `protest_tally` (Task 13): signatures are counted with `admitted(l)`. The current signature is also ordered by `coalesce(e.unit_event_no, max)` instead of always last. For live events this is identical, because unit_event_no is assigned before apply. It stops a released old signature from overriding a person's later signature.
4. `cond_protests` (Task 13): duplicate_signature uses `admitted(l)`.
5. `final_instance_ok` (Task 15): uses `admitted(a)`.
6. `cert_cycle_start` (Task 15): uses `admitted(l)`.
7. `cond_lifecycle` (Task 15): the certification duplicate_signature check uses `admitted(l)`.
8. `apply_lifecycle` (Task 15): the certification signature count uses `admitted(l)`.
9. `in_force` (Task 13): redefined via `admitted`; semantics unchanged.
10. `stage_fresh` (Task 15): one new check. If an accepted quarantine outcome for an event of the stage has its resolution event above the projection cursor, the stage is not fresh. Otherwise the stage could be validated right after a release, before the worker has projected the released event.
11. `submit_one` (Task 13 version): `quarantine_outcome_pkey` was added to the concurrent_duplicate retry list. Two resolutions of the same tournament-level event have no common stage lock.

`match_completed_at` already used `in_force`, so it needed no change.

## Carry-over (b)
- **match.completed / score.voided:** releasing either runs `after_protests(l)`, which calls `recompute_match_deadlines` (tested).
- **protest.decision_signed:** a released signature goes through `apply_protests`, which re-runs the tally, and later tallies also count it (tested).
- **confirmation.recorded(disputed):** a released disputed confirmation files the automatic `protest.filed` (tested). It is an internal event authored by the resolver (the quarantine.resolved author), with no device and no lease. It cannot be authored by the confirming judge, because ingest step 3 requires `author_user_id = auth.uid()`. The confirmation's own lease is usually the expired one that caused the quarantine, so reusing it would quarantine the protest again.

## TDD evidence
RED: ran `npx supabase db reset`, then `cd supabase/tests && psql ... -f rules_quarantine.test.sql` with the brief's test only and no migration. Result: 16 of 24 failed. For example:
- tests 1–3 had `accepted` where `rejected:params_not_validated` was expected
- test 12 had `1:validated` where `2:open` was expected
- tests 21–23 had outcome NULL

This is expected, because the Task 12 stubs accept everything and write no outcomes.

Extra check: I ran the extended test file against the brief's migration text alone.
- Tests 29 and 30 fail. The revoke is accepted and re-opens the certified stage; no automatic protest is filed.
- An aborted transaction then stopped the rest of the file.
- So the carry-over code is exercised by the extra tests.

GREEN:
- Focused file: 37/37 ok.
- `npx supabase db reset && npx supabase test db` gives `Files=16, Tests=628 … Result: PASS` (conformance included).
- `cd server/db_it && dart test` gives "All tests passed!".

## Files
- supabase/migrations/20260924001600_ingest_rules_quarantine.sql (new)
- supabase/tests/rules_quarantine.test.sql (new)

## Deviations from the brief
- The brief's `apply_rules_quarantine` used `case … end` inside the INSERT values. I replaced it with a `v_outcome` variable, to avoid the CLI splitter quirk and for readability.
- The brief did the re-check inline (resolve plus conditions). It is now in `quarantine_recheck`, with the additions listed above.
- Every function in this migration gets `revoke execute … from public` (controller ruling). `submit_one` keeps its grant, which is restated explicitly.
- Reapproval queries are also scoped by `tournament_id`, and duplicate_signature/count use `admitted`.
- `lock_quarantine` also locks the discipline row and stages for selected rules events, and all units of a match for selected match-level events.
- 13 tests were added; the plan went from 24 to 37.

## Self-review / concerns
1. **Lifecycle events of a closed stage:** except for lifecycle events, any quarantined event of a non-open stage is rejected as `stage_not_open` on release. This includes `stage.protest_window_changed`, which the live path accepts on a validated stage. I chose this to follow carry-over (c) literally; it is a conservative choice.
2. **stage.validated can never be released successfully:** it is itself an unresolved quarantine of the stage, so the re-check returns not_fresh. The TD has to validate again live.
3. **Relative ordering is not revisited:** released events keep the unit_event_no/stage_event_no they got at ingest time. The only correction is the certification-cycle check (stale signature gives stage_not_validated). Any other "latest by unit_event_no" logic treats a released event at its original position.
4. **A released quarantine.resolved:** possible only if the resolution itself was quarantined, for example from a revoked device. Applying it runs a nested resolution without taking lock_quarantine's ordered locks. Row UPDATEs still take implicit locks, and a deadlock becomes a retry. This is not tested.
5. **Selection with neither event_ids nor filter:** it selects every unresolved quarantined event of the tournament. Spec §2.9 item 5 requires one of the two. This is assumed to be enforced by the Task 10 structure checks; I did not verify that here.
6. **Concurrent overlapping resolutions:** the two-session deadlock test is still deferred to Task 23, as the brief says.

---

## Fix round 1 (commit f687c94)

Changes, in the same migration 20260924001600 and its test file:
1. **Quarantined resolution:** `quarantine_recheck` now rejects a released `quarantine.resolved` up front with the reason `resolution_not_releasable`, so no nested resolution runs.
2. **Frozen selection:**
   - `lock_quarantine` computes the preliminary selection once. It then takes the ordered locks (discipline rows, then stages, then units). Under those locks it returns `uuid[]`: the preliminary ids that still have no outcome, in seq order.
   - It was dropped and recreated with this new return type; the argument signature is unchanged and the revoke is kept.
   - `ingest_lock` (the Task 12 body, byte-identical except the quarantine branch) passes the list through ctx as `quarantine_ids`.
   - The condition gives `nothing_to_resolve` when the list is empty.
   - The apply step loops only over those ids. It also skips any id that got an outcome after the loop opened. The filter is never re-evaluated.
3. **Reapproval authority bound to the discipline:** when certified or published stages are affected, `final_instance_ok(e)` must hold and the authority event's `stage_id` must be one of `reapproval_stages(td)`. Otherwise the event is rejected with `authority_required`.
4. **Rejected targets:** `ingest_resolve` (the Task 10 body, byte-identical except the target check, revoke kept) now treats a target whose quarantine outcome is reject like a rejected target: `supersedes_target_rejected`.
5. **Protest window change:** `stage.protest_window_changed` is exempt from the `stage_not_open` release check. `cond_protests` applies the live rule (the stage must be started).
6. **Automatic protest:** the protest filed on release now carries `authority_ref` = the released confirmation's event_id.
7. **Tests** (the plan went from 37 to 47):
   - a decision on a stage of another discipline does not authorize a reapproval
   - the automatic protest's authority_ref
   - voiding a target rejected from quarantine gives `supersedes_target_rejected`
   - the client_seq_from/to filter is inclusive (10 and 11 rejected, 12 untouched)
   - a mixed own+foreign event_ids list: the foreign event gets no outcome
   - the lease_id filter
   - the exact repro for item 1: the outer resolution is accepted; Q1 gets reject `resolution_not_releasable`; E gets accept; E0, which was not listed, stays unresolved
   - a released protest window change applies to a validated stage

RED: I ran the new test file against the round-0 migration (HEAD~). 7 tests failed:
- 14: accepted instead of `authority_required`
- 15: a knock-on of 14 (`duplicate_signature`)
- 32: the automatic protest carried no authority_ref
- 40: accepted instead of `supersedes_target_rejected`
- 45: `retry:concurrent_duplicate` instead of accepted (the loop)
- 46: no outcomes
- 47: `reject:stage_not_open`

GREEN:
- The focused file: 47/47 pass.
- `npx supabase db reset && npx supabase test db` gives `Files=16, Tests=638 … Result: PASS`.
- `server/db_it` `dart test`: all tests pass.

Notes:
- **Events that arrive after the preliminary selection** are not part of the frozen list, even if they match the filter. They need a later resolution.
- **Test adjustment:** the test reads the quarantined resolution's id as postgres, because authenticated has no read policies.
