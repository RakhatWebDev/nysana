### Task 10: Цикл

**Files:** `lib/src/loop.dart`, `test/unit/loop_test.dart`, `test/it/loop_test.dart`.

**Interfaces:** `final class WorkerLoop { Future<void> iterate(); }` — §5 спецификации: турниры с работой → `readAbove` пачками → грязные этапы (события этапа; `quarantine.resolved` — этапы его выбранных событий; `rules.approve`/`rules.reapproval_signed` — этапы дисциплины) → для каждого: `stageInputs` → снимок → `admittedEventsOfStage` → `foldStage` → `diffStage` → `writeStage`; затем `advanceCursor` до последней прочитанной позиции **только если** все грязные этапы турнира записаны (успехом или error). Ожидание: `LISTEN events` или таймер.

**Tests:** unit (MemoryStore) — событие этапа делает этап грязным; `quarantine.resolved` делает грязными этапы выпущенных событий; при исключении записи курсор не сдвигается и повторная итерация дописывает; этап с ошибкой ядра получает error-статус, курсор идёт дальше. it — живой сценарий: судья вводит подход → через одну итерацию `proj_unit_score` и `proj_standing` обновлены; «падение посреди записи» (подменить соединение, закрыть посреди `writeStage`) → курсор не сдвинут, следующая итерация доводит до конца.

- [ ] Commit `feat(worker): main loop with dirty stages and safe cursor`.

