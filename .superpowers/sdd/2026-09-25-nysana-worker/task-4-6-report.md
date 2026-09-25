# Tasks 4–6 report (subproject 3: NysanaLive worker)

Branch `feat/worker`, repo `/home/user/nysana`. Commits, in order:

- `eb65723` feat(worker): event model and store interface (Task 4)
- `9ae4179` feat(worker): postgres store — horizon reads and stage inputs (Task 5)
- `ea650d1` feat(worker): advisory lease with epoch fencing (Task 6)

Final gate, run once after all three tasks (from `server/worker` unless noted):

```
export PATH=/opt/dart-sdk/bin:$PATH
dart format --output=none --set-exit-if-changed .   # 13 files, 0 changed
dart analyze --fatal-infos                           # No issues found!
dart test test/unit                                  # 18 tests, all passed
dart test test/it                                    # 12 tests, all passed
```
```
cd /home/user/nysana
npx supabase db reset                                 # Finished supabase db reset
npx supabase test db                                   # Files=25, Tests=865, Result: PASS
```

---

## Task 4 — Model and `WorkerStore` (`eb65723`)

**What.** `lib/src/model.dart`: `StoredEvent` (the `event_log` row subset from
the brief, plus `admitted`) with `toCoreEvent()` (→ `nysana_core.Event`,
`effectiveAtMs` from `effectiveAt.toUtc().millisecondsSinceEpoch`) and
`Cursor(txId, seq)` with `(tx_id, seq)` ordering (`tx_id` kept as a decimal
string — `xid8` is wider than a signed 64-bit `int`; only comparison and
round-tripping back into SQL are needed, so string length-then-lexicographic
comparison is enough since Postgres never emits a leading zero).

`lib/src/store.dart`: the `WorkerStore` interface exactly as named in the
brief (`tournamentsWithWork`, `readAbove`, `admittedEventsOfStage`,
`stageInputs`, `currentProjections`, `writeStage`, `advanceCursor`), plus the
raw-data types it needs that the brief describes but doesn't fully shape:
`StageInputs` (+ `StageMatch`), `ProjectionSet` (table name → row maps), and
`StageWrite` (+ `ChannelMessage`). These are kept as plain data containers —
assembling a core-specific snapshot from `StageInputs` and diffing against
`ProjectionSet` is the `snapshot`/`fold`/`projection` modules' job (later
tasks), not this one's.

`test/support/memory_store.dart`: `MemoryStore implements WorkerStore` over
in-memory lists, with a settable `horizon` (upper bound, exclusive — the
in-memory analogue of `tx_id < pg_snapshot_xmin(...)`), and
`stageInputsByStage`/`projectionsByStage`/`writes` maps a test can seed or
inspect for the methods Task 4 doesn't exercise.

**TDD.** RED: temporarily removed `.toUtc()` from `toCoreEvent` and swapped
the comparison order in `Cursor.compareTo` (seq before tx). `dart test
test/unit/model_test.dart` → 2 of 7 failing:
```
Cursor orders by tx_id first, then by seq [E]
  Expected: a value less than <0>  Actual: <1>
MemoryStore.readAbove withholds events at or above the horizon ... [E]
  Expected: [Cursor(100, 1), Cursor(100, 3)]  Actual: [Cursor(100, 1)]
```
(the `effectiveAtMs` test still passed even without `.toUtc()`, since
`DateTime.millisecondsSinceEpoch` is timezone-invariant regardless of the
`isUtc` flag — kept the explicit `.toUtc()` anyway, since it documents the
contract and costs nothing.) Reverted both changes — GREEN: `dart test
test/unit` → 18/18 passed.

**Files.** `server/worker/lib/src/model.dart`, `server/worker/lib/src/store.dart`,
`server/worker/test/support/memory_store.dart`, `server/worker/test/unit/model_test.dart`.

**Deviations.** None from the brief's named interfaces. `StageInputs`/
`ProjectionSet`/`StageWrite`'s internal shape is my own design (brief gives
only their role, not their fields) — kept intentionally minimal/generic
(row-maps keyed by table name) rather than guessing at the fold/projection
modules' exact needs ahead of time.

**Concerns.** None.

---

## Task 5 — `PgStore` — read (`9ae4179`)

**What.** `lib/src/pg_store.dart`: `PgStore implements WorkerStore`, connecting
as `nysana_worker` (`set role nysana_worker` right after `Connection.open`,
matching the brief and §5.1). Implements the three read paths in scope:

- `readAbove`: the brief's SQL contract (`(tx_id, seq) > (@tx, @seq)`,
  `tx_id < pg_snapshot_xmin(pg_current_snapshot())`, `ingest_status <>
  'rejected'`, ordered `(tx_id, seq)`, `limit`), adapted to an explicit
  column list instead of `l.*` (see Deviations).
- `admittedEventsOfStage`: `where stage_id = @s and nysana_private.admitted(l)`,
  ordered `(tx_id, seq)`.
- `stageInputs`: `null` unless `stage.started_at is not null` (confirmed this
  is exactly "an active `stage.started`" — `cond_stage_decisions` rejects a
  second `stage.started` once `started_at` is set, and nothing ever clears
  it, so there's no separate "admitted-and-not-superseded" check needed);
  otherwise joins `stage`/`competition`/`tournament_discipline` for kind/seq/
  params, `stage_field` for the frozen entries, `match` for bracket slots, and
  `admittedEventsOfStage` for the events.

`tournamentsWithWork`, `currentProjections`, `writeStage`, `advanceCursor`
throw `UnimplementedError` with a note pointing at the task that will fill
them in (`fold`/`projection`/`loop`) — Task 5's brief title is explicitly
"read", and none of its listed tests touch these.

`test/it/support/db.dart`: copied from `server/db_it/test/support/db.dart`
(`uuid`, `open`, `installHelpers`/`dropHelpers`, `World`/`newWorld`, `actAs`,
`submit`, `ev`, `endScore`/`endSubject`), plus `openAsWorker()` (`open()` then
`set role nysana_worker`), `rawEvent` (wraps helpers.psql's
`tests.raw_event`, for direct `ingest_status` control), and
`insertEventBypassingTrigger` (see Deviations).

**TDD.** RED (two separate, targeted breaks, each reverted before the next):
1. Removed the `tx_id < pg_snapshot_xmin(...)` clause from `readAbove`.
   `dart test test/it/pg_store_read_test.dart` → the horizon test failed:
   ```
   Expected: ['e97fd8...']  Actual: ['e97fd8...', 'b7bf55...']
   ```
   (the row from the still-open transaction leaked through).
2. Removed `s.started_at is not null` from `stageInputs`'s query.
   `dart test ... -n "stageInputs is null"` → failed:
   ```
   Expected: null  Actual: <Instance of 'StageInputs'>
   ```
   Reverted both — GREEN: `dart test test/it/pg_store_read_test.dart` → 7/7
   passed; full `dart test test/it` (with Task 6's file) → 12/12 passed.

**Files.** `server/worker/lib/src/pg_store.dart`,
`server/worker/test/it/support/db.dart`,
`server/worker/test/it/pg_store_read_test.dart`; deleted
`server/worker/test/it/placeholder_test.dart`.

**Deviations from the brief.**
1. `select l.*, nysana_private.admitted(l) as admitted` → an explicit column
   list, with `tx_id::text`, `ingest_status::text`, `source::text`. Reason:
   `package:postgres` has no built-in codec for `xid8` (comes back as opaque
   `UndecodedBytes`) or for the `ingest_status`/`event_source` enum types
   without a cast. Same filter, same order, same columns the brief lists for
   `StoredEvent` — purely a driver-compatibility adaptation, not a behavior
   change.
2. The "open transaction holds the horizon" test can't use the shared
   `tests.raw_event` helper (from `supabase/tests/_support/helpers.psql`,
   committed in an earlier task) for the row inserted *inside* the
   deliberately-held-open transaction: `raw_event` does `alter table
   public.event_log disable/enable trigger`, which takes an ACCESS EXCLUSIVE
   lock on `event_log` held until commit — while held open on purpose for the
   test, it deadlocked every other session touching `event_log` (including
   the read itself). Worked around by adding
   `insertEventBypassingTrigger`, which uses `set local
   session_replication_role = replica` (transaction/session-scoped, no table
   lock) instead, and derives its author from the test's own world's
   `u_hj` (no dependency on the `tests.raw_event`'s hardcoded world `'a'`).
   `helpers.psql` itself is untouched. The other four tests still use
   `tests.raw_event` as intended (short-lived, autocommitted calls, where its
   locking is a non-issue) and pass.
3. `rawEvent`'s calls all go through `admin` (session `tests.world('a')` was
   called once in `setUpAll` so `tests.raw_event`'s hardcoded `tests.wid('u_hj')`
   — always world `'a'` — resolves); this is a one-line addition to test
   setup, not a change to shared fixtures.

**Concerns.** `PgStore.connect(String dbUrl)` (a `NYSANA_DB_URL` → `Connection`
convenience for a future `main.dart`) is written but not exercised by any
test — nothing in Tasks 4–6 needs it yet. `dart analyze` passes on it, but a
later task using it for real should give it a quick sanity check.

---

## Task 6 — Lease and fencing (`ea650d1`)

**What.** `lib/src/lease.dart`:
- `Lease(Connection, {required holder})`: `tryAcquire()` runs
  `pg_try_advisory_lock(7201)` on its own session; on success, `update
  worker_lease set epoch = epoch + 1, holder = @holder, heartbeat_at = now()
  ... returning epoch` and caches the epoch. `epoch` getter (throws
  `StateError` if read before a successful `tryAcquire`). `heartbeat()` sets
  `heartbeat_at = now()` only. `release()` calls `pg_advisory_unlock` and
  clears the cached epoch.
- `StaleEpoch implements Exception`.
- `projBegin(Session, int epoch)`: calls `nysana_private.proj_begin(epoch)`
  and maps a `ServerException` with `code == 'P0001' && message ==
  'stale_epoch'` to `StaleEpoch`; anything else is rethrown unchanged. Not
  part of the brief's named `Lease` interface, but needed for the brief's own
  IT scenario ("a write with the old epoch → `StaleEpoch`") to have anything
  to call — a later `writeStage` will call this as the first statement of its
  transaction.

Checked the `proj_guard` conflict the dispatch flagged: `worker_lease` is
**not** in `proj_guard`'s table list in `20260924002200_roles_worker.sql`
(only `proj_stage_status`, `proj_unit_score`, `proj_standing`, `proj_match`,
`proj_bracket_slot`, `proj_final_ranking`, `proj_team_standing`,
`proj_protest`, `worker_cursor` are). So `tryAcquire`'s plain `update
worker_lease ...` needs no `proj_begin` first, exactly as the brief says —
**no adaptation was needed here**, confirmed rather than assumed.

**TDD.** RED: temporarily made `projBegin`'s catch block unconditionally
`rethrow` (never map to `StaleEpoch`). `dart test test/it/lease_test.dart -n
"stale epoch"` → failed:
```
Expected: throws <Instance of 'StaleEpoch'>
  Actual: threw ServerException:<Severity.error P0001: stale_epoch>
```
(also confirms the exact `code`/`message` `projBegin` matches on). Reverted —
GREEN: `dart test test/it/lease_test.dart` → 5/5 passed; full `dart test
test/it` → 12/12 passed.

**Files.** `server/worker/lib/src/lease.dart`, `server/worker/test/it/lease_test.dart`.

**Deviations.** `projBegin` is an addition beyond the brief's literal
interface list (`Lease` + `StaleEpoch`), needed to make the stale-epoch IT
scenario testable at all before `writeStage` exists. Kept it to one small,
single-purpose function; a future `PgStore.writeStage` should call it rather
than duplicating the P0001/`stale_epoch` mapping.

**Concerns.** `main`'s exit-code-3 handling of `StaleEpoch` is out of scope
for this task (no `main.dart` yet) — noted only so the future task doesn't
forget the mapping already exists here.

---

## Self-review (all three tasks)

- Re-read every diff against its brief line by line; interfaces match the
  briefs' names and signatures verbatim.
- No worker logic performs core computation (places, pass, seeding, etc.) —
  `PgStore` only moves rows; `Lease` only manages the lock/epoch.
- No stray `print`/debug output; no leftover RED-inducing edits (each was
  reverted immediately after capturing its failure, then re-verified GREEN
  before moving on).
- `dart format`/`dart analyze --fatal-infos` clean across the whole package,
  not just the new files.
- Ran the full `test/it` directory together (not just per-file) to catch
  cross-file interference under `dart_test.yaml`'s `concurrency: 1` — passes.
- Ran `npx supabase db reset && npx supabase test db` after all three
  commits — `Result: PASS` (865 tests), confirming no migration/pgTAP
  regression from this work (none was expected — no migrations were added).
