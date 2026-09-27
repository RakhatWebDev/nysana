# Task 21 report: Публичные снимки, согласие на публикацию, каналы Realtime

## Status: DONE

## What was implemented

- `supabase/migrations/20260924002100_public_realtime.sql`:
  - `nysana_private.is_public_tournament(uuid)` and `nysana_private.person_publishable(uuid)`
    (security definer, `search_path = ''`), executable by `anon`/`authenticated` and `anon`
    respectively.
  - Column-limited `anon` SELECT grants on `tournament`, `category`, `competition`, `stage`,
    `match`, `delegation`, `entry`, `entry_member`, `person`, and full-row grants on
    `live_timer`/`proj_standing`/`proj_match`/`proj_bracket_slot`/`proj_final_ranking`/
    `proj_team_standing` (these five carry no sensitive columns).
  - `public_read` RLS policies (`anon, authenticated`) on `tournament` (`visibility = 'public'`)
    and, via a loop, on `category`/`competition`/`stage`/`match`/`delegation`/`entry`/
    `entry_member`/`live_timer`/`proj_standing`/`proj_match`/`proj_bracket_slot`/
    `proj_final_ranking`/`proj_team_standing` (`is_public_tournament(tournament_id)`); a
    `person`-only `public_read` policy for `anon` gated by `person_publishable(id)`.
  - Nine `security_invoker` views: `public_tournament`, `public_stage`, `public_entry`,
    `public_standing`, `public_match`, `public_bracket_slot`, `public_final_ranking`,
    `public_team_standing`, `public_live_timer`, granted `SELECT` to `anon, authenticated`.
    `public_entry.display` resolves to `entry.name` for teams, `{family_name, given_name,
    latin_name}` when consent is `granted` and `results_publication` is in scope, and
    `{placeholder: true, bib}` otherwise (withdrawn, unknown, or the row hidden by RLS) — the
    same `case` runs for `authenticated`, so signed-in non-staff viewers get the same
    treatment.
  - `realtime.messages`: `SELECT` granted to `anon, authenticated`; `nysana_public_channel`
    policy (`anon, authenticated`) matches topic `t:<uuid>:public` and requires
    `is_public_tournament`; `nysana_staff_channel` policy (`authenticated`) matches
    `t:<uuid>:staff` and requires `is_staff`. No INSERT policy exists, so client publishes to
    either channel raise `42501` even though the base `anon`/`authenticated` roles hold
    table-level INSERT (Supabase's stock realtime grant) — RLS with no permissive INSERT
    policy blocks it.
  - `nysana_private.after_broadcast(public.event_log)` replaced (same signature as the Task
    12/17b stub) to `realtime.send` `{kind: 'event', event_id, type, status, reason, stage_id,
    unit_id, side, device_id, seq}` to `t:<tournament_id>:staff` — ids and statuses only, no
    score/protest values or payload.
- `supabase/tests/public_realtime.test.sql`: the brief's 16-assertion test plus one assertion
  I added (see Deviations) for 17 total.

## TDD evidence

RED: `cd supabase/tests && PGPASSWORD=postgres psql -h 127.0.0.1 -p 54322 -U postgres -f public_realtime.test.sql`
(after `npx supabase db reset` on the pre-Task-21 tree):
```
psql:public_realtime.test.sql:37: ERROR:  relation "public.public_tournament" does not exist
LINE 1: select count(*) from (select 1 from public.public_tournament...
```
Matches the brief's expected failure exactly.

GREEN (same command, after adding the migration):
```
 ok 1 - anon sees a public tournament
 ok 2 - anon does not see a private tournament
 ok 3 - anon reads standings of a public tournament
 ok 4 - anon reads nothing of a private tournament
 ok 5 - consented athlete is shown by name
 ok 6 - withdrawn consent shows only the bib
 ok 7 - unknown consent shows only the bib
 ok 8 - anon has no birth dates
 ok 9 - anon sees only people who consented to publication
 ok 10 - anon has no event log
 ok 11 - anon reads the live timer
 ok 12 - consent applies to signed-in viewers too
 ok 13 - anon receives the public channel of a public tournament
 ok 14 - anon cannot read the public channel of a private tournament
 ok 15 - non-staff cannot read the staff channel
 ok 16 - staff channel carries ids and statuses only
 ok 17 - clients cannot publish to tournament channels
```

Full suite: `npx supabase db reset && npx supabase test db` →
`Files=22, Tests=820, ... Result: PASS` (all 22 files, including `rls.test.sql`, which was
already written in Task 20 to exclude the tables Task 21 opens to `anon` from its closed-table
list and to mark world B private for tenant-isolation checks — no conflict).

Dart: `cd server/db_it && dart test` → `All tests passed!`; `dart format --set-exit-if-changed .`
and `dart analyze --fatal-infos` both clean (no Dart source changed by this task; this is the
migration-label check only).

## Files changed
- `supabase/migrations/20260924002100_public_realtime.sql` (new)
- `supabase/tests/public_realtime.test.sql` (new)

## Deviations from the brief

1. **Explicit `revoke execute ... from public` after `is_public_tournament` and
   `person_publishable`.** The brief's SQL creates these two functions and grants `execute`
   directly, without the `revoke ... from public` line the controller's carry-over notes
   require for every `nysana_private` function this task creates. Added both revoke lines
   (harmless in practice — `nysana_private`'s default privileges already strip public execute
   from schema functions — but keeps the migration consistent with every other function in
   this schema, which states it explicitly). `after_broadcast` needed no new revoke: it is a
   `create or replace` of the Task 12/17b stub, which already carries `revoke execute ...
   from public` with no grants, and `create or replace` does not reset an existing object's
   ACL.
2. **One extra pgTAP assertion** (test 14, "anon cannot read the public channel of a private
   tournament", raising the plan from 16 to 17). This exercises the Task 17 carry-over
   directly: `apply_timer` (Task 17) publishes to `t:<tid>:public` unconditionally, regardless
   of tournament visibility. I logged in as world B's (private) timekeeper, submitted a
   `timer.started` event for world B's stage, and confirmed `anon` reading topic
   `t:<world-b-tournament>:public` sees zero rows. This is not in the brief's own test file,
   which never emits an event into world B at all, so the brief alone does not prove the
   `nysana_public_channel` policy actually closes the gap for a private tournament's broadcast
   traffic; I added the coverage per the dispatch's explicit instruction to verify it.

No other deviations. All column names, table names, and SQL in the brief matched the actual
schema (verified `tournament`, `category`, `competition`, `stage`, `match`, `delegation`,
`entry`, `entry_member`, `live_timer`, `proj_standing`, `proj_match`, `proj_bracket_slot`,
`proj_final_ranking`, `proj_team_standing`, and `event_log` column-by-column against their
`create table` statements before writing the migration).

## On the carry-over question: should `apply_timer` skip publishing for non-public tournaments?

Followed the brief as instructed: `apply_timer` (Task 17) is untouched and still publishes to
`t:<tid>:public` unconditionally. My view: it would be a reasonable additional hardening for
`apply_timer` to check `is_public_tournament` before calling `realtime.send`, both to avoid
writing rows to `realtime.messages` that no one but staff can ever read (a small amount of
write amplification on every timer event for private/unlisted tournaments) and as defense in
depth in case a future migration ever changes or removes the `nysana_public_channel` policy.
That said, it is not required for correctness today: this task's RLS policy on
`realtime.messages` (`nysana_public_channel`, requiring `is_public_tournament`) is the actual
security boundary per §3.8/§3.9, and it holds regardless of what `apply_timer` publishes — test
14 above confirms a private tournament's public-channel timer message is unreadable to `anon`.
I left `apply_timer` alone since it is a committed Task 17 migration and the brief does not ask
for a change there; if the controller wants the optimization, it would be a small, low-risk
follow-up to `20260924001700_timer_draw.sql`'s successor (that migration itself must not be
edited).

## Self-review

- Diff matches the brief's migration text verbatim except the two `revoke` lines added above.
- Views: all nine created `with (security_invoker = true)` as required; none carry sensitive
  columns beyond what the brief lists (no `birth_date`, no full journal detail).
- Grants: only `anon` received new grants; no `INSERT`/`UPDATE` was granted to `anon` or
  `authenticated` on anything touched by this task, and `tournament_org` remains ungranted.
  `realtime.messages` already carried stock Supabase `INSERT`/`SELECT`/`UPDATE` grants for
  `anon`/`authenticated` before this task; this task adds only `SELECT` (redundant with the
  existing grant, kept for explicitness per the brief) and read policies — no write policy was
  added, so the pre-existing `INSERT` grant remains blocked by RLS with no matching policy
  (confirmed by test 17, `42501`).
- Checked that `realtime.topic()` and `is_staff` were already executable by `anon`/
  `authenticated` (the former via Supabase's stock realtime extension, the latter from Task
  7/20) before relying on them inside the new policies — no additional grant needed.
- Ran the full pgTAP suite and the Dart suite once green; both pass with a clean `db reset` in
  between. No previously-passing test file broke.

## Concerns

None. The only open question is the `apply_timer` hardening discussed above, which I'm
reporting as a view rather than acting on, per the dispatch's "follow the brief; report your
view" instruction.

---

## Fix round 1 (controller review)

Commit: `9f0837e` fix(db): review round 1 — entry_display(), topic-exact channel policies,
apply_timer visibility gate. Same two files edited in place
(`supabase/migrations/20260924002100_public_realtime.sql`,
`supabase/tests/public_realtime.test.sql`), per the coordinator's explicit instruction to edit
this task's own not-yet-merged migration rather than add a new one.

### Findings addressed

**#1/#2 (privacy): `anon` could read `entry_member.person_id` for every entrant and
`entry.name` for individual entries, with no consent gate.**

- Added `nysana_private.entry_display(p_entry uuid) returns jsonb` (`security definer`,
  `search_path = ''`, `stable`): team → `entry.name`; individual with consent `granted` and
  `results_publication` in scope → `{family_name, given_name, latin_name}`; otherwise
  (withdrawn/unknown/no member) → `{placeholder: true, bib}`. `revoke execute ... from public`,
  then `grant execute ... to anon, authenticated`. Internally it does
  `entry left join lateral (entry_member filtered to role = 'athlete', order by seq limit 1)
  left join person`, so it also tolerates an entry with reserve members without erroring on
  "more than one row returned by a subquery".
- `public_entry` now selects `nysana_private.entry_display(e.id) as display` and no longer
  joins `entry_member`/`person` at all; the view stays `security_invoker = true` (the function
  itself, not the view, does the privileged read).
- Removed the `anon` column grant on `entry_member` and on `person` entirely (there was nothing
  to explicitly `revoke` — I edited the not-yet-applied migration to simply not grant them,
  which has the identical end state and is cleaner than grant-then-revoke in the same file).
  Removed `entry_member` from the loop that creates the `public_read` row policy (so neither
  `anon` nor `authenticated` gets a new row-visibility policy on it from this task — staff still
  see it via the pre-existing `staff_read` policy from `rls.sql`). Removed the `person`-only
  `public_read` policy and the `nysana_private.person_publishable` function outright: grepped
  the whole `supabase/` tree first and confirmed `person_publishable` had no other caller before
  deleting it.
- `entry`'s `anon` column grant no longer includes `name` (team names are surfaced only through
  `entry_display()`, which reads `entry.name` as the function's owner, bypassing `anon`'s column
  grant).
