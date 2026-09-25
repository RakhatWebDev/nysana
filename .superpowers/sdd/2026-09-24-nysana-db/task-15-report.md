# Task 15 report — stage lifecycle

Status: DONE
Commit: 79a5c6a feat(db): stage lifecycle with freshness check, certification signatures, revoke and publish

## Implemented
`supabase/migrations/20260924001500_ingest_lifecycle.sql` (brief's migration, near-verbatim):
- `nysana_private.blocking_flags()`: the 11 §2.8 codes.
- `nysana_private.stage_fresh(uuid)`: the projection row exists and has no error; no accepted/quarantined stage event above `(cursor_tx, cursor_seq)` except ones from this transaction; no unresolved quarantine; no blocking flag (`code` or `code:ref`).
- `nysana_private.final_instance_ok(event_log)`: `authority_ref` points to an accepted event of the same tournament. With appeals enabled that must be `appeal.decided`. Otherwise it must be `protest.legacy_decided`, or a `protest.decision_signed` whose case is `decided`. A `quarantine.resolved` never qualifies.
- `nysana_private.cert_cycle_start(uuid)`: the `stage_event_no` of the last accepted `stage.validated`.
- `cond_lifecycle` / `apply_lifecycle` replace the Task 12 stubs, with the exact signatures. Conditions and transitions follow the brief's table.
- Every new function is followed by `revoke execute … from public`. No grants.

Carry-overs:
- a. `apply_lifecycle(stage.scoring_closed)` calls `recompute_stage_deadlines`. A test checks that with the `stage_completed` anchor the side deadline is null before closing and equals `scoring_closed_at + 1800s` after it.
- b. `open_protests` counts cases in `open` and in `disagreement`. Both have tests.
- c. `scoring_closed` and `validated` check `result_unit_side` only. A test plants an empty leftover unit (no sides); it blocks neither closing nor validation.
- d. Nothing to change: the tally is Task 13's.
- final_instance_ok: `quarantine.resolved` leads to `quarantined:authority_required` (brief test).

## Tests
`supabase/tests/lifecycle.test.sql` has 37 tests: the brief's 22 plus 15 new ones. The new tests are in world `c`:
- `stage_not_started`
- `stage_not_validated` for `certified` and for `revoked` on an open stage
- carry-overs a, b and c
- revoke from `validated` without an authority is accepted and reopens the stage
- `final_instance_ok` for a board signature of a decided protest (true) and of an undecided protest (false)
- with appeals enabled: `appeal.decided` (true) and `protest.legacy_decided` (false)

RED (`npx supabase db reset && npx supabase test db`, tests written, no migration): lifecycle failed 20 of 33 run ("Bad plan 35/33"). The stubs accept everything: e.g. `have: accepted want: rejected:not_fresh`, `have: open want: certified`. The script also stopped at `ERROR: function nysana_private.final_instance_ok(event_log) does not exist`. This was expected.

GREEN: `npx supabase db reset && npx supabase test db` gives `Files=15, Tests=571 … Result: PASS`, conformance included. `cd server/db_it && dart test` gives `All tests passed!`.

## Deviations
1. In `final_instance_ok` I replaced `case when … then … else … end` with the equivalent boolean `(enabled and appeal) or (not enabled and (…))`. This avoids the known Supabase CLI splitter quirk. Behavior is the same.
2. I added `revoke execute … from public` after each function (controller ruling).
3. The test has 15 extra assertions for the carry-overs; the plan goes from 22 to 37.

## Self-review / notes
- Test pitfall: calling `final_instance_ok(tests.row(... tests.raw_event(...)))` in one statement returns false. The stable function uses the statement snapshot, so it does not see the row inserted in the same statement. The authority events are therefore created first, in a `do` block via `tests.put`.
- `final_instance_ok` accepts any `protest.decision_signed` of a decided case, not only the deciding signature (`decided_event_id`), as the brief says. It also does not check that the decision belongs to the same stage as the revoked one. Tightening either is a possible follow-up.
- Revoking from `validated` needs no authority (brief table). `stage.published` needs no freshness check (brief).
- Files: `supabase/migrations/20260924001500_ingest_lifecycle.sql`, `supabase/tests/lifecycle.test.sql`.

---

# Fix round 1 (commit 4484021)

## Changes
`20260924001500_ingest_lifecycle.sql`:
1. **Revoke authority must concern this stage.** `final_instance_ok` itself is unchanged and still stage-agnostic, for Task 16. At the `certification.revoked` call site the authority event must also have `stage_id = e.stage_id`. For `protest.decision_signed`, only the case's deciding event counts (`protest_case.decided_event_id = authority_ref`).
2. **`stage.validated` needs closed scoring.** It is rejected with `scoring_not_closed` when `scoring_closed_at is null`; this check runs before freshness. A side with a null `protest_deadline` counts as `protest_window_open`, but only when the stage has a `protest_window`. Deviation: without this guard, a stage with no protest window (null deadlines on every side) could never be validated.
3. **`stage_fresh` own-transaction exclusion.** It now applies only to own-transaction events of type `stage.scoring_closed`, `stage.validated` or `stage.certified`.

`lifecycle.test.sql` now has 57 tests (was 37):
- World a:
  - The first `stage.validated` now expects `scoring_not_closed`.
  - New: after closing, with no projection row, validation is `not_fresh`.
  - The cursor fixture moves past the raw quarantined event, so the "unresolved quarantine" test isolates that one reason.
  - New: `stage.certified` is `not_fresh` when a blocking flag is set.
  - New: `not_signer`. `u_director` gets `no_permission` (no `result.certify`), so the test narrows `signer_roles` to `["technical_delegate"]` and signs as `u_hj`, then restores the roles.
  - New: a legacy decision on s2 does not reopen certified s1 (`quarantined:authority_required`).
- World c:
  - `required_signers` is 2.
  - The projection fixture comes after the raw `protest.filed` row, via `pg_temp.cursor_c()` (upsert to the current max seq).
  - Batch `[score.corrected, stage.validated]` in one `submit_events` call: the second is `not_fresh`.
  - A null side deadline gives `protest_window_open`.
  - Signature reset: td signs, validation is revoked, the stage is re-validated. td signs again and is accepted, the stage stays `validated`, then hj signs and it becomes `certified`.
  - Revoking the certified stage with a non-deciding signature of the decided case gives `quarantined:authority_required`. The deciding signature is accepted and the stage is `open`.
  - Direct `final_instance_ok` tests still pass: a non-deciding signature of a decided case is true (stage-agnostic by design).
- Freshness with a foreign `tx_id` (raw rows, `tx_id` = current xid + 1000; `stage_fresh` called directly on c s2):
  - baseline fresh
  - another stage above the cursor: fresh
  - same stage above the cursor: not fresh
  - cursor advanced: fresh
  - `error` set: not fresh

## Evidence
- RED: new tests run against the round-0 migration: 8 failures (1, 22–23, 35–37, 46–47). 23, 37 and 47 are knock-on failures: an earlier revoke or validation was accepted too early. The foreign-tx tests pass on the old code too; the old exclusion already handled foreign transactions, so they are coverage tests.
- GREEN: `npx supabase db reset && npx supabase test db` gives `Files=15, Tests=591 … Result: PASS`. `server/db_it` `dart test` gives `All tests passed!`.
