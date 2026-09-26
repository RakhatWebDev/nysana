# Task 11 report (subproject 3: NysanaLive worker)

Branch `feat/worker`, repo `/home/user/nysana`. Commits, in order:

- `ed075cf` fix(worker): transient db errors in cross-stage reads retry
  (two carried Task 10 review items)
- `8a2d0c5` feat(worker): recompute queue with official-change reports
  (Task 11)

Final gate, run once after both commits (from `server/worker` unless noted):

```
export PATH=/opt/dart-sdk/bin:$PATH
dart format --output=none --set-exit-if-changed .   # 28 files, 0 changed
dart analyze --fatal-infos                           # No issues found!
dart test test/unit                                  # 71 tests, all passed
dart test test/it                                    # 26 tests, all passed
```
```
cd /home/user/nysana
npx supabase db reset                                 # Finished supabase db reset
npx supabase test db                                   # Files=25, Tests=865, Result: PASS
```

---

## Commit 1 — `fix(worker): transient db errors in cross-stage reads retry`

Two carried minors from the Task 10 review:

**(a)** `loop.dart`'s `_computeProjectionSet` (the `buildSnapshot` +
cross-stage assembly + `foldStage` `try`) caught `on Object`, which silently
turned a database/connection exception raised by a store read *during*
cross-stage assembly (`_withCrossStageData`'s qualification/elimination
`stageInputs` lookups) into a `ProjectionSet.error` row — exactly the kind of
transient DB error that §12 says must instead go the per-tournament retry
path (cursor withheld), the same as a top-level `writeStage` failure. Only
`SnapshotError` (bad discipline/team-standing params — pure, no I/O) should
become an error row; `foldStage` itself already catches every core exception
internally and can never throw past its own `try`, so narrowing the outer
catch to `on SnapshotError` is exactly the fix — nothing else can legitimately
reach it except a propagating DB error, which now does exactly that.

Renamed/moved `WorkerLoop._computeProjectionSet` to a top-level
`loop.computeProjectionSet(store, inputs, stages, {required coreVersion})`
while I was in there (needed by Task 11 for reuse anyway — see below), with
`_withCrossStageData`/`_qualificationRef`/`_find` (renamed `_findStage`)
alongside it as top-level helpers taking `store` explicitly.

**(b)** The error-row computation (`own` events → max `seq`/
`stage_event_no`) was duplicated: `fold.dart`'s private `_ownEvents`/
`_computedAtSeq`/`_computedAtStageEventNo` (used inside `foldStage`'s own
catch) and `loop.dart`'s private `_errorProjectionSet` (used when the failure
happens *before* `foldStage` runs) computed the same thing independently.
Exported one helper, `fold.errorSetFor(stageId, admitted, error, stack,
{required coreVersion})`, used in both places; `loop.dart`'s private copy is
gone.

**Test (`test/unit/loop_test.dart`).** A `_FlakyCrossStageStore` wraps
`MemoryStore` and throws a plain `Exception` from `stageInputs` for a chosen
stage id, once. Scenario: a qualification stage `q` whose events are already
"processed" (cursor pre-set past them via `advanceCursor`, so `q` is never
directly dirty itself), and a bracket stage `e` with one new `stage.started`
event (directly dirty). `_writeStage('e', ...)` reads `e`'s own inputs
directly (outside the `try`, unaffected), then `computeProjectionSet`'s
`_withCrossStageData` looks up `q`'s `stageInputs` for `ElimSnap.feeding` —
the store throws there. First `iterate()`: no write at all for `e` (not even
an error row), cursor stays at the pre-set position. Second `iterate()`
(store no longer throws): `e` is retried, folds successfully, writes, cursor
advances.

### TDD evidence (commit 1)

RED — reverted the catch clause back to `on Object catch` (the pre-fix
shape) and ran the new test:
```
dart test test/unit/loop_test.dart -n "a DB/connection error"
```
```
Expected: empty
  Actual: [(int, StageWrite):(1, Instance of 'StageWrite')]
```
(a write happened — the DB error was silently absorbed into an error row
instead of propagating, exactly the bug being fixed). Reverted — GREEN:
`dart test test/unit/loop_test.dart` → 6/6 passed.

I did not force a separate RED for (b) (the `errorSetFor` export/dedup): it
is a pure refactor with no behavior change — `fold_test.dart`'s existing
"exceptions become an error-only ProjectionSet" case (asserting exact
`computed_at_seq`/`computed_at_stage_event_no` values) already pins the
formula on the `foldStage` side, and passed unchanged throughout.

---

## Commit 2 — `feat(worker): recompute queue with official-change reports`

### What I implemented

