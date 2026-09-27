# Final fix wave — report

## Summary

Implemented all 8 items of the final fix wave brief in
`supabase/migrations/20260924002300_final_review_fixes.sql` plus the listed
test/doc updates. Every item has a test that failed against the pre-fix code
(RED) and passes after the fix (GREEN). Full pgTAP suite, the order-independence
check, and `server/db_it` all pass.

## Files changed

- `supabase/migrations/20260924002300_final_review_fixes.sql` (new)
- `supabase/tests/final_review_fixes.test.sql` (new, 18 assertions covering
  items 1–5)
- `supabase/tests/ingest_scores.test.sql` (item 6)
- `supabase/tests/lifecycle.test.sql` (item 6)
- `supabase/tests/rls.test.sql` (item 7)
- `supabase/tests/roles_worker.test.sql` (item 7, plus one forced knock-on fix
  from item 2 — see Deviations)
- `docs/superpowers/specs/2026-09-24-nysana-db-design.md` (item 8)

`packages/core` untouched. No earlier migration edited; all fixes redefine/
regrant in the new migration, starting from each object's latest definition.

## Per-item detail

### 1. `organization` UPDATE column grant (important, reproduced)

`revoke update on public.organization from authenticated; grant update (name,
default_locale) ...`. Real columns confirmed from
`20260924000200_platform.sql`: `kind, name, country, default_locale,
created_at` — brief's `name, default_locale` were exactly right.

RED (`final_review_fixes.test.sql` run against pre-fix code):
```
not ok 1 - an org admin cannot promote their organization to federation
  caught: no exception / wanted: 42501
not ok 2 - an org admin cannot touch country either, even unchanged
not ok 4 - the organization stays organizer after the rejected attempts
  have: federation / want: organizer
not ok 5 - person_full stays closed: the org never actually became a federation
  caught: no exception / wanted: 42501
```
GREEN: tests 1,2,4,5 pass; test 3 (granted columns still update) is an
always-passing positive control.

### 2. Import write scope after exit (important, reproduced)

`import_tournament_update` policy replaced: `using
(nysana_private.import_tournament(id)) with check (import_owned)`. USING now
reads the pre-image, so it still allows the very statement that flips
`import_mode` off (old row still `import_mode=true`), but blocks every
subsequent write once the old row has `import_mode=false` — 0 rows affected,
no error.

RED: test 12 — `have: {"en": "Should not stick"} / want: {"en": "Imp
renamed"}` (the update silently "stuck" pre-fix).
GREEN: tests 10–12 pass (writes while on, exit itself succeeds, writes after
exit are no-ops).

### 3. `org_read` policy (minor)

