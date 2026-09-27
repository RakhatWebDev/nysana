# Task 18 report: Устройства, аренда, отзыв, `events_since`

## Summary

Implemented exactly the brief's Step 3 migration and Step 1 test, with two
small mechanical deviations (below). All 18 pgTAP assertions in the new file
pass, the full `npx supabase test db` suite passes (18 files, 673 tests), and
`server/db_it`'s Dart suite passes.

## Files changed

- Created `supabase/migrations/20260924001800_devices_leases.sql`
- Created `supabase/tests/devices_leases.test.sql`

## What was implemented

- `nysana_private.lease_expiry(p_tournament, p_at)` — earliest "end of
  competition day `d` + `lease_grace`" strictly after `p_at`, over
  `starts_on..ends_on`; day end computed as
  `(d + lease_day_end_local)::timestamp at time zone timezone` (correctly
  DST-aware, since the tz conversion is applied per calendar day); `null`
  once the tournament's last day + grace has passed.
- `nysana_private.scope_within(p_req, p_scope)` — requested scope is inside
  an assignment's scope: every non-empty dimension of the assignment
  (`disciplines`/`categories`/`targets`) is present in the request and the
  assignment's array is a superset of the request's; `delegation_id` must
  match exactly when the assignment restricts it.
- `public.register_device(p_label, p_platform)` — inserts a device row for
  `auth.uid()`, storing `session_id` from `auth.jwt() ->> 'session_id'`.
- `public.start_work(p_tournament, p_device, p_scope, p_core_version)` —
  validates device ownership/revocation and tournament membership
  (`42501 not_authorized`), rejects `platform = 'web'`
  (`not_enabled_in_v1`), rejects a core version below the tournament's
  `min_core_version` (`core_version_too_old`), requires a staff assignment
  whose scope covers the requested scope (`scope_not_assigned`), computes a
  per-lease expiry via `lease_expiry` (`tournament_ended` if null), and
  inserts the `scoring_lease` row.
- `nysana_private.can_revoke(p_owner, p_device)` — true for the device's
  owner, a platform operator, or anyone holding `staff.manage` or
  `quarantine.resolve` in the tournament of one of the device's leases.
- `public.revoke_lease(p_lease)` / `public.revoke_device(p_device)` — permission
  via `can_revoke`, else `42501`; `revoke_device` sets `revoked_at` on the
  device, revokes all its (still-active) leases, and deletes the
  `auth.sessions` row for its `session_id`.
- `nysana_private.covers_stage(p_tournament, p_stage)` — caller has an
  assignment covering the stage's discipline/category, ignoring the
  `targets` and `delegation_id` dimensions of the scope.
- `nysana_private.events_visible(...)` / `public.events_since(...)` — returns
  admitted events (accepted, or quarantined with an `accept` outcome, via
  `nysana_private.admitted`) strictly below the horizon, after the
  `(tx_id, seq)` cursor, filtered to events that have a `stage_id` (so
  tournament-level events, which never carry one, are never returned) and
  visible to the caller: side events by the server-known side entry's area
  (unit's own `result_unit_side` row if any, else the unit's direct
  `entry_id` for individual `end` units — never the client-claimed entry
  from the payload), match-level events by any side of any unit of the same
  match, stage-level events via `covers_stage`. `events_since` takes the
  horizon from `pg_snapshot_xmin(pg_current_snapshot())` and caps the limit
  at 1000.
- Every `nysana_private` function created here has its
  `revoke execute ... from public;` immediately after it. The five public
  RPCs are revoked from `public, anon` and granted to `authenticated`.

## TDD evidence

**RED** — moved the new migration out of `supabase/migrations` temporarily,
ran `npx supabase db reset` (all prior migrations only), then:

```
cd supabase/tests && PGPASSWORD=postgres psql -h 127.0.0.1 -p 54322 -U postgres -f devices_leases.test.sql
```

