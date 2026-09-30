### Task 9: `recompute` и `compare`

**Files:** `lib/src/recompute.dart`, `lib/src/compare.dart`, `lib/src/corrections.dart`, `test/it/compare_test.dart`.

**Contract:** `recompute` — воркер в процессе (`WorkerLoop` + `RecomputeQueue` из `nysana_worker`) до пустой очереди и курсора на горизонте. `compare` — таблица §7.6: места и суммы квалификации, пары сетки по раундам с позициями, счёт и победитель каждого матча, итоговые места, размер сетки; три источника (ядро / Firestore / expected) → вывод по таблице; `known_corrections.yaml` (что, почему, кто утвердил, категория из §7.6) снимает расхождение; неописанное → код 2. Отчёт без имён.

**Tests (it):** синтетика + синтетический `known_corrections.yaml` → код 0; удаление одной записи коррекций → код 2 и строка в отчёте; заложенная ошибка переноса протокола классифицируется как «ручная правка протокола или ошибка переноса».

- [ ] Commit `feat(atyrau): recompute and three-source compare`.

**Note (after Tasks 4–6):** command handlers take `(args, out, err)`; raw values from source documents are never written to files — use the masking helper (`value #<hash8> (N chars)`) as precheck does.
**From the Tasks 4–6 re-review (settle in Task 9, before the guide is confirmed with the owner):** (1) one rule for a combined printed score cell `1+33` → `total` = 33, `shootoff` = `1+33`; make templates/README.md and synth.dart agree and parse it in compare; (2) guide wording: `winner` for final and third-place rows = the athlete who won; align column naming `shootoff` (qualification) vs `shoot_off` (bracket) to one name; (3) plant one under-filled bracket (bye) in synth so byes run end to end through reconcile and compare; (4) compare must require `unreconciled.csv` to be empty (or report coverage) — expected holds only agreed rows.

**Carried (Tasks 7–8 re-review):** make test/it/import_events_test.dart 'a stage is certified only when…' self-contained (own tournament fixture), so it passes alone on a fresh reset.
