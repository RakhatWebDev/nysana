# Task 17b report — Owner decision: no redraw without authority

## Fix report (review round 1)

**Finding:** the redraw guard checked only `e.authority_ref is null`, which the
coordinator judged too weak — the brief should have required the same authority
validation `cond_stage_decisions` already applies to `seed.swapped`/`bracket.override`:
`nysana_private.authority_ok(e)`.

**Fix:** in `supabase/migrations/20260924001850_redraw_guard.sql`, the redraw predicate's
gate changed from `e.authority_ref is null` to `not nysana_private.authority_ok(e)`.
Confirmed the current (latest) definition of `authority_ok` is the one in
`20260924001600_ingest_rules_quarantine.sql` (a later `create or replace` than
`20260924001200_ingest_scores.sql`'s original, and nothing redefines it after task 16):
it requires `authority_ref` to be non-null **and** resolve to an `admitted` event of the
same tournament whose type is one of `protest.decision_signed` (with a `decided`
`protest_case`), `protest.legacy_decided`, `quarantine.resolved`, `appeal.decided`, or
`certification.revoked`. A missing or unresolvable `authority_ref` now falls straight
into the same `return ('redraw_requires_authority', null)::nysana_private.verdict` —
still a reject, never a quarantine, as required. Nothing else in the migration changed
(body of `draw_lots`/`events_since` untouched; only the one predicate and its comments).

**Test fix:** `supabase/tests/redraw_guard.test.sql` — replanned `10` → `12`. The old
single "redraw with an authority_ref → accepted" assertion (using `gen_random_uuid()`,
which the old check accepted but the fixed check must reject) was split into two:
- a redraw with `authority_ref = gen_random_uuid()` (resolves to nothing) →
  `rejected` / `redraw_requires_authority` (moved the authority-event creation —
  `tests.raw_event('quarantine.resolved', ...)`, done once, before the `authenticated`
  role switch, since it needs table-owner privileges — earlier in the file so it's
  available here);
- a redraw with `authority_ref` = that real, `authority_ok`-satisfying `quarantine.resolved`
  event → `accepted`.

  The same authority event is also reused (unchanged) as the `authority_ref` for the G2
  `score.voided` step, since `authority_ok` only cares that the referenced event is
  admitted, of the right type, and in the same tournament — nothing stops one authority
  event from backing two different actions in the test.

**RED** (reverted the migration's predicate to the old `e.authority_ref is null` form,
kept the new test): 
```
ok 1 - first draw of group G is accepted
ok 2 - a second draw of the same group via draw_lots is rejected
ok 3 - the rejection reason is redraw_requires_authority
not ok 4 - a redraw with an authority_ref that authority_ok rejects is still rejected
not ok 5 - the reason is still redraw_requires_authority
ok 6 - a redraw of G carrying an authority_ok-satisfying authority_ref is accepted
... (7-12 ok)
```
Exactly the two new assertions fail against the old, too-weak check — as expected.

**GREEN** (restored the fixed migration):
```
npx supabase db reset   # applied cleanly
cd supabase/tests && PGPASSWORD=postgres psql -h 127.0.0.1 -p 54322 -U postgres -f redraw_guard.test.sql
```
```
ok 1 - first draw of group G is accepted
ok 2 - a second draw of the same group via draw_lots is rejected
ok 3 - the rejection reason is redraw_requires_authority
ok 4 - a redraw with an authority_ref that authority_ok rejects is still rejected
ok 5 - the reason is still redraw_requires_authority
ok 6 - a redraw of G carrying an authority_ok-satisfying authority_ref is accepted
ok 7 - a protocol-method tie.resolved of an already drawn G is unaffected
ok 8 - first draw of group G2 is accepted
ok 9 - a stage-level score.voided of the G2 draw, with authority, is accepted
ok 10 - after the annulment, a new draw of G2 is accepted like a first one
ok 11 - draw_lots never leaves a ticket behind, accepted or rejected
ok 12 - an out-of-range p_after_tx also raises 22023
```

**Full re-verification:**
```
npx supabase db reset && npx supabase test db
```
```
...
/home/user/nysana/supabase/tests/redraw_guard.test.sql ........... ok
...
Files=19, Tests=710,  5 wallclock secs
Result: PASS
```
(710 = the prior 708 plus the 2 net-new assertions from the split test.)

```
export PATH=/opt/dart-sdk/bin:$PATH
cd server/db_it && dart test
```
```
00:00 +1: All tests passed!
```

**Commit:** `a5fd352 fix(db): redraw guard — validate authority_ref with authority_ok, not just non-null`

This also resolves the earlier report's second Concern (authority_ref accepted at face
value) — the redraw guard is now exactly as strict as `seed.swapped`/`bracket.override`.
The first Concern (an authorized redraw not retiring the earlier in-force draw) is
unrelated to this fix and remains open per the original report below.

