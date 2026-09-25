# Task 17 report — live_timer + Realtime, draw_lots

## Implemented
- `supabase/migrations/20260924001700_timer_draw.sql` (brief SQL verbatim, plus one line):
  - `nysana_private.apply_timer(event_log, jsonb)` replaces the Task 12 stub: merges state into `live_timer`
    (started → running/phase/duration_s/started_at; paused → paused/remaining_ms; stopped → stopped),
    `updated_at = effective_at`, then `realtime.send({kind:'timer', stage_id, state}, 'timer', 't:<tid>:public', true)`
    in the same transaction.
  - `public.draw_lots(uuid, text[]) returns jsonb` security definer: 42501 without `tie.resolve` on the stage area;
    group members from `proj_standing.tie_group` (<2 or >256 → 22023); 2 bytes/member from `gen_random_bytes`,
    order by 16-bit key then entry_id; `draw_entropy` = hex of all bytes; inserts `draw_ticket`, sets GUC
    `nysana.draw_ticket` = `token::text` transaction-local, calls `submit_one` (tie.resolved, method draw), deletes
    the ticket and resets the GUC to `''` (transaction-local) — so later events in the same transaction cannot
    reuse it (and the ticket row is gone anyway). Revoked from public, anon; granted to authenticated.
  - `cond_timer` left as the Task 12 stub (brief defines no timer conditions).
- `supabase/tests/timer_draw.test.sql` — brief test verbatim (11 tests).

## Deviations
- Added `revoke execute on function nysana_private.apply_timer(public.event_log, jsonb) from public;` after the
  `create or replace` (controller ruling; ACL is preserved by create or replace anyway, so harmless).

## TDD
- RED: `cd supabase/tests && PGPASSWORD=postgres psql -h 127.0.0.1 -p 54322 -U postgres -f timer_draw.test.sql`
  → `ok 1`, `not ok 2 - the trigger mirrors the timer into live_timer`, `not ok 3 - ... broadcast ...`,
  `not ok 4 - pause keeps the phase`, then `ERROR: function public.draw_lots(uuid, text[]) does not exist`.
  Expected: apply_timer was a stub and draw_lots did not exist.
- GREEN: same command after `npx supabase db reset` → ok 1..11.

## Verification
- `npx supabase db reset && npx supabase test db` → Files=17, Tests=649, Result: PASS (incl. conformance).
- `cd server/db_it && dart test` → All tests passed.
- Focused psql check: timer events get stage_event_no 1,2; `timer.stopped` yields status stopped (other keys kept
  by the merge, as specified); draw_lots-authored event has author_user_id = caller; GUC is `''` after draw_lots;
  a singleton group raises `unknown tie group` (22023).

## Self-review / concerns
- The `case e.type … end` in apply_timer did not trip the CLI splitter (db reset OK).
- `timer.stopped` keeps phase/duration_s/started_at/remaining_ms from the prior state (merge semantics per brief);
  clients should rely on `status`.
- draw_lots runs submit_one as the definer (postgres), so the event_log insert RLS policy is bypassed; author is still
  the caller via `current_uid()` and the ingest trigger's authorization (tie.resolve) still applies.

## Fix round 1 (review: approved + small fixes)
Changes (`20260924001700_timer_draw.sql`, `timer_draw.test.sql`; new commit):
1. draw_lots, after the 42501 permission check: `p_group_keys` null **or empty** → 22023 'group keys required';
   duplicate (or null) keys → 22023 'group keys must be distinct and not null' (count(distinct) vs cardinality).
   Empty array included because it would otherwise submit a tie.resolved with no groups.
2. Group with < 2 members → 22023 'unknown tie group %'; > 256 members → 22023 'tie group too large' (separate check).
3. Tests (plan 11 → 17): event author_user_id = caller (u_hj); null keys; duplicate keys; 257-member group
   (fixture: 257 extra entries inserted before force_start, since entries freeze after stage start);
   stage of world 'b' → 42501 'not_authorized'; random non-existent stage id → identical 42501 'not_authorized'.
Order of checks: the permission check stays first, so unauthorized callers learn nothing about arguments/groups.

Commands / output:
- `cd supabase/tests && psql ... -f timer_draw.test.sql` → ok 1..17.
- `npx supabase db reset && npx supabase test db` → Files=17, Tests=655, Result: PASS.
- `cd server/db_it && dart test` → All tests passed.
