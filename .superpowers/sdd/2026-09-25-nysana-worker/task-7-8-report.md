# Tasks 7-8 report (subproject 3: NysanaLive worker)

Branch `feat/worker`, repo `/home/user/nysana`. Commits, in order:

- `9045ffc` test(worker): cover null stageId and qualification stageInputs
  (carried-over minors from the Tasks 4-6 review)
- `8baa0ce` feat(worker): stage snapshots from db inputs (Task 7)
- `ece8ecf` feat(worker): fold stages into projection rows (Task 8)
- `cc4e648` fix(worker): review fixes for snapshots and fold (fix round 1)

Final gate, run once after both tasks (from `server/worker` unless noted):

```
export PATH=/opt/dart-sdk/bin:$PATH
dart format --output=none --set-exit-if-changed .   # 17 files, 0 changed
dart analyze --fatal-infos                           # No issues found!
dart test test/unit                                  # 33 tests, all passed
dart test test/it                                    # 13 tests, all passed
```
```
cd /home/user/nysana
npx supabase db reset                                 # Finished supabase db reset
npx supabase test db                                   # Files=25, Tests=865, Result: PASS
```

---

## Carried-over minors (`9045ffc`)

- `server/worker/test/unit/model_test.dart`: added `a null stageId becomes
  the empty string on the core event` — `_event(stageId: null).toCoreEvent()`
  → `core.stageId == ''`. Already true of the existing code (`stageId ?? ''`
  in `model.dart`); this only closes the coverage gap the Tasks 4-6 review
  flagged.
- `server/worker/test/it/pg_store_read_test.dart`: added `stageInputs for a
  qualification stage has an empty matches list and the frozen field
  entries` — `tests.force_start(w.id('s1'))` (qualification, no `match` rows
  inserted) then `store.stageInputs(w.id('s1'))` has `stageKind ==
  'qualification'`, `matches` empty, `fieldEntryIds` the 4 world entries.
  Also already true of the existing `PgStore.stageInputs`; new coverage only.

Both ran green on the first try (`dart test test/unit/model_test.dart`,
`dart test test/it/pg_store_read_test.dart`) — no production code changed
for this commit.

---

## Task 7 — Stage snapshots (`8baa0ce`)

**What.** `lib/src/snapshot.dart`: `StageSnapshot? buildSnapshot(StageInputs
inputs)` (§6), turning the raw per-stage DB shape into the core's own
snapshot type for that `stage.kind`:

- **`QualSnap(QualificationSnapshot core)`** — `parseDisciplineParams(
  inputs.disciplineParams)` gives `DisciplineParams`; `params` is its
  `.qualification` (`stages[0]`, always — `DisciplineParams.parse` enforces
  the qualification stage is first); `entryIds` is `inputs.fieldEntryIds`;
  `advanceCount` is `discipline.bracket?.size.resolve(fieldEntryIds.length)`
  (`null` with no bracket stage); `dsqEffect` is `discipline.bracket
  ?.dsqEffect ?? 'annul_all'` (core's own default, matching what `dsqEffect`
  means when there is nothing to disqualify out of).
