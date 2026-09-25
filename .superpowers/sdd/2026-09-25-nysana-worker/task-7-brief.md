### Task 7: Снимки этапов

**Files:** `lib/src/snapshot.dart`, `test/unit/snapshot_test.dart`.

**Interfaces:** `sealed class StageSnapshot`: `QualSnap(QualificationSnapshot core)`, `ElimSnap(EliminationSnapshot core, QualificationStateRef? feeding)`, `AggregateSnap(TeamStandingParams, sources)`; `StageSnapshot? buildSnapshot(StageInputs inputs)` по §6: параметры — `parseDisciplineParams(tournament_discipline.params)`, этап `stages[seq-1]`; `advanceCount` — размер сетки следующего этапа (`bracket_size` fixed или правило по числу участников снимка); `dsqEffect` — из параметров сетки; сетка: `size`, `seeds` из действующего `stage.started`, `matchSlots` из таблицы `match` (`kind, round, position` → ключ слота ядра).

**Tests (unit):** на пресетах ALTYN ORDA (из ядра) — квалификация: параметры, состав, advanceCount = 32, dsqEffect `annul_all`; сетка: size 32, seeds из payload, matchSlots для всех 31 основных матчей + матча за 3-е; ошибка параметров → `SnapshotError` (этап получит `error`), не падение цикла.

- [ ] Commit `feat(worker): stage snapshots from db inputs`.