## Implemented

1. `supabase/migrations/20260924001850_redraw_guard.sql`:
   - `create or replace function nysana_private.cond_stage_decisions(...)` — the latest
     definition (from `20260924001400_ingest_stage_decisions.sql`; confirmed no later
     migration redefines it) copied byte-identical, with one new check added before the
     final `return (null, null)`:
     - For `e.type = 'tie.resolved'` with `e.authority_ref is null`: if any group in
       `e.payload -> 'groups'` has `method = 'draw'` and its `group_key` matches a group
       with `method = 'draw'` in some other `tie.resolved` event `l` on the same stage
       where `nysana_private.in_force(l)` is true, the event is rejected with
       `redraw_requires_authority`. `nysana_private.in_force` (task 16) already encodes
       "admitted and not annulled by an admitted `score.voided`" — since `tie.resolved`
       is in `nysana_private.stage_class_types()`, any `score.voided` targeting it always
       resolves at `level = 'stage'` (`ingest_resolve`), so `in_force` here is exactly
       "not annulled by an admitted stage-level `score.voided`".
     - `revoke execute ... from public` kept as before.
   - `public.draw_lots`: the old 2-argument function is dropped and replaced by
     `draw_lots(p_stage uuid, p_group_keys text[], p_authority_ref uuid default null)`
     (body otherwise byte-identical), threading `'authority_ref', p_authority_ref` into
     the envelope passed to `nysana_private.submit_one`. Verified (in the local DB) that
     `create or replace` with an added trailing default parameter does **not** replace a
     function of the old arity — it creates a second, ambiguous overload (`function ...
     is not unique` on a 2-arg call). So the migration explicitly `drop`s the 2-arg
     function first, leaving exactly one `draw_lots`, and 2-argument calls keep working
     via the default. Revoke/grant updated to the new 3-arg signature.
   - `public.events_since`: `create or replace`, body byte-identical except the cursor
     cast's exception handler now catches `numeric_value_out_of_range` in addition to
     `invalid_text_representation` (folded Task 18 review minor). Verified locally that
     `'99999999999999999999999'::xid8` raises SQLSTATE `22003`
     (`numeric_value_out_of_range`), which the old handler did not catch.
   - No change was needed in `public.draw_lots`'s own logic to make a rejected redraw
     return `{status: rejected, reason: redraw_requires_authority}` without raising:
     `draw_lots` already returns whatever `nysana_private.submit_one` returns, and a
     condition-step rejection is always a normal jsonb result (`ingest_reject`), never a
     raised exception. Verified by test.

2. `supabase/tests/redraw_guard.test.sql` (pgTAP, plan 10).

## TDD evidence