- **`ElimSnap(EliminationSnapshot core, QualificationStateRef? feeding,
  {required competitionId})`** — `size` is read back from the `match` table
  itself (`2 * count of kind='main' round=1 matches`), not recomputed from a
  participant count: the bracket was already built at `stage.started` and
  does not change, and the match table is the authoritative record of it
  (including any bye padding a `RuleBracketSize` might have chosen). `seeds`
  comes from the effective `stage.started` event's payload (`inputs.events`,
  looked up by `type == 'stage.started'`) — empty list if that event isn't
  found or carries no `seeds` (an unseeded/undrawn bracket; `foldElimination`
  already treats a short seed list as trailing `null`s). `matchSlots` maps
  each `StageMatch.matchId` to the core's slot key via `(kind, round,
  position)`: `kind == 'third'` → `'third'`, else `'r$round:p$position'`.
- **`AggregateSnap(String stageId, TeamStandingParams params, sources)`** —
  `params` from `parseTeamStandingParams(inputs.stageParams)` (the stage's
  own params, not the discipline's — §6 names this explicitly, unlike the
  other two kinds).

A discipline/team-standing params failure (schema or semantic) throws
`SnapshotError(stageId, message)` (`implements Exception`) instead of
returning `null` — matches the brief's "ошибка параметров → SnapshotError
(этап получит error), не падение цикла" precisely: `fold.foldStage` (Task 8)
catches exactly this and turns it into a `proj_stage_status.error` row, and
the brief's own elimination test ("no bracket stage in discipline params")
goes through the same path. `buildSnapshot` returning `null` is reserved for
a `stage.kind` this worker doesn't know about — never exercised by real data
today, kept only so the nullable return type in the brief's own signature
means something.

**Tests (unit, `test/unit/snapshot_test.dart`, 8 cases).** ALTYN ORDA
`puta` preset params (`altynOrdaPresetDrafts`, imported straight from
`nysana_core`) for the qualification and elimination happy-path cases:
qualification carries the preset's `ends`/`arrowsPerEnd`, `advanceCount ==
32` (`bracket_size: fixed 32`), `dsqEffect == 'annul_all'`; a discipline
with the bracket stage (and its `advance` key) stripped has `advanceCount ==
null`. Elimination: built a full 32-bracket `BracketStructure` (with third
place) worth of `StageMatch` rows plus a `stage.started` event carrying 32
seeds — `size == 32`, `seeds` equal the payload, `matchSlots` has all 31
main slots plus `third`, and `feeding == null` (see Deviations). Two
`SnapshotError` cases (qualification with `disciplineParams: {}`, and
elimination with no bracket stage in otherwise-valid params). One
`aggregate` happy path + one invalid-params case. One "unknown stage kind"
→ `null`.

**Deviations from the brief.**
1. **`ElimSnap.feeding` and `AggregateSnap.sources` are always empty from
   `buildSnapshot`.** `buildSnapshot` takes one stage's `StageInputs`, which
   only ever describes that one stage — it has no way to reach the *feeding*
   qualification stage's own field/params (for `finalRanking`, needed by
   `proj_final_ranking`) or the *other programs'* stages (for the aggregate's
   `proj_team_standing`). The brief's own text for §6 never actually
   describes how `buildSnapshot` would populate these two fields — only the
   parameters/size/seeds/matchSlots parts have concrete recipes — so I read
   this as intentional: a later orchestrator (`loop`, which does hold more
   than one stage's inputs in hand across a tournament) is meant to build
   `QualificationStateRef`/`FinalRankingSource` itself and substitute them
   into the snapshot before calling `fold.foldStage`. Task 7's own test list
   doesn't exercise a non-null `feeding` either, which is consistent with
   this reading. Task 8's tests exercise the non-null case by constructing
   `ElimSnap`/`AggregateSnap` directly (bypassing `buildSnapshot`), so the
   *fold* side of this wiring is real and tested even though the *snapshot*
   side of it isn't wired up yet.
2. **Added `QualificationStateRef` and `FinalRankingSource`** (both in
   `snapshot.dart`) — named by the brief's interface line but not shaped by
   it. `QualificationStateRef` holds a `QualificationSnapshot` +
   `List<StoredEvent>` (not an already-folded `QualificationState`):
   deliberately raw, so that `fold.dart` is the only module that ever calls
   into the core to compute a `QualificationState`/`EliminationState` — a
   `snapshot`-module type holding a *computed* core state would have crossed
   that line. `FinalRankingSource` mirrors the same shape for one aggregate
   program (its own `QualificationStateRef`, optional
   `EliminationSnapshot`/events, `dsqEffect`, `groupOfEntry`).
3. **`StageSnapshot` gained an abstract `String get stageId`**, and
   `AggregateSnap` an explicit `stageId` field, and `ElimSnap` an explicit
   `competitionId` field — none of these are in the brief's one-line
   interface listing (`QualSnap(QualificationSnapshot core)`,
   `ElimSnap(EliminationSnapshot core, QualificationStateRef? feeding)`,
   `AggregateSnap(TeamStandingParams, sources)`). `fold.foldStage` needs a
   stage id for every kind to label `proj_stage_status`/`SnapshotError` rows
   (`AggregateSnap`'s `TeamStandingParams`/`sources` carry no stage id at
   all), and `proj_final_ranking`'s primary key is `(competition_id,
   entry_id)`, not `(stage_id, entry_id)` — a bracket stage's own
   `EliminationSnapshot` has no competition id either. Both are plain,
   necessary plumbing; `QualSnap`/`ElimSnap.core.stageId` already existed and
   now satisfy `stageId` via a one-line override.
4. **`ElimSnap`'s constructor is no longer purely positional** — added
   `{required this.competitionId}` alongside the brief's two positional
   arguments (`core`, `feeding`), for the reason in (3).

**Concerns.** None beyond (1) above, which is really a scope boundary, not
a bug — flagged clearly in case the `loop` task's brief already has its own
(different) idea of how cross-stage wiring should work.

---

## Task 8 — Fold into `ProjectionSet` (`ece8ecf`)

**What.** `lib/src/fold.dart`: `ProjectionSet foldStage(StageSnapshot snap,
List<StoredEvent> admitted, {required String coreVersion})`. `admitted` is
filtered to `e.stageId == snap.stageId` before anything else (defensive —
`orderEvents`/`foldQualification`/`foldElimination` already do their own
`stageId` filtering internally, but the worker's own aggregates
below — `computed_at_seq`, `computed_at_stage_event_no`, the unit-id
lookup — need the same scoping). The whole per-kind computation is wrapped
in `try`/`on Object catch (error, stack)`, mapping any core exception to
`ProjectionSet.error(snap.stageId, error.toString(), stack)` (added to
Task 4's `ProjectionSet` as a factory — still just `{tables}`, this factory
only pre-fills a single `proj_stage_status` row with `error` set and no
other tables, exactly the brief's "без строк, только статус с error").

Per §7, row construction:
- **`proj_stage_status`** — `flags` as `'<code>:<ref>'` strings (`sortedFlags`
  output already deduplicated/sorted by core); `error: null` on success;
  `computed_at_seq` = max `seq` of the folded (own) events; `computed_at
  _stage_event_no` = max `stageEventNo` of the folded events (0 if none).
- **`proj_unit_score`** — one row per `SubjectLedger` subject
  (`QualificationState`/`EliminationState.ledger.subjects`). The DB's real
  `result_unit.id` (`unit_id` column) is recovered from `admitted`, not
  invented: scanning for any `score.entered`/`score.submitted` event whose
  payload carries a `subject`, grouping by a side-stripped key (`end:
  $entryId:$end`, `round:$matchId:$round`, `so:$matchId:$phase` — the same
  `result_unit` covers both sides of a duel round/shootoff phase, per §13 of
  the db subproject's design), and reading its `StoredEvent.unitId` (which
  the DB ingest trigger already stamped identically on every event of that
  unit, so one `score.entered`/`score.submitted` is enough even once
  `score.corrected`/`score.voided` have touched the same subject). `side` is
  the subject's own side (1 for a qualification end, `RoundSubject
  .side`/`ShootoffSubject.side` for a duel). `arrows` is the value's arrow
  list when it's an `ArrowsValue`, else `null`; `total` is `value?.total`.
  `flags` is the subset of the stage's flags whose `ref` equals this exact
  subject key (so a duel round's two sides don't share flags meant for only
  one of them). A subject with no resolvable unit id (only reachable via a
  malformed admitted stream — `score.corrected`/`voided` referencing a
  subject with no matching `entered`/`submitted`) is skipped rather than
  guessed at.
- **`proj_standing`** — `QualificationState.standings` 1:1 (`rank` =
  `position`, `tie_group` = `tieGroupKey`); `seed` is the 1-based index into
  `QualificationState.seeds` when the entry is in it, else `null` — `seeds`
  itself is `null` whenever any flag is outstanding, so this gives "seed
  filled only for those who passed" for free, straight from the core's own
  invariant.
- **`proj_match` / `proj_bracket_slot`** — `proj_match` is `BracketMatch` 1:1
  (`state` = `result.toJson()`, `status`/`winner_entry` from the same);
  `live` is `{'round': <rounds completed so far> + 1}` when the match's
  status is `'in_progress'`, else `null` — not specified anywhere beyond
  §7's one line ("live — текущий раунд"), so this is my own reading of
  "current round," clearly a guess (see Deviations). `proj_bracket_slot`
  emits one row per **(slot, side)** rather than one per slot: the schema's
  primary key `(stage_id, kind, round, position)` has no side column, so I
  encode the side into `position` (`2 * slot.position - 2 + side`, i.e. a
  round's `matchesInRound(round)` matches become `2 * matchesInRound(round)`
  slot-sides — round 1 of a 32-bracket gets positions 1..32, matching the 32
  seed lines feeding it) — decodable back to `(slot, side)` with no
  ambiguity, which the ALTYN ORDA test round-trips to check the row against
  `BracketMatch.entry1`/`entry2` and the `bracket_conflict` flag directly.
  `source` is `'seed:$n'` / `'winner:$slotKey'` / `'loser:$slotKey'`, from
  the core's own `BracketStructure.feed`.
- **`proj_final_ranking`** — `finalRanking(...)` rows, only when
  `ElimSnap.feeding` is set (folding it with `foldQualification` to get the
  `QualificationState` `finalRanking` needs); rows with `place == null`
  (`basis: 'excluded'`) are left out, since the column is `not null`; when
  `finalRanking` itself returns `null` (bracket not fully decided or
  self-contradictory), the table is the empty list, matching §7's "иначе
  строки удаляются" once Task 9's diff sees the table went from non-empty to
  empty.
- **`proj_team_standing`** — `teamStanding(...)` over `AggregateSnap.sources`
  (each source folded independently into a `finalRanking`, then merged into
  one `groupOfEntry` map and one `competitions` list); `breakdown` is
  `{'medals': row.medals}` — not specified by the brief at all (see
  Deviations).

**Tests (unit, `test/unit/fold_test.dart`, 6 cases; imports
`packages/core/test/support/{event_builder,scenarios}.dart` by relative
path, per the brief).**
1. A 4-entry qualification with `advanceCount: 2` and a 3-way total tie
   spanning the cut, unresolved: `proj_stage_status.flags == ['tie
   _unresolved:tb:2']`; every `proj_standing.seed` is `null`; the tied
   entries share `tie_group == 'tb:2'`, the untied one is `null`.
2. The same, after a `tie.resolved` breaking the tie: flags empty; `seed`
   is `1`/`2` for the two who now pass, `null` for the other two — this is
   the brief's "seed заполнен только у прошедших," and `tie_group` is
   unchanged by the resolution (it survives on both entries either way).
3. `proj_unit_score` for one of those ends: `unit_id` is the fabricated-but-
   consistent id `EventBuilder` assigns (`u:end:e1:1`), `side == 1`,
   `total == 3`, `arrows == null` (the params use `input: 'end_total'`),
   `flags` empty.
4. The base 4 events fed in reverse order (a different unit-to-unit
   ordering) produce byte-for-byte the same `proj_standing`/`proj_stage
   _status` rows once both are sorted by `entry_id` — the brief's
   permutation-invariance point.
5. `foldStage` on a hand-built `ElimSnap` with an empty `matchSlots` (which
   makes core's own `foldElimination` throw `ArgumentError('snapshot has no
   match for slot …')`) returns a `ProjectionSet` with `tables.keys == 
   ['proj_stage_status']` and that row's `error` containing the thrown
   message — the brief's "исключение → error-набор."
6. The full ALTYN ORDA `puta` preset scenario (12 entries, deterministic
   scores building a tie that gets resolved, a 32-bracket with third place
   fully played out via `simulateBracket`, `finalRanking`) — mirrors
   `packages/core/test/support/scenarios.dart`'s own `scenarioOutputs`
   almost exactly, but keeps the intermediate typed core objects
   (`QualificationState`, `EliminationState`, the `finalRanking` list)
   instead of just their JSON, so the test can assert every `foldStage`
   row against the matching core value directly: `proj_standing` against
   `QualificationState.standings` field-by-field (including the same
   `seed` derivation as in test 2); `proj_match` against `BracketMatch`;
   `proj_bracket_slot` decoded back to `(slot, side)` and checked against
   `BracketMatch.entry1`/`entry2` and the `bracket_conflict` flag; `proj
   _final_ranking` against `finalRanking(...)`'s placed (non-excluded)
   entries, including `competition_id`. This is also the only test that
   exercises `ElimSnap.feeding` (built directly, since `buildSnapshot`
   never sets it — see Task 7 Deviations).

**TDD.** RED for the qualification-tie tests came for free on the first
write, but not for the reason intended: `QualificationParams(arrowValues:
[0, 1], input: 'end_total')` with hand-picked totals of 3/2/2/1 tripped
`checkValue`'s `total_out_of_range` (`arrows_per_end(1) * max_arrow_value
(1) == 1`, so anything above `1` is `invalid_value`), collapsing the
intended `tb:2` 2-way tie into a `tb:0` 3-way tie between the "invalid"
entries instead:
```
Expected: ['tie_unresolved:tb:2']
  Actual: ['invalid_value:end:e1:1', 'invalid_value:end:e2:1',
           'invalid_value:end:e3:1', 'tie_unresolved:tb:0']
```
This was a test-data bug, not a `foldStage` bug (confirmed by working
through the core's own `checkValue`/`_tiebreak` logic by hand for these
inputs) — fixed by widening `arrowValues` to `[0, 1, 2, 3]` so the totals
are legal, and reran: `dart test test/unit/fold_test.dart` → 6/6 passed,
with the tie now genuinely 2-way at `tb:2` as intended. I did not keep a
separately-broken build of `fold.dart` itself to force a RED on production
code, since `foldStage`'s correctness is already pinned end-to-end by test
6 (an independent re-derivation from core state) — a hand-broken variant
of `fold.dart` would only have re-proven that test 6 notices row
mismatches, which the RED above already demonstrates for a much cheaper
class of bug (bad fixture data slipping through unnoticed). GREEN: full
`dart test test/unit` → 33/33 passed; `dart test test/it` → 13/13 passed
(unchanged from Task 7 — Task 8 touches no IT-relevant code).

**Files.** `server/worker/lib/src/fold.dart` (new),
`server/worker/test/unit/fold_test.dart` (new); extended
`server/worker/lib/src/snapshot.dart` and `server/worker/lib/src/store.dart`
(see Task 7's Deviations (3) and this task's own factory addition).

**Deviations from the brief.**
1. **`proj_bracket_slot`'s row shape (one row per (slot, side), `position`
   encoding the side) is my own design**, not given by the brief or
   derivable from the schema alone — the table's primary key `(stage_id,
   kind, round, position)` has no side column, yet a slot plainly has two
   occupants with independent `source`/`conflict`. I chose the encoding in
   §7's "Что" above; a reviewer with the original intent for this table
   should check it against whatever the client/admin side expects to read
   back from `position`.
2. **`proj_match.live`'s shape (`{'round': n}` while `status ==
   'in_progress'`, else `null`)** is a guess — §7 gives only "текущий
   раунд" with no further detail, and no test in either brief's list
   touches it. Not covered by any of my tests beyond it round-tripping
   through `Map<String, Object?>` cleanly.
3. **`proj_team_standing.breakdown` (`{'medals': row.medals}`)** is
   likewise a guess with no test — `TeamRow` also carries `points`, which
   I left out of `breakdown` since it's already the column `points` itself;
   `medals` has nowhere else to go, which is why it's the one field I
   picked.
4. **No test exercises `AggregateSnap`/`proj_team_standing` beyond letting
   `_foldAggregate` run with an empty `sources` list** (via
   `buildSnapshot`, indirectly, in Task 7's own aggregate test) — Task 8's
   test bullet list doesn't mention team standing or the aggregate kind at
   all, and (per Task 7's Deviations) `buildSnapshot` never produces a
   non-empty `sources` today, so there was no natural scenario data to
   drive a real one. The wiring (fold each source independently, merge
   `groupOfEntry`, call `teamStanding`) is written and analyzed but
   unexercised beyond the empty case.

**Concerns.**
- The two guesses above (`proj_match.live`, `proj_team_standing.breakdown`)
  and the `proj_bracket_slot` position encoding are the parts of this task
  most likely to need correcting once whatever reads them (an admin UI, a
  later task) states its actual expectation — flagging clearly rather than
  presenting them as settled.
- `ElimSnap.feeding`/`AggregateSnap.sources` being always-empty from
  `buildSnapshot` (Task 7) means `proj_final_ranking`/`proj_team_standing`
  will not actually appear from the live worker loop until the orchestrator
  (presumably `loop`) is built to supply them — `fold.dart`'s side of that
  contract is implemented and tested (test 6 above), but nothing today
  calls it that way outside tests. Worth confirming against the `loop`
  task's brief when that task starts.

---

## Self-review (both tasks, plus the carried-over minors)

- Re-read every diff against its brief line by line; interfaces match the
  briefs' literal names (`buildSnapshot`, `StageSnapshot`/`QualSnap`/
  `ElimSnap`/`AggregateSnap`, `foldStage`) with the additions listed above
  under Deviations, each with a concrete reason tied to a downstream need
  (mostly: something needed a stage or competition id that the brief's
  bare interface line didn't carry).
- No worker logic performs core computation itself — `snapshot.dart` only
  reshapes DB rows into the core's own snapshot types (`QualificationSnapshot`
  /`EliminationSnapshot`/`TeamStandingParams`) and validates params via the
  core's own `parseDisciplineParams`/`parseTeamStandingParams`; all counting
  (places, pass, seeding, winners, flags) happens inside `foldQualification`/
  `foldElimination`/`finalRanking`/`teamStanding` in `fold.dart`, never
  reimplemented.
- Determinism: row assembly never introduces its own ordering — flags come
  from core's already-`sortedFlags` output, `proj_standing`/`proj_unit_score`
  /`proj_bracket_slot` are built by iterating the core's own already-ordered
  lists (`standings`, `ledger.subjects`, `structure.slots`), and the
  permutation test in `fold_test.dart` checks this directly for one table.
- `dart format`/`dart analyze --fatal-infos` clean across the whole package
  (not just the new files) after every commit.
- Ran `dart test test/unit` and `dart test test/it` together (not just the
  new files) before each commit, and `npx supabase db reset && npx supabase
  test db` once at the end — `Result: PASS` (865 tests), confirming no
  regression from either task (neither touched a migration).
- No stray `print`/debug output; no leftover RED-inducing edits.

---

## Fix round 1 (`cc4e648`) — review returned "Needs fixes"

Gate, run once after all five items (from `server/worker` unless noted):

```
export PATH=/opt/dart-sdk/bin:$PATH
dart format --output=none --set-exit-if-changed .   # 18 files, 0 changed
dart analyze --fatal-infos                           # No issues found!
dart test test/unit                                  # 40 tests, all passed
dart test test/it                                    # 14 tests, all passed
```
```
cd /home/user/nysana
npx supabase db reset                                 # Finished supabase db reset
npx supabase test db                                   # Files=25, Tests=865, Result: PASS
```
(The very first `npx supabase test db` after the fixes, run without a fresh
`db reset` first, failed 3 subtests in `roles_worker.test.sql`/
`journal.test.sql` on `stale_epoch`/`proj_begin_required` — leftover state
from the `dart test test/it` runs in this same session bumping
`worker_lease.epoch` via `Lease.tryAcquire`, not a regression from this
commit. `npx supabase db reset` then `npx supabase test db` came back clean,
as shown above; unrelated to any of the five items below.)

### 1. Critical — `ProjectionSet.error` missing not-null columns

`proj_stage_status` (`journal.sql`) has `computed_at_stage_event_no`,
`computed_at_seq` and `core_version` as `not null` with no default; the
Task 8 `ProjectionSet.error` factory set only `stage_id`/`flags`/`error`,
so the row it built could never actually be inserted.

**Fix.** `foldStage` now computes `own` (this stage's admitted events),
`computedAtSeq` and `computedAtStageEventNo` once, **before** the `try` —
they're pure list operations over `[StoredEvent]`, independent of whether
the core throws — and passes `own` down to whichever `_fold*` helper runs,
plus all three values into `ProjectionSet.error` in the `catch`. `Projection
Set.error`'s signature gained `{required computedAtSeq, required
computedAtStageEventNo, required coreVersion}` and now stamps them on the
same `proj_stage_status` row, so an error and a success from the same
events carry identical values for all three — matches §12's "этап получает
`error` в `proj_stage_status`" reading literally (a real, insertable row).

**Tests.**
- Unit (`fold_test.dart`, extended the existing "broken elimination
  snapshot" case): fed it two `StoredEvent`s with known `seq`/
  `stageEventNo` (5/2 and 9/3) instead of an empty list, and asserted
  `computed_at_seq == 9`, `computed_at_stage_event_no == 3`, `core_version
  == coreVersion`, `flags == []`, alongside the original `error` check.
- IT (`test/it/fold_error_row_test.dart`, new file): builds a `Projection
  Set.error` row, then — inside a transaction it rolls back — inserts it
  into `public.proj_stage_status` via `admin` (bypasses `proj_guard`, which
  only checks `current_user = 'nysana_worker'`) with plain stand-in values
  for the three columns outside `foldStage`'s scope (`tournament_id`,
  `cursor_tx` via `pg_current_xact_id()`, `cursor_seq: 0`), then reads the
  row back and checks `error`/`computed_at_seq`/`computed_at_stage_event_no`
  /`core_version` round-tripped. This proves the *columns fold.dart owns*
  are complete — it doesn't (and can't yet) prove the full row Task 9's
  `PgStore.writeStage` will eventually build is complete, since that also
  needs the tournament's cursor and the stage's `tournament_id`, neither of
  which is `foldStage`'s job (see the Task 7 report's Deviations on scope).

### 2. Important — `proj_bracket_slot.conflict` missed the `entry:<id>` flag form

`elimination.dart` raises `bracket_conflict` two ways: `'matchId:side'`
(a side's occupant conflicts with its scored entrant) and `'entry:<id>'`
(one entrant occupies two live slots at once — same round, or final vs.
third place). `_bracketSlotRows` only checked the first form.

**Fix.** The `conflict` check now also matches `f.ref == 'entry:$entryId'`
for the row's own `entry_id` (when non-null) — a slot-side row is
`conflict: true` if *either* its own `(matchId, side)` flag exists *or* its
occupant appears in an `entry:<id>` flag.

**Test.** New unit group in `fold_test.dart`: a 4-entry, no-third-place
bracket where a `bracket.override` forces seed 1 (already occupying
`r1:p1` side 1) into `r1:p2` side 1 too — `elimination.dart`'s "one entrant,
two live slots in the same round" check fires `entry:e1`. Asserts *both*
bracket-slot rows for `e1` (in `r1:p1` and `r1:p2`) are `conflict: true`,
and the other two rows (the actual seed-2/seed-3 occupants) are `conflict:
false`.

### 3. Controller ruling — absent table key vs. empty list

`task-9-brief.md` now states the ruling: a key absent from `Projection
Set.tables` means "this fold doesn't manage the table" (the diff must
leave existing rows alone); an empty list means "no rows" (the diff
deletes existing rows). `tables[x]`/`operator []` can't tell these apart
(both read as `null`/`[]`).

**Fix.**
- `ProjectionSet` gained `bool has(String table) => tables.containsKey
  (table)`, with a doc comment on the class spelling out the contract
  (mirroring the wording `task-9-brief.md` now carries, so Task 9 and this
  file agree word for word).
- `proj_final_ranking` was already correctly omitted (not emitted empty)
  when `ElimSnap.feeding` is `null` — confirmed and left as-is, with a
  comment now pointing at the ruling.
- `proj_team_standing` was **not** already conditional — Task 8's original
  code always added the key (as `[]` when `AggregateSnap.sources` was
  empty). Fixed to omit the key entirely when `sources.isEmpty`, matching
  `proj_final_ranking`'s pattern exactly (present only when there's a real
  source to compute from).

**Tests.** New unit group `foldStage: absent table key vs empty list` in
`fold_test.dart`, three cases: `proj_final_ranking` absent with `feeding:
null`; `proj_team_standing` absent with `sources: []`; `proj_team_standing`
present (and non-empty) with one hand-built `FinalRankingSource` (a
qualification-only program, no bracket).

### 4. Minor — `_eliminationSnapshot` didn't validate the bracket size

`round1 * 2` was used as `EliminationSnapshot.size` with no check that
`round1 > 0` or that the result is a power of two; `BracketStructure`'s own
`assert` for this is compiled out of release builds, so a corrupt `match`
table (missing round-1 rows, or a count that isn't a clean bisection) would
have built a nonsensical structure silently instead of failing loudly.

**Fix.** Two explicit checks, each throwing `SnapshotError`: `round1 <= 0`
→ `'no round-1 matches found for elimination stage'`; `size` not a power of
two (`size < 2 || (size & (size - 1)) != 0`) → `'bracket size $size (from
$round1 round-1 matches) is not a power of two'`.

**Tests.** Two new cases in `snapshot_test.dart`'s elimination group: empty
`matches` list → `SnapshotError` containing `'no round-1 matches'`; three
round-1 matches (`size == 6`) → `SnapshotError` containing `'not a power of
two'`.

### 5. Minor — a `RuleBracketSize` snapshot test

Task 7's own tests only exercised `FixedBracketSize` (the ALTYN ORDA preset
uses `bracket_size: {kind: fixed, size: 32}`); `advanceCount`'s `RuleBracket
Size.resolve(participants)` path had no coverage.

**Test.** New case in `snapshot_test.dart`'s qualification group: a copy of
the puta discipline with `bracket_size` replaced by `{kind: rule, rule:
[{size: 16, lte: 8}, {size: 32}]}` (via a new `_withBracketSize` helper that
rebuilds the params without mutating the shared, cached `altynOrdaPreset
Drafts` object — `_withoutBracket` already had to do the same for the same
reason). A 6-entry field resolves to `advanceCount == 16`; a 12-entry field
to `32`.

### Self-review (fix round 1)

- Re-read `task-9-brief.md`'s ruling text and matched `ProjectionSet`'s new
  doc comment to it, so a reader doesn't have to cross-reference to see
  they agree.
- Confirmed the `proj_guard` trigger only special-cases `current_user =
  'nysana_worker'` (`roles_worker.sql`), so the new IT test's `admin`
  (`postgres` superuser) connection can insert directly without a `proj_
  begin` — didn't have to add lease/epoch machinery to a test that isn't
  about fencing.
- Checked that the existing `'no bracket stage in discipline params'`
  elimination test still throws for that reason and not the new round-1
  check — it does (`bracket == null` is checked, and throws, before the
  round1 count is ever computed).
- Ran `dart test test/unit`/`test/it` (whole directories, not just touched
  files) after every edit, and `npx supabase db reset && npx supabase test
  db` once at the end — clean.
- No stray debug output; no leftover broken-on-purpose edits.

**Concerns carried over from the original report, still open:** `proj_
match.live`'s shape, `proj_team_standing.breakdown`'s shape, and the
`proj_bracket_slot` position-encodes-side design are unchanged by this fix
round (not in scope of the five items) and still worth a second look from
whoever consumes these tables. `ElimSnap.feeding`/`AggregateSnap.sources`
are still always empty from `buildSnapshot` itself (Task 7's scope
boundary) — `fold.dart`'s side of that contract is exercised directly by
tests, as before.