`lib/src/recompute.dart` (new): `final class RecomputeQueue` with three
public methods, all built on the shared `loop.computeProjectionSet` (moved
there by commit 1's refactor) rather than a second copy of the
snapshot+cross-stage+fold pipeline — "reuse the loop's per-stage refold
machinery … rather than duplicating", per the dispatch.

1. **`Future<bool> recomputeStep(Duration budget)`** — the brief's named
   interface. `_store.claimRecomputeJob()` (one `update … for update skip
   locked` on `status = 'queued'`, `priority desc, created_at`); `false` if
   the queue is empty. On a claimed job: `job.scope['force'] == true &&
   job.scope['reason'] is String` decides whether an archived tournament
   still gets written (§9's `scope.force`/`scope.reason`, a field of the
   job's own `scope` jsonb — not the same-named `recompute_job.reason`
   column, which is `RecomputeJob.reason`); every stage id in `scope`
   (`_stageIdsOf`, below) is refolded through `computeProjectionSet`,
   compared against `currentProjections` on **only** the official columns
   (`proj_standing.rank/qualified/seed`, `proj_match.winner_entry`,
   `proj_final_ranking.place` — §5 п.7/§9), written through
   `WorkerStore.writeStage` (same `proj_begin(epoch)` path as the live loop)
   unless the tournament is archived (`closed`/`archived`) and not forced,
   and the job is marked `done` with `report = {'changes': [...]}` (a
   non-empty list logs `level=alarm` — the `recompute_report`). Any
   exception other than `StaleEpoch` marks the job `failed` with
   `report.error`. A `StaleEpoch` is **not** caught into `report.error` — it
   propagates out of `recomputeStep` unmodified, exactly like
   `WorkerLoop._iterateTournament`'s own handling (§4): the job is left
   `running` rather than falsely reported as `failed` by a process whose
   lease is already gone (see Concerns — this is a real caught-in-self-review
   bug, not a hypothetical, see TDD evidence below).
2. **`Future<void> checkCoreVersion(String tournamentId)`** (§3, not
   individually named in the brief's one interface signature, but described
   in the same paragraph: "смена `coreVersion`… → задание… на все открытые
   этапы турнира… прежде чем обновить `worker_cursor.core_version`"): if
   `cursorCoreVersion(tournamentId) != coreVersion` (and not `null` — an
   untouched tournament has nothing to compare against), enqueues one
   `core_version` job on `openStagesOf(tournamentId)` (stages with an active
   `stage.started`), then updates `worker_cursor.core_version` (through
   `proj_begin(epoch)`, `setCursorCoreVersion`). The actual refold of those
   stages happens later, through the ordinary queue/`recomputeStep` — every
   projection row carries its own `core_version` already (§3), so there is
   no correctness reason to block on refolding synchronously here.
3. **`Future<void> selfCheck()`** (§9, likewise described in the same
   paragraph, not a named interface): picks `randomOpenStage()`, refolds it
   from scratch, and compares against `currentProjections` via `_stale` —
   which reuses `projection.diffStage`'s own upsert/delete formula for every
   table but `proj_stage_status` (which `diffStage` never diffs against
   `current` at all, by design — see `projection.dart`), so `flags`/`error`
   are compared directly against the fresh fold's own status row. A
   mismatch enqueues a `self_check` job and logs `level=alarm`. Counting
   "every `selfCheckEvery` iterations" is the caller's job (`main`, Task 14,
   via `WorkerConfig.selfCheckEvery`) — this method is one check.

`lib/src/loop.dart`: `computeProjectionSet` and its helpers made top-level
(see commit 1) so `recompute.dart` can call the exact same function
`WorkerLoop` uses — no second cross-stage-assembly implementation exists
anywhere in the package.

`lib/src/store.dart`: `RecomputeJob` (`id`/`scope`/`reason`) and nine new
`WorkerStore` methods: `claimRecomputeJob`, `completeRecomputeJob`,
`failRecomputeJob`, `enqueueRecomputeJob`, `tournamentStatus`,
`cursorCoreVersion`, `setCursorCoreVersion`, `openStagesOf`,
`randomOpenStage`.

`lib/src/pg_store.dart`: SQL for all nine — `claimRecomputeJob` is exactly
the brief's own `update … where id = (select … for update skip locked limit
1) returning …`; `setCursorCoreVersion` wraps `proj_begin(epoch)` around a
plain `update worker_cursor set core_version = …` (leaves `cursor_tx`/
`cursor_seq` untouched); `openStagesOf`/`randomOpenStage` filter on
`stage.started_at is not null` (§6's own definition of "an active stage" —
there is no `archived` stage lifecycle, only a `tournament.status`, so
"open" here means "has data to fold", not a `stage_lifecycle` value).

`test/support/memory_store.dart`: mirrors all nine methods over a plain
`List<Map<String, Object?>>` job queue (`jobs`, tests seed/read it directly,
same style as `writes`) and the existing `_coreVersions` map (already
written by `advanceCursor`, now also read back).

### Tests

**Unit (`test/unit/recompute_test.dart`, `MemoryStore`, 11 cases).**
1. The report lists only official-field changes (`rank` for both entries)
   when a real qualification refold is compared against a hand-built
   "current" with both `rank`s *and* an unrelated `total` different — the
   `total` difference never appears in `report.changes`, even though the
   real write still carries the correct new `total` (the report narrows
   what is *shown*, not what is written).
2. A cosmetic-only refold (official fields identical to what a fresh fold
   gives) produces an empty `changes` list.
3. An archived tournament (`closed`/`archived`) without `scope.force` does
   not write (`store.writes` stays empty) but the job still reaches `done`
   with a (non-empty, since it's the very first fold) report.
4. The same archived tournament, with `scope.force: true` and a
   `scope.reason`, does write.
5. An empty queue: `recomputeStep` returns `false`, touches nothing.
6. **A `StaleEpoch` from `writeStage` propagates out of `recomputeStep`
   unmodified** (not turned into `report.error`), leaving the job `running`
   — see TDD evidence, this is where the self-review catch above is pinned.
7–9. `checkCoreVersion`: a stale version enqueues a `core_version` job on
   the tournament's open stages and bumps the cursor version; a matching
   version does nothing; a tournament the worker never touched (no
   `worker_cursor` row) does nothing.
10–11. `selfCheck`: a from-scratch refold that disagrees with "nothing
   recorded yet" enqueues a `self_check` job and logs an alarm; a refold
   that matches exactly what an earlier recompute actually wrote (built by
   running one real recompute pass first and seeding its own output back as
   "current", including its `proj_stage_status` row — the most faithful way
   to build a "matches a real fold" fixture without hand-guessing the
   core's row shapes) enqueues nothing.

**IT (`test/it/recompute_test.dart`, real Postgres, 2 cases).**
1. **The brief's named scenario**: `u_td` approves rules
   (`params_validated_hash` set directly via SQL — same technique
   `rules_quarantine.test.sql` uses, the hash is only compared for equality,
   never actually verified cryptographically), then `u_td` and `u_hj` each
   sign `rules.reapproval_signed` (both are in the world's default
   `reapproval.signer_roles`) — the ingest trigger's own
   `apply_rules_quarantine` (§4.6) inserts the `recompute_job` (`reason =
   'rules_reapproved'`, `priority = 100`, `scope.stages` listing both `s1`
   and `s2` of the discipline) once the second distinct signer signs. One
   `RecomputeQueue.recomputeStep()` against a real `PgStore` claims it,
   folds `s1` (started via `tests.force_start`, gets a real
   `proj_stage_status` row) and skips `s2` (never started, §6, no crash),
   and the job reaches `status = 'done'` with a `report`.
2. **Live-vs-queue ordering**: three cheap `operator`-reason jobs
   (`scope.stages: []`) are inserted directly by SQL ahead of a judge's
   `score.entered` on a real stage. `WorkerLoop.iterate()` then
   `RecomputeQueue.recomputeStep()`, called once each in that order:
   `proj_unit_score` for the live event is present afterward (`iterate()`
   ran first and completed), and the total `queued` count in
   `recompute_job` dropped by **exactly one** (not three) — one
   `recomputeStep` call does not drain a long backlog, so a long queue
   cannot delay the next iteration's live work. (The count is a
   before/after delta over the whole table, not a check that one of *this
   test's own* three jobs specifically was taken — see Self-review below,
   this was a real flakiness bug I found and fixed while iterating on the
   test itself.)

### TDD evidence (commit 2)

**Official-only report.** RED: temporarily added `'total'` to
`_officialColumns['proj_standing']`. `dart test test/unit/recompute_test.dart
-n "the report lists only official fields"`:
```
Expected: false
  Actual: <true>