**RED** — with the migration moved aside, ran the new test file directly:
```
cd supabase/tests && PGPASSWORD=postgres psql -h 127.0.0.1 -p 54322 -U postgres -f redraw_guard.test.sql
```
Output (relevant lines):
```
ok 1 - first draw of group G is accepted
not ok 2 - a second draw of the same group via draw_lots is rejected
# Failed test 2: "a second draw of the same group via draw_lots is rejected"
#         have: accepted
#         want: rejected
not ok 3 - the rejection reason is redraw_requires_authority
# Failed test 3: "the rejection reason is redraw_requires_authority"
#         have: NULL
#         want: redraw_requires_authority
psql:redraw_guard.test.sql:38: ERROR:  function public.draw_lots(uuid, text[], uuid) does not exist
```
This is the expected failure: without the guard, a redraw is silently accepted (test 2/3
fail exactly on the new behavior), and the rest of the file errors out because the
3-argument `draw_lots` overload doesn't exist yet — both expected, both fixed by the
migration.

**GREEN** — restored the migration, `npx supabase db reset` (applied cleanly, including
the `when invalid_text_representation or numeric_value_out_of_range then` exception
clause — no CLI-splitter trouble), then:
```
cd supabase/tests && PGPASSWORD=postgres psql -h 127.0.0.1 -p 54322 -U postgres -f redraw_guard.test.sql
```
```
ok 1 - first draw of group G is accepted
ok 2 - a second draw of the same group via draw_lots is rejected
ok 3 - the rejection reason is redraw_requires_authority
ok 4 - a redraw of G carrying a non-null authority_ref is accepted
ok 5 - a protocol-method tie.resolved of an already drawn G is unaffected
ok 6 - first draw of group G2 is accepted
ok 7 - a stage-level score.voided of the G2 draw, with authority, is accepted
ok 8 - after the annulment, a new draw of G2 is accepted like a first one
ok 9 - draw_lots never leaves a ticket behind, accepted or rejected
ok 10 - an out-of-range p_after_tx also raises 22023
```

## Test scenario notes

- G1 = `tb:0,1` (e1, e2): first draw accepted; unauthorized second draw rejected with
  `redraw_requires_authority`; redraw with a (non-validated, per the owner decision's
  literal wording — "carries a non-null authority_ref") random `authority_ref` accepted;
  a `method: protocol` group for the same, already-drawn `group_key` accepted regardless
  (non-draw methods unaffected).
