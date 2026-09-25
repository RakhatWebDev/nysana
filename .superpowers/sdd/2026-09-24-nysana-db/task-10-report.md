# Task 10 report — Сущности турнира, ключ единицы, структурные проверки §2.9 (шаги 12–13)

Status: DONE_WITH_CONCERNS (one earlier-task test adjusted, see Deviations)
Commit: 3b2e92b feat(db): resolve tournament entities, unit keys and correction targets; section 2.9 structure checks

## Implemented
- `supabase/migrations/20260924001000_ingest_resolve.sql` (brief SQL verbatim, plus revokes):
  - `nysana_private.stage_class_types()` (immutable, the 5 stage-class types).
  - `nysana_private.in_field(uuid, uuid)` (security definer).
  - `create or replace nysana_private.ingest_resolve(public.event_log)` — step 12: tournament-scoped stage lookup (foreign = non-existent → `unknown_entity`), tournament-level events (no stage, own discipline), on-behalf person, correction-target classes (§6.3 table), subject → unit key (end / round / shootoff), match-level unit (`match`, seq 0), protest decisions, stage-level field checks (entry.status_changed, target.reassigned, bracket.override, match.legacy_result, tie.resolved members/order/shootoff entries).
  - `create or replace nysana_private.ingest_structure(public.event_log, jsonb)` — step 13 codes: `tie_order_not_permutation`, `tie_shootoff_scores_invalid`, `draw_outside_draw_lots`, `seed_out_of_range`, `quarantine_selector_invalid`, `reapproval_version_order`.
  - Signatures byte-identical to Task 8 stubs. `revoke execute ... from public` right after every function (new ones and the replaced ones; the latter is a no-op since `create or replace` keeps the ACL). No grants (the brief lists none; the functions are called from `ingest`, security definer as owner).
- `supabase/tests/_support/helpers.psql`: `tests.row(jsonb, text)` and `tests.raw_event(text, uuid, jsonb)` verbatim.
- `supabase/tests/ingest_resolve.test.sql`: 34 assertions (brief, with one syntax fix).

## TDD evidence
RED: `npx supabase db reset && npx supabase test db` (whole directory; single-file runs don't work in the cloud env)
- First run: psql `ERROR: syntax error at or near ")"` at the shootoff-scores assertion (brief typo, fixed — see Deviations).
- After the fix: `ingest_resolve.test.sql (Tests: 34 Failed: 33) Failed tests: 1-25, 27-34`, `Result: FAIL`. Expected: the stub returns `{}` / `null`. Test 26 (`void of an annulment is a stage-level no-op`, asserts absence of `reject`) passes trivially against the stub.

GREEN: `npx supabase db reset && npx supabase test db` → all 11 files ok (access, generated/catalog, generated/conformance, ingest_content, ingest_identity, ingest_resolve, journal, platform, structure, util), `Tests=312`, `Result: PASS`.
`cd server/db_it && dart test` → `All tests passed!`.
packages/core not touched.

## Deviations
1. Test typo: in the `tie_shootoff_scores_invalid` assertion the line `jsonb_build_object('entry_id', tests.wid('e2'), 'total', 0)))))))),` had one closing paren too many (syntax error). Removed one paren; intent unchanged.
2. `supabase/tests/ingest_identity.test.sql` (Task 8 test, not a migration) — test 25 "forged seq, level and uploaded_by are replaced by the ingest" forged `level = 'stage'` and expected `level = null`, which only held while `ingest_resolve` was a stub. With step 12 in place the ingest correctly writes `level = 'stage'` for `timer.stopped`. Changed the forged value to `'unit'` and the expectation to `'stage'`, so the test still proves the client value is replaced (forging `'stage'` would not prove anything now). The brief said ingest_identity should pass unchanged; this was not possible because the assertion depended on the stub. Controller may prefer a different adjustment.

## Self-review
- Every new/replaced function in nysana_private is `set search_path = ''` with qualified names and revoked from PUBLIC.
- Tests do not read tables as `authenticated`; step functions are called directly as postgres via pg_temp helpers.
- Conformance (107 cases) still passes: step-12 rejects (e.g. `unknown_entity`) are not core/identity reasons, so "ok" cases stay ok.

## Concerns
- Deviation 2 above (modified an earlier task's test).
- `ingest_resolve` casts payload fields (`::uuid`, `::int`, `::public.unit_kind`) and relies on step 8–11 schema validation to have rejected malformed values earlier; a value that got past the schema would now raise (by design, submit_one re-raises).

---

## Fix round 1 (controller rulings)

Changes (new commit; `20260924001000_ingest_resolve.sql` and `ingest_resolve.test.sql` only; revokes unchanged):
1. `quarantine.resolved` empty selector: `if not (coalesce(e.payload ? 'event_ids', false) or coalesce(e.payload -> 'filter', '{}'::jsonb) <> '{}'::jsonb)` → `quarantine_selector_invalid`. Test: `{"outcome": "accept"}` is rejected with that reason.
2. `on_behalf_of_person_id`: the person must have a `staff_assignment` in this tournament (any validity window), else `unknown_entity`. Tests: world b's head judge on behalf gives the same full answer as a random uuid (and it is `unknown_entity`); a judge of this tournament (u_j1) on behalf resolves without reject.
3. Test 26 companion: `fix('score.voided','annul') ->> 'level' = 'stage'`.
4. `bracket.override` / `match.legacy_result` on a stage that has not started → `stage_not_started` (checked before the match lookup). Tests for both on world b's unstarted s2.
5. Draw ticket: `t.token::text = current_setting('nysana.draw_ticket', true)`. I kept the comparison against the ticket token as the brief had it, not `e.event_id` from the ruling's example. Test: GUC set to `not-a-uuid` gives `draw_outside_draw_lots` and does not raise.
6. Tests: a real accepted event of world b as the supersedes target gives the same full answer as a random target (`supersedes_target_unknown`). A match inserted into world b: a round subject and `match.completed` against it give the same full answer as a random match id (`unknown_entity`). `shootoff_scores` naming e3 (not a member) with method shootoff → `tie_shootoff_scores_invalid`.
plan(34) → plan(47).

Test typo again: my copied shootoff assertion reproduced the brief's extra closing paren, which I fixed in the same way.

RED (new tests, with the migration change stashed): `ingest_resolve.test.sql Tests: 42 Failed: 4 (17-18, 20-21)`: the on-behalf oracle and stage_not_started assertions failed. Then `ERROR: invalid input syntax for type uuid: "not-a-uuid"` at the malformed-GUC assertion (item 5), which aborted the file before the empty-selector assertion ran. The empty-selector bug is plain from the old expression: `not (false or NULL)` is NULL, so the `if` does not fire.
GREEN: `npx supabase db reset && npx supabase test db` → all files ok, Tests=325, `Result: PASS`. `server/db_it dart test` → All tests passed.
