# Task 7 report: Область назначения и `has_perm`

## What was implemented

- `supabase/migrations/20260924000700_access.sql` — creates, all in `nysana_private`:
  - `scope_covers(s jsonb, area jsonb) returns boolean` — `immutable`, `language sql`. Empty
    dimension (`disciplines`/`categories`/`targets` missing/`null`/`[]`) is no restriction;
    non-empty dimension requires containment of the matching `area` key; `delegation_id` empty
    string is no restriction, otherwise exact match.
  - `area_of(p_stage uuid, p_entry uuid) returns jsonb` — `stable security definer`. Joins
    `stage → competition` for discipline/category, left-joins `entry`/`target_assignment` by
    `(entry_id, stage_id)` for delegation/target_no (both null-safe when `p_entry` is null);
    `jsonb_strip_nulls` drops absent keys.
  - `has_perm_person(p_tournament, p_person, p_perm, p_area, p_at) returns boolean` — `stable
    security definer`. Checks an active `staff_assignment` (`valid_from <= p_at <` `valid_to` or
    null), permission membership, scope-required-but-empty exclusion, and `scope_covers`.
  - `has_perm(p_tournament, p_perm, p_area default '{}', p_at default now()) returns boolean` —
    delegates to `has_perm_person` for `auth.uid()`'s person.
  - `role_keys(p_tournament, p_person, p_at) returns text[]` — distinct active role keys,
    alphabetical, excluding scope-required-but-empty rows.
  - `is_member(p_tournament, p_person, p_at, p_since) returns boolean`.
  - `is_staff(p_tournament) returns boolean` — `role_keys` non-empty for the caller.
  - `covers_area(p_tournament, p_area) returns boolean` — caller has an active assignment whose
    scope covers `p_area`.
  - `is_org_admin(p_org) returns boolean`, `is_platform_operator() returns boolean`.
- `supabase/tests/access.test.sql` — pgTAP, plan(24), per brief verbatim.

## TDD evidence

RED — `cd supabase/db (worktree) && npx supabase db reset && npx supabase test db supabase/tests/access.test.sql`:
```
psql:.../access.test.sql:6: ERROR:  function nysana_private.scope_covers(unknown, unknown) does not exist
...
Result: FAIL
```
Matches the brief's expected failure exactly.

GREEN — same command after adding the migration:
```
/Users/rzhus/nysana-wt/db/supabase/tests/access.test.sql .. ok
All tests successful.
Files=1, Tests=24,  ...
Result: PASS
```

Full suite — `npx supabase db reset && npx supabase test db`:
```
/Users/rzhus/nysana-wt/db/supabase/tests/access.test.sql ............. ok
/Users/rzhus/nysana-wt/db/supabase/tests/generated/catalog.test.sql .. ok
/Users/rzhus/nysana-wt/db/supabase/tests/journal.test.sql ............ ok
/Users/rzhus/nysana-wt/db/supabase/tests/platform.test.sql ........... ok
/Users/rzhus/nysana-wt/db/supabase/tests/structure.test.sql .......... ok
/Users/rzhus/nysana-wt/db/supabase/tests/util.test.sql ............... ok
All tests successful.
Files=6, Tests=126, ...
Result: PASS
```
All previously-passing files (including `util.test.sql`, which asserts no `nysana_private`
routine is granted to PUBLIC) still pass.

## Files changed

- `supabase/migrations/20260924000700_access.sql` (new)
- `supabase/tests/access.test.sql` (new)

## Deviations from the brief and why