Output (first failure, matches the brief's expected RED exactly):

```
psql:devices_leases.test.sql:12: ERROR:  function nysana_private.lease_expiry(uuid, timestamp with time zone) does not exist
LINE 1: select is(nysana_private.lease_expiry(tests.wid('t'), pg_tem...
                  ^
HINT:  No function matches the given name and argument types. You might need to add explicit type casts.
```

Restored the migration.

**GREEN** —

```
npx supabase db reset
cd supabase/tests && PGPASSWORD=postgres psql -h 127.0.0.1 -p 54322 -U postgres -f devices_leases.test.sql
```

```
1..18
ok 1 - daytime lease ends at day end plus grace
ok 2 - after day end, within grace — same deadline
ok 3 - after grace — the next competition day
ok 4 - no lease after the last day
ok 5 - winter time: 22:00+01 + 2 h
ok 6 - summer time: 22:00+02 + 2 h
ok 7 - device keeps the auth session
ok 8 - lease expiry is computed per lease
ok 9 - lease scope is the requested scope
ok 10 - a lease only inside the assignment
ok 11 - a target judge cannot lease the whole tournament
ok 12 - no web leases in v1
ok 13 - old clients get no lease
ok 14 - a device of another user
ok 15 - revoking a device revokes its leases and ends its session
ok 16 - judge 1 sees only target 1 scores
ok 17 - head judge sees all scores
ok 18 - events of an open transaction are above the horizon
```

**Full suite**:

```
npx supabase db reset && npx supabase test db
```

```
Files=18, Tests=673,  5 wallclock secs
Result: PASS
```

(all 18 files pass, including `generated/conformance.test.sql`)

**Dart**:

```
export PATH=/opt/dart-sdk/bin:$PATH
cd server/db_it && dart test
```

```
+1: All tests passed!
```

(only the migration-label smoke test lives there; no db_it changes were
needed for this task)

## Deviations from the brief (both mechanical, behavior-preserving)

1. **`events_visible`'s visibility condition**: the brief's draft uses a
   scalar `case l.level when ... end` inside the `where` clause. Per this
   project's established precedent (tasks 14/15/16 hit a Supabase CLI
   migration-splitter quirk with `case … end` inside a function body and
   rewrote around it), I replaced it with the equivalent
   `(level = 'stage' and covers_stage(...)) or (level = 'match' and
   exists(...)) or (level not in ('stage','match') and covers_area(...))`.
   This is truth-table-equivalent to the original `case` for every reachable
   row (level is always non-null whenever `stage_id` is set, per
   `ingest_resolve`'s `apply_ctx`); the only theoretical difference is if
   `level` were `null`, which cannot happen in practice. In this run the
   plain `case` did **not** actually trip the splitter (`db reset` applied
   fine either way, verified separately) — I made the substitution anyway
   for consistency with the rest of the codebase and to avoid relying on
   that quirk not firing in a different environment. Worth flagging in case
   the reviewer prefers the literal brief text.
2. **`events_visible`'s admitted check**: the brief's draft duplicates the
   "accepted, or quarantined with an `accept` outcome" logic inline. I
   replaced it with a call to `nysana_private.admitted(l)` (added in Task
   16 as the single "in force" predicate), since `l` is already the full
   `event_log` row this function selects from. Semantically identical; just
   reuses the existing predicate instead of duplicating it, per the
   controller's note in my dispatch about following Task 16's convention.

No other deviations. `register_device`/`start_work`/`revoke_lease`/
`revoke_device`/`covers_stage`/`scope_within`/`lease_expiry`/`can_revoke`
were implemented verbatim from the brief.

## Self-review

- Every `nysana_private.*` function created here is immediately followed by
  its own `revoke execute ... from public;` (checked line by line against
  the migration file).
- The five `public.*` RPCs are revoked from `public, anon` and granted to
  `authenticated` only, matching the convention used by
  `submit_events`/`draw_lots` in earlier tasks.
- No RLS select policy was added or needed; the test only reads
  `public.device` / `public.scoring_lease` / `auth.sessions` after
  `reset role` (as `postgres`), never as `authenticated`, matching the
  Task-20 constraint.
- `events_visible`'s `where l.stage_id is not null` clause is what actually
  enforces "tournament-level events are never returned" (they never carry a
  `stage_id`, per `ingest_resolve`), rather than an explicit `level <>
  'tournament'` check — this is deliberate and matches the brief's own
  query.
- Verified `nysana_private.side_entry` (Task 11) is *not* what
  `events_visible` calls for side-event visibility; instead it joins
  `result_unit_side` by `(unit_id, side)` directly and falls back to
  `result_unit.entry_id` for individual `end` units. This is the same
  "server-known entry" resolution Task 11 uses (unit's own side row first,
  falling back to the unit's own direct entry), just inlined as a join
  rather than calling `side_entry` — `side_entry` additionally falls back to
  `match_side_entry` (which also consults `proj_match`) when the unit's own
  side row is absent; `events_visible` does not follow that further
  fallback. This means: if a match/round/shootoff-kind unit has no
  `result_unit_side` row yet for the event's side (e.g., a score recorded
  before the side's row exists, or the side coming only from `proj_match`
  seeding), `events_visible` would compute the area from `u.entry_id`
  (null for non-`end` units) — i.e. `area_of(stage_id, null)`, which drops
  the target/delegation dimensions instead of resolving through
  `proj_match`. I implemented the brief exactly as given (its query does
  not call `side_entry`/`match_side_entry`), but flagging this per the
  dispatch's note to report if this task uses the claimed vs. server-known
  entry differently from Task 11's ruling. In practice, for `end`-kind units
  (individual scoring, the case actually exercised in this task's test) the
  unit's own direct `entry_id` is always present as soon as the unit row
  exists, so this gap only matters for match-side events on units without
  an established side row yet — the test suite doesn't exercise that case.
- Confirmed `scope_covers`/`scope_within`/`lease_expiry` logic against all
  6 lease-expiry assertions (including the two DST-boundary ones) and all
  4 `start_work` failure-mode assertions by tracing through the SQL by hand
  before running; all matched.

## Concerns

- The `events_visible`/`match_side_entry` gap noted above (match-side
  events on units without an established `result_unit_side` row yet falling
  back to `area_of(stage_id, null)` instead of `proj_match`) is a literal
  reading of the brief; it is not covered by this task's test and I did not
  change it, per instructions to follow the brief and only report
  deviations, not redesign. Flagging for the reviewer to confirm whether
  `events_visible` should instead reuse `nysana_private.side_entry` for
  full parity with Task 11's authorization resolution.
- No other concerns; full suite and Dart tests are green.

---

## Fix round 1 (controller rulings)

New commit editing `20260924001800_devices_leases.sql` and
`devices_leases.test.sql` in place (no new migration file), per the
controller's dispatch. `plan()` bumped from 18 to 39.

### Changes, one per ruling

**1. (Important) `events_since` skipped quarantine-accepted events for
clients already past their original `(tx_id, seq)`.** Fixed by giving each
row an *effective cursor position*: `coalesce(r.tx_id, l.tx_id)` /
`coalesce(r.seq, l.seq)`, where `r` is the event's resolution event
(`quarantine_outcome.resolution_event_id`, joined only when
`outcome = 'accept'`) — the same join `nysana_private.stage_fresh` uses
(`20260924001600_ingest_rules_quarantine.sql` ~L624-631). This effective
position is what the WHERE clause filters `> cursor` and `< horizon`
against, what `ORDER BY` uses, and what's returned as the row's `tx_id`/
`seq`. An event accepted directly keeps its own position (no
`quarantine_outcome` row exists for it, so `r` is null and `coalesce`
falls through). Test: `qz` (a score under an already-expired lease) is
quarantined and invisible; a later visible event (`after1`) establishes an
"already read" cursor; `u_hj` accepts `qz` via `quarantine.resolved`;
paging from the `after1` cursor now returns `qz` (assertions 31-33).

**2. (Important) `revoke_lease`/`revoke_device` authority scoping.**
Replaced the single `nysana_private.can_revoke(p_owner, p_device)` (which
authorized via *any* lease the device ever held, in any tournament) with
two dedicated functions:
- `nysana_private.can_revoke_device(p_device public.device)` — owner,
  platform operator, or `staff.manage`/`quarantine.resolve` in the
  tournament of one of the device's **live** leases
  (`revoked_at is null and expires_at > now()`). An expired or already-
  revoked lease no longer grants a tournament's staff any authority over
  the device (assertion 18).
- `nysana_private.can_revoke_lease(p_lease public.scoring_lease)` — the
  lease's own owner (matched via `app_user.person_id = lease.person_id`,
  not the device's `user_id`), platform operator, or
  `staff.manage`/`quarantine.resolve` in **that lease's own**
  `tournament_id` — not any tournament the underlying device happens to
  have another lease in (assertions 20-25).
Both are wrapped in `coalesce(..., false)` so a `null` from any branch
(e.g. `auth.uid()` being null) can never make the whole expression `null`,
which `if not ...` would silently treat as "don't raise".

**3. (Important) Negative/positive authorization tests added:** a plain
judge (`u_j2`, no `staff.manage`/`quarantine.resolve`) gets `42501` from
both `revoke_device` and `revoke_lease` on another user's device/lease
(assertions 20-21); staff of a *different* tournament (`tests.world('b')`'s
director) gets `42501` from both, on the same device/lease (assertions
22-23); `revoke_lease` succeeds for the lease owner (assertion 24) and for
staff of the lease's own tournament, via `quarantine.resolve` this time —
`u_hj`, keeping `staff.manage` coverage on the pre-existing `revoke_device`
test (assertion 19) and exercising the other branch here (assertion 25).

**4. (folded) `start_work` core version.** `p_core_version is null` is now
an explicit `or` branch (previously `string_to_array(null, '.')` produced
a SQL `null` comparison, which is falsy in `if`, silently *skipping* the
rejection). A malformed version string (e.g. `'1.x.0'`) previously raised
a raw `22P02 invalid_text_representation` from the `::int[]` cast; now
wrapped in a nested `begin ... exception when invalid_text_representation
... end` block that re-raises the intended `P0001 core_version_too_old`
(assertions 14-15).

**5. (folded) `events_visible` side-entry resolution and explicit
`tournament` exclusion.** Rewrote the visibility predicate into four
mutually exclusive branches (still no `case … end`, per the established
CLI-splitter workaround):
- `level = 'stage'` → `covers_stage` (unchanged).
- `level = 'match'`, **or** `side is null` on a unit that belongs to a
  match (round/shootoff units without a specific side, e.g. some
  `protest.*` subjects) → the "any side of the match" rule (unchanged
  shape, now shared between both cases).
- `side is not null` and the unit belongs to a match →
  `nysana_private.area_of(stage_id, nysana_private.side_entry(unit_id,
  match_id, side))`, i.e. Task 11's own side-resolution helper (with its
  `proj_match` fallback via `match_side_entry`), replacing the inlined
  `result_unit_side` join from before.
- the unit does **not** belong to a match (individual `end` units) → the
  unit's own direct `entry_id`, unchanged (this is the case
  `nysana_private.side_entry` cannot handle, since it always resolves
  through `result_unit_side`/`proj_match`, both keyed by `match_id`, which
  `end` units never have — see the "Concerns" note below).
