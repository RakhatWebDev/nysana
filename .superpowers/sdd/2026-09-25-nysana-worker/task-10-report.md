# Task 10 report (subproject 3: NysanaLive worker)

Branch `feat/worker`, repo `/home/user/nysana`. Commits, in order:

- `b6767b0` test(worker): private-tournament write test uses a real data row
  (carried-over minor from the Task 9 review)
- `1349fb0` feat(worker): main loop with dirty stages and safe cursor (Task 10)

Final gate, run once after both commits (from `server/worker` unless noted):

```
export PATH=/opt/dart-sdk/bin:$PATH
dart format --output=none --set-exit-if-changed .   # 25 files, 0 changed
dart analyze --fatal-infos                           # No issues found!
dart test test/unit                                  # 59 tests, all passed
dart test test/it                                    # 24 tests, all passed
```
```
cd /home/user/nysana
npx supabase db reset                                 # Finished supabase db reset
npx supabase test db                                   # Files=25, Tests=865, Result: PASS
```

---

## Carried-over minor (`b6767b0`)

`server/worker/test/it/write_test.dart`'s "a private tournament gets no
message on its public channel" test wrote only a bare `proj_stage_status`
row — after Task 9's fix round 1 ("no public message on a metadata-only
refold"), that row alone gives no public message regardless of visibility, so
the test no longer actually pinned the private/public distinction. Gave it a
real `proj_standing` row and added a paired public-tournament case with the
identical input that does get a public message, so the two tests together
pin the visibility check specifically.

## What I implemented

`lib/src/loop.dart` (new): `final class WorkerLoop { Future<void> iterate(); }`
(§5.2). `iterate()` calls `tournamentsWithWork()` and processes each
tournament:

1. **Read** — `readAbove` in batches (`batchLimit`, default 500) from
   `currentCursor` (new store method — see below) until a batch comes back
   shorter than the limit (caught up to the horizon snapshot taken at that
   call). While reading, collects three things per event: its own `stage_id`
   (→ directly dirty), `quarantine.resolved` event ids (→ resolved via a
   store join, see below — this event type carries no `stage_id` of its own,
   `EventLevel.tournament` in `event_type_rules`), and
   `rules.approve`/`rules.reapproval_signed`'s `tournament_discipline_id`
   payload field.
