# Task 4 report: Реестр, правила, структура турнира, заявки, назначения, аренда

## Summary

Implemented per `task-4-brief.md` exactly as specified, with one systematic
addition mandated by the implementer instructions (explicit `revoke execute
... from public` for every new `nysana_private` function — the brief's SQL
didn't include these, but the controller ruling in the dispatch requires them
for all migrations after Task 1).

## Files changed

- `supabase/tests/_support/helpers.psql` — appended `tests.assign`,
  `tests.world`, `tests.wid`, `tests.force_start`, `tests.match_id` (Step 1,
  verbatim from the brief).
- `supabase/tests/structure.test.sql` — new file, verbatim from the brief
  (Step 2), `plan(40)`.
- `supabase/migrations/20260924000300_structure.sql` — new file. Brief's
  Step 4 SQL verbatim, plus 7 `revoke execute on function
  nysana_private.<fn> from public;` statements (one per new function:
  `scope_is_empty`, `tournament_bi`, `set_org_from_tournament`,
  `td_params_guard`, `individual_entry_check`, `freeze_after_start`,
  `staff_assignment_check`), placed after the function's own trigger(s) are
  created, matching the placement convention already used in
  `20260924000200_platform.sql` (e.g. `person_merge_guard`).

## TDD evidence

**RED** — `npx supabase db reset && npx supabase test db supabase/tests/structure.test.sql`
(run after Steps 1–2, before Step 4/migration existed):

```
Connecting to local database...
psql:/Users/rzhus/nysana-wt/db/supabase/tests/_support/helpers.psql:64: ERROR:  relation "public.staff_assignment" does not exist
LINE 4:   insert into public.staff_assignment (tournament_id, person...
                      ^
/Users/rzhus/nysana-wt/db/supabase/tests/structure.test.sql .. 
Dubious, test returned 3 (wstat 768, 0x300)
No subtests run 
Result: FAIL
error running container: exit 1
```

Expected failure: Task 4's schema (`staff_assignment` and the rest) doesn't
exist yet, so `tests.assign` (used inside `tests.world`, loaded via `\ir` at
the top of every test file) fails at parse/load time before any plan runs.
This matches the brief's expected RED (`relation "public.tournament" does
not exist` — same root cause, first table hit differs only because the
helper touches `staff_assignment` first via `tests.assign`).

**GREEN** — after writing the migration:

```
$ npx supabase db reset
Applying migration 20260924000100_util.sql...
Applying migration 20260924000200_platform.sql...
Applying migration 20260924000300_structure.sql...
Finished supabase db reset on branch main.
{"target":"local","version":"","message":"Reset local database."}

