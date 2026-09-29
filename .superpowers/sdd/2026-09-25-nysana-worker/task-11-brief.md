### Task 11: Пересчёт и версия ядра

**Files:** `lib/src/recompute.dart`, `test/unit/recompute_test.dart`, `test/it/recompute_test.dart`.

**Interfaces:** `Future<bool> recomputeStep(Duration budget)` — берёт одно задание (`status = queued`, по `priority desc, created_at`) через `update … set status='running' … returning` (`for update skip locked`), пересчитывает этапы `scope`, сравнивает **официальные итоги** (места/позиции, `qualified`, `seed`, победители матчей, итоговые места) старых и новых проекций → `report = {changes: [...]}`; изменения → лог `alarm`; архив (`closed/archived`) — без записи, если нет `scope.force = true` и `scope.reason`. Смена `coreVersion` относительно `worker_cursor.core_version` → задание `reason='core_version'` на открытые этапы турнира. Самопроверка — раз в `selfCheckEvery` итераций случайный открытый этап: свёртка с нуля ≠ записанным строкам → задание + `alarm`.

**Tests:** unit — отчёт перечисляет только официальные изменения; архив без `force` не пишет. it — задание `rules_reapproved` от триггера (переутверждение правил во всех подписях) пересчитывается и получает `done`; при одновременных живых событиях и длинной очереди живые проекции обновляются в той же итерации до шага очереди.

- [ ] Commit `feat(worker): recompute queue with official-change reports`.