```
(the unofficial `total` difference leaked into the report). Reverted —
GREEN: full file → 11/11 passed.

**Archive without force.** RED: temporarily changed the write guard from
`if (!archived || force)` to `if (true)`. `dart test
test/unit/recompute_test.dart -n "an archived tournament without scope.force"`:
```
Expected: empty
  Actual: [(int, StageWrite):(1, Instance of 'StageWrite')]
```
(a write happened despite the archive rule). Reverted — GREEN: full file →
11/11 passed.

**`StaleEpoch` not swallowed (the self-review catch).** My first draft of
`recomputeStep` had a single `on Object catch` around the whole job, which
would have turned a `StaleEpoch` from `writeStage` into `report.error` +
`status = 'failed'` — exactly the zombie-worker-keeps-running bug
`global-constraints.md`'s Review Focus #2 is about ("зомби-воркер не
пишет… процесс выходит с кодом 3"), just one call site later than
`WorkerLoop`. RED: removed the `on StaleEpoch { rethrow; }` clause (the
draft's actual shape) and ran the "zombie worker" test:
```
Expected: throws <Instance of 'StaleEpoch'>
  Actual: <Closure: () => Future<bool>>
   Which: returned a Future that emitted <true>
```
(the exception was swallowed, the job silently marked `failed` instead of
the process exiting). Reverted to the fixed shape (`on StaleEpoch { rethrow;
}` before the generic catch, same order as `WorkerLoop._iterateTournament`)
— GREEN: full file → 11/11 passed.

I did not force a separate RED for `checkCoreVersion`/`selfCheck`'s four
cases or either IT test: each fails immediately against the obvious wrong
implementation (skip the version check entirely, skip the staleness check
entirely, no `recompute_job` insert at all, drain the whole queue in one
call) — the three RED runs above are the ones a subtly-wrong implementation
would most plausibly still pass (a report that shows one field too many, a
guard with the condition flipped/dropped, and a catch clause ordered wrong),
matching the bar Tasks 9–10's own reports used.

### Files changed

- `server/worker/lib/src/fold.dart` (`errorSetFor` exported, used by
  `foldStage`'s own catch)
- `server/worker/lib/src/loop.dart` (`computeProjectionSet` and its helpers
  moved to top-level; catch narrowed to `SnapshotError`)
- `server/worker/lib/src/recompute.dart` (new)
- `server/worker/lib/src/store.dart` (`RecomputeJob`, nine new `WorkerStore`
  methods)
- `server/worker/lib/src/pg_store.dart` (the nine methods implemented)
- `server/worker/test/support/memory_store.dart` (mirrors the nine methods)
- `server/worker/test/unit/loop_test.dart` (new cross-stage-DB-error test;
  `_FlakyStore`/new `_FlakyCrossStageStore` updated for the grown interface)
- `server/worker/test/it/loop_test.dart` (`_CloseMidWriteStore` updated for
  the grown interface)
- `server/worker/test/unit/recompute_test.dart` (new)
- `server/worker/test/it/recompute_test.dart` (new)

### Deviations from the brief, and why

1. **`checkCoreVersion`/`selfCheck` are my own names — the brief's
   "Interfaces" section names only `recomputeStep`.** The same paragraph
   describes both behaviors in full (§3's core-version job, §9's
   self-check), and Task 11's own title is "Пересчёт **и версия ядра**" —
   leaving either unimplemented would leave the task's own title half done.
   Neither is wired into a poll loop here (that is `main`'s job, Task 14,
   which does not exist yet) — each is a single, testable operation the
   future main loop calls on its own schedule (`checkCoreVersion` per
   tournament, `selfCheck` every `selfCheckEvery` iterations).
2. **`computeProjectionSet` moved out of `WorkerLoop` into a top-level
   function in `loop.dart`, exported.** The brief's own instruction (dispatch
   text, not the brief file) says to reuse the loop's per-stage refold
   machinery "rather than duplicating it" — the only way to do that without
   copying `_withCrossStageData`/`_qualificationRef`/`_find` into
   `recompute.dart` verbatim is to make the loop's version callable from
   outside `WorkerLoop`. `WorkerLoop` itself is unchanged in behavior — its
   `_writeStage` just calls the (now top-level) function instead of a
   private method of the same body.
3. **`recomputeStep`'s `budget` parameter is accepted but not enforced
   mid-job.** See Concerns.
4. **`RecomputeJob.scope`'s `force`/`reason` fields and the `stages` list's
   two shapes (`[stageId, …]` vs `[{'stage_id': …, …}, …]`) are my own
   design**, since only the `rules_reapproved` shape is fixed by an existing
   trigger (`nysana_private.apply_rules_quarantine`, read directly rather
   than guessed) — `core_version`/`self_check`/`operator` scopes are
   otherwise unconstrained by anything already committed. `_stageIdsOf`
   accepts both shapes so a future `operator` SQL insert can use whichever
   is more convenient.
5. **`openStagesOf`/`randomOpenStage`'s "open" = `stage.started_at is not
   null`**, not a `stage_lifecycle` value — checked `stage_lifecycle`'s
   actual enum (`'open' | 'validated' | 'certified' | 'published'`,
   `20260924000300_structure.sql`) directly: filtering on
   `lifecycle = 'open'` would *exclude* stages that reached `validated`/
   `certified`/`published` but might still need a `core_version` recompute,
   which is the opposite of what §3 wants. "Has data to fold" (§6's own
   definition of an active stage) is the reading that actually serves the
   feature's purpose.

### Self-review

- Read the Task 10 review ruling's exact wording twice more before writing
  the fix commit's narrowed catch, and matched it to `foldStage`'s actual
  behavior (it never throws past its own `try`) rather than assuming.
- **Found and fixed the `StaleEpoch`-swallowed-into-`report.error` bug
  described above** by re-reading `WorkerLoop._iterateTournament`'s own
  `on StaleEpoch { rethrow; } on Object catch { … }` ordering side by side
  with my first draft of `recomputeStep` and noticing the two didn't match —
  added the same ordering, then wrote the regression test in this report's
  TDD evidence to pin it, rather than trusting the fix without a RED/GREEN
  pair.
- **Found and fixed test flakiness in the "live vs. queue" IT test**: my
  first version tagged its own three seed jobs and asserted exactly two of
  *them* remained queued after one `recomputeStep` call. Since
  `recompute_job` has no per-test isolation (nothing resets it between
  `dart test` invocations, unlike a pgTAP test's own rolled-back
  transaction) and `claimRecomputeJob` orders by `priority desc,
  created_at` — oldest first among equal priority — a leftover `queued` row
  from an *earlier* run of the same file (older `created_at`) gets claimed
  ahead of the current run's own fresh rows every time, so the tag-specific
  assertion failed on the second and later runs of the same file even
  though the code was correct. Rewrote it as a before/after delta over the
  *total* `queued` count (still seeded with the same three jobs to
  guarantee "a long queue" exists, still tagged, but only for
  `addTearDown` cleanup, not for the assertion) — verified by running the
  file five times in a row without a `db reset` between runs, all green,
  before moving on. This is the reason the final gate above runs `db reset`
  before the last verification pass — to start the report's own numbers
  from a clean table.
- No worker logic performs core computation — `recompute.dart` only
  orchestrates reads (`stageInputs`, `stagesOfTournament`,
  `currentProjections`), calls the shared `computeProjectionSet`/
  `diffStage` (both already-reviewed), and does its own field-level
  comparison for the *report* (a pure Dart map diff over already-computed
  rows, not a recount) plus straightforward Dart `Set`/`List` bookkeeping.
- Checked `recompute_job`'s actual grants (`20260924002200_roles_worker.sql`:
  `nysana_worker` has `insert, update, delete` on it, `for all using(true)`
  — no `proj_guard` trigger on this table, unlike the `proj_*`/
  `worker_cursor` tables) before assuming `claimRecomputeJob`/
  `completeRecomputeJob`/`failRecomputeJob`/`enqueueRecomputeJob` don't need
  `proj_begin` — only the actual projection writes (`writeStage`, reused
  as-is) and the `worker_cursor.core_version` update
  (`setCursorCoreVersion`) do.
- Checked `apply_rules_quarantine`'s exact `recompute_job` insert
  (`20260924001600_ingest_rules_quarantine.sql`) directly for the
  `rules_reapproved` scope's real shape, rather than guessing it, before
  writing `_stageIdsOf` and the IT test's assertions on it.
- Ran `dart test test/unit`/`test/it` as whole directories (not just the
  new/changed files) after every change; ran the IT recompute file five
  times back-to-back without a `db reset` between runs while chasing the
  flakiness above; ran `npx supabase db reset && npx supabase test db`
  twice (mid-way and at the end) — `Result: PASS` (865/865) both times,
  confirming no regression (this task adds no migration).
- No stray `print`/debug output; every RED edit above was reverted
  immediately after capturing its failure and re-verified against `git
  diff --stat` showing no leftover diff, then re-confirmed GREEN.

### Concerns

- **`recomputeStep`'s `budget` parameter is accepted but not enforced
  mid-job.** A job's `scope.stages` list is processed to completion in one
  call regardless of elapsed time, because `recompute_job` has no
  per-stage progress column and `claimRecomputeJob` only ever picks up
  `status = 'queued'` rows — a job left partway through (`status =
  'running'`) if I *did* bail out early on budget would never be resumed by
  any future call, silently stalling forever. In practice every job's scope
  observed so far (`rules_reapproved`'s own trigger, this task's tests) is a
  handful of stages, so the per-call cost is small; if a future `operator`
  insert or `core_version` job (whose `scope.stages` spans an entire
  tournament) turns out large enough for `budget` to matter in practice,
  the fix belongs together with adding real per-job progress tracking (a
  `scope.done_stage_ids` column or similar), not a bare early-`break`.
- **A `recompute_job` left `running` by a `StaleEpoch` (the new main process
  taking over mid-job) has no automatic recovery path** — same shape as the
  `budget` concern above, and for the same underlying reason
  (`claimRecomputeJob` never reclaims `running` rows). The row is not lost
  (an operator can see it and requeue it by hand), and it does not risk
  writing wrong data (the interrupted `writeStage` call itself rolled back,
  same guarantee `WorkerLoop`'s own zombie handling relies on) — but nothing
  in v1 requeues it automatically. Worth a look alongside `/health`'s
  `recompute_queued` metric (Task 14) — a `running` job with no matching
  live worker for longer than a lease cycle is exactly the kind of thing an
  operator dashboard should surface.
- Carried over, untouched by this task: `proj_match.live`'s shape,
  `proj_team_standing.breakdown`'s shape, the `proj_bracket_slot`
  position-encoding, and the drain loop's per-tournament fairness bound
  inside one `iterate()` call (flagged by Task 10) are all still open items
  for whoever's task or review touches them next.

---

## Fix round 1

Review found 3 Important issues plus one Minor. One commit:
`fix(worker): recompute cursor, budget and job recovery`.

Final gate, run once after the fix commit:

```
export PATH=/opt/dart-sdk/bin:$PATH
dart format --output=none --set-exit-if-changed .   # 28 files, 0 changed
dart analyze --fatal-infos                           # No issues found!
dart test test/unit                                  # 77 tests, all passed
dart test test/it                                    # 28 tests, all passed
```
```
cd /home/user/nysana
npx supabase db reset                                 # Finished supabase db reset
npx supabase test db                                   # Files=25, Tests=865, Result: PASS
```
(Docker/dockerd was down at the start of this round — started it, waited for
the `supabase_db_nysana` container to accept connections, then ran the gate
above.)

### 1. `proj_stage_status.cursor_tx/cursor_seq` could make `stage_fresh` false

`_recomputeStage` set the written cursor to `currentCursor(tournamentId) ??
Cursor('0', 0)`. Two bugs in one: an absent `worker_cursor` row (a
tournament the live loop never touched, or a stage recomputed before it)
fell back to `Cursor('0', 0)`, and any real event has `(tx_id, seq) >
(0, 0)` — `nysana_private.stage_fresh` (`20260924001500_ingest_lifecycle
.sql`) would then read the freshly recomputed stage as permanently stale
(its own first check: any admitted/quarantined event of the stage with
`(tx_id, seq) > (cursor_tx, cursor_seq)` means "not fresh"). Separately,
even a present `worker_cursor` isn't necessarily *this stage's* right
answer — it is the *tournament's* last-read position, which could be
behind what this specific recompute just read if, e.g., this is the very
first fold this stage has ever had.

Fix: `cursor = max(worker_cursor if present, max (tx_id, seq) among
`inputs.events` — the stage's own admitted events this fold actually
read)`, compared through `Cursor`'s own ordering. This is "not worse than"
either source: not worse than what the tournament already knows, and not
worse than what this recompute itself just read. Added `_maxCursorOf`
(loops `inputs.events`, each already carrying a `.cursor` getter).

**Tests.** Unit (`test/unit/recompute_test.dart`): (a) no `worker_cursor`
row — the written cursor is the max over the stage's own two events, not
`Cursor(0, 0)`; (b) a `worker_cursor` already ahead of the stage's own max
(simulating other stages having moved it further) is not moved backwards.
IT (`test/it/recompute_test.dart`): a stage recomputed via
`RecomputeQueue.recomputeStep` with **no** `WorkerLoop.iterate()` ever
run for that tournament (so no `worker_cursor` row exists at all) —
`select nysana_private.stage_fresh(stage_id)` reads `true` afterward.

RED: reverted to the old `?? Cursor('0', 0)` fallback and ran the unit
test:
```
Expected: Cursor:<Cursor(1, 2)>
  Actual: Cursor:<Cursor(0, 0)>