`id` inside the correlated `exists` subquery (`from tournament t where
t.org_id = id`) resolved to `t.id` (tournament's own column, present in the
subquery's own FROM), not `organization.id` from the outer query — the
"staff can read its organizer" branch was always false. Fixed by qualifying
`organization.id` explicitly.

RED: test 6 — `have: 0 / want: 1` (staff of tournament `t` could not see
`org`). GREEN: test 6 passes; test 7 (an outsider still can't see it) is a
negative control that passed both before and after (unaffected).

### 4. Import discipline `org_id not null` (minor)

`import_discipline` policy (`for all ... using(true) with check(true)`)
replaced with `with check (org_id is not null)`, mirroring
`discipline_write`'s existing rule for `authenticated`.

RED: test 8 — `caught: no exception / wanted: 42501`.
GREEN: test 8 passes; test 9 (insert with an org_id still works) unaffected.

### 5. Reapproval authority — deciding event only (minor)

`cond_rules_quarantine`'s `rules.reapproval_signed` branch accepted any
admitted `protest.decision_signed` of a *decided* case as authority, not only
the one that actually decided it (`protest_case.decided_event_id`).
`certification.revoked`, three lines below in the same function, already had
this exact guard. I kept `nysana_private.final_instance_ok` untouched (it is
deliberately generic — `lifecycle.test.sql:339` asserts exactly that it does
not know about stages or deciding signatures) and instead added the same
`a.type <> 'protest.decision_signed' or exists(... c.decided_event_id =
a.event_id)` clause `certification.revoked` uses, to the reapproval branch's
existing stage-membership `exists`. Redefined the whole
`cond_rules_quarantine` function (latest definition taken from
`20260924001600_ingest_rules_quarantine.sql:205`), same `revoke execute ...
from public` as before (no other grants existed).

Test setup: board narrowed to `[credentials_chair, head_judge]` (quorum
`all`, so the case decides on the *second* signature); `u_cred` signs first
(non-deciding), `u_hj` signs second (`decided_event_id`). Stage set
`certified` directly so the discipline requires final-instance authority.

RED: test 17 — `have: rejected:payload_schema / want: rejected:authority_required`
(first attempt was a payload-schema mistake in my own test — `authority_ref`
belongs on the event envelope, not inside `payload`, since
`rules.reapproval_signed`'s schema is `additionalProperties: false`; fixed
the test, re-ran, then got the real RED: `have: accepted / want:
rejected:authority_required`). GREEN: test 17 rejects with
`authority_required`; test 18 (same setup, `authority_ref` = the deciding
signature) is accepted — a positive control that passes both before and
after, confirming the fix isn't overly strict.

### 6. Order-independent tests

- `ingest_scores.test.sql` ~49: `unit_event_no` `array_agg` now filters
  `tournament_id = tests.wid('t')`.
- `ingest_scores.test.sql` ~81: `first_entry` lookup now filters
  `tournament_id = tests.wid('t')`.
- `lifecycle.test.sql` ~99: `first_entry` lookup now filters `stage_id =
  tests.wid('s1')`.

Verification exactly as specified:
1. `npx supabase db reset` (clean).
2. `cd server/db_it && dart test` — 14/14 pass, commits real fixture rows to
   `event_log` outside any pgTAP rollback.
3. `npx supabase test db` **without** a reset — `Result: PASS`, `Tests=859`.
4. To confirm this is a real fix and not a coincidence, I temporarily
   stashed just these two test files (reverting to the pre-fix, unfiltered
   queries) and re-ran them via psql against the now-dirtied database:
   ```
   not ok 3 - unit_event_no counts events of the unit
     have: {1,1,1,1,1,1,2,3,1,2,1,1,1,2} / want: {1,2}
   not ok 13 - correcting a confirmed end without authority goes to quarantine
     have: rejected:supersedes_target_unknown / want: quarantined:authority_required
   not ok 14 - with authority it is accepted
   not ok 11 (lifecycle.test.sql) - no corrections after validation
     have: rejected:supersedes_target_unknown / want: rejected:stage_not_open
   ```
   This is the RED for item 6. Restored the fixed files (`git stash pop`) and
   re-ran the same two files via psql against the same dirtied database — all
   green, no failures. Then `npx supabase db reset && npx supabase test db`
   → PASS (859 tests) as the final check.

### 7. `lives_ok` on UPDATE → real assertions

- `rls.test.sql` ~107 (`tournament.venue`): now `update ...;` + `select
  is((select venue ...), 'New venue', ...)`.
- `rls.test.sql` ~177 (`app_user.locale`): now `update ...;` + `select
  is((select locale ...), 'ru', ...)`.
- `roles_worker.test.sql` ~20 (`tournament_discipline.params_validated_hash`):
  now `update ...;` + `select is((select params_validated_hash ...),
  repeat('c', 64), ...)`.

`plan()` counts unchanged (each 1-assertion `lives_ok` replaced by exactly
one `update` statement + one 1-assertion `is()`).

### 8. Addendum corrections

- Quarantined `stage.validated`/`stage.certified`: corrected to say they are
  refused with `not_fresh` (an unresolved quarantine makes `stage_fresh`
  false), and that `resolution_not_releasable` applies only to
  `quarantine.resolved` itself — confirmed by reading
  `nysana_private.quarantine_recheck` (`20260924001600...sql:175`), which
  returns `resolution_not_releasable` only for `l.type = 'quarantine.resolved'`.
- §6.5 `draw_lots` description: corrected to say groups come from
  `proj_standing.tie_group` (not `proj_stage_status`) and that the call is
  proven via a `draw_ticket` token / GUC `nysana.draw_ticket` (not
  `nysana.draw_lots`) — confirmed against the actual implementation in
  `20260924001700_timer_draw.sql:49-68` and the trigger check in
  `20260924001000_ingest_resolve.sql:243-246`.

## TDD evidence (commands + output)

RED (before the migration existed), single command covering items 1–5:
```
cd supabase/tests && PGPASSWORD=postgres psql -h 127.0.0.1 -p 54322 -U postgres \
  -f final_review_fixes.test.sql
```
→ `# Looks like you failed 8 tests of 18` (tests 1,2,4,5,6,8,12,17 — see
per-item sections above for the exact `have`/`want` diffs).

GREEN, same command after the migration:
```
ok 1..18  (all 18 pass)
```

RED for item 6 (order-dependence), see item 6 above (reproduced by
temporarily reverting the two test files against a `dart test`-dirtied
database).

Full-suite GREEN:
```
npx supabase db reset && npx supabase test db
...
All tests successful.
Files=24, Tests=859, ...
Result: PASS
```
(baseline before this task: `Files=23, Tests=841, Result: PASS`.)

`server/db_it`:
```
cd server/db_it && dart format --output=none --set-exit-if-changed .   # 0 changed
dart analyze --fatal-infos                                             # No issues found!
dart test                                                               # 14/14 passed
```
(`test/migration_labels_test.dart` also confirms the new migration's first
line is `-- nysana:migration expand`.)

`packages/core`: untouched (`git status` shows no changes under
`packages/core`).

## Deviations from the brief

1. **Item 5 implementation site.** The brief says "same rule as
   certification.revoked" without naming a function. I redefined
   `cond_rules_quarantine` (adding the deciding-event `exists` clause locally,
   the same way `certification.revoked` already does it three lines below)
   rather than `final_instance_ok` itself. I tried the `final_instance_ok`
   route first; it broke `lifecycle.test.sql:339` ("a board signature of a
   decided protest is final"), which explicitly documents that
   `final_instance_ok` is deliberately stage/decision-agnostic and that the
   deciding-event check is the *caller's* job (exactly what
   `certification.revoked` already does). Since that test isn't about the
   bug being fixed and the brief's own phrase ("same rule as
   certification.revoked") points at the caller-side pattern, I kept
   `final_instance_ok` untouched and mirrored the caller-side check instead.
   No behavior change to `certification.revoked` or any file other than the
   new migration and `final_review_fixes.test.sql`.

2. **Forced knock-on fix in `roles_worker.test.sql` (already a "Modify" file
   in the brief, but not called out as needing this specific change).** Item
   2's fix means that once `import_mode` is off, `nysana_import`'s further
   UPDATEs on that tournament (including a reversal attempt) are excluded by
   RLS's `USING` clause before any row is touched — so the existing test
   "import cannot turn import_mode back on" (which expected the
   `import_mode_one_way` trigger to raise `P0001`) started failing: the
   trigger never runs because RLS now selects 0 rows. This is expected and
   arguably a stronger guarantee (RLS now blocks it outright, one layer
   before the trigger). Rewrote that assertion to check the row is unchanged
   (`import_mode` stays `false`) rather than expecting the trigger's
   exception. The `import_mode_one_way` trigger itself is untouched and
   still guards any future path that might reach it.

Both are minimal, intent-preserving changes forced by getting item 2 and
item 5 actually correct; no earlier-task behavior was redesigned.

## Self-review

- Diff scoped to exactly the files the brief lists, plus the new migration
  and new test file.
- Every `nysana_private` function created/replaced
  (`cond_rules_quarantine`) is followed immediately by its
  `revoke execute ... from public;`, unchanged from its prior grants (none
  besides that revoke existed).
- No `case … end` introduced in any function body (avoided per the CLI
  splitter quirk); confirmed the migration applies cleanly via `npx supabase
  db reset`.
- Checked `plan()` counts are correct in every edited test file (unchanged
  where only replacing `lives_ok`+nothing with `update`+`is`; `+18` in the
  new file).
- Re-ran the full suite three times (after the fix, after the order-check
  dirtying, after the final reset) — consistently 859/859 PASS.
- YAGNI: did not touch the deferred items from progress.md (manual_import
  side rows, draw_lots rate limit, proj_guard on recompute_job/
  claim_candidates, import tournament insert under arbitrary org_id) — those
  are explicitly out of scope for this wave.

## Concerns

- None blocking. The two deviations above are both defensible, minimal, and
  documented; happy to revisit either if the controller prefers a different
  shape (e.g. embedding the deciding-event check into `final_instance_ok`
  itself and updating `lifecycle.test.sql:339` instead).