- Controller ruling in force (from dispatch, not in the brief text): every function created in
  `nysana_private` needs an explicit `revoke execute on function <sig> from public;` right after
  it. The brief's Step-3 SQL block only listed `revoke`/`grant` pairs at the bottom for the
  functions it grants to `anon`/`authenticated`, and said nothing about `has_perm_person`,
  `role_keys`, `is_member`. I added an explicit `revoke execute ... from public;` immediately
  after each of those three as well (no `grant`, matching that they are not in the brief's grant
  list), consistent with the pattern already used throughout `platform.sql` and `structure.sql`
  (e.g. `audit()`, `person_merge_guard()`, `staff_assignment_check()`). This is additive
  (narrows PUBLIC's default privileges further) and does not change any function's behavior for
  `anon`/`authenticated`/internal `security definer` callers, so it does not fall under "changes
  behavior the brief specifies." No other deviation — the SQL logic, function signatures, and
  test file are verbatim from the brief.

## Self-review

- Diff is exactly the two new files listed above; no earlier migration was touched.
- Every created function has an explicit `revoke ... from public` (verified by grep and by the
  passing `util.test.sql` PUBLIC-privilege assertion).
- Grants match the brief's list exactly: `scope_covers` → anon+authenticated; `has_perm`,
  `is_staff`, `covers_area`, `area_of`, `is_org_admin`, `is_platform_operator` → authenticated
  only; `has_perm_person`, `role_keys`, `is_member` → no grant (internal helpers, called only
  from other `security definer` functions owned by the same role, or directly by pgTAP/tests
  running as a superuser that bypasses grants).
  Walked through each pgTAP assertion by hand against the fixture in `helpers.psql` (target
  numbers for e1..e4 on s1/s2, delegation d1/d2, role permission sets for `judge`/`head_judge`/
  `team_manager`) before running; all matched, no fixture surprises.
- YAGNI: no extra functions, columns, or indexes added beyond the brief's interface list.
- Output is pristine: no `NOTICE`/`WARNING` lines in the reset or test runs beyond Supabase CLI's
  normal container-restart messages.

## Concerns

- None. `is_org_admin` treats any `org_membership` row (role `owner` or `admin`) as "admin,"
  which matches the brief's SQL verbatim; flagging in case that naming is revisited later, but it
  is not a bug against this brief.

---

## Fix round 1 (review findings)

Fixed in place in `supabase/migrations/20260924000700_access.sql` (this task's own, unshared
migration) with a new commit — no history rewrite.

### 1. Scope shape (`nysana_private.scope_valid`)

Added `nysana_private.scope_valid(s jsonb) returns boolean` (`immutable`, `search_path ''`),
placed before `scope_covers`:
- `s` must be a jsonb **object**.
- every key must be one of `disciplines`, `categories`, `targets`, `delegation_id`.
- `disciplines`/`categories`, when present and not JSON `null` (checked via
  `nullif(s -> k, 'null'::jsonb) is null`, matching the existing `scope_is_empty` idiom), must be
  a jsonb **array** whose every element is a **string** matching
  `^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$`.
- `targets`, when present and not null, must be an **array** whose every element is a jsonb
  **number** with no fractional part (`(e #>> '{}')::numeric = trunc(...)`) and `>= 1`.
- `delegation_id`, when present and not null, must be a **string** that is either `""` or matches
  the same lowercase uuid pattern.

Added, right after `scope_valid` (before `scope_covers`, so the function exists first):
```sql
alter table public.staff_assignment
  add constraint staff_assignment_scope_valid check (nysana_private.scope_valid(scope));
alter table public.scoring_lease
  add constraint scoring_lease_scope_valid check (nysana_private.scope_valid(scope));
```
`revoke execute on function nysana_private.scope_valid(jsonb) from public;` added immediately
after creation, per the standing rule.

**Grant verification (per the ruling's instruction to verify, not assume):** empirically tested
whether a CHECK constraint's function call runs under the invoking role's privileges or the table
owner's. Built a throwaway function/table/constraint, revoked `EXECUTE` from `PUBLIC` with no
other grant, then `set role authenticated; insert ...`:
```
ERROR:  permission denied for function __test_check_fn
```
This confirms CHECK constraints run with the **invoking role's** privileges, not the table
owner's — contrary to what the ruling's phrasing speculated. However, no RLS policy currently
grants `authenticated` (or `anon`) direct `INSERT`/`UPDATE` on `staff_assignment` or
`scoring_lease` — both have RLS enabled with **zero** policies defined so far (checked: no
`create policy` exists anywhere in `supabase/migrations/*.sql` yet), which denies all non-owner
DML outright, and all current writers (test fixtures, future `security definer` RPCs owned by
the schema owner) already have implicit execute on functions they own. So `scope_valid` is **not
needed** by anything reachable today. Per the ruling's own fallback ("if not needed, keep it
revoked from public only"), I left it revoked-only, with no `grant ... to authenticated`. This
will need revisiting once a task adds RLS `INSERT` policies allowing direct client writes to
these two tables.

### 2. `scope_covers` fail-closed delegation match

Changed:
```sql
and (coalesce(s ->> 'delegation_id', '') = ''
  or s ->> 'delegation_id' = area ->> 'delegation_id')
```
to:
```sql
and (coalesce(s ->> 'delegation_id', '') = ''
  or coalesce(s ->> 'delegation_id' = area ->> 'delegation_id', false))
```
so a delegation-scoped assignment compared against a stage-level area (`area ->> 'delegation_id'`
is SQL `NULL`) returns `false`, not `NULL`. Covered directly by new test (e) below, asserted with
`is(..., false, ...)` rather than `ok(not ...)` so a regression to `NULL` would fail loudly
instead of accidentally passing `ok(not null)`.

### 3. `role_keys` / `is_staff` ignore zero-permission roles

Added `and cardinality(r.permissions) > 0` to `role_keys`'s `where` clause. `is_staff` inherits
this automatically (it calls `role_keys`). `has_perm_person`/`covers_area` already require
`p_perm = any(r.permissions)` or a covering scope, so no change needed there.

### 4. New pgTAP coverage (plan 24 → 31)

Added to `supabase/tests/access.test.sql`, all after `tests.world()` so fixture ids are
available:
- (a) `throws_ok` — inserting a `judge` assignment with scope `{"target": [1]}` (unknown key)
  raises `23514`.
- (b) `throws_ok` — scope `{"targets": 3}` (non-array) raises `23514`.
- (c) `scope_covers` with a `disciplines` scope covers `area_of(s1, e1)`, and does not cover the
  same area with `tournament_discipline_id` overridden to a fresh `gen_random_uuid()`.
- (d) same pair for a `categories` scope vs. `category_id`.
- (e) `scope_covers({"delegation_id": d1}, area_of(s1, null))` is exactly `false` (stage-level
  area has no `delegation_id`) — asserted with `is(..., false, ...)`, not `ok(not ...)`, per the
  fix's intent to make the fail-closed behavior observable.

Verified by hand that the existing world fixture still satisfies `scope_valid`: judge scopes
`{"targets": [1]}` / `{"targets": [2]}` (integer arrays), timekeeper `{"disciplines": [td]}`
(uuid-string array, `v_td` is coerced to a jsonb string by `jsonb_build_array`), team_manager
`{"delegation_id": d1}` (uuid string), all other roles `{}` (empty object, no bad keys) — all
valid.

### Commands and output

RED-for-the-fix (constraint didn't exist yet) was skipped as a separate recorded step since this
is a fix round on an already-green migration; instead verified GREEN directly after each edit,
then the full suite:

```
$ npx supabase db reset && npx supabase test db supabase/tests/access.test.sql
...
/Users/rzhus/nysana-wt/db/supabase/tests/access.test.sql .. ok
All tests successful.
Files=1, Tests=31,  0 wallclock secs (...)
Result: PASS

$ npx supabase test db
/Users/rzhus/nysana-wt/db/supabase/tests/access.test.sql ............. ok
/Users/rzhus/nysana-wt/db/supabase/tests/generated/catalog.test.sql .. ok
/Users/rzhus/nysana-wt/db/supabase/tests/journal.test.sql ............ ok
/Users/rzhus/nysana-wt/db/supabase/tests/platform.test.sql ........... ok
/Users/rzhus/nysana-wt/db/supabase/tests/structure.test.sql .......... ok
/Users/rzhus/nysana-wt/db/supabase/tests/util.test.sql ............... ok
All tests successful.
Files=6, Tests=133,  1 wallclock secs (...)
Result: PASS
```

### Files changed (fix round 1)

- `supabase/migrations/20260924000700_access.sql` (edited: added `scope_valid` + two `check`
  constraints, fixed `scope_covers` delegation clause, added zero-permission guard to
  `role_keys`)
- `supabase/tests/access.test.sql` (edited: plan 24 → 31, added the 7 tests above)

### Concerns

- `scope_valid` is currently unreachable by any non-superuser role (no RLS insert policies exist
  yet on `staff_assignment`/`scoring_lease`), so its `authenticated` reachability is unverified in
  practice, only empirically verified in the abstract (throwaway function/table). Flagging for
  whichever task adds direct-write RLS policies on these two tables to re-check whether
  `scope_valid` then needs `grant execute ... to authenticated`.