```
Reverted to the fix — GREEN: `dart test test/unit/recompute_test.dart` →
17/17 passed.

### 2. `budget` was unused

`recomputeStep(Duration budget)` accepted `budget` but never read it — a
job with a long `scope.stages` list would run to completion in one call
regardless of elapsed time, exactly the "recompute can starve live
input" risk Review Focus #5 is about, just moved from "per tournament"
(Task 10's concern) to "per job".

Fix: `RecomputeQueue` takes an injectable `Stopwatch Function()? stopwatch`
(defaults to `Stopwatch.new`) — the per-stage loop in `recomputeStep`
starts one via this factory and checks `sw.elapsed` after each stage
completes. If there is at least one stage left **and** the budget is
already exceeded, the loop stops there: the job is completed with the
partial `report.changes` (only what was actually folded/written so far)
plus `report.continued_as`, and a new job is enqueued with the *same*
`reason`/`priority` and the *same* `scope` except `stages`, which is cut
down to whatever's left (`{...job.scope, 'stages': remaining}` — a single
key replacement, so `scope.force`/`scope.reason` for an archived
tournament survive the split untouched, and `rules_reapproved`'s own
`{'stage_id': …, 'lifecycle_before': …}` entries for the remaining stages
keep their original shape, not flattened to bare ids). `RecomputeJob`
gained a `priority` field (needed to carry it into the continuation);
`enqueueRecomputeJob` now returns the new job's id (needed for
`continued_as`).

**Test.** Unit, with a `_FakeStopwatch` (a plain `Stopwatch` subclass whose
`elapsed` is a fixed `Duration` the test sets — no `sleep`, fully
deterministic): a two-stage job, `budget = 1ms`, a fake stopwatch reporting
`1s` elapsed on every read. After one `recomputeStep` call: only stage one
was folded/written; the original job is `done` with a one-entry
`report.changes` and a `report.continued_as`; a new job exists, `queued`,
same `reason`/`priority`, `scope.stages == ['q2']`. A second test (fake
stopwatch always `Duration.zero`) confirms a budget that's never exceeded
still processes every stage in one call with no continuation job — the
split path doesn't fire spuriously.

RED: disabled the budget-exceeded branch (`if (false && stagesLeft > 0 &&
sw.elapsed > budget)`) and ran the split test:
```
Expected: an object with length of <1>
  Actual: [(int, StageWrite):(1, ...), (int, StageWrite):(1, ...)]
   Which: has length of <2>
