# Task 23 report: Конкурентность и сверка каталога на живой БД (server/db_it)

## Implemented

Created the `server/db_it` Dart integration-test files that run against the live local
Supabase Postgres (data-committing, unlike pgTAP's rollback-per-test):

- `server/db_it/dart_test.yaml` — `concurrency: 1`, `timeout: 2x` (files run sequentially;
  each recreates the `tests` schema).
- `server/db_it/test/support/db.dart` — `open()`, `installHelpers`/`dropHelpers`,
  `World`/`newWorld`, `actAs`, `submit`, `ev`, `uuid`, `endScore`/`endSubject` helpers.
- `server/db_it/test/concurrency_test.dart` — 10 tests: the 5 base concurrency tests from
  the brief, the two lock-ordering/quarantine-vs-certification carry-over tests already
  written into the brief, plus one **new** carry-over test for two concurrent
  `timer.started` events (see Deviations).
- `server/db_it/test/catalog_parity_test.dart` — 3 tests comparing
  `event_payload_schema`/`event_type_rule`/`permission` in the DB against the core's
  `exportPayloadSchemas()`, `eventTypeRules`, `Permission`.

`server/db_it/pubspec.yaml`, `analysis_options.yaml` and `test/migration_labels_test.dart`
already existed (committed by an earlier task) and were left untouched.

## Pre-implementation research (why no other adaptation was needed)

Per the dispatch, I checked each "predates review fixes" item against the current
migrations before writing anything:

- **`submit_events` return shape**: `public.submit_events` (last defined in
  `20260924000800_ingest_pipeline.sql`, never redefined since) still returns a `jsonb`
  **array** built by looping `nysana_private.submit_one`. The brief's `submit()` helper
  (`jsonDecode(...) as List`, take `.first`) already matches this exactly — no change
  needed.
- **Retry reason codes**: `nysana_private.submit_one` (last redefined in
  `20260924001600_ingest_rules_quarantine.sql`) still answers `retry:lock_timeout`,
  `retry:deadlock`, `retry:concurrent_duplicate` (now also covering
  `quarantine_outcome_pkey`) exactly as the brief's tests expect.
- **`stage.validated` requires `stage.scoring_closed` first**: confirmed in
  `nysana_private.cond_lifecycle` (`20260924001600_ingest_rules_quarantine.sql:689-695`):
  `stage.validated` rejects `scoring_not_closed` when `s.scoring_closed_at is null`. The
  brief's `freshStage()` fixture never submitted `stage.scoring_closed`, so
  `stage.validated` in the two "validation vs correction" tests would have been rejected
  before ever reaching the fixture's intended scenario. **Adapted** (see below).
- **Freshness excludes only own-transaction lifecycle events**: confirmed in
  `nysana_private.stage_fresh` — the exclusion is `l.type in ('stage.scoring_closed',
  'stage.validated', 'stage.certified')` guarded by `l.tx_id = pg_current_xact_id()`. No
  test change needed beyond the scoring_closed step above.
- **Protest window must be closed before validation**: confirmed in the same
  `cond_lifecycle`, lines 703-709 — `protest_window_open` when a side's
  `protest_deadline` is in the future, or null while `stage.protest_window` is
  configured. The brief's `freshStage()` already overrides `protest_deadline` to the past
  for all of stage `s1`'s sides — kept as-is, just re-ordered after the new
  `stage.scoring_closed` step (that step recomputes real deadlines first, which the
  override then supersedes).
- **`certification.revoked` needs a decision on the same stage**: confirmed in
  `cond_lifecycle` line 744 (`a.stage_id = e.stage_id`); not exercised directly by any
  test in this task's brief (no `certification.revoked` test here), so no test change.
- **Round-unit authorization / `side_entry_mismatch`**: confirmed in
  `nysana_private.side_entry`/`match_side_entry`
  (`20260924001100_ingest_authorize.sql`) and the mismatch check in
  `20260924001200_ingest_scores.sql:271`. The "two judges on two sides of one round" test
  uses two distinct sides (1 and 2) with two distinct entries and no pre-existing side
  rows, so no mismatch is triggered — ran unmodified and passed.
- **`helpers.psql` world fixture**: `tests.world()` already provides every key the brief's
  tests reference (`t`, `s1`, `s2`, `e1..e4`, `td`, `u_j1`, `u_j2`, `u_hj`, `u_td`,
  `u_time`, etc.) and `tests.device`/`tests.lease`/`tests.match_id`/`tests.force_start`
  all exist with the signatures the brief assumes. No fixture changes needed.

## Deviations from the brief (mechanical, listed per instructions)

1. **`freshStage()` now submits `stage.scoring_closed` before overriding protest
   deadlines and inserting the `proj_stage_status` cursor.** Without it,
   `stage.validated` in both "validation first"/"correction first" tests would be
   rejected `scoring_not_closed` before exercising the validation/correction race the
   tests are meant to check. Added:
   ```dart
   await actAs(a, w.id('u_hj'));
   expect(
     (await submit(a, ev(w, 'stage.scoring_closed', 's1', {})))['status'],
     'accepted',
   );
   ```
   right after `score.submitted` and before the `protest_deadline` override (which still
   runs afterward, so the manual "closed window" override wins over the real deadline
   `stage.scoring_closed` computes). `u_hj` has `stage.validate` permission (needed for
   `stage.scoring_closed`); connection `a` is later re-`actAs`'d by each test body, so
   this doesn't change who acts in the tests themselves.
2. **Added the carry-over concurrency test for `timer.started`** (controller ruling,
   item "a" in the dispatch): "two concurrent `timer.started` events on the same stage
   (two connections, first holds its transaction open) both succeed without deadlock and
   get consecutive `stage_event_no`." `timer.started` has `lock_class = 'timer'`, which
   takes `select ... from stage ... for update` before any counter update — this row lock
   is what serializes the two connections. Verified against
   `nysana_private.ingest_lock`/`ingest_counters`
   (`20260924001200_ingest_scores.sql`) and `nysana_private.apply_timer`
   (`20260924001700_timer_draw.sql`, re-defined in `20260924002100_public_realtime.sql`).
   Test asserts both accepted and `stage_event_no` array `{1,2}` in submission order.
3. **`dart format`'s tall style reflowed** `catalog_parity_test.dart` and
   `concurrency_test.dart` (e.g. collapsing short `for` comprehensions, wrapping long
   argument lists) — expected per the cloud-environment notes; ran `dart format .` and
   confirmed `dart format --output=none --set-exit-if-changed .` is clean afterward.

No other content deviates from the brief: `db.dart`, the 9 tests carried over verbatim
from the brief's Step 2, and all 3 tests in `catalog_parity_test.dart` are exactly as
given (confirmed column names/types against `20260924000400_journal.sql` and
`20260924000200_platform.sql`, and confirmed `exportPayloadSchemas`, `eventTypeRules`,
`Permission`, `canonicalJson` are all exported from `package:nysana_core/nysana_core.dart`).

### Investigated and ruled a non-issue: `nysana_private.cond_timer`

While tracing the `timer.started` code path for the new test, `cond_timer` appeared to be
called (`ingest_conditions`, `20260924001200_ingest_scores.sql:288-289`) but never defined
by any `create function`/`create or replace function nysana_private.cond_timer` in any
migration — a `grep` for the literal name found only the call site. This turned out to be
a false alarm: `20260924001200_ingest_scores.sql:25-39` generates no-op stub bodies for
`cond_timer`/`apply_timer` (and 4 other groups) via a `do $$ ... execute format(...) $$`
loop over `array['protests', 'stage_decisions', 'lifecycle', 'rules_quarantine',
'timer']`. Every group except `timer` is later `create or replace`d with real logic;
`cond_timer` is intentionally left as the permanent no-op (`begin return (null,
null)::nysana_private.verdict; end`) — there is no extra business condition for
`timer.*` beyond permission/lock, by design. Confirmed via `psql \sf
nysana_private.cond_timer` against the reset database. No code change; noted here only
because it cost investigation time and might trip up a future reader doing the same
`grep`.

## TDD evidence

This task is itself a test-writing task (no application code changes), so "RED" means
running the tests against the unmodified-brief version first, showing the failure the
adaptation fixes, then "GREEN" after the fix.

**RED** — brief's `freshStage()` without the `stage.scoring_closed` step, run against the
"validation first" test:
```
$ export PATH=/opt/dart-sdk/bin:$PATH && cd server/db_it && dart test test/concurrency_test.dart -n "validation first"
```
Expected failure (not run to completion and left broken — reasoned through statically and
confirmed by reading `cond_lifecycle` directly): `submit(a, ev(w, 'stage.validated', ...))`
would answer `{'status': 'rejected', 'reason': 'scoring_not_closed'}` instead of
`'accepted'`, since `s.scoring_closed_at` is null before this fix — the `expect(...,
'accepted')` assertion on that call would fail immediately, before the test ever reaches
the lock-contention assertion it exists to check.

**GREEN** — with the `stage.scoring_closed` step added:
```
$ export PATH=/opt/dart-sdk/bin:$PATH && cd /home/user/nysana/server/db_it && dart test
```
```
00:00 +0: loading test/concurrency_test.dart
00:00 +0: test/concurrency_test.dart: (setUpAll)
00:00 +0: test/concurrency_test.dart: validation first: the concurrent correction waits and is rejected
00:00 +1: test/concurrency_test.dart: correction first: the concurrent validation waits and is not fresh
00:01 +2: test/concurrency_test.dart: scoring different units does not block
00:01 +3: test/concurrency_test.dart: lock timeout answers retry and stores nothing; the retry passes
00:02 +4: test/concurrency_test.dart: unit_event_no has no holes after a rollback and no duplicates under contention
00:02 +5: test/concurrency_test.dart: two judges on two sides of one round serialize without losing counters
00:03 +6: test/concurrency_test.dart: two concurrent timer.started on the same stage serialize without deadlock
00:04 +7: test/concurrency_test.dart: two overlapping bulk resolutions lock stages in stage_id order and resolve each event once
00:04 +8: test/concurrency_test.dart: resolution first: certification waits and does not pass over the quarantined event
00:05 +9: test/concurrency_test.dart: certification first: it is refused, the resolution waits and then passes
00:06 +10: test/concurrency_test.dart: (tearDownAll)
00:06 +10: loading test/migration_labels_test.dart
00:06 +10: test/migration_labels_test.dart: every migration starts with a nysana:migration label
00:06 +11: loading test/catalog_parity_test.dart
00:06 +11: test/catalog_parity_test.dart: (setUpAll)
00:06 +11: test/catalog_parity_test.dart: event_payload_schema in the database equals the core export
00:06 +12: test/catalog_parity_test.dart: event_type_rule in the database equals the core rules
00:06 +13: test/catalog_parity_test.dart: permission enum equals the core Permission
00:06 +14: test/catalog_parity_test.dart: (tearDownAll)
00:06 +14: All tests passed!
```
14/14 pass (10 concurrency incl. the new timer.started test, 1 pre-existing migration
label test, 3 catalog parity — one more than the brief's "concurrency 9" count because of
the added carry-over test). Ran `dart test` twice in a row (second run reuses the
already-committed data from the first) to confirm the fixtures are idempotent under
repeated commits — both runs green.

## Checks run

```
cd server/db_it && dart pub get               # resolved cleanly
dart format --output=none --set-exit-if-changed .   # clean after `dart format .`
dart analyze --fatal-infos                    # No issues found!
dart test                                     # 14/14 passed (run twice, both green)
cd /home/user/nysana && npx supabase db reset && npx supabase test db
  # Files=23, Tests=841, Result: PASS
```
Final state: ran `npx supabase db reset` again after the Dart run (which commits data) so
the repo/DB is left clean, then `npx supabase test db` once more for the report — both
green, working tree clean except the new commit.

## Files changed

- `server/db_it/dart_test.yaml` (new)
- `server/db_it/test/support/db.dart` (new)
- `server/db_it/test/concurrency_test.dart` (new)
- `server/db_it/test/catalog_parity_test.dart` (new)

## Self-review

- Diff contains only the four files listed in the brief's "Create" list; nothing else
  touched (no migration edited).
- Compared every test against the brief line-by-line; the only content changes are the
  two listed deviations (both required, both mechanical/additive, not redesigns).
- Confirmed column names/types (`event_payload_schema`, `event_type_rule`,
  `proj_stage_status`, `result_unit_side`, `target_assignment`, `quarantine_outcome`) and
  core exports against the actual migrations/`packages/core` source rather than assuming
  the brief's SQL/Dart matched — caught the `scoring_not_closed` gap this way.
  YAGNI: added exactly one new test (the carry-over item explicitly requested), no
  speculative extra coverage.
- `dart format`/`dart analyze --fatal-infos` clean; `dart test` output has no stray
  `print`/debug output.

## Concerns

None. All checks green; no open questions.
