# Task 12 & 13 report (subproject 3: NysanaLive worker)

Branch `feat/worker`, repo `/home/user/nysana`. Commits, in order:

- `7b0329c` chore(worker): assert continuation stage alignment
  (deferred minor carried from the Task 11 report)
- `8c0a5bd` feat(worker): discipline params validation (Task 12)
- `7c57a72` feat(worker): protest mirror projection (Task 13)

Final gate, run once after all three commits (from `server/worker` unless
noted):

```
export PATH=/opt/dart-sdk/bin:$PATH
dart format --output=none --set-exit-if-changed .   # 32 files, 0 changed
dart analyze --fatal-infos                           # No issues found!
dart test test/unit                                  # 77 tests, all passed
dart test test/it                                    # 34 tests, all passed (run twice, no reset between — stable)
```
```
cd /home/user/nysana
npx supabase db reset                                 # Finished supabase db reset
npx supabase test db                                   # Files=25, Tests=865, Result: PASS
```

---

## Commit 0 — `chore(worker): assert continuation stage alignment`

Task 11 report's deferred minor: `recompute.dart`'s `_continueJob` slices the
raw `scope['stages']` list by the same index `recomputeStep`'s loop uses to
index into `_stageIdsOf(job.scope)` — correct only if the two lists have
identical length (`_stageIdsOf` silently drops any entry it doesn't
recognize). Added an `assert` comparing the two lengths, with a message that
explains the misalignment risk, right before the `sublist(fromIndex)` call.
No behavior change for any currently-shaped `scope.stages` (all existing
tests still pass unmodified) — this only guards against a *future* scope
shape change silently breaking the continuation-job split.

---

## Task 12 — `feat(worker): discipline params validation`

### What I implemented

`lib/src/params.dart` (new): `final class ParamsCheck` with one public
method, `Future<bool> checkOne(int epoch)` (§10, §5.6 doc addition):

1. `WorkerStore.nextUnvalidatedDiscipline()` — one `tournament_discipline`
   row with `params_validated_hash is null and params_errors is null`
   (`limit 1`, no per-tournament scoping — the brief's own SQL is a plain
   global `select`). `false` if the queue is empty.
2. `core.parseDisciplineParams(row.params)` (the core's actual API behind
   the brief's generic "`validateParams`/`parseDisciplineParams` ядра"
   wording — `parseDisciplineParams` is the one that exists, returning
   `ParamsOk<DisciplineParams>` or `ParamsInvalid<DisciplineParams>`).
3. `ParamsOk` → `WorkerStore.setParamsValidated(epoch, id, params,
   core.paramsHash(params))` — `paramsHash` is `registry.dart`'s own
   pre-existing wrapper around `digestOf` (`String paramsHash(Object? json)
   => digestOf(json)`, already exported by `nysana_core.dart`), so this is
   exactly "хеш = `digestOf(params)` ядра" from the brief, spelled through
   the core's own named entry point rather than calling `digestOf` directly.
   `ParamsInvalid` → `WorkerStore.setParamsErrors(epoch, id, params, [{'path':
   e.path, 'code': e.code, 'message': e.message}, ...])`.

`lib/src/store.dart`: `DisciplineParamsRow` (`id`/`params`) and three new
`WorkerStore` methods — `nextUnvalidatedDiscipline`, `setParamsValidated`,
`setParamsErrors`.