- Added `l.level <> 'tournament'` explicitly alongside `l.stage_id is not
  null` in the candidates filter, per the ruling, even though the latter
  already excludes tournament-level events in practice (they never carry a
  `stage_id`, per `ingest_resolve`).
No dedicated new test exercises the `side_entry`/`proj_match`-fallback
branch specifically (see Concerns) — regression coverage for the unit and
match branches comes from the existing/expanded assertions, and the
`u_j1`/`u_j2`/`u_hj` visibility assertions (26-27) continue to exercise the
unmodified "unit without a match" branch.

**6. (folded) `events_since` cursor progress and negative limit.**
Restructured `events_visible` around two CTEs: `candidates` (admitted
events after the cursor, below the horizon, **ordered and limited by
`p_limit` before visibility is applied**) and `visible` (the subset of
`candidates` the caller can see). This bounds the work of one call to
`p_limit` admitted rows regardless of how many are invisible to the
caller, and — per the ruling's "add a trailing marker row per the brief's
style" option — appends one synthetic row (`event_id = null`, all other
data columns `null`, `tx_id`/`seq` = the last scanned candidate's cursor)
whenever the candidates' cursor position has advanced past the last
visible row's (including when zero rows were visible at all). A poller
that always takes `max(tx_id, seq)` across everything returned — real rows
and the marker — advances monotonically every call and never rescans a
range it has already examined, even if none of it was visible to it.
Documented this shape (including the marker convention) in the migration's
own comment, per the instruction to document it if a markerless shape
wasn't possible. `public.events_since` became `plpgsql` (from `sql`) to
add an explicit `p_limit < 0 → 22023` guard before calling
`events_visible`. Tests: 29 (foreign tournament → empty), 30 (negative
limit → 22023), 34 (page 1 returns the next visible real event), 35 + 36
(a page whose only candidate is invisible returns just the marker, whose
cursor is strictly past the previous page), 37 + 38 (a second all-invisible
page still advances further, never repeating), 39 (the following page,
once a visible candidate is reached again, returns it).