- Added `alter table public.entry add constraint entry_individual_no_name check (kind = 'team'
  or name is null);`. Checked every `insert into public.entry` in `supabase/tests/` and
  `supabase/migrations/` (`stage_decisions.test.sql`, `_support/helpers.psql`,
  `timer_draw.test.sql`, `structure.test.sql` ×2) before adding it — none of them sets `name` on
  an individual entry, so nothing else needed a fixture change.

**#3 (important): the two realtime channel policies never compared the row's own `topic`
column to the session's `realtime.topic()` setting** — they only checked the *format* and
*visibility* of the session's current topic, so any row in `realtime.messages` (any
tournament's channel) was readable once the session had opened a valid topic for a tournament
it was allowed to see. Added `topic = realtime.topic() and ...` to both `nysana_public_channel`
and `nysana_staff_channel`.

**#4 (defense in depth): `apply_timer` published to `t:<tid>:public` unconditionally.**
`create or replace`d it (in this same migration, not touching the Task 17 migration file) with
the body otherwise byte-identical to `20260924001700_timer_draw.sql`'s version, wrapping only
the `realtime.send` call in `if nysana_private.is_public_tournament(e.tournament_id) then ...
end if;`. Kept `revoke execute on function nysana_private.apply_timer(public.event_log, jsonb)
from public;` immediately after, matching the convention.