2. **Dirty stages** — direct dirtiness from step 1, plus
   `releasedStagesOf(resolutionEventId)` for each quarantine resolution, plus
   every stage of a touched discipline (via `stagesOfTournament`, which now
   also carries `tournament_discipline_id` for this). `_propagateDirty`
   (§5.2 п.3, the controller's ruling after the Tasks 7-8 review): a dirty
   qualification stage marks its own competition's elimination stage dirty
   and all aggregate stages of the tournament dirty; a dirty elimination
   stage (directly or via that qualification propagation) marks all
   aggregate stages dirty too — one pass, no fixed-point needed since
   aggregate stages are a terminal sink.
3. **Per dirty stage** (`_writeStage`) — `stageInputs` (`null` → the stage has
   no `stage.started` yet, §6: nothing to fold, "done" without a write, does
   not block the cursor), `currentProjections`, `_computeProjectionSet`,
   `diffStage`, `writeStage(epoch, ...)`.
4. **`_computeProjectionSet`** — the controller's second ruling: `build
   Snapshot` + cross-stage source assembly + `foldStage` **in one try**. A
   `StaleEpoch` from `writeStage` is never caught here — it's caught in the
   caller and rethrown unmodified out of `iterate()` (the process exits 3).
   Any other exception anywhere in this stack becomes a
   `ProjectionSet.error` row for that stage via `_errorProjectionSet` (mirrors
   `fold.foldStage`'s own error-row shape — `computed_at_seq`/
   `computed_at_stage_event_no` from the max over that stage's own events —
   without reaching into `fold.dart`'s private helpers).
5. **Cross-stage assembly** (`_withCrossStageData`, the actual new plumbing
   `buildSnapshot` couldn't do on its own, per the Tasks 7-8 report's noted
   scope boundary):
   - `ElimSnap`: finds the qualification stage of the same `competition_id`
     with `seq == stageSeq - 1` (via `stagesOfTournament`), reads its
     `stageInputs`, builds its `QualSnap`, wraps `.core` + its events into a
     `QualificationStateRef`, and rebuilds
     `ElimSnap(base.core, feeding, competitionId: base.competitionId)`. If
     that qualification stage isn't started yet (`stageInputs` returns
     `null`), `feeding` stays `null` — `proj_final_ranking` is then *absent*
     from the fold's output, not empty (Task 9's ruling, already implemented
     in `fold.dart` — this task just had to actually supply or withhold
     `feeding` correctly).
   - `AggregateSnap`: for every `competition_id` in the tournament with a
     qualification stage, the same qualification lookup, plus (if present)
     that competition's elimination stage's `EliminationSnapshot` + events,
     `dsqEffect` from the elimination's own `BracketParams.dsqEffect` when
     there is one, else the qualification's own `dsqEffect` field (itself
     already defaulted from the discipline's bracket params in
     `snapshot.dart`, or `annul_all` with no bracket at all), and
     `groupOfEntry` from the new `entryGroups(tournamentId, groupBy)` store
     call. A competition whose qualification hasn't started is simply
     skipped from `sources` for this pass (not an error) — consistent with
     the same absent-source ruling.

`lib/src/store.dart`: `StageMeta` (`stageId`/`competitionId`/`seq`/`kind`,
plus `tournamentDisciplineId` — see Deviations) and four new `WorkerStore`
methods: `currentCursor`, `stagesOfTournament`, `releasedStagesOf`,
`entryGroups`.

`lib/src/pg_store.dart`: implemented `tournamentsWithWork` and
`advanceCursor` (both were `UnimplementedError` stubs pointing at "the loop
module") plus the four new methods:

- `tournamentsWithWork`: `event_log left join worker_cursor`, `tx_id <
  pg_snapshot_xmin(...)`, `ingest_status <> 'rejected'`, and either no
  `worker_cursor` row or `(tx_id, seq) > (cursor_tx, cursor_seq)` — exactly
  the doc comment Task 4 already wrote for this method.
- `currentCursor`: reads `worker_cursor` by `tournament_id`, `null` if absent.
- `advanceCursor`: `proj_begin(epoch)` then upsert `worker_cursor` — one
  short transaction, as the brief specifies (`worker_cursor` is under
  `proj_guard`, unlike `worker_lease`, confirmed against
  `20260924002200_roles_worker.sql`'s guarded-table list again here).
- `stagesOfTournament`: `stage join competition` for
  `competition_id`/`tournament_discipline_id`/`seq`/`kind`.
- `releasedStagesOf`: `quarantine_outcome join event_log` on `event_id`,
  filtered to `outcome = 'accept'` and a non-null `stage_id`, for a given
  `resolution_event_id`.
- `entryGroups`: `entry join delegation`, `delegation_id`or `country`
  depending on `groupBy`, for every entry of the tournament.

`test/support/memory_store.dart`: mirrors all four new methods over plain
maps a test seeds directly (`stagesByTournament`,
`releasedStagesByResolution`, `entryGroupsByTournamentAndGroupBy`), plus
`currentCursor` reading the store's existing (previously private) `_cursors`
map.

## Tests

**Unit (`test/unit/loop_test.dart`, `MemoryStore`, 5 cases).**
1. A plain stage event makes that stage dirty; the write is queued and the
   cursor advances to the last read position.
2. `quarantine.resolved` (a tournament-level event with no `stage_id` of its
   own) makes dirty exactly the stages `releasedStagesOf` says it released —
   proves the loop doesn't rely on the resolution event's own (nonexistent)
   stage scoping.
3. **The controller-ruling scenario**: a 4-entry qualification feeding a
   2-slot bracket (`e3`/`e4` never enter the bracket at all — their
   `finalRanking` place is decided purely by qualification order, "не
   прошедшие в сетку"), a bracket played out via `simulateBracket`, and an
   aggregate (team-standing, `medals` mode) stage over that one program. One
   `iterate()` gives `e1`=1st/`e2`=2nd (bracket)/`e3`=3rd/`e4`=4th (by
   qualification order) and a bronze medal to `e3`'s delegation. A
   `score.corrected` on `e4`'s qualification total (raising it above `e3`'s,
   still below the bracket cutoff) is the **only** new event of the second
   pass — neither the bracket stage nor the aggregate stage gets one of their
   own. The second `iterate()` swaps `e3`/`e4`'s `proj_final_ranking` places
   and moves the bronze medal from `e3`'s delegation to `e4`'s — this is the
   dirty-propagation ruling exercised end to end (qualification dirty → its
   bracket stage dirty → all aggregate stages dirty, with zero direct events
   on either).
4. A `writeStage` exception (not `StaleEpoch`) leaves the cursor untouched;
   a second `iterate()` (against a store that no longer fails) retries the
   same event and finishes the job, advancing the cursor.
5. A core exception during snapshot-building (empty discipline params on an
   elimination stage — `SnapshotError` before `foldStage` even runs) still
   produces a written `StageWrite` with `error != null`, and the cursor
   still advances (the error was written, §12).

**IT (`test/it/loop_test.dart`, real Postgres, 3 cases).**
1. A judge submits `score.entered` for one end through the real
   `submit_events` pipeline (`actAs`/`submit`, not the `raw_event` bypass);
   one `WorkerLoop.iterate()` against a real `PgStore` produces the
   `proj_unit_score` row (`total`/`side`) and the `proj_standing` row
   (`total`/`rank`), and advances the cursor. (`tests.world`'s default
   `tournament_discipline.params` is `'{}'`, which `parseDisciplineParams`
   rejects — set a minimal valid qualification-only discipline first, same
   shape as the unit tests'.)
2. "Crash mid-write": one `PgStore.writeStage(..., beforeCommit: ...)` call
   (a testing seam Task 9 already added) closes its own connection
   (`close(force: true)`) right before the implicit `COMMIT` — verified
   empirically in a throwaway script beforehand that this reliably makes the
   pending commit throw and the transaction roll back, not just "probably".
   `WorkerLoop.iterate()` absorbs this internally (it's not `StaleEpoch`) and
   returns normally with `worker_cursor`/`proj_stage_status` untouched; a
   second `iterate()` with a fresh connection (the first is now closed, same
   as a real reconnect) finishes writing `proj_standing` and advances the
   cursor.
3. A direct smoke test of the two new `PgStore` methods neither of the above
   two scenarios touches (`entryGroups`, `releasedStagesOf`) — no aggregate
   stage or quarantine event appears in either IT scenario, and I didn't want
   to ship untested SQL. `entryGroups` grouped by `delegation` and by
   `country` against `tests.world`'s two delegations; `releasedStagesOf`
   against a real `quarantine_outcome` row (`accept` outcome) found the
   released event's stage, and an unrelated resolution id found nothing.

## TDD evidence

**Unit — dirty propagation (test 3).** RED: temporarily replaced
`_propagateDirty(directDirty, stages)` with plain `directDirty` (no
propagation at all). `dart test test/unit/loop_test.dart -n "cross-stage"`:
```
Bad state: No element
dart:core                        Iterable.last
test/unit/loop_test.dart 379:12  main.<fn>.<fn>.teamRows
```
(the aggregate stage was never processed at all, since nothing marked it
dirty without its own event). Reverted — GREEN: `dart test
test/unit/loop_test.dart` → 5/5 passed.

**Unit — cursor safety (test 4).** RED: temporarily changed the
`advanceCursor` guard from `if (allWritten)` to `if (true)`. `dart test
test/unit/loop_test.dart -n "write exception"`:
```
Expected: null
  Actual: Cursor:<Cursor(1, 1)>
```
(the cursor advanced past a stage whose write had thrown). Reverted — GREEN:
full `dart test test/unit` → 59/59 passed.

I didn't force a separate RED for test 1/2/5 (plain dirty detection,
quarantine-released dirtiness, core-exception-still-advances) or for either
IT test: each is pinned by an assertion that fails immediately against the
obvious wrong implementation (skip the event's own `stage_id`, ignore
`quarantine.resolved` entirely, let a `SnapshotError` propagate and crash the
whole pass) — the two RED runs above demonstrate the harness catches a real
regression for the two rules from the controller's ruling that are easiest to
get subtly wrong (propagation, and the "written, including error, means
advance" cursor rule), the same bar the Tasks 7-9 reports used for their own
"didn't force every possible RED" cases. The IT "crash mid-write" test's
underlying mechanism (`close(force: true)` inside `beforeCommit` reliably
throwing before commit) was verified empirically in a throwaway script
(`server/worker/probe_tmp.dart`, deleted before writing any test code) before
relying on it in the real test — see Deviations.

## Files changed

- `server/worker/lib/src/loop.dart` (new)
- `server/worker/lib/src/store.dart` (`StageMeta`, four new `WorkerStore`
  methods)
- `server/worker/lib/src/pg_store.dart` (`tournamentsWithWork`,
  `advanceCursor` implemented; `currentCursor`, `stagesOfTournament`,
  `releasedStagesOf`, `entryGroups` added)
- `server/worker/test/support/memory_store.dart` (mirrors the four new
  methods)
- `server/worker/test/unit/loop_test.dart` (new)
- `server/worker/test/it/loop_test.dart` (new)
- `server/worker/test/it/write_test.dart` (carried-over minor, see above)

## Deviations from the brief, and why

1. **Three `WorkerStore` methods beyond the one the brief names
   (`stagesOfTournament`).** The brief's own text says: "Нужный метод
   `WorkerStore` (этапы турнира с `competition_id`/`seq`/`kind`) добавить в
   этой задаче" — naming exactly one. Building the cross-stage snapshots the
   brief also describes in the same paragraph needs more than that one read
   path:
   - `currentCursor` — the loop has to resume `readAbove` from *somewhere*
     per tournament; without a method to read `worker_cursor` back, there is
     no way to avoid re-reading (and re-flagging as dirty) the tournament's
     entire history on every single `iterate()` call, which would defeat the
     cursor's whole purpose (and, worse, make every stage "dirty" on every
     pass, refolding the entire tournament forever — directly against
     `global-constraints.md`'s review focus #5, "пересчёт не тормозит живой
     ввод").
   - `releasedStagesOf` — `quarantine.resolved` is `EventLevel.tournament`
     (`event_type_rules.dart`): its own `event_log` row carries no
     `stage_id` at all (confirmed by reading the actual event-level table,
     not assumed from the test helper `tests.raw_event`, which sets one only
     as a bypass convenience). "Этапы его выбранных событий" is only
     answerable by joining `quarantine_outcome` back to `event_log`, so
     something has to expose that join.
   - `entryGroups` — `AggregateSnap`'s `sources` need
     `FinalRankingSource.groupOfEntry` (§6: "источники — итоговые места
     программ турнира" implies grouping spans every program of the
     tournament), and nothing in `StageInputs` carries delegation/country —
     `stage_field`'s columns are `stage_id`/`entry_id`/`tournament_id`/
     `org_id` only (checked the migration directly).

   All three are read-only, single-purpose, and documented in `store.dart`
   with the reasoning above repeated briefly at the call site, matching the
   precedent set by Tasks 7-9 (each of which also added store/snapshot
   surface beyond its brief's literal one-line interface list when the
   described behavior needed it, and flagged it the same way).
2. **`StageMeta.tournamentDisciplineId`** — the brief's own parenthetical
   only lists `competition_id`/`seq`/`kind`. Added because the same
   paragraph also assigns the loop responsibility for `rules.approve`/
   `rules.reapproval_signed` propagation ("этапы дисциплины"), and those
   events' payload only carries `tournament_discipline_id` (checked
   `payloads.dart` directly) — with no field connecting a stage to its
   discipline, that propagation rule would be unimplementable. One extra
   joined column on the same query, not a second round trip.
3. **`WorkerLoop`'s wait/poll loop and the recompute-queue step are out of
   scope**, left for `main` (Task 14, per its own brief) and the recompute
   task (11-13) respectively — `iterate()` is exactly what its own interface
   signature (`Future<void> iterate()`, no loop, no sleep) says: one pass
   over everything currently pending, nothing more. Confirmed against
   `task-14-brief.md` before assuming this rather than guessing.
4. **`_errorProjectionSet` duplicates ~15 lines of `fold.foldStage`'s private
   `own`/`computedAtSeq`/`computedAtStageEventNo` computation** rather than
   exporting those helpers from `fold.dart`. Chose duplication over widening
   `fold.dart`'s already-reviewed-and-approved public surface for a helper
   only `loop.dart` needs, and the computation itself is a pure, small,
   easily-eyeballed max-over-a-filtered-list — low risk of the two copies
   silently diverging in a way that matters (both need only agree that a
   `ProjectionSet.error` row's `computed_at_seq`/`computed_at_stage_event_no`
   match what a successful fold of the same events would have produced,
   which is a one-line invariant either copy makes obvious by inspection).
5. **The two probe scripts used to verify assumptions before writing
   production/test code** (`server/worker/probe_tmp.dart`, for the
   `close(force: true)`-inside-`beforeCommit` technique) were deleted
   immediately after use, before any commit — not part of the diff.

## Self-review

- Re-read `task-10-brief.md`'s exact wording for the dirty-propagation and
  one-try rulings and matched `_propagateDirty`/`_computeProjectionSet`'s
  doc comments to it line for line.
- No worker logic performs core computation — `loop.dart` only orchestrates
  reads (`stageInputs`/`admittedEventsOfStage`-via-`stageInputs.events`),
  calls `buildSnapshot`/`foldStage` (both already-reviewed core-facing
  modules), and hands the result to `diffStage`/`writeStage` (also
  already-reviewed). The only "counting" `loop.dart` itself does is Dart
  `Set`/`Map` bookkeeping over stage ids and event types.
- Checked `EliminationSnapshot`/`QualificationSnapshot`'s actual field names
  (`params`/`dsqEffect`) against `packages/core/lib/src/stage/*.dart` rather
  than assuming, for `FinalRankingSource.dsqEffect`'s fallback chain.
- Checked `event_type_rules.dart` directly for `quarantine.resolved`'s
  `EventLevel.tournament` (rather than trusting the test helper's convenience
  `stage_id`) before designing `releasedStagesOf` — this is the one place in
  this task where trusting existing test fixtures instead of the real event
  contract would have produced code that looks right in unit tests but does
  nothing in production (a resolution event's real `stage_id` column is
  always `null`).
- Verified `_disciplineParams`/`_teamStandingParams`'s exact JSON schema
  (`disciplineSpec`/`qualificationSpec`/`bracketSpec`/`matchCumulativeSpec`/
  `teamStandingSpec` in `packages/core/lib/src/formats/*.dart`) by reading the
  spec objects directly rather than guessing field names, for both the unit
  and IT tests' hand-built discipline JSON.
- Worked out the actual bracket seeding (`seedPairs`/`BracketStructure.feed`)
  by reading `packages/core/lib/src/bracket/{seeding,structure}.dart`
  directly rather than assuming a "seed 1 vs seed 2" pairing — my first
  attempt at the cross-stage recompute unit test assumed round-1-losers get
  distinct, adjacent places (3rd/4th) and had to be redesigned once the
  actual `finalRanking` grouping semantics (round-1 losers in a
  no-third-place bracket **tie** for the same place — checked directly in
  `packages/core/lib/src/ranking/final_ranking.dart`) showed that assumption
  wrong; the final version uses a "not in the bracket at all" scenario
  instead, where `finalRanking`'s "не прошедшие в сетку" group gives each
  qualification position its own distinct place — a cleaner and more
  directly on-point demonstration of the ruling than my first attempt would
  have been anyway.
- Ran `dart test test/unit`/`test/it` as whole directories (not just the new
  files) after every change, `dart test test/it` twice back-to-back with no
  `db reset` between runs (Task 9's note on shared `worker_lease` state) —
  both passed — and `npx supabase db reset && npx supabase test db` twice
  (once mid-way, once at the end) — `Result: PASS` (865/865) both times,
  confirming no regression from this task (it adds no migration).
- No stray `print`/debug output; both RED edits were reverted immediately
  after capturing their failures, then re-verified GREEN; the probe script
  was deleted before any commit.

## Concerns

- **The drain loop inside `_iterateTournament` has no fairness bound across
  tournaments within one `iterate()` call**: a single extremely active
  tournament's `readAbove` loop only stops once it catches up to a horizon
  snapshot that keeps moving while it reads (each `readAbove` call takes a
  fresh `pg_snapshot_xmin` at execution time). This is inherent to "readAbove
  пачками" fully draining one tournament before moving to the next
  (matches the brief's own step ordering), and the recompute-queue step
  (§5.2 п.7, out of this task's scope) is exactly where the design already
  puts fairness/budget concerns (`NYSANA_RECOMPUTE_BUDGET_MS`) — flagging it
  here only because Task 10 is where the drain loop itself lives, in case a
  later task's review wants an explicit per-tournament batch cap in
  `iterate()` too.
- **`_withCrossStageData` re-fetches the same qualification/elimination
  `stageInputs` from the store once per dirty stage that needs them** (e.g.
  a qualification stage that feeds both an elimination stage and an
  aggregate stage gets read twice, once for each). No caching across dirty
  stages within one `_iterateTournament` call — correct (every read reflects
  the current DB state either way) but not the cheapest possible; consistent
  with this codebase's stated "full refold on every change" philosophy
  (§2 of the design doc) rather than a bug, but worth a look if `/metrics`'s
  `fold_ms` (Task 14) ever shows this mattering in practice.
- Carried over, untouched by this task: `proj_match.live`'s shape,
  `proj_team_standing.breakdown`'s shape, and the `proj_bracket_slot`
  position-encoding are still the Task 7-8 implementer's own design guesses,
  still worth a second look from whoever consumes these tables.
