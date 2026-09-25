# Task 13 report: protests, board quorum, protest windows, match.completed in force

Status: DONE_WITH_CONCERNS
Commit: 7e3c44c feat(db): protests, board quorum, protest windows and the match.completed in force

## Implemented
New file `supabase/migrations/20260924001300_ingest_protests.sql`. It is the brief's SQL verbatim, with one addition: a `revoke execute … from public` after every function, per the controller ruling. No grants are added, and the brief lists none.
- `in_force(event_log)`: the event is in force if it was accepted directly or accepted from quarantine, and no in-force `score.voided` voids it.
- `match_completed_at(uuid)`: the `effective_at` of the in-force `match.completed` with the highest `unit_event_no` in the match-level unit.
- `recompute_unit_deadlines`, `recompute_match_deadlines` (replacing the Task 12 stubs with the same signatures) and `recompute_stage_deadlines`. Supported anchors: unit_submitted, match_completed, stage_completed. With no window or no anchor, the deadline is null.
- `protest_tally`: supports quorum `all` and `majority`. Each person counts once. If signatures give more than one outcome, the case becomes `disagreement`. Once quorum is reached with a single outcome, the case becomes `decided`, the side becomes `confirmed`, and `refresh_unit` runs.
- `cond_protests` / `apply_protests` / `after_protests` replace the Task 12 stubs with the same signatures. They return exactly the reason codes the brief specifies.
  - `protest.filed` creates only a `protest_case`. It never touches `result_unit_side`.
  - Internal events and `legacy_import` skip the window check.

New file `supabase/tests/protests.test.sql`: the brief's test verbatim, plan(21).

## TDD evidence
RED: `npx supabase db reset && npx supabase test db`, run with only the test file present:
```
# Failed test 1: "unit_submitted anchor: deadline = submit + window"  have: NULL want: 00:30:00
# Failed test 3: "protest ids are unique"  have: accepted want: rejected:protest_exists
# Failed test 7: "first board signature"  have: rejected:unknown_entity want: accepted
...
Failed 18/21 subtests (1, 3, 5-17, 19-21); Files=13, Tests=483; Result: FAIL
```
This was the expected failure: the stubs gave null deadlines and created no `protest_case`, so signatures resolved to unknown_entity.

GREEN: `npx supabase db reset && npx supabase test db` passes all 13 files, including generated/catalog and conformance. Files=13, Tests=483, Result: PASS.
`cd server/db_it && dart test` also passes.

## Deviations from the brief
Only the revoke lines, which the controller ruling requires. The brief's commit command lacked the `Claude-Session` trailer; the commit uses the cloud-environment trailer.

## Self-review / concerns
1. **Race with an uncommitted round unit (flagged by the controller).** `match.completed` has no condition over "all units of the match", so the brief lets a round land after completion anyway. The problem is the deadline.
   - `match.completed` locks the match's existing units. A round unit that another uncommitted transaction has just inserted is invisible to both the lock and `recompute_match_deadlines`.
   - That round's own `score.submitted` → `refresh_unit` → `recompute_unit_deadlines` ran before `match.completed` committed, so it saw no in-force completion.
   - Result: after both commits, that round's sides keep `protest_deadline = null`. No protest can be filed on them (`protest_window_not_open`), and a future `protest_window_open` check would treat the window as closed.
   - Any later event on that unit, or on the match, recomputes the deadline and repairs it. Not redesigned.
2. **Quarantined events.**
   - `after_protests` runs only for `ingest_status = 'accepted'` (Task 12 `ingest_after`). A `match.completed`, or its void, that is later accepted out of quarantine will not trigger `recompute_match_deadlines`. `match_completed_at` itself does count it, through `in_force`.
   - The same gap applies to board signatures: `protest_tally` and `duplicate_signature` count only `ingest_status = 'accepted'` signatures, not quarantine-accepted ones.
   - The quarantine-resolution task should call the recompute/tally for these events.
3. **stage_completed anchor.** The deadline is recomputed only when something calls `recompute_stage_deadlines`/`recompute_unit_deadlines`. The lifecycle task's `stage.scoring_closed` apply should call `recompute_stage_deadlines`.
4. **Two `protest.filed` events with the same `protest_id` on different units at the same time** each pass the `protest_exists` check under their own unit lock. The second one then hits `protest_case_pkey`. `submit_one` re-raises unique violations other than its two known constraints, so the whole batch gets a server error instead of `rejected:protest_exists`. This needs a client uuid collision or a malicious replay; left as is.
5. **Disagreement is terminal.** Once a case is in `disagreement`, every later signature gets `protest_not_open`. The brief/spec defines no path that resolves a disagreement.
6. The `majority` quorum is implemented but the test does not exercise it; the test covers only `all`.

## Files
- supabase/migrations/20260924001300_ingest_protests.sql (new)
- supabase/tests/protests.test.sql (new)

---

## Fix round 1 (commit 00527d5)

The migration 20260924001300_ingest_protests.sql and its test were edited in a new commit; history was not rewritten. Quorum and disagreement behavior was not changed.

1. **`protest_case_pkey` race is a retry.** The migration now ends with `create or replace nysana_private.submit_one(jsonb)`.
   - It is byte-identical to the Task 12 version except for one line: the unique-violation constraint list gains `'protest_case_pkey'`, so that violation also returns retry `concurrent_duplicate` (retry_after_ms 100).
   - The revoke from public and the grant to authenticated and nysana_import are re-issued, as in Task 12.
