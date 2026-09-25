# Task 11 report — Аренда и права (шаги 14–15)

Status: DONE. Commit: 0a0dcb8 feat(db): lease scope and permission checks per side, quarantine for revoked assignments

## Implemented
- `supabase/migrations/20260924001100_ingest_authorize.sql` (label `expand`):
  - `nysana_private.event_areas(public.event_log, jsonb) returns jsonb[]` — candidate areas (side entry / match side entries from result_unit_side + proj_match, else stage / payload entry_id or winner_entry_id at stage level / tournament: `{tournament_discipline_id}` or `{}`).
  - `nysana_private.required_perms(public.event_log, jsonb) returns public.permission[]` — score.entered/submitted (on_behalf → score.enter_on_behalf, else score.write), match.completed (score.write | score.correct), score.corrected/voided (own target in entered/submitted side or match level → score.write | score.correct; otherwise score.correct), others → event_type_rule.permission.
  - `create or replace nysana_private.ingest_authorize(e, ctx, p_lease)` with the Task 8 signature: with lease — no area in lease scope → reject `outside_lease`; no permission at server_received_at → quarantine `outside_assignment`; without lease — no permission → reject `no_permission`.
  - Each function followed by `revoke execute ... from public;` (controller ruling); no grants (the brief lists none).
- `supabase/tests/ingest_authorize.test.sql` — verbatim from the brief; plan = 24 + 2 × (rules with permission, excluding score.corrected/voided) = 80.

## TDD evidence
- RED: `npx supabase db reset && npx supabase test db` (whole directory, since single-file runs do not work here) → `ingest_authorize.test.sql (Tests: 80 Failed: 42)`, `Result: FAIL`. This was expected: the stub returns ok for every case, so every reject/quarantine assertion failed and every allow assertion passed.
- GREEN: same command → all 11 files ok, `Files=11, Tests=405`, `Result: PASS` (includes generated/conformance.test.sql; ingest_identity unchanged).
- `cd server/db_it && dart test` → `All tests passed!`

## Deviations from the brief
- I added the three `revoke execute ... from public;` lines required by the controller ruling. They were not in the brief's SQL. The revoke after `create or replace ingest_authorize` repeats the one from Task 8 and changes nothing, but keeps the pattern the same everywhere.
- The commit trailer uses the two cloud-environment lines, not the single line in the brief.
- No other changes. The brief's SQL and test ran as written.

## Self-review
- Checked the ctx keys used (`level`, `unit_id`, `side`, `entry_id`, `match_id`, `target_author_person_id`) against `ingest_resolve` from Task 10. All of them are set there.
- For a correction whose target is at unit level with a null side, the side lookup finds nothing, so only score.correct is accepted. This fails closed, as intended.
- Tests do not read tables as authenticated. The fixture scopes pass `scope_valid`.

## Concerns
None.

---

## Fix round 1 (controller rulings) — commit 123ead3

### Changes (migration 20260924001100_ingest_authorize.sql)
- New helpers, each with `revoke execute ... from public` and no grants:
  - `nysana_private.match_entries(uuid) returns uuid[]`: the match entries the server knows, from the side rows of the match's units plus proj_match entry1/entry2.
  - `nysana_private.side_entry(p_unit uuid, p_match uuid, p_side int) returns uuid`: the entry the server knows for a side, from the result_unit_side row for (unit, side), otherwise proj_match entry1 or entry2 for the match. The match comes from ctx, or from the unit's match_id.
  - `nysana_private.event_bound_areas(e, ctx) returns jsonb[]`: areas that must all be covered, in addition to at least one area from event_areas. For side events this is the area of the side entry the server knows.
  - `nysana_private.perm_covers(tournament, person, perms[], any[], all[], at) returns boolean`: true if one permission covers at least one of `any` and every area in `all`.
- `event_areas`:
  - Side events (ctx side not null) use the claimed entry, or the server-known entry if nothing is claimed (ruling 1a; the server-known entry is also enforced through the bound areas).
  - Match-level events with payload.entry_id (ruling 1b): if the server knows any match entries and the claimed entry is not one of them, the function returns `'{}'`. Nothing covers an empty set, so the result is `no_permission` online and `outside_lease` with a lease.
  - Match-level events without an entry (ruling 1c) use only server-known entries, falling back to the stage area.
- `ingest_authorize`:
  - The lease must cover at least one area from event_areas and every bound area.
  - When the author has no permission at `server_received_at`, the result is quarantine `outside_assignment` only if `perm_covers` holds at `p_lease.issued_at` (ruling 2). Otherwise it is reject `no_permission`.

### Tests (ingest_authorize.test.sql)
The plan() formula is now `35 + 2 × N + count(alt_permission is not null)`, for 80 → 96 tests. New tests:
- Probes with proj_match seeded:
  - u_j2 scores round side 2 claiming e2 → no_permission.
  - u_j2 shootoff.measured with e2 → no_permission.
  - u_j1 scores side 2 (e4) → ok.
  - u_j1 measures e1 → ok.