**7. (folded) Additional tests.** `tournament_ended` (assertion 16, via a
temporary `starts_on`/`ends_on` update on the world tournament, restored
right after); foreign tournament id → empty like non-existent (assertion
29, using a second `tests.world('b')` tournament the caller has no
assignment in, not just a random UUID); pagination across two pages
(assertions 34-39, folded together with the marker tests above, since
building the marker scenario already requires paging through several
calls). **`scope_required` role with an empty scope**: I did *not* add a
new, distinct test for this. `staff_assignment_check`
(`20260924000300_structure.sql` — an earlier, committed task) rejects any
insert where `r.scope_required and nysana_private.scope_is_empty(new.scope)`
at the DB level, for every representation `scope_is_empty` treats as empty
(`{}`, `{"targets": []}`, `{"targets": null}`, …). So a *stored* assignment
scope that is empty on a scope-required role cannot exist to test against.
The realistic equivalent — a scope-required role (`judge`, non-empty
assignment scope) asked to start work with an **empty requested** scope —
was already covered by the pre-existing assertion 11 ("a target judge
cannot lease the whole tournament"), which I kept unchanged. Flagging this
interpretation in case the controller meant something else by the bullet.

### Commands and results

RED was not re-run for this fix round (existing GREEN code was edited in
place per the review, not test-first from a failing state); the fix was
verified directly:

```
npx supabase db reset && npx supabase test db
```
```
Files=18, Tests=694,  5 wallclock secs
Result: PASS
```
(694 = 673 + 21, since `devices_leases.test.sql` went from 18 to 39
assertions; all other 17 files unchanged and still passing.)

```
export PATH=/opt/dart-sdk/bin:$PATH
cd server/db_it && dart test
```
```
+1: All tests passed!
```

Focused run of just the new/changed file (all 39 assertions individually
confirmed `ok`, none skipped or failing):

```
cd supabase/tests && PGPASSWORD=postgres psql -h 127.0.0.1 -p 54322 -U postgres -f devices_leases.test.sql
```

### Self-review (fix round)

- Every new `nysana_private.*` function (`can_revoke_device`,
  `can_revoke_lease`) has its `revoke execute ... from public;`
  immediately after it; the replaced `can_revoke` and its revoke line were
  removed together, and I grepped the whole `supabase/` tree afterward to
  confirm no other file references the old name.
- Re-verified by hand that `coalesce(..., false)` in both `can_revoke_*`
  functions actually matters: `auth.uid()` is `null` for an unauthenticated
  caller, `p_lease.person_id` compared against a null in the `exists`
  clause is fine (exists just finds no row), but the top-level `or` chain
  as a whole could still evaluate SQL `null` rather than `false` if, say,
  `has_perm` or `is_platform_operator` themselves ever returned `null`
  instead of `false` for a null `auth.uid()` — `coalesce` closes that off
  unconditionally rather than relying on tracing every branch.
- Confirmed `events_visible`'s new `candidates`/`visible` split doesn't
  change the two pre-existing direct-`events_visible` assertions
  (26-27, "judge 1 sees only target 1 scores" / "head judge sees all
  scores"): both still pass with `p_limit = 1000`, comfortably above the
  two events involved.
- Confirmed the `union all` marker branch never fires spuriously: it's
  gated on `cand_max.n > 0 and (cand_max.mx_tx, cand_max.mx_seq) >
  (coalesce(visible_max.mx_tx, '0'::xid8), coalesce(visible_max.mx_seq,
  0))`, i.e. strictly greater than the last visible row's own cursor (or
  than the zero sentinel when nothing was visible at all) — a page whose
  single visible row is also the last candidate scanned emits no marker
  (verified via assertion 34, which returns exactly one row, the real
  event, not two).
- Re-ran the full suite and `dart test` after all edits (see above);
  previously-passing files remain green.

### Concerns

- Per ruling #5, `events_visible` now calls `nysana_private.side_entry`
  for match-side events, matching Task 11's own resolution (including its
  `proj_match` fallback). This function still cannot be used for
  individual `end`-unit events (they have `side = 1` set by
  `ingest_resolve` for bookkeeping, but no `match_id` and no
  `result_unit_side` row at all — `side_entry`/`match_side_entry` always
  resolve through `match_id`, so calling it for an `end` unit returns
  `null`, which would silently drop the target/delegation dimensions from
  `area_of`). I kept a separate, `match_id is null` branch that reads
  `result_unit.entry_id` directly for that case, verified against
  assertions 26-27 (which are exactly `end`-unit, individual-scoring
  events) — but this means the fix is not "always call `side_entry`", it's
  "call `side_entry` only for events whose unit actually belongs to a
  match". Flagging in case the controller's "side events use
  `nysana_private.side_entry(...)`" wording meant something broader.