`lib/src/pg_store.dart`:
- `nextUnvalidatedDiscipline`: the brief's own `select id, params from
  tournament_discipline where params_validated_hash is null and
  params_errors is null` plus `limit 1` (a single row per call, matching
  `ParamsCheck.checkOne`'s "one discipline per call" shape).
- `setParamsValidated`/`setParamsErrors`: `proj_begin(epoch)` then `update
  ... set params_validated_hash/params_errors = ... where id = @id::uuid and
  params = @params::jsonb` — the brief's exact conditional-write contract.
  jsonb equality in Postgres compares by parsed value, not text, so this is
  robust to key-order differences between what Dart read and what's
  currently stored.

`lib/src/loop.dart`: `WorkerLoop` now holds a `ParamsCheck(_store)` and
`iterate()` calls `await _paramsCheck.checkOne(epoch)` once, before the
per-tournament loop — "раз за итерацию, до живой свёртки" from the dispatch,
read literally (once per `iterate()` call, not once per tournament — the
underlying query is global, not tournament-scoped, so running it once per
tournament would make no sense).

`test/support/memory_store.dart`: `disciplineParamsById`/`seedDiscipline`,
`paramsValidatedHash`/`paramsErrors` (readable by tests), and the three
`WorkerStore` methods — `setParamsValidated`/`setParamsErrors` compare
`canonicalJson(disciplineParamsById[id])` against `canonicalJson(params)`
before writing, mirroring the SQL `where params = ...` condition exactly
(a `Map` doesn't have useful `==` on its own).

### Migration / grants decision (per the brief's explicit checklist)

Checked `20260924002200_roles_worker.sql` directly before assuming anything
needed a new migration:

- `tournament_discipline` is **not** in the `proj_guard`-protected table list
  (only the `proj_*`/`worker_cursor` tables are, `roles_worker.sql` lines
  38-44) — a plain `update` on it from `nysana_worker` needs no `proj_begin`
  to succeed at the DB level.
- The worker **already has** `grant update (params_validated_hash,
  params_errors) on public.tournament_discipline to nysana_worker` plus
  `create policy worker_validate on public.tournament_discipline for update
  to nysana_worker using (true) with check (true)` — both from
  `20260924002200_roles_worker.sql` (subproject 2, already committed).
  `roles_worker.test.sql`'s own pgTAP test (`update ... set
  params_validated_hash = ... where id = tests.wid('td')`, run as
  `nysana_worker`) already exercises this grant and passes.

**No new migration.** Per global-constraints.md item 4 ("worker works only
as role `nysana_worker`... writes only within a transaction started by
`proj_begin`"), `setParamsValidated`/`setParamsErrors` still open with
`proj_begin(epoch)` regardless of the table not being guard-protected — that
constraint is the worker's own general writing discipline (§4 доп. подпроекта
3: "Каждая пишущая транзакция начинается с `nysana_private.proj_begin
(epoch)`"), not conditional on a specific table's trigger.

### Tests (`test/it/params_test.dart`, real Postgres, 3 cases — as named by
the brief, IT only, no unit test file)

1. **Valid parameters**: a fresh world's discipline gets a real, schema-valid
   qualification-only shape (same shape `loop_test.dart`'s
   `_qualOnlyDiscipline` uses, since `tests.world`'s own default `params =
   '{}'` is invalid). `ParamsCheck.checkOne` (looped — see below) ends with
   `params_validated_hash` a 64-hex-char string and `params_errors` null;
   then `rules.approve` submitted through the real `submit_events` pipeline
   with that exact hash is `accepted` — closing the loop the brief names
   explicitly ("`rules.approve` с этим хешем принимается").
2. **Invalid parameters** (the world's own default `'{}'`): `checkOne` ends
   with `params_errors` a non-empty list, `params_validated_hash` null.
3. **Concurrent change**: seeds valid params, captures that value as "what a
   read would have seen", then changes the real DB row's `params` for real
   (a stand-in for a concurrent actor), then calls `store.setParamsValidated`
   (and separately `setParamsErrors`) directly with the *stale* captured
   params — asserts neither column gets written. This exercises the SQL
   condition itself directly rather than trying to win a real timing race
   against a second process, which would be nondeterministic; the brief's
   own contract is exactly "the write is conditional", which this pins.

**Shared-DB queue caveat, called out in the test file itself:**
`nextUnvalidatedDiscipline` is a *global* queue, not scoped to one
tournament — other IT test files (`loop_test.dart`, `recompute_test.dart`,
...) share the same live Postgres instance with no reset between files, and
each creates its own `tests.world()` (also unvalidated by default). So a
single `checkOne()` call in `params_test.dart` isn't guaranteed to land on
*this* test's own row first. Test 1/2 use a `checkUntilProcessed` helper that
calls `checkOne` repeatedly (up to 500 times, each call safely processes
whichever row is next — theirs or someone else's) until the target row's own
`params_validated_hash`/`params_errors` becomes non-null, rather than
assuming a single call reaches it. This is the same "shared-table caution"
lesson the Task 11 report's own IT tests already documented for
`recompute_job`/`worker_cursor`.

I verified this doesn't corrupt other files' scenarios: `recompute_test.dart`'s
IT test sets a *valid* discipline shape via `_setDiscipline` and then
directly `update`s `params_validated_hash` via raw SQL (bypassing
`rules.approve` entirely) — even if a concurrent `checkOne` from another file
grabs that row in the brief window before `_setDiscipline` runs (while
`params` is still the invalid `'{}'` default), `tournament_discipline`'s own
`td_params_guard` trigger (`20260924000300_structure.sql`) resets
`params_validated_hash`/`params_errors` back to `null` on *any* real change to
`params` — so `_setDiscipline`'s own `update` wipes out whatever a racing
`checkOne` wrote, cleanly, before `recompute_test.dart`'s own direct SQL
touches the hash. Confirmed no other IT file reads/asserts on
`params_validated_hash`/`params_errors` (`grep` across `test/it/*.dart`).

### TDD evidence

**Conditional write (test 3).** RED: temporarily dropped `and params =
@params::jsonb` from both `setParamsValidated`/`setParamsErrors`'s SQL.
```
dart test test/it/params_test.dart -n "conditional update"
```
```
Invalid argument (parameters): Contains superfluous variables: params: _Map len:3
```
(the code still passed the now-unused `params` bind parameter — a direct,
loud failure of exactly the removed condition, not a silent pass). Reverted
— GREEN: `dart test test/it/params_test.dart` → 3/3 passed.

**Validation branch swapped (tests 1/2).** RED: swapped the `ParamsOk`/
`ParamsInvalid` cases in `params.dart` (valid params → `setParamsErrors`
with no errors; invalid → `setParamsValidated`).
```
dart test test/it/params_test.dart -n "valid parameters|invalid parameters"
```
```
Expected: null
  Actual: []
...
Expected: null
  Actual: '44136fa355b3678a1146ad16f7e8649e94fb4fc21fe77e8310c060f61caaff8a'
```
(both branches produced exactly the opposite column). Reverted — GREEN: full
file → 3/3 passed.

### Files changed (Task 12)

- `server/worker/lib/src/params.dart` (new)
- `server/worker/lib/src/store.dart` (`DisciplineParamsRow`, three new
  `WorkerStore` methods)
- `server/worker/lib/src/pg_store.dart` (the three methods implemented)
- `server/worker/lib/src/loop.dart` (`ParamsCheck` wired into
  `WorkerLoop.iterate()`)
- `server/worker/test/support/memory_store.dart` (mirrors the three methods)
- `server/worker/test/it/loop_test.dart`, `test/unit/loop_test.dart`,
  `test/unit/recompute_test.dart` (their hand-rolled `WorkerStore` test
  doubles updated for the grown interface — no behavior change)
- `server/worker/test/it/params_test.dart` (new)

### Deviations from the brief, and why

1. **No `test/unit/params_test.dart`** — the brief's own "Files:" line for
   Task 12 names only `lib/src/params.dart`/`test/it/params_test.dart`,
   matching this codebase's existing precedent of IT-only test files for
   thin, mostly-SQL-glue modules (`lease_test.dart`, `fold_error_row_test
   .dart`). `ParamsCheck.checkOne`'s only real logic is a two-way branch on
   `parseDisciplineParams`'s result, already exercised in both directions by
   the real IT tests — a `MemoryStore`-based unit test would only duplicate
   that same branch against a fake, with no `WorkerStore` behavior it
   doesn't already need to fake anyway (a real conditional SQL `update` is
   not meaningfully unit-testable without either a real DB or reimplementing
   Postgres's own jsonb equality in the fake).
2. **`WorkerStore.setParamsValidated`/`setParamsErrors` take the same
   `params` value back in, rather than an opaque "read token"** — the
   brief's own contract names the columns/condition directly (`where id = $1
   and params = $2`), so this mirrors it literally: the caller (`ParamsCheck
   .checkOne`) already holds `row.params` from the read, and passes it straight
   through.

---

## Task 13 — `feat(worker): protest mirror projection`

### What I implemented

`lib/src/protests.dart` (new): `List<Map<String, Object?>> protestRowsOf(List<
ProtestCase> cases, {required int computedAtSeq, required String coreVersion})`
— pure, no I/O. For each `ProtestCase` (raw data from
`WorkerStore.protestsOfStage`): `protest_event_id` = `filedEventId`, `unit_id`,
`status`, `deadline` (as ISO-8601 UTC string — see below), `signatures` (see
below), `appeal_status: null` (appeals are out of this subproject's v1, per
§7's own scope table), plus `computed_at_seq`/`core_version` — the same
values the rest of this stage's fold carries (§7: "все строки несут
`computed_at_seq`… и `core_version`"), since `proj_protest` isn't folded by
the core on its own and so can't compute its own.

`_latestSignatures`: filters to `admitted` events, keeps the one with the
highest `unitEventNo` per `authorPersonId` (the same measure `nysana_private
.protest_tally` already uses in the DB to decide the *status* this code just
mirrors — not recomputed here, only mirrored), then **canonically sorts by
`person_id`** (per the dispatch: "Signatures canonical sort; latest signature
per person") — this is the global determinism rule (identical events →
byte-identical rows): neither the DB join's row order nor `event_log`'s own
order is a guaranteed, stable key order for an array.

### Design decision: separate read, not folded by the core (per dispatch)

`protest_case`/`protest.decision_signed` are entirely independent of the
core's stage snapshots (`QualificationSnapshot`/`EliminationSnapshot`/
`TeamStandingParams`) — the core has no concept of a protest at all (§7:
"только для экранов"). So `proj_protest` is **not** added inside
`fold.foldStage`; instead, `loop.computeProjectionSet` (shared by the live
loop and `recompute.RecomputeQueue`, unchanged interface) calls a new,
separate `WorkerStore.protestsOfStage(stageId)` read and merges its output
into the `ProjectionSet` `foldStage` already produced, **after** a successful
fold. Two consequences of exactly where this sits in `computeProjectionSet`'s
existing `try`/`on SnapshotError catch`:

- The `protestsOfStage` call is *inside* the `try`, but Dart's `on
  SnapshotError catch` only intercepts that one exception type — a DB/
  connection error from `protestsOfStage` (or from the cross-stage source
  reads next to it) propagates straight through the `catch` clause to the
  caller, taking the exact same retry path (cursor withheld, §12) that Task
  11's review ruling already established for `_withCrossStageData`'s own
  reads. No new exception-handling branch was needed for this.
- On the `SnapshotError` path (bad discipline/team-standing params before
  `foldStage` even runs), `proj_protest` is **intentionally not added** —
  `ProjectionSet.error` keeps its existing shape (`proj_stage_status` only).
  A protest technically doesn't depend on the broken discipline params at
  all, so this is a deliberate (not forced) choice: the existing "svertka
  failed, this pass computed nothing else" invariant (§12 — the whole stage
  is skipped until fixed, not just the core-derived tables) stays uniform
  across every table this fold could have touched, rather than carving out
  one exception for a table that happens to be readable independently. If a
  future review disagrees, the fix is a one-line addition to the `on
  SnapshotError` branch — flagged in Concerns below.

`lib/src/store.dart`: `ProtestCase` (`filedEventId`/`unitId`/`status`/
`deadline`/`signatures`) and one new `WorkerStore` method, `protestsOfStage`.

`lib/src/pg_store.dart`:
- `protestsOfStage`: `protest_case` join `result_unit_side` (on
  `unit_id`/`side`, since `protest_case.side` is the *filed* side, and
  `result_unit_side.protest_deadline` is per-side — the only place the
  deadline lives) filtered by `stage_id`, then, per case, a second query for
  its admitted `protest.decision_signed` events (`payload->>'protest_id'`,
  reusing `_eventColumns`/`_toStoredEvent` exactly like
  `admittedEventsOfStage`).
- `currentProjections`: added a `proj_protest` read scoped to the stage via
  `join protest_case on protest_case.filed_event_id = proj_protest
  .protest_event_id where protest_case.stage_id = @s` — **`proj_protest` has
  no `stage_id` column of its own** (checked `20260924000400_journal.sql`'s
  table definition directly: `protest_event_id` PK, `tournament_id`,
  `org_id`, `unit_id`, `status`, `deadline`, `signatures`, `appeal_status`,
  `computed_at_seq`, `core_version` — no `stage_id`), so this join through
  `protest_case` is the *only* way to answer "this stage's current
  `proj_protest` rows", the same shape `proj_final_ranking`'s own
  `competition_id`-keyed read already uses one join up from `stage_id` for
  the same underlying reason (no stage of its own).
- `writeStage`: added `proj_protest` to the same generic `_deleteRows`/
  `_upsertRows` calls every other table already goes through — no
  special-casing needed there since `_deleteRows`/`_upsertRows` are already
  table-name/primary-key-generic.
- `_protestRowFromDb`: `proj_protest.deadline` comes back from Postgres as a
  `DateTime` (real `timestamptz` column) — `canonicalJson`
  (`packages/core/lib/src/util/canonical_json.dart`) throws on anything that
  isn't null/bool/int/String/List/Map, so the "current" row read from the DB
  converts it to the same ISO-8601 UTC string `protestRowsOf` itself writes,
  so `projection.diffStage`'s canonical-JSON comparison compares like types.
  `_castFor`/`_paramFor` gained a `_timestamptzColumns = {'deadline'}` case
  (`::timestamptz`) for the reverse direction (writing that same string back).
- `_jsonbColumns`/`_uuidColumns` gained `'signatures'`/`'protest_event_id'`.

`lib/src/projection.dart`: `projectionPrimaryKeys['proj_protest'] =
['protest_event_id']` — required for `diffStage`'s per-table key lookup
(without it, a `proj_protest` key appearing in `ProjectionSet.tables` at all,
even with zero rows, throws `ArgumentError: unknown projection table`).

`lib/src/loop.dart`: `computeProjectionSet` now also calls `store
.protestsOfStage(inputs.stageId)` and merges `protestRowsOf(...)` into the
returned `ProjectionSet` (see design decision above); no changes needed to
dirty-stage detection at all — `protest.filed`/`protest.decision_signed`/
`protest.legacy_decided` events already carry a real `stage_id` on their
`event_log` row (`nysana_private.ingest_resolve`'s "события по subject" and
"решения по протесту" branches both set `level: 'unit'` with the *filing
stage*'s own `stage_id`, checked directly against `20260924001000_ingest_
resolve.sql`), so `WorkerLoop`'s existing "any event's own `stage_id` → that
stage is dirty" rule already covers protest events for free — the same
per-stage fold/write path (dirty-stage detection → `stageInputs` →
`computeProjectionSet` → `diffStage` → `writeStage`) every other table goes
through, exactly what the dispatch asked for ("follows the same diff/
absent-vs-empty semantics and stage scoping").

`test/support/memory_store.dart`: `protestsByStage` map + `protestsOfStage`
override, mirroring the existing `stageInputsByStage`/`projectionsByStage`
style (test seeds it directly; default empty).

### Tests (`test/it/protests_test.dart`, real Postgres, 3 cases — as named by
the brief, IT only)

A shared `fileProtest()` helper builds: a fresh world with a *valid*
qualification-only discipline (see below), a two-role protest board
(`credentials_chair`/`head_judge`, quorum `all` — the same simplified board
`supabase/tests/protests.test.sql`'s own disagreement/re-sign scenario uses,
instead of `tests.world`'s three-role default, so a decision needs exactly
two agreeing signatures, not three), a scored-and-submitted end for `e1`
(creates the `result_unit`/`result_unit_side` a protest needs, with its
30-minute `unit_submitted`-anchored deadline — `tests.world`'s own stage `s1`
default), and one `protest.filed` submitted by `u_tm1` through the real
`submit_events` pipeline.

1. **Filed → open, with a deadline, no signatures yet**: one
   `WorkerLoop.iterate()` produces a `proj_protest` row keyed by the filed
   event's id, `status: 'open'`, `signatures: []`, `appeal_status: null`, and
   `deadline` equal (`isAtSameMomentAs`) to the real `result_unit_side
   .protest_deadline` — the "row mirrors the DB, not something the worker
   computed" property, checked directly against the DB's own value rather
   than just asserting non-null.
2. **Two signatures, different outcomes → `disagreement`, both listed,
   canonically sorted**: `credentials_chair` signs `upheld`, `head_judge`
   signs `rejected` (matches `supabase/tests/protests.test.sql`'s own `p2`
   scenario, same board). `status: 'disagreement'`; `signatures` has exactly
   both `{person_id, outcome, event_id}` entries, sorted by `person_id` —
   built and compared against an explicitly `.sort()`-ed expected list
   (`tests.person_of` for the two real person ids), not just checked for
   presence.
3. **Re-sign → decided, latest signature per person only**: continues from
   the same disagreement (`upheld`/`rejected`), then `credentials_chair`
   re-signs `rejected` — now both board roles agree, quorum `all` is
   satisfied, `nysana_private.protest_tally` decides. `status: 'decided'`;
   `signatures` has **exactly 2** entries (not 3, even though
   `credentials_chair` signed twice) — the *first* `upheld` signature from
   that person must not appear, only their later `rejected` one, alongside
   `head_judge`'s single `rejected` signature.

**Why a valid discipline is required even for a protest-only scenario**: per
the design decision above, `proj_protest` is only added to a *successful*
fold's `ProjectionSet` — with `tests.world`'s own default `params = '{}'`,
`buildSnapshot` would throw `SnapshotError` before `computeProjectionSet` ever
reaches the `protestsOfStage` call, and `proj_protest` would never be
written. All three tests set the same valid qualification-only params
`loop_test.dart`/`recompute_test.dart`/`params_test.dart` already use.

### TDD evidence

**Latest-signature selection (test 3).** RED: flipped `_laterThan`'s
comparison (`<` instead of `>`).
```
dart test test/it/protests_test.dart -n "re-signing"
```
```
Which: at location [1]['outcome'] is 'upheld' instead of 'rejected'
```
(the *earlier* signature won instead of the latest one). Reverted — GREEN:
full file → 3/3 passed.

**Canonical sort (test 2).** RED: removed the `rows.sort(...)` call in
`_latestSignatures`. Ran the disagreement test **three times in a row**
(without a `db reset` between runs, since `tests.new_user`'s person ids are
`uuid_v7` — time-ordered, and `tests.world`'s fixed staff-creation order
already puts `u_hj`'s person id before `u_cred`'s every time, so this isn't a
coincidental one-off):
```
dart test test/it/protests_test.dart -n "two signatures"
```
```
Which: at location [0]['person_id'] is '...91d1-...' instead of '...91ca-...'
```
(all three runs failed identically — the map's insertion order, cred-then-hj
by signing order, is the *opposite* of the canonical, person-id-ascending
order this scenario's fixed staff-creation order always produces).
Reverted — GREEN: full file → 3/3 passed, run twice more for good measure.

I did not force a separate RED for test 1 (plain "filed → open, empty
signatures") or for the `currentProjections`/`writeStage` SQL plumbing
itself: an obviously wrong implementation of either (skip the join, forget
the delete/upsert calls) fails immediately and loudly (a thrown
`ArgumentError: unknown projection table` from `diffStage` the moment
`projectionPrimaryKeys` is missing the entry, or a straightforward "row never
appears"/"stale row never disappears" assertion failure) rather than passing
by coincidence — the same bar the Task 9-11 reports used for their own
"didn't force every possible RED" cases.

### Files changed (Task 13)

- `server/worker/lib/src/protests.dart` (new)
- `server/worker/lib/src/store.dart` (`ProtestCase`, one new `WorkerStore`
  method)
- `server/worker/lib/src/pg_store.dart` (`protestsOfStage` implemented;
  `currentProjections`/`writeStage` extended for `proj_protest`; new
  `_protestRowFromDb`, `_timestamptzColumns`, cast-set entries)
- `server/worker/lib/src/projection.dart` (`proj_protest` primary key)
- `server/worker/lib/src/loop.dart` (`computeProjectionSet` merges
  `protestRowsOf` into its result)
- `server/worker/test/support/memory_store.dart` (mirrors `protestsOfStage`)
- `server/worker/test/it/loop_test.dart`, `test/unit/loop_test.dart`,
  `test/unit/recompute_test.dart` (their `WorkerStore` test doubles updated
  for the grown interface — no behavior change)
- `server/worker/test/it/protests_test.dart` (new)

### Deviations from the brief, and why

1. **No new migration** — `proj_protest`'s table, its `proj_guard` trigger,
   and the worker's insert/update/delete grant on it are all already in
   place from subproject 2 (`20260924000400_journal.sql`,
   `20260924002200_roles_worker.sql`), confirmed by reading both directly
   before assuming anything was missing.
2. **`protests.protestRowsOf` takes `computedAtSeq`/`coreVersion` as required
   named parameters, not implicit** — the brief's contract only lists the
   row's own columns; these two are needed because `proj_protest`'s table
   definition has `computed_at_seq bigint not null, core_version text not
   null` (checked the migration directly), and since this table isn't folded
   by the core itself, nothing else supplies them — `loop.computeProjectionSet`
   passes through the exact same values the rest of that stage's fold
   already carries (`folded['proj_stage_status'].single['computed_at_seq']`),
   so a `proj_protest` row's metadata always agrees with its sibling rows'
   from the same pass.
3. **`ProtestCase`/`protestsOfStage` split between two files (`store.dart`'s
   type/interface, `protests.dart`'s pure row-building)** — matches this
   codebase's own established convention (`StageMeta`/`StageInputs`/
   `RecomputeJob` all live in `store.dart` as "raw data from the DB", while
   the modules that turn raw data into projection rows — `fold.dart`,
   `snapshot.dart` — stay separate), not a deviation from the brief's named
   file (`lib/src/protests.dart` still holds all of the actual row-assembly
   logic the brief describes) so much as following the existing split.

### Self-review (both tasks)

- Re-read both brief files' exact wording (conditional-write SQL, "absent
  vs. empty", "canonical sort; latest signature per person") once more
  before finalizing each module, matching doc comments to it line for line.
- No worker logic performs core computation in either module:
  `params.dart` only branches on the core's own `parseDisciplineParams`
  result and calls the core's own `paramsHash`; `protests.dart` only filters/
  sorts already-fetched rows (a `Map`/`List` reduction, not a recount of
  anything the DB's own `protest_tally` trigger already decided) and mirrors
  `status`/`deadline` verbatim.
- Checked `tournament_discipline`'s actual grants
  (`20260924002200_roles_worker.sql`) and `proj_protest`'s actual table
  definition (`20260924000400_journal.sql`, no `stage_id` column) directly
  before designing the store/SQL layer for either task, rather than assuming
  either shape.
- Checked `nysana_private.ingest_resolve`'s actual handling of `protest
  .filed`/`protest.decision_signed`/`protest.legacy_decided` directly
  (`20260924001000_ingest_resolve.sql`) before assuming these events already
  carry a usable `stage_id` on their own `event_log` row — confirming
  `WorkerLoop`'s existing dirty-stage detection needed zero changes for Task
  13, rather than guessing and adding unneeded new plumbing.
- Checked `nysana_private.protest_tally`'s actual "last signature per
  person" measure (`unit_event_no` descending,
  `20260924001300_ingest_protests.sql`) directly before choosing the same
  measure in `_latestSignatures`, so the worker's mirror can never disagree
  with what the DB's own trigger already decided from the same events.
- **Split what was originally one combined working-tree change into two
  independently buildable, independently green commits** — after
  implementing and testing both tasks together (since they share
  `WorkerStore`'s interface and several of the same files), I mechanically
  removed every Task-13-specific line from `store.dart`/`pg_store.dart`/
  `projection.dart`/`loop.dart`/`memory_store.dart`/the four hand-rolled
  `WorkerStore` test doubles, re-ran `dart format`/`analyze --fatal-infos`/
  `dart test test/unit`/`dart test test/it` against that Task-12-only tree
  (77/34, both green), committed, then restored the exact same Task-13 text
  back (confirmed via `dart format --output=none --set-exit-if-changed .`
  reporting zero changes — no formatting drift from the round-trip) before
  committing Task 13 on top — rather than one commit mixing the two tasks'
  named deliverables together.
- Ran `dart test test/it` twice back-to-back without a `db reset` between
  runs (both stable) and `npx supabase db reset && npx supabase test db`
  three times across the session (once per commit's checkpoint plus once at
  the very end) — `Result: PASS` (865/865) every time. One accidental
  `npx supabase test db` run *without* a preceding fresh `db reset`
  (immediately after a batch of Dart IT tests had already committed real
  `worker_lease.epoch` changes) did fail 3 pgTAP assertions in
  `roles_worker.test.sql` that assume a fresh `epoch = 0` — not a real bug,
  just a reminder that `db reset` must immediately precede `test db`, not
  have Dart IT tests run in between; a clean reset-then-test pair right
  after showed `Result: PASS` again.
- No stray `print`/debug output; every RED edit (the two SQL conditions, the
  two branches in `params.dart`, `_laterThan`'s comparison, the removed
  `.sort()`) was reverted immediately after capturing its failure and
  re-verified GREEN before moving on; `git diff --stat` showed no leftover
  diff at each step.

### Concerns

- **`proj_protest` is not written when the same stage's `SnapshotError`
  fires** (bad discipline/team-standing params) — a deliberate choice (see
  Task 13's design-decision section above), but it means a protest filed
  against a stage whose discipline params are currently broken won't get a
  `proj_protest` row until the params are fixed and the stage refolds
  successfully, even though the protest data itself has nothing to do with
  those params. In practice `params.dart` (Task 12, this same PR) validates
  discipline params up front specifically so stages don't stay broken for
  long, but if a future review wants `proj_protest` written independently of
  the rest of the fold's success, the fix is a small, explicit addition
  inside `computeProjectionSet`'s `on SnapshotError` branch (fetch/merge
  `protestsOfStage` there too), not a redesign.
- **`ParamsCheck.checkOne`'s global (not per-tournament) queue** means one
  `WorkerLoop.iterate()` call across a large multi-tournament deployment only
  ever validates one discipline per pass, tournament-agnostic — matches the
  brief's own SQL exactly (no `tournament_id` in the `where` clause), but
  worth a look if a deployment ever accumulates a large backlog of
  unvalidated disciplines faster than one-per-iteration can drain (the same
  kind of budget concern Task 11's `recomputeStep` already has its own
  `budget` parameter for — this check has none, since the brief didn't ask
  for one and a single discipline-params validation is cheap compared to a
  multi-stage recompute job).
- Carried over, untouched by this work: `proj_match.live`'s shape, `proj_
  team_standing.breakdown`'s shape, `proj_bracket_slot`'s position-encoding,
  the drain loop's per-tournament fairness bound, `recompute_job`'s lack of
  a fencing token for `requeueRunningJobs` — all still open items flagged by
  earlier task reports for whoever's task or review touches them next.