- The same probes with proj_match deleted, where only a side-2 row for e4 exists (the row u_j1's accepted score would create):
  - u_j2 round claiming e2 → no_permission.
  - u_j2 match.completed → no_permission.
  - u_j2 shootoff.measured with e2 → no_permission.
  - u_j1 side 2 → ok.
- Leases:
  - In scope, with the permission → ok (ruling 4).
  - u_time holds a lease with scope {} but never had score.write → no_permission.
  - Revoked-assignment case: lease1's issued_at moved into the old assignment interval (now − 90 min) → still quarantine `outside_assignment`.
  - A lease issued after the assignment ended → no_permission.
- Alt-permission matrix (ruling 3): for each of the 5 rules with alt_permission (match.completed, score.corrected, score.entered, score.submitted, score.voided), a role holding only the alt permission is accepted. For enter_on_behalf the test sets on_behalf_of_person_id. For corrected/voided with ctx level stage, the permission required is score.correct.

### Evidence
- RED: the new tests run against the migration from commit 0a0dcb8, `npx supabase db reset && npx supabase test db` → tests 11, 12, 15, 17, 32 and 35 fail, `Result: FAIL`. These are the bypass probes and the two lease cases that should now be rejected.
- GREEN: `npx supabase db reset && npx supabase test db` → `Files=11, Tests=421`, `Result: PASS`, including conformance. `server/db_it` `dart test` → `All tests passed!`
- The test "u_j2 match.completed with only a side row" already passed before the fix, because the old code used only server-known entries for match-level events without an entry. It stays as a regression guard.

### Notes
- Ruling 1b is as literal as it reads: once the server knows any entry of the match, a shootoff.measured naming any other entry is rejected. If only one side is known, a measure for the other side is rejected too. That is the fail-closed choice, and in practice both sides are known by the shoot-off stage.
- shootoff.measured's payload.side is not cross-checked against the entry. This is not part of authorization.

---

## Fix round 2 (controller ruling on shoot-off sides) — commit 505cb3b

### Changes
- New `nysana_private.match_side_entry(p_match uuid, p_side int) returns uuid` (revoked from public). It returns the side-N entry of a match as the server knows it. It takes the result_unit_side row for side N among the match's units, preferring the match-level unit and then the lowest seq. If there is none, it takes proj_match entry1 or entry2.
- `side_entry(unit, match, side)` now uses the unit's own side row first, then falls back to `match_side_entry`. Before, the fallback was proj_match only.
- `event_areas`, match level, when the payload has `entry_id` and `side` (shootoff.measured):
  - If the server knows that side's entry and the claimed entry differs → `'{}'`, so the event is not covered (`no_permission`, or `outside_lease` with a lease).
  - Otherwise the area is the claimed entry's area, which equals the known entry's area when the side is known.
  - Knowing only the other side no longer causes a rejection.
- The earlier match_entries membership rule still applies only to a match-level payload entry that has no `side`, which does not happen with the current catalog.

### Interpretation
The ruling defines "the result_unit_side row for the match-level side". I read it as a side-N row in any unit of this match, with the match-level unit first. With the narrower reading (the match unit's row only), the existing bypass probe would have been accepted. That probe has no proj_match, only a round side-2 row for e4, and u_j2 measures side 2 naming e2. The ruling says to keep that probe rejecting, so I used the wider reading.

### Tests
plan() is now `37 + …`, for 98 tests in the file.
- New case (a): proj_match for match (s2, main, 1, 2) with entry1 = e2 and entry2 null. u_j2 (target 2) measures side 2 naming e3 → ok.
- New case (b): the same match, u_j2 measures side 1 naming e3 → no_permission.
- All earlier bypass probes are kept and still reject.

### Evidence
- RED: the new tests run against the round-1 migration → `Failed test 19: "a shoot-off measure for the unknown side uses the claimed entry"`, `Result: FAIL`. The round-1 match_entries rule rejected it because only the other side was known.
- GREEN: `npx supabase db reset && npx supabase test db` → `Files=11, Tests=423`, `Result: PASS`. `server/db_it` `dart test` → `All tests passed!`

---

## Fix round 3 (lookup order) — commit 762d323

### Changes
- The lookup order for a side's server-known entry is now:
  1. The event unit's own result_unit_side row for that side (`side_entry`).
  2. proj_match entry1 or entry2 by side.
  3. A side row from any other unit of the match, with the match-level unit first, then the lowest seq (`match_side_entry`).
- shootoff.measured now uses `side_entry(ctx unit_id, match, payload.side)`. Its own unit is the match-level unit, so it follows the same order.

### Tests
plan() is now `39 + …`. A new probe, placed before variant (б), runs with proj_match = e1/e4 and a planted side-2 row = e2 on round 3 of m11. The planted row is deleted afterwards so the later variants are unaffected.
- u_j2 scores round 2, side 2, naming e2 → no_permission.
- u_j1 scores round 2, side 2, naming e4 → ok.

### Evidence
- RED: the new tests run against the round-2 migration → tests 15 and 16 fail, `Result: FAIL`.
- GREEN: `npx supabase db reset && npx supabase test db` → `Files=11, Tests=425`, `Result: PASS`. `server/db_it` `dart test` → `All tests passed!`