- No new pgTAP assertion exercises the `side_entry`/`proj_match`-fallback
  path itself (a match round/shootoff-kind unit's side visible only
  through `proj_match`, no `result_unit_side` row yet) — constructing that
  scenario needs a discipline/format whose stages actually go through
  `round`/`shootoff` subject-based scoring with match sides not yet
  written to `result_unit_side`, which the test world's `puta` discipline
  format doesn't appear to exercise via the existing pipeline (only `end`-
  kind individual scoring and whole-match `match.completed`/`shootoff.*`
  events are demonstrated elsewhere in this codebase's tests). This is the
  same gap already flagged in the original report; ruling #5 fixed the
  *code* to route through `side_entry` as asked, but I did not find a way
  to add a targeted regression test for it within this task's existing
  fixtures without materially extending the test world setup, which felt
  out of scope for a folded/minor item. Flagging for the controller.
- The "scope_required role with empty scope" test interpretation (see
  ruling #7 above) is my best reading given the DB-level constraint that
  makes the literal scenario uncreatable; happy to add a different test if
  the controller meant something else.
- No other concerns; full suite (694 tests) and Dart tests are green.

---

## Fix round 2 (controller ruling after re-review, using probe2/3/4.sql)

New commit editing `20260924001800_devices_leases.sql` and
`devices_leases.test.sql` in place again. `plan()` bumped from 39 to 43.
I ran the three probe files against my round-1 code first to reproduce
every finding, then against each intermediate version of the fix, and
again against the final code before writing tests.

### (a) Events accepted by one `quarantine.resolved` shared one cursor

Confirmed with `probe2.sql`: `q1`/`q2`, quarantined together and accepted
by a single `quarantine.resolved`, both got the resolution event's
`(tx_id, seq)` as their cursor — an identical pair. A page landing exactly
on that pair (e.g. `p_limit = 1`) could never move past it without also
skipping whichever of `q1`/`q2` it didn't return.

**Fix**: the cursor is now a triple — `(eff_tx, eff_seq, own_seq)`, where
`own_seq` is the event's own `event_log.seq` (always unique, even when
`eff_tx`/`eff_seq` collide because several events share one resolution).
`nysana_private.events_visible` gained a trailing `p_after_own_seq bigint
default null` parameter (appended *after* `p_limit`, not inserted in the
middle, so every existing positional call — including all three probe
files — keeps working unchanged); `public.events_since` gained the same
parameter, also trailing, after its own `p_limit`. Filtering, ordering and
grouping the marker's own last-row lookup (see (b)) all use this triple.
Return tables on both functions gained an `own_seq` column, placed right
after `seq`.