2. **`protest_exists` is scoped to the tournament.** The check now also requires `pc.tournament_id = e.tournament_id`. There is no test for this scoping; the coordinator did not ask for one.
   - Side effect: if a `protest_id` is reused across tournaments, the insert hits `protest_case_pkey` and the client gets retry `concurrent_duplicate` instead of `protest_exists`.
3. **Tests: plan(21) → plan(32).**
   - A protest filed exactly at the deadline (side deadline set to now(), which equals server_received_at) → `rejected:protest_window_not_open`.
   - In-force completion is chosen by `unit_event_no`. `match.completed` C1 has its `effective_at` moved to now()+1h: the append-only trigger is disabled for that update only, inside the rolled-back transaction. C2 then gives deadlines now()+30m.
   - Voiding C2 falls back to C1 (deadline now()+90m).
   - Void of a void: the `score.voided` that targets the void of C2 is accepted, and it changes nothing. `match_completed_at` stays now()+1h and the deadlines stay now()+90m.
   - Majority quorum with 3 board roles: after the 1st signature the case is still `open`; the 2nd distinct signer makes it `decided:rejected`.
   - One person with two board roles (u_cred given head_judge too; quorum all, 2 roles): the signature is accepted and the case stays `open`.
   - The `protest_case_pkey` race is simulated by a temporary BEFORE INSERT trigger on protest_case that raises unique_violation with that constraint. The answer is `{"status":"retry","reason":"concurrent_duplicate","retry_after_ms":100}`, and no event_log row is left.

**RED:** I temporarily removed `protest_case_pkey` from the list and ran `npx supabase db reset && npx supabase test db`. Result: `ERROR: simulated race` aborted protests.test.sql ("planned 32 tests but ran 28"), Result: FAIL. The other new tests pin the existing behavior and passed on the first run, as the review expected.

**GREEN:** `npx supabase db reset && npx supabase test db` gives Files=13, Tests=494, Result: PASS. `server/db_it` `dart test` passes.

---

## Fix round 2 (commit d69e4fa): owner decisions Q1/Q2 and the protest_exists revert

Changes are in 20260924001300_ingest_protests.sql and its test, in a new commit. The revoke rule is kept.

**A. Q1: quorum semantics**
- `protest_tally` first takes each person's latest accepted signature (highest `unit_event_no`). The event being applied always counts as that person's latest.
- Then, for each outcome among those latest signatures:
  - `all`: the outcome reaches quorum when its signers' `role_keys(tournament, person, signature server_received_at) ∩ board` covers every board role. A person holding two board roles covers both but is still one signer.
  - `majority`: the outcome reaches quorum when its distinct signers number at least `cardinality(roles)/2 + 1`.

**B. Q2: re-signing and disagreement**
- If exactly one outcome reaches quorum, the case is `decided` with that outcome: `decided_event_id` is set, the side is `confirmed`, and `refresh_unit` runs.
- Otherwise the case is `disagreement` if the latest signatures differ, and `open` if they agree. `outcome` is set back to null in both cases.
- Interpretation: when latest signatures differ, the case is decided only if exactly one outcome reaches quorum. This follows the phrase "no outcome has quorum". If two outcomes both reach quorum, which is possible under `majority` with more signers than roles, the case is `disagreement`.
- `cond_protests`:
  - `protest_not_open` now applies only when the status is neither `open` nor `disagreement`. This also covers `protest.legacy_decided`, so a legacy decision can resolve a disagreement.
  - `duplicate_signature` now applies only when the person's latest accepted signature has the same outcome as the new one.
- The tally holds the latest signatures in arrays (`unnest(v_p, v_os, v_at)`), not a temp table.

**C. Global protest_exists**
- The tournament filter is removed; there is a comment explaining why.
- The `protest_case_pkey` → retry `concurrent_duplicate` mapping in `submit_one` is kept.

**Tests: plan(32) → plan(39)**
- Q2, on the existing p2 disagreement: u_hj re-signs `rejected` → `duplicate_signature`; u_hj re-signs `upheld` → accepted; p2 is then `decided:upheld`.
- Q1 (board [credentials_chair, head_judge], quorum all):
  - u_hj and a second head judge (hj2, a new user) sign `upheld` → the case stays `open`.
  - u_cred then signs `upheld` → `decided:upheld`.
- The earlier round-1 test "two roles of one person count once (all)" is replaced to match Q1:
  - u_cred, now holding both roles, signs p6 → `decided:upheld` under `all`.
  - Board [credentials_chair, head_judge, chief_secretary], quorum majority: u_cred signs p9 → accepted, and p9 stays `open` (one signer, needs 2).
- C: u_tm1 in world a files with protest_id `pl` from world b → `rejected:protest_exists`.

**RED:** the new test file was run against the round-1 migration (stashed). Tests 18–20, 30, 32 and 39 failed:
- `protest_not_open` instead of `duplicate_signature` or accepted;
- two head judges gave `decided`, the two-role person did not decide;
- the foreign id gave `retry:concurrent_duplicate`.

**GREEN:** `npx supabase db reset && npx supabase test db` gives Files=13, Tests=501, Result: PASS. `server/db_it` `dart test` passes.