```
(both stages ran in one call, no split). Reverted — GREEN: full file →
17/17 passed.

### 3. `recompute_job` rows stuck `running` after a takeover/crash

`claimRecomputeJob` only ever claims `status = 'queued'`, so a job a
previous main process left `running` (lease taken over, or the process
crashed) could never be picked up again by anyone.

Fix: `WorkerStore.requeueRunningJobs()` — a plain `update … set status =
'queued' where status = 'running' returning id`, count of affected rows
returned. Implemented on `PgStore` (SQL above) and `MemoryStore` (loop over
`jobs`). Added a line to `task-14-brief.md`'s contract: `main` calls
`requeueRunningJobs()` right after lease acquisition (the epoch bump),
before the first `checkCoreVersion`/`recomputeStep` — matches this
same reasoning (a job left over from *this* process's own previous
lease-holding period, or another instance's, is indistinguishable and
both need requeuing at exactly that point).

**Tests.** Unit: four seeded jobs (`running`×2, `queued`, `done`) —
`requeueRunningJobs()` returns `2`, the two `running` ones become `queued`,
the other two are untouched. IT: one row inserted directly with
`status = 'running'`, `store.requeueRunningJobs()` (through a real
`PgStore`) returns `>= 1` (not exactly `1` — shared-table caution, same
lesson as the "long queue" IT test's before/after-delta redesign in the
original Task 11 report) and the row itself reads back `queued`.

RED: temporarily made `MemoryStore.requeueRunningJobs()` a no-op returning
`0`. `dart test test/unit/recompute_test.dart -n "returns running jobs"`:
```
Expected: <2>
  Actual: <0>