$ npx supabase test db
Connecting to local database...
/Users/rzhus/nysana-wt/db/supabase/tests/platform.test.sql ... ok
/Users/rzhus/nysana-wt/db/supabase/tests/structure.test.sql .. ok
/Users/rzhus/nysana-wt/db/supabase/tests/util.test.sql ....... ok
All tests successful.
Files=3, Tests=65,  0 wallclock secs ( 0.03 usr  0.01 sys +  0.03 cusr  0.01 csys =  0.08 CPU)
Result: PASS
```

65 = util plan(5) + platform plan(20) + structure plan(40). All previously
passing files (`util.test.sql`, `platform.test.sql`) still pass. The
"nysana_private functions are not executable by PUBLIC" assertion in
`util.test.sql` passed, confirming the added revokes are correct and
complete (no new nysana_private function was left grantable to PUBLIC).

## Deviations from the brief

1. Added `revoke execute on function nysana_private.<fn>(...) from public;`
   after each of the 7 new `nysana_private` functions — not present in the
   brief's Step 4 SQL. Required by the implementer-instructions dispatch
   ("Controller ruling in force"): Task 1's `alter default privileges`
   statement in `util.sql` only covers functions created in that same
   migration transaction/session scope in practice needed re-asserting per
   migration; this is consistent with how Task 3's `20260924000200_platform.sql`
   already revokes execute on every `nysana_private` function it defines.
   No behavior change to the brief's intent — `scope_is_empty` still has its
   specified `grant ... to anon, authenticated` (added after the revoke, same
   order as the `uuid_v7` precedent in `util.sql`); the six trigger functions
   get no additional grants (trigger firing doesn't require the invoking role
   to hold EXECUTE, matching the existing precedent for `person_merge_guard`,
   `person_merge_collapse`, `audit()` in `platform.sql`).
2. No other deviations. All table/column definitions, enum values, trigger
   logic, and test helper code were taken verbatim from the brief.

## Self-review

- Diff scope matches the brief's "Files" list exactly: one migration, one
  test file, one helpers append. No unrelated files touched.
- Verified all 21 tables in the brief's produce-list exist and are covered
  by `has_table` in the test (person_claim, event_note, claim_candidates,
  judge_accreditation, discipline, tournament_discipline, tournament,
  category, competition, stage, match, delegation, entry_request, entry,
  entry_member, target_assignment, stage_field, result_unit,
  result_unit_side, staff_assignment, scoring_lease = 21).
- Verified RLS is enabled on all 21 new tables plus the pre-existing ones
  (the `bool_and(relrowsecurity)` assertion over all `public` base tables
  passed).
- Verified composite-FK pattern: every table with `tournament_id` has either
  `unique (id, tournament_id)` (parent-of-tournament-scoped-children tables)
  or a composite FK `(x_id, tournament_id) references ... (id, tournament_id)`
  (child tables), per the brief's requirement. `discipline` and
  `judge_accreditation` are intentionally org-scoped, not tournament-scoped,
  and carry no `tournament_id` column — consistent with their role (shared
  discipline templates / accreditation independent of any one tournament).
- Verified trigger ordering note in the brief ("BEFORE triggers fire in name
  order, so `aa_set_org` before `freeze_after_start`/`staff_assignment_check`")
  holds: alphabetically `aa_set_org` < `freeze_after_start` <
  `staff_assignment_check` < `staff_assignment_no_delete` <
  `tournament_bi`/`td_params_guard` are each the only BEFORE trigger on their
  table, so no other ordering conflicts exist.
- No dead code, no extra helpers beyond what the brief specified (YAGNI).
- `dart format`/`dart analyze` not applicable — no Dart files touched by
  this task.

## Concerns

None. Migration applies cleanly on a fresh `db reset`, all 65 pgTAP
assertions across all three test files pass, and the PUBLIC-execute
invariant holds for every `nysana_private` function defined so far
(Tasks 1, 3, and 4).

---

## Fix round 1 (pre-merge review)

Controller ruling: fix in this task's own migration
`20260924000300_structure.sql` as a new commit (history not rewritten).
Four review findings addressed, all in that same migration file plus the
matching `structure.test.sql` additions.

### 1. Freeze bypass by re-pointing (important)

`freeze_after_start()` only checked `coalesce(new, old)`'s parent
competition, which on `UPDATE` collapses to `new`'s value alone — an entry
could be re-pointed at an *unstarted* competition of the same tournament,
silently escaping the freeze that its *old* (started) competition should
have enforced.

Fix: the function now computes `v_old_competition` and `v_new_competition`
separately per table (`entry`: `old`/`new` `competition_id` directly;
`entry_member`: competition of `old`/`new` `entry_id`; `target_assignment`:
competition of `old`/`new` `stage_id`), each guarded by `tg_op` so `OLD`/`NEW`
are only read when the operation actually provides them (`OLD` unset on
INSERT, `NEW` unset on DELETE — referencing an unset record field raises a
PL/pgSQL error). It then raises `frozen_after_stage_started` if *either*
resolved competition has a started stage:
`s.competition_id in (v_old_competition, v_new_competition)`.

Test added (`structure.test.sql`, "заморозка после старта" section): after
`force_start(s1)`, re-point `e1` to a brand-new, unstarted competition of the
same tournament (created inline via a data-modifying CTE) — still refused
with `frozen_after_stage_started`.

### 2. `tournament.org_id` was not immutable (important)

`tournament` had no update-time guard at all; `org_id` could be changed
freely on an existing tournament, silently reparenting everything under it.

Fix: extended `nysana_private.tournament_bi()` (renamed usage stays the
same) to branch on `tg_op`: the existing INSERT logic (`import_owned`,
timezone check) runs only on INSERT; on UPDATE it raises `'tournament_id and
org_id are immutable'` (`P0001`) when `new.org_id is distinct from
old.org_id` — same message text used by `set_org_from_tournament()` for
child tables, since `tournament` has no `tournament_id` of its own but the
invariant is the same one. Trigger changed from `before insert` to `before
insert or update`.

Test added: `update public.tournament set org_id = ... where id =
tests.wid('t')` throws `P0001` / `tournament_id and org_id are immutable`.

### 3. Missing composite FKs (important)

`result_unit`, `result_unit_side`, `claim_candidates`, and `entry_request`
had plain single-column FKs (or none) pointing at parent rows without
pinning them to the same `tournament_id`, so a row could reference a parent
belonging to a *different* tournament while claiming its own
`tournament_id` — breaking the tenant-isolation invariant every other child
table in this migration already enforces.

Fix:
- Added `unique (id, tournament_id)` to `result_unit` and `person_claim`
  (the latter was missing it even though `claim_candidates` and
  `entry_request` already referenced it by plain `id`).
- `result_unit`: replaced the plain `match_id uuid references
  public.match (id)` with a bare `match_id uuid` column plus composite FKs
  `(entry_id, tournament_id) → entry(id, tournament_id)` and `(match_id,
  tournament_id) → match(id, tournament_id)`. Both `entry_id` and `match_id`
  stay nullable; Postgres' default `MATCH SIMPLE` skips the FK check when
  either column of the pair is `NULL`, so the existing "exactly one of
  entry_id/match_id is set, depending on `kind`" check constraints are
  unaffected.
- `result_unit_side`: replaced the plain `unit_id uuid references
  public.result_unit (id)` with a bare column plus composite FKs `(unit_id,
  tournament_id) → result_unit(id, tournament_id)` and `(entry_id,
  tournament_id) → entry(id, tournament_id)`.
- `claim_candidates`: replaced the plain `claim_id uuid references
  public.person_claim (id)` with a bare column plus `(claim_id,
  tournament_id) → person_claim(id, tournament_id)`.
- `entry_request`: replaced the plain (nullable) `claim_id uuid references
  public.person_claim (id)` with a bare column plus `(claim_id,
  tournament_id) → person_claim(id, tournament_id)` (nullable, `MATCH
  SIMPLE` again skips the check when `claim_id is null`).
- Table creation order already had `person_claim` before both
  `claim_candidates` and `entry_request`, and `result_unit` before
  `result_unit_side`, so no reordering was needed.

Test added: build a `result_unit` row for world `a`'s stage `s1`/entry
`e1`, then try to insert a `result_unit_side` naming world `b`'s `e1` but
world `a`'s `tournament_id` — fails `23503` (composite FK on
`(entry_id, tournament_id)`).

(Note: `create temp table t_ru as insert into ... returning id` is not
valid Postgres syntax — `CREATE TABLE AS` only accepts a query, not a bare
DML statement. Wrapped the insert in a data-modifying CTE: `create temp
table t_ru as with ins as (insert ... returning id) select id from ins;`.
This is a mechanical fix to my own test code, not a brief deviation, since
the composite-FK requirement itself came from the review, not the original
brief.)

### 4. Folded minors

- `nysana_private.scope_is_empty()`: added `'{}'::jsonb` to the set of
  per-dimension values treated as empty (alongside `null`, `[]`, `""`), so a
  scope like `{"targets": {}}` is now correctly treated as empty. (The
  top-level `s = '{}'::jsonb` case — an empty scope object — was already
  handled correctly before this fix: `jsonb_each('{}')` yields zero rows, so
  `not exists(...)` over an empty set is vacuously `true` regardless of the
  `where` clause.)
- `individual_entry_check()`: now also fires on `update of kind` on `entry`
  (an entry flipping between `individual`/`team` needs its membership count
  re-checked). On `entry_member`, the function now checks **both** the old
  and new `entry_id` on `UPDATE` (an entry_member row can move from one
  entry to another via a PK-column update), using a small `uuid[]` built
  from whichever of `old.entry_id`/`new.entry_id` the `tg_op` makes
  available, deduplicated implicitly by looping and re-checking (idempotent
  — no-op the second time if the two ids coincide).
  No new pgTAP case was requested for this item (the coordinator's message
  didn't ask for one for #4, unlike #1–#3 which explicitly did), so none was
  added; the existing individual-entry test still exercises the base path
  unchanged and still passes.

### plan() count

`structure.test.sql`: `plan(40)` → `plan(43)` (three new `throws_ok` cases:
tournament org_id immutable, freeze re-pointing, result_unit_side composite
FK).

### Verification

```
$ npx supabase db reset
Applying migration 20260924000100_util.sql...
Applying migration 20260924000200_platform.sql...
Applying migration 20260924000300_structure.sql...
Finished supabase db reset on branch main.

$ npx supabase test db
Connecting to local database...
/Users/rzhus/nysana-wt/db/supabase/tests/platform.test.sql ... ok
/Users/rzhus/nysana-wt/db/supabase/tests/structure.test.sql .. ok
/Users/rzhus/nysana-wt/db/supabase/tests/util.test.sql ....... ok
All tests successful.
Files=3, Tests=68,  1 wallclock secs ( 0.02 usr  0.01 sys +  0.01 cusr  0.01 csys =  0.05 CPU)
Result: PASS
```

68 = util plan(5) + platform plan(20) + structure plan(43). All previously
passing assertions still pass; the "nysana_private functions are not
executable by PUBLIC" check in `util.test.sql` still passes (no new
`nysana_private` function was introduced by this fix round — only existing
function bodies/triggers changed — so the existing 7 revokes from Task 4
still cover everything, and none needed adding).

### Files changed (fix round 1)

- `supabase/migrations/20260924000300_structure.sql` — edited in place
  (own task's migration, pre-merge, per controller ruling).
- `supabase/tests/structure.test.sql` — three new pgTAP cases, `plan(40)` →
  `plan(43)`.

### Concerns

None. All four review findings are addressed and verified by a fresh
`db reset` + full `test db` run.
