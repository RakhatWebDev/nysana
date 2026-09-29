### Task 3: Схема выгрузки Firestore

**Files:** `lib/src/firestore/model.dart`, `lib/src/firestore/reader.dart`, `test/firestore_test.dart`.

**Contract:** явные типы для документов всех коллекций выгрузки `backup_firestore.mjs --full` (`athletes`, `athletes/*/results`, `matches`, `judges`, `bracket_config`, `protests`, `settings`, `archives`, `archives/*/results`; `broadcast`, `judge_feedback` — только перечислить в отчёте). Поля — по коду старого приложения (в отчёте исполнителя — таблица «поле → где читается/пишется в старом коде»). `readExport(dir)` проверяет `manifest.json` (SHA-256 каждого файла, число документов) и возвращает `FirestoreExport`; ошибка манифеста — исключение с именем файла. Неизвестное поле — предупреждение с путём документа, не молчаливый пропуск; неверный тип — ошибка с путём.

**Tests:** разбор примера каждого типа (примеры — синтетические, написанные вручную по форме); искажённый манифест; неизвестное поле → предупреждение; неверный тип → ошибка с путём.

- [ ] Commit `feat(atyrau): typed firestore export reader`.