```
Reverted — GREEN: full file → 17/17 passed.

### Minor — a partial multi-stage failure was hiding real writes

When a multi-stage job's *n*-th stage throws (any exception but
`StaleEpoch`), the stages before it had already been folded and written —
those rows are real. The original `on Object catch` called
`failRecomputeJob(job.id, error.toString())` with no `changes`, so
`report.changes` for a `failed` job was always empty, hiding evidence of
what actually happened to the tournament's data.

Fix: `failRecomputeJob` gained an optional `changes` parameter
(`report = {'error': …, 'changes': …}`); `recomputeStep`'s catch now passes
the `changes` accumulated before the exception, and logs `level=alarm` for
them separately from the "recompute job failed" alarm, if non-empty.

**Test.** Unit: a two-stage job, a `_FailOnNthWriteStore` that throws a
plain `Exception` from `writeStage` on the second call (first stage's
write goes through the real `MemoryStore`, second is intercepted). After
`recomputeStep`: exactly one write happened (`stageId == 'q1'`); the job
is `failed`, `report.error` is set, and `report.changes` has exactly one
entry for `q1`.

RED: temporarily dropped `changes: changes` from the `failRecomputeJob`
call in the catch block. `dart test test/unit/recompute_test.dart -n "a job
that fails on its second stage"`:
```
Expected: an object with length of <1>
  Actual: []
```
Reverted — GREEN: full file → 17/17 passed.