Note on `probe2.sql` itself: its manual paging loop tracks only 2 fields
(`ctx = r.tx_id`, `cs = r.seq`) across iterations and never threads
`own_seq` through, calling `events_visible` with the same 5 positional
arguments every time (`p_after_own_seq` defaults to `null`, i.e. "before
everything at that eff position" per the ruling's own words). Since it
never advances `own_seq`, re-running that *exact* script against the fixed
code has it re-fetch `q1` (or whichever is the group's own first member) on
every one of its 10 iterations rather than surfacing `q2` — this is the
`null`-means-"start of this position" semantics working exactly as
specified, not a new bug: a caller has to track `own_seq` to page inside a
group, which `probe2.sql`'s loop was written to demonstrate the *original*
bug, not to exercise the fixed 3-part API. My own regression test (below)
uses proper 3-part tracking and gets both events, each exactly once.

Test (assertions 36-40): two events (`g1`, `g2`) quarantined under one
expired lease, confirmed `quarantined` and invisible while pending;
`quarantine.resolved` accepts both together; paging with `p_limit = 1`
from before the group returns `g1`, then `g2`, then nothing — using a new
`pg_temp.advance(key, user, after_key, limit)` helper that threads all
three cursor parts through `tests.put`/`tests.val` between steps.

### (b) Marker cursor built from independent `max(tx)`/`max(seq)` skips a visible event

Confirmed with `probe3.sql`'s P4 block (three synthetic rows: an older
transaction that got a *later* `seq`, simulating out-of-order commits).
Round 1's marker used `max(cursor_tx)` and `max(cursor_seq)` as two
*independent* aggregates over the scanned candidates. With rows at
`(x-2, 900010)` and `(x-1, 900001)` both in the scanned window, that
produced the pair `(x-1, 900010)` — a value no real row has, and one that
sorts *past* the real next visible row at `(x-1, 900002)`. A client
resuming from that phantom would skip the real row forever.

**Fix**: the marker is now the *actual last row* of the candidates in
their own scan order — `select … from candidates order by cursor_tx desc,
cursor_seq desc, own_seq desc limit 1` (`cand_last`), compared against the
actual last row of `visible` the same way (`visible_last`), never
independent per-column maxima. Verified directly against `probe3.sql`: page
1 (`p_limit = 2`) now returns a marker at the *real* position `(x-1,
900001)` (the true last-scanned row), and a follow-up page from that marker
correctly reaches the genuinely visible row at `(x-1, 900002)` — confirmed
by hand with an extra ad hoc script before writing the test, and by
`probe3.sql`'s own "P4 all" output showing only the one real, visible row
(no phantom, no duplicate).

Test (assertions 41-42): the same three-row setup (fresh unit ids and
event ids so it doesn't collide with earlier assertions' data), `p_limit =
2` returns exactly one marker row (not a real event), and paging from that
marker with `p_limit = 1` returns the genuinely visible event next.

### (c) Markers leak activity to callers with no rights in the tournament

New `nysana_private.can_read_tournament(p_tournament)`: true only if the
caller currently holds *some* staff assignment in that tournament
(`nysana_private.is_member`, i.e. "staff with a current assignment" taken
literally — not `is_staff`, which additionally requires a role with
`permissions <> '{}'`, a narrower reading I didn't want to risk), is a
platform operator, or administers the tournament's organization
(`is_org_admin`). Wrapped in `coalesce(…, false)`. `candidates` now filters
on this predicate, so a caller with no standing in the tournament gets an
empty `candidates` CTE — no visible rows *and* no marker, closing the
"activity oracle" the ruling describes.

Test (assertions 30-33, using `probe4.sql`'s structure): a raw event
inserted directly into tournament b's log (bypassing the pipeline, with an
explicit `tx_id` well below the real horizon, so the check is
horizon-independent) is visible to tournament b's own head judge (1 row),
invisible to tournament a's head judge — legitimate staff, just of the
*wrong* tournament (0 rows, not even a marker), invisible to a user with no
assignment anywhere at all, checked through the real `public.events_since`
(not the manufactured horizon) for the "commit-independent" property the
ruling asked for, and a nonexistent tournament id answers the same empty
way.

### (d) No `ORDER BY` on the output

The final `union all` of `visible` and the marker row had no `order by` at
all — nothing guaranteed the caller received rows in cursor order (matters
once page contents can include a marker plus real rows, or once a caller
relies on the last row's cursor being the page's maximum).

**Fix**: wrapped the union in a CTE (`unioned`) and added a final `select …
from unioned order by tx_id_x, seq, own_seq` — ordering by the *typed*
`xid8`/`bigint` columns (kept untyped through the CTE, cast to `text` only
in the outermost projection), not their text-cast forms, since text
ordering of decimal `xid8` values is not numeric order. (First attempt used
`order by tx_id::xid8, seq, own_seq` directly after the `union all`, which
Postgres rejects — "Only result column names can be used" inside a
UNION's own `ORDER BY" — hence the extra wrapping CTE.)

Test (assertion 43): two more visible events submitted in a fixed order,
fetched together in one `p_limit = 1000` call, and their `event_id`s
compared (as an ordered array, via a bare `array_agg` with no `order by`
inside it, so it reflects whatever order the function itself produced) to
the exact submission order.

### (e) Weak discriminating tests

- **Foreign tournament id**: replaced with the (c) cluster above, which
  now uses a tournament that *has* an admitted event instead of an empty
  one, so the test actually exercises the new access check rather than
  the (already-correct) `tournament_id` filter alone.
- **Cross-tournament revoke**: added a new assertion (26) using a device
  with a **live** lease in both tournament a and tournament b (mirroring
  `probe3.sql`'s P3 exactly: `tests.lease` for the a-lease, `tests.lease(…,
  'b')` for the b-lease on the *same* device), then tournament b's director
  calling `revoke_lease` on the a-lease — still `42501`. This is the
  version that would have wrongly succeeded under a device-wide (rather
  than lease's-own-tournament) authority check, unlike my round-1 test
  (kept as assertions 22-23), whose device had no relationship to
  tournament b at all and so didn't discriminate old from new code.
  I did *not* add a matching assertion for `revoke_device` in this same
  dual-lease setup: `probe3.sql`'s own P3 output shows `revoke_device`
  *succeeding* for tournament b's director here, which is correct and
  intended per round 1's ruling #2 ("device revoke authority counts only
  live leases" — of the device, in any tournament, not the lease's own
  tournament) — asserting failure there would have been wrong.

### (f) `p_after_tx` cursor validation

Not explicitly one of (a)-(e) but listed in ruling #4: a malformed
`p_after_tx` (e.g. `'not-a-cursor'`) previously raised a raw
`22P02 invalid_text_representation` from the `::xid8` cast inside
`events_since`. Wrapped that cast in its own `begin … exception when
invalid_text_representation … end` block, re-raising `22023` (assertion
35), mirroring the same pattern already used for `start_work`'s core
version parsing.

### Commands and results

```
npx supabase db reset && npx supabase test db
```
```
Files=18, Tests=698,  5 wallclock secs
Result: PASS
```
(698 = 673 + 39 [round 1] − 39 + 43 [round 2] = 673 + 25 net; other 17
files unchanged and still green.)

```
export PATH=/opt/dart-sdk/bin:$PATH
cd server/db_it && dart test
```
```
+1: All tests passed!
```

Re-ran all three probes against the final code (see per-item sections
above for what each showed):

```
cd supabase/tests
PGPASSWORD=postgres psql -h 127.0.0.1 -p 54322 -U postgres -f /path/to/probe2.sql
PGPASSWORD=postgres psql -h 127.0.0.1 -p 54322 -U postgres -f /path/to/probe3.sql
PGPASSWORD=postgres psql -h 127.0.0.1 -p 54322 -U postgres -f /path/to/probe4.sql
```

Focused run of the changed test file (all 43 assertions `ok`):

```
cd supabase/tests && PGPASSWORD=postgres psql -h 127.0.0.1 -p 54322 -U postgres -f devices_leases.test.sql
```

### Self-review (fix round 2)

- Traced through the exact chronological seq numbers of every event in the
  quarantine-group test (assertions 36-40) by hand before running it, to
  confirm `g1`'s and `g2`'s shared `eff_seq` (the resolution's own seq)
  really would have collided under the old 2-part cursor, and that
  `own_seq` correctly separates them.
- Caught my own bug while building the concurrent-order test: my first
  draft resumed the "past the marker" check with `p_limit = 1000`, which
  swept in every other already-admitted event in the tournament (all at
  the real, much larger, current-transaction `tx_id`) ahead of the
  genuinely-visible synthetic row, because the synthetic rows use
  deliberately small `tx_id`s that sort *before* real ones — the test
  failed with the wrong event id. Fixed by resuming with `p_limit = 1` for
  that specific check (testing "the very next candidate", not "the next
  match somewhere in a big page"), and by capturing a fresh baseline
  (`base2`, via `u_hj`, who sees everything) before the following ORDER-BY
  test, so it isn't polluted by the same small-`tx_id` synthetic rows.
- Verified the `can_read_tournament` gate doesn't affect any of the
  pre-existing visibility assertions (all real test users hold a current
  staff assignment in their own world's tournament).
- Confirmed `nysana_private.events_visible`'s signature change (trailing
  `p_after_own_seq`) doesn't break any 5-positional-argument call site,
  including the three probe files, by re-running them unmodified against
  the final code.
- Re-ran the full suite and `dart test` after all edits (see above).

### Concerns

- Per (a) above: `probe2.sql`, re-run verbatim against the fixed code,
  will show its 10-iteration loop stuck re-fetching the same event instead
  of finding both — this is expected under the new 3-part cursor contract
  (a caller must track `own_seq` to page inside a group; `null` is
  explicitly "start of this position" per the ruling), not a regression.
  Flagging so it isn't mistaken for one when re-verifying.
- `revoke_device` succeeding for tournament b's director in the new P3-style
  dual-live-lease test (see (e)) is intentional per round 1's ruling, not
  an oversight — flagging in case the controller wants device-level
  authority scoped to a lease's own tournament too (that would be a
  behavior change beyond what either round asked for).
- No other concerns; full suite (698 tests) and Dart tests are green.