- G2 = `tb:2,3` (e3, e4): first draw accepted; a real, authorized stage-level
  `score.voided` of that draw (authority chain via a directly-inserted admitted
  `quarantine.resolved` event, matching `nysana_private.authority_ok`'s type list) is
  accepted; a subsequent unauthorized draw of the same group is then accepted again, like
  a first draw, because the earlier draw is annulled.
- Chose two disjoint groups (rather than reusing G1 for every step) because `authority_ref`
  alone doesn't retroactively un-force the earlier draw — after the authorized redraw of
  G1, G1 now has *two* in-force draws, so a same-group void/redraw-without-authority
  narrative needed a clean group; G2 keeps that scenario unambiguous.
- Used `draw_lots`'s own jsonb result (`->> 'event_id'`) to get the target event id for
  the `score.voided`, and `tests.raw_event(...)` (bypassing the ingest trigger, as
  `postgres`, not `authenticated` — per the "tests must not read tables as authenticated"
  rule) to fabricate a minimal admitted `quarantine.resolved` authority event, rather than
  running the full quarantine-resolution flow.
- `events_since('...', '99999999999999999999999')` → `throws_ok(..., '22023', ...)`.

## Full verification

```
npx supabase db reset && npx supabase test db
```
```
...
/home/user/nysana/supabase/tests/redraw_guard.test.sql ........... ok
...
Files=19, Tests=708,  5 wallclock secs
Result: PASS
```
All 19 test files (18 previously existing + the new one) pass, 708 assertions.

```
export PATH=/opt/dart-sdk/bin:$PATH
cd server/db_it && dart test
```
```
00:00 +1: All tests passed!
```
(the migration-label test — confirms the new migration's first line is the
`-- nysana:migration expand` label).

No Dart source was added or changed, so `dart format`/`dart analyze` were not applicable
beyond this.

## Files changed

- `supabase/migrations/20260924001850_redraw_guard.sql` (new)
- `supabase/tests/redraw_guard.test.sql` (new)

## Deviations from the brief

- The brief's "check no later migration redefined it" pointed at
  `nysana_private.cond_stage_decisions`; confirmed via grep that
  `20260924001400_ingest_stage_decisions.sql` is indeed the only (and thus latest)
  definition.
- `draw_lots`: the brief says "add optional `p_authority_ref uuid default null` to
  draw_lots ... keeping the old signature callable." Implemented as *drop the 2-arg
  function, create one 3-arg function with a default* rather than literally keeping two
  separate function objects, because `create or replace` cannot turn a 2-arg function
  into a 3-arg one in place, and leaving both would make 2-argument calls ambiguous
  (verified: `function ... is not unique`). The net effect matches the brief's intent —
  existing 2-argument call sites are unaffected — with only one function object in the
  catalog (cleaner than a genuinely duplicated-body overload). Noted here since it's a
  small implementation-detail deviation from the literal phrasing, not from the required
  behavior.
- No other mechanical deviations; SQL/logic otherwise as specified.

## Self-review

- Diff is minimal: one migration (3 `create or replace`/`drop+create`, each with its
  `revoke`/`grant` kept), one test file.
- Checked the redraw predicate only inspects `method = 'draw'` groups, both in the
  incoming event and in the historical `tie.resolved` being matched against — non-draw
  methods (including a *historical* draw's group_key being reused later by a
  `protocol`/`shootoff`/`other` method) are unaffected, matching "non-draw methods are
  unaffected."
- Confirmed `in_force` was already defined (task 16) and available to this migration;
  no new helper needed.
- Confirmed the redraw check runs inside `cond_stage_decisions`, which executes after
  `ingest_lock` has taken the stage's exclusive lock (`stage_exclusive` for `tie.resolved`)
  — i.e. "under the stage lock," as required.
- Confirmed `ingest_structure`'s existing `draw_outside_draw_lots` check (requiring the
  `draw_ticket` GUC) still runs *before* conditions, so by the time our check runs, any
  `method: draw` group already came through `draw_lots` legitimately — the new guard is a
  business rule on top of that, not a replacement for it.
- All previously-passing pgTAP files still pass (18/18 unaffected + 1 new), full-suite
  count 708 assertions, `Result: PASS`.
- Considered whether the redraw guard should validate `authority_ref` resolves to a real
  admitted decision (as `authority_ok`/`final_instance_ok` do for other authority gates in
  this file), but the brief's owner-decision text says only "carries a non-null
  authority_ref," and the accompanying test spec confirms this ("test via a direct call
  of the condition function or via draw_lots if it accepts an authority_ref parameter" —
  no mention of validating the reference). Implemented literally; flagged here for the
  reviewer in case the intended semantics were meant to be stricter.

## Concerns

- The one behavioral point worth a second look in review: an authorized redraw does not
  retroactively stop being "in force" — after an authority-carrying redraw, the *original*
  draw is still in force too (nothing voids it automatically), so a tournament could end up
  with two or more simultaneously in-force draws of the same group if authority is used
  repeatedly without ever voiding the earlier one. This matches a literal reading of the
  owner decision (it only gates *creating* a new draw, it doesn't retire the old one), but
  it does mean downstream projections/consumers must pick "the" draw for a group by some
  tie-break (e.g., latest by `stage_event_no`) rather than assuming uniqueness. Flagging
  since it wasn't explicitly addressed in the brief and isn't this task's scope to fix.
- `authority_ref` on the redraw is accepted at face value (see Self-review above) — a
  client could pass any non-null uuid, even one that doesn't resolve to a real event, and
  bypass the guard. This is what the brief specifies, but it's worth the controller
  confirming that's intentional (vs. the stricter `authority_ok` pattern used elsewhere in
  this same function for `seed.swapped`/`bracket.override`).