### Files changed (fix round 1)

- `server/worker/lib/src/recompute.dart` (cursor fix, budget/continuation,
  partial-failure report)
- `server/worker/lib/src/store.dart` (`RecomputeJob.priority`,
  `enqueueRecomputeJob` returns the new id, `failRecomputeJob` takes
  `changes`, new `requeueRunningJobs`)
- `server/worker/lib/src/pg_store.dart` (the above implemented in SQL)
- `server/worker/test/support/memory_store.dart` (mirrors the above)
- `server/worker/test/unit/loop_test.dart`,
  `server/worker/test/it/loop_test.dart` (their `WorkerStore` test doubles
  updated for the grown interface — no behavior change)
- `server/worker/test/unit/recompute_test.dart` (11 new cases across the
  three fixes and the minor)
- `server/worker/test/it/recompute_test.dart` (2 new cases:
  `stage_fresh`, `requeueRunningJobs`)
- `.superpowers/sdd/2026-09-25-nysana-worker/task-14-brief.md` (one line:
  `requeueRunningJobs()` after lease acquisition, before the first
  `checkCoreVersion`/`recomputeStep`)

### Self-review (fix round 1)

- Read `nysana_private.stage_fresh`'s actual SQL
  (`20260924001500_ingest_lifecycle.sql`) directly before designing the
  cursor fix, rather than assuming what "fresh" checks — its first branch
  (`(l.tx_id, l.seq) > (p.cursor_tx, p.cursor_seq)` over every
  accepted/quarantined event of the stage) is exactly what
  `_maxCursorOf(inputs.events)` needs to dominate, since `inputs.events`
  is already every currently-admitted event of that stage
  (`admittedEventsOfStage`, no `after` cursor).
