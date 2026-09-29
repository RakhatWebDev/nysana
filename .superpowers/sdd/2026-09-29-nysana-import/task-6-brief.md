### Task 6: Протоколы — шаблон и сверка копий

**Files:** `templates/protocol_qualification.csv`, `templates/protocol_bracket.csv`, `lib/src/protocols.dart`, `test/protocols_test.dart`.

**Contract:** CSV только с ключами: дисциплина, категория, мишень, позиция, (раунд/матч), суммы, место — без имён. `reconcile(copyA, copyB)` → совпавшие строки в `acceptance/atyrau/expected/` и список расхождений со ссылкой на строку обеих копий. Разбор строгий: неизвестная колонка, пустой ключ, нечисловая сумма — ошибка со строкой.

**Tests:** совпадающие копии → полный expected; заложенное расхождение → не попадает в expected и есть в отчёте; порядок строк в копиях не важен.

- [ ] Commit `feat(atyrau): protocol template and two-copy reconciliation`.