### Test changes (plan 17 → 23)

Added to `supabase/tests/public_realtime.test.sql`:
- A team entry fixture (`kind = 'team'`, `name = '{"en": "Team X"}'`), inserted *before*
  `tests.force_start(tests.wid('s1'))` — `freeze_after_start` blocks any entry insert into a
  competition once one of its stages has started, so the fixture has to land first; its id is
  carried across statements via `tests.put`/`tests.val` (the GUC-backed helper already used
  elsewhere in this suite).
- `throws_ok` on `update public.entry set name = ... where id = e1` expecting `23514` — also had
  to run *before* `force_start`, for the same freeze reason (after `force_start`, any update to
  `entry` raises `frozen_after_stage_started` before the `CHECK` is even reached, which is a
  different SQLSTATE (`P0001`) and made the first version of this test fail with "caught:
  P0001... wanted: 23514"). Split the original single setup `do` block into a pre-freeze part
  (world creation, team entry, this check) and a post-freeze part (`force_start`, consent
  updates, standings) to fit both new assertions in their required window.
- `select display from public.public_entry where entry_id = <team>` as `anon`, expecting
  `entry.name` verbatim.
- `throws_ok('select person_id from public.entry_member limit 1', '42501', ...)` and
  `throws_ok('select name from public.entry limit 1', '42501', ...)` as `anon`.
- Replaced the old assertion `is(tests.count_as('select 1 from public.person'), 1::bigint, ...)`
  (which depended on the now-removed `person_publishable`/partial-row-visibility design) with
  `throws_ok('select 1 from public.person limit 1', '42501', ...)`, since `person` is now closed
  to `anon` at the table level, not filtered row-by-row. Kept the pre-existing `birth_date`
  throws_ok test alongside it (still true, and cheap to keep as defense-in-depth coverage of a
  particularly sensitive column).
- `is(tests.count_as(... where topic = 't:<world-b>:public'), 0::bigint, ...)` right after
  submitting a private-tournament (`world b`) `timer.started` event, run at the top level
  (`postgres`, bypassing RLS) so it proves the row was never *created*, not merely that it is
  hidden — this is the round's #4 fix.
- A manual `insert into realtime.messages (...)` as `postgres` for `t:<world-b>:staff`
  ("контрольная запись"), followed by, while logged in as `u_hj` (staff of world A) with the
  session's `realtime.topic` still set to `t:<world-a>:staff`,
  `is(tests.count_as(... where topic = 't:<world-b>:staff'), 0::bigint, ...)` — proves the
  `topic = realtime.topic()` fix (round's #3) actually stops A's staff session from reading B's
  row by filtering on the literal topic string in the `WHERE` clause, independent of RLS.

### TDD evidence

RED (first attempt at the new assertions, before splitting the setup `do` block around
`force_start`):
```
not ok 1 - individual entries cannot carry a name
# Failed test 1: "individual entries cannot carry a name"
#       caught: P0001: frozen_after_stage_started
#       wanted: 23514
```
This confirmed the ordering problem described above (team-entry insert and the name-check probe
both need to run before `force_start` freezes the competition); fixed by reordering, no
migration change was needed for this particular failure.

GREEN: `cd supabase/tests && PGPASSWORD=postgres psql -h 127.0.0.1 -p 54322 -U postgres -f
public_realtime.test.sql` → all 23 `ok`, including:
```
 ok 1 - individual entries cannot carry a name
 ok 2 - apply_timer does not publish to the public topic of a non-public tournament
 ...
 ok 10 - team entry shows its name
 ...
 ok 12 - anon has no access to person at all
 ok 13 - anon cannot read entry_member.person_id
 ok 14 - anon cannot read entry.name
 ...
 ok 22 - A's staff session topic does not leak B's staff channel row
 ok 23 - clients cannot publish to tournament channels
```

Full suite: `npx supabase db reset && npx supabase test db` → `Files=22, Tests=826, ... Result:
PASS` (up from 820 tests, +6 net in this file — matches the plan going from 17 to 23).

Dart: `cd server/db_it && dart test` → `All tests passed!`; `dart format
--output=none --set-exit-if-changed .` and `dart analyze --fatal-infos` both clean.

### Self-review (fix round)

- Grepped for `person_publishable` and for every `insert into public.entry` before removing the
  function and adding the `CHECK`, respectively — no other caller/fixture depended on either.
- Confirmed `entry_display()`'s `security definer` ownership (the migration-applying `postgres`
  role owns every object it creates) means it bypasses both RLS and column grants on
  `entry`/`entry_member`/`person` for its own internal query, which is exactly why `anon` no
  longer needs any grant on the latter two tables at all.
- Confirmed the `topic = realtime.topic()` addition doesn't regress the three pre-existing
  passing scenarios (own public channel, own staff channel, non-staff-on-staff-channel) by
  re-running the full suite green.
- Confirmed `apply_timer`'s new body is otherwise byte-identical to
  `20260924001700_timer_draw.sql`'s version (only the `realtime.send` call is now conditional) —
  diffed the two definitions by eye line by line.
- Re-ran `npx supabase db reset && npx supabase test db` (PASS, 22/22 files) and
  `server/db_it && dart test`/`dart format`/`dart analyze` (all clean) once more after the final
  edit, before committing.

### Concerns

None outstanding. All four review findings are fixed and covered by new, passing assertions.
