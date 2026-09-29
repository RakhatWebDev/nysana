### Task 4: Модель и `WorkerStore`

**Files:** `lib/src/model.dart`, `lib/src/store.dart`, `test/support/memory_store.dart`, `test/unit/model_test.dart`.

**Interfaces:**
- `StoredEvent` — строка журнала: `seq, txId (BigInt/String), eventId, tournamentId, stageId?, unitId?, type, level, payload, supersedesEventId?, authorityRef?, authorPersonId, onBehalfOfPersonId?, source, unitEventNo?, stageEventNo?, stageEventNoSeen?, effectiveAt (UTC), ingestStatus, admitted (bool)`; `Event toCoreEvent()` → `Event` ядра (`effectiveAtMs` = миллисекунды UTC, `seq`, счётчики).
- `Cursor(txId, seq)` с порядком.
- `abstract interface class WorkerStore`:
  - `Future<List<String>> tournamentsWithWork()` — турниры, у которых есть события выше `worker_cursor` ниже горизонта или нет строки `worker_cursor`;
  - `Future<(List<StoredEvent>, Cursor?)> readAbove(String tournamentId, Cursor? after, {int limit})` — SQL §5.2, только ниже горизонта;
  - `Future<List<StoredEvent>> admittedEventsOfStage(String stageId)`;
  - `Future<StageInputs?> stageInputs(String stageId)` — всё для снимка (§6), `null`, если нет действующего `stage.started`;
  - `Future<ProjectionSet> currentProjections(String stageId)`;
  - `Future<void> writeStage(int epoch, StageWrite w)` — одна транзакция: `proj_begin`, диф, `proj_stage_status`, сообщения;
  - `Future<void> advanceCursor(int epoch, String tournamentId, Cursor c, String coreVersion)`;
  - очередь, параметры, протесты — методы задач 11–13.
- `MemoryStore` в `test/support` реализует интерфейс поверх списков.

**Tests:** `toCoreEvent` сохраняет все поля, `effectiveAtMs` из UTC; `Cursor` сравнение `(tx, seq)`; `MemoryStore.readAbove` не отдаёт события выше заданного «горизонта» и отдаёт по порядку.

- [ ] Commit `feat(worker): event model and store interface`.

