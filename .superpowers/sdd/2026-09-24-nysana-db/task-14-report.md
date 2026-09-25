# Task 14 report — stage.started with the seeding check, stage decisions

Status: DONE_WITH_CONCERNS
Commit: b19a751 feat(db): stage start snapshot with certified-seeding check, stage decisions

## What was implemented
- `supabase/migrations/20260924001400_ingest_stage_decisions.sql` (brief's Step 3 SQL):
  - new `nysana_private.bracket_snapshot_ok(event_log)`: the bracket size is a power of two and at least 2; there are size − 1 main matches and at most one third-place match; each match's round and position fall inside the bracket; no match is repeated; no `match_id` already exists in `match`; every seed appears in `entries`.
  - `cond_stage_decisions` replaces the Task 12 stub with the same name and signature. It covers `stage_already_started`, `previous_stage_not_certified` (the previous stage is locked `for share`), `snapshot_invalid`, `seeds_mismatch` (seeds are matched against `proj_standing.seed` of the certified qualification, and a seed larger than the bracket size is also rejected), `not_elimination_stage` (checked before `stage_not_open`), `stage_not_open`, the `authority_required` quarantine for `seed.swapped` / `bracket.override`, and `target_occupied`.
  - `apply_stage_decisions` replaces the Task 12 stub with the same name and signature. On start it writes the snapshot's places to `target_assignment`, the entries to `stage_field` and the matches to `match` with their payload ids, and sets `started_at = effective_at` plus `bracket_size` (elimination stages only). On `target.reassigned` it upserts the entry's place.
  - `revoke execute ... from public;` follows each of the three functions (controller ruling). The brief lists no other grants.
- `supabase/tests/stage_decisions.test.sql`: the brief's test (20 checks) plus one added check (21 in total).

## Deviations from the brief
1. **Test: `tests.match_id` called as `authenticated`.** The brief's `bracket.override` case called `tests.match_id(...)` inside the submitted event while the role was `authenticated`. RLS on `match` (no select policies until Task 20) made it return NULL, so the event was rejected with `payload_schema`. Fix: the id is saved as postgres right after the bracket start, using `do $$ perform tests.put('final', tests.match_id(...)) $$`, and read back with `tests.val('final')`. The test's intent is unchanged.
2. **Repeated `match_id` inside the payload** (falls under the brief's "matches repeat" rule). The brief's SQL only checked for repeated (kind, round, position). Two matches sharing one `match_id` hit `match_pkey` during apply. `submit_one` re-raises a unique_violation on `match_pkey`, so the whole batch would fail. Added to `bracket_snapshot_ok`: `count(distinct match_id) <> jsonb_array_length(matches)` → false (`snapshot_invalid`). Added test "a match id is not repeated in the snapshot", so `plan(20)` became `plan(21)`.

## TDD evidence
- RED: `npx supabase db reset && npx supabase test db` with only the test file present → `stage_decisions.test.sql Failed 18/20` (tests 1–4 and 6–11 got `accepted`, 7 and 14 got 0 rows, 13 got NULL, 15/18/19 got `stage_not_started`, and so on). This is expected: the stubs check nothing and nothing writes `stage_field`.
- First GREEN attempt: 19/20 passed. Test 17 got `rejected:payload_schema` (the RLS problem in deviation 1). Fixed in the test.
- The added check without the new condition: the test file aborted after 11 checks ("planned 21 but ran 11"), because the `match_pkey` violation propagated. With the condition in place it passes.
- GREEN: `npx supabase db reset && npx supabase test db` → `All tests successful. Files=14, Tests=522 ... Result: PASS` (includes conformance).
- `cd server/db_it && dart test` → `All tests passed!`

## Files
- supabase/migrations/20260924001400_ingest_stage_decisions.sql (new)
- supabase/tests/stage_decisions.test.sql (new)

## Self-review / concerns
- **A place held by an entry outside the snapshot (not fixed, needs a decision).** Suppose the snapshot gives entry X place 1A, but 1A is already held in `target_assignment` of this stage by entry Y, and Y is not in the snapshot (for example Y dropped out before the start). The upsert then conflicts on `target_assignment_place_key`. That constraint is DEFERRABLE INITIALLY DEFERRED, so the error only fires at commit and fails the whole `submit_events` call, not just this event. The brief only checks for repeated places inside the snapshot. Possible fixes: delete this stage's `target_assignment` rows for entries not in the snapshot, or reject with `snapshot_invalid`. Either one changes behavior the brief specifies, so I left it for the controller.
- `target.reassigned` onto a place held by an entry outside `stage_field` is also rejected with `target_occupied`. That is consistent with the brief's condition.
- The brief's `seeds_mismatch` check reads `proj_standing` without a lock. `stage_exclusive` locks the bracket stage and the previous stage is locked `for share`, so a concurrent certification or revocation of the qualification is serialized. A concurrent worker rewrite of `proj_standing` is not; that is expected, since standings of a certified stage do not change.

---

## Fix round 1 (controller rulings) — commit b14270b

### Changes (supabase/migrations/20260924001400_ingest_stage_decisions.sql)
1. **(Critical) Stage places equal the snapshot.** Before its upsert, `apply_stage_decisions` for `stage.started` deletes this stage's `target_assignment` rows whose entry is not in `payload.entries` or whose snapshot element has no place. The delete runs inside the ingest trigger, where `freeze_after_start`'s `pg_trigger_depth() > 1` exemption applies. The test confirms this: the qualification of world b has already started, and the delete goes through.
2. **Previous stage = nearest lower seq**: `p.seq < s.seq order by p.seq desc limit 1 for share`.
3. **Stricter snapshot checks:**
   - non-null seeds must be distinct (in `bracket_snapshot_ok`);
   - each entry element has both `target_no` and `position` or neither. This is in the general snapshot check of `cond_stage_decisions`, not in `bracket_snapshot_ok`, because it applies to qualifications too;
   - a third-place match is allowed only when size >= 4: the limit is `least(v_size / 4, 1)`.
   All three return `snapshot_invalid`.
   - Note: my first attempt used a `case when ... end` expression. The Supabase CLI statement splitter cut the migration there ("syntax error at end of input"), even though the expression sits inside `$$`. Rewritten as `least(...)`.

### Tests (stage_decisions.test.sql, plan 21 → 33)
Setup, run as postgres:
- a second competition in world a with one entry;
- a `match` row in world b's bracket, so an existing match id is available;
- world b's bracket moved to seq 5, so its stages are numbered 1 and 5.

`pg_temp.start` gained a `p_world` parameter (default 'a').

New checks:
- an entry of another competition of the same tournament → `snapshot_invalid`;
- `target_no` without `position` → `snapshot_invalid`;
- a `match_id` that already exists in `match` → `snapshot_invalid` (refused, not raised);
- repeated seed → `snapshot_invalid`;
- a seed not in entries → `snapshot_invalid`;
- a bracket of 2 with a third-place match → `snapshot_invalid`;
- `not_elimination_stage` is answered before `stage_not_open`;
- the seq gap: world b's bracket (seq 5) with an uncertified qualification (seq 1) → `previous_stage_not_certified`;
- the place hand-off in world b's qualification: the snapshot leaves out e4 (who holds 2B) and gives 2B to e1 → `accepted`; `lives_ok('set constraints public.target_assignment_place_key immediate')` succeeds; e4 has no place; e1 has 2B.

Deviations from the ruling:
- **Place hand-off scenario runs on world b's qualification (s1), not the bracket.** In the world fixture, e4 holds 2B only in s1; in s2 it holds 1B. A bracket snapshot also cannot leave out a certified seed, so the scenario can only run on a qualification.
- **`set constraints` is limited to `target_assignment_place_key`.** `set constraints all immediate` also fired the deferred `individual_entry_needs_one_member` check on the setup's extra entry, which has no member. That check has nothing to do with this test.
- **`not_elimination_stage` order is tested by a direct call to `cond_stage_decisions`** (as postgres, via `tests.row`), not through `submit_events`. Through the pipeline, a stage decision on a qualification never reaches step 16: `seed.swapped` gets `seed_out_of_range` at step 13 (bracket_size is null), and a `bracket.override` match can't belong to that stage at step 12. So this code is unreachable through the pipeline today. It stays as defence in depth.

### Evidence
- RED: the new test file against the round-0 migration (`git show b19a751:...`) → failed tests 4, 5, 7, 9, 16, 18. The place-pair snapshot was accepted, which started s1 and cascaded into later checks. Seeds repeated and a third-place match in a bracket of 2 gave `seeds_mismatch` instead of `snapshot_invalid`. The run aborted: "planned 33 tests but ran 28".
- GREEN: `npx supabase db reset && npx supabase test db` → `All tests successful. Files=14, Tests=534 ... Result: PASS`. `cd server/db_it && dart test` → `All tests passed!`
