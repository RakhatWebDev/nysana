### Task 8: Свёртка → `ProjectionSet`

**Files:** `lib/src/fold.dart`, `test/unit/fold_test.dart`.

**Interfaces:** `ProjectionSet foldStage(StageSnapshot snap, List<StoredEvent> admitted, {required String coreVersion})` — `orderEvents` + `foldQualification`/`foldElimination`, затем строки: `stageStatus` (flags `code:ref`, `computedAtStageEventNo`), `unitScores`, `standings`, `matches`, `bracketSlots`, `finalRanking` (для сетки, если `finalRanking(...)` не null), `teamStandings`; все с `computedAtSeq` = max `seq` среди свёрнутых и `coreVersion`. Исключение ядра → `ProjectionSet.error(stageId, text, stack)` (без строк, только статус с `error`).

**Tests (unit):** сценарии ядра (`test/support/scenarios.dart` можно импортировать через path) → строки совпадают с ожидаемыми, собранными прямо из состояния ядра; флаги в формате `код:ссылка`; перестановка событий разных единиц не меняет строки; `tie_group` = ключ группы ядра; `seed` заполнен только у прошедших; исключение → error-набор.

- [ ] Commit `feat(worker): fold stages into projection rows`.