- Confirmed `Cursor`'s ordering (`compareTo`/`>`) is a real total order
  across differing `tx_id`s (already exercised by `readAbove`/the live
  loop) before relying on `tournamentCursor > stageCursor` to pick the
  larger of two cursors from unrelated reads.
- Re-verified all three RED/GREEN pairs plus the Minor's with
  `git diff --stat` after every revert, confirming no leftover diff before
  moving to the next fix — same discipline as the original Task 11 report.
- Ran `dart test test/it/recompute_test.dart` three times back-to-back
  without a `db reset` between runs (the "long queue" test's own
  before/after-delta design, kept from the original report, needs this to
  stay green) before the final full-suite verification.
- Ran the full `dart test test/unit` (77) and `dart test test/it` (28)
  suites, not just the changed files, plus `npx supabase db reset &&
  npx supabase test db` (865/865, `Result: PASS`) once at the end.
- No stray `print`/debug output; every probe edit (the `if (false && …)`
  guard, the no-op `requeueRunningJobs`, the dropped `changes:` argument,
  the reverted cursor fallback) was undone immediately after capturing its
  RED output.

### Concerns (fix round 1)

- The continuation job created when a budget cuts a multi-stage job short
  does not track *why* it was split beyond its own existence — an operator
  looking only at the continuation row has no direct pointer back to the
  job it continues (the *original* job's `report.continued_as` points
  forward, nothing points backward). Not worth a schema change for v1
  (`recompute_job` has no free column for it without a migration, which is
  out of scope for a Dart-only fix round), but worth a `scope.continues`
  field if this ever needs a migration for another reason anyway.
- `requeueRunningJobs()` is a blunt instrument: it requeues *every*
  `running` job in the table, including one a **different, still-live**
  worker instance might legitimately be mid-processing at the exact moment
  `main` calls it right after acquiring the lease. In practice this race is
  extremely narrow (the old instance's next write attempt would hit
  `stale_epoch` and exit before finishing anyway, per §4, and
  `claimRecomputeJob`'s `for update skip locked` still prevents two
  processes from working the *same* row concurrently even if both think
  it's `queued`), but it means a job can theoretically be picked up twice
  in quick succession (once by the dying old instance, once by the new one
  after the requeue) — both writes are individually safe (idempotent
  full refolds through the same `writeStage`/`diffStage` path), just
  possibly redundant. Not fixed here since it needs either a fencing token
  on `recompute_job` rows or accepting the redundant-work cost, which is a
  design call for whoever owns `main`'s exact startup sequencing (Task 14).
