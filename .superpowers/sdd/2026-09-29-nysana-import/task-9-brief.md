### Task 9: `recompute` и `compare`

**Files:** `lib/src/recompute.dart`, `lib/src/compare.dart`, `lib/src/corrections.dart`, `test/it/compare_test.dart`.

**Contract:** `recompute` — воркер в процессе (`WorkerLoop` + `RecomputeQueue` из `nysana_worker`) до пустой очереди и курсора на горизонте. `compare` — таблица §7.6: места и суммы квалификации, пары сетки по раундам с позициями, счёт и победитель каждого матча, итоговые места, размер сетки; три источника (ядро / Firestore / expected) → вывод по таблице; `known_corrections.yaml` (что, почему, кто утвердил, категория из §7.6) снимает расхождение; неописанное → код 2. Отчёт без имён.

**Tests (it):** синтетика + синтетический `known_corrections.yaml` → код 0; удаление одной записи коррекций → код 2 и строка в отчёте; заложенная ошибка переноса протокола классифицируется как «ручная правка протокола или ошибка переноса».

- [ ] Commit `feat(atyrau): recompute and three-source compare`.
