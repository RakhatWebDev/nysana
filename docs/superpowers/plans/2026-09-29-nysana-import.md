# План подпроекта 5 — импорт и приёмка ALTYN ORDA (Атырау)

Спецификация: `docs/superpowers/specs/2026-09-29-nysana-import-design.md` (утверждена 2026-09-29) и §7 основной спецификации.
Ветка: `feat/import` от `main` (воркер уже в `main`). Исполнение subagent-driven: исполнитель → ревью → исправления; финальный обзор всей ветки — opus.
Формат плана: интерфейсы, точные контракты и конкретные тест-кейсы, без готовых тел функций.

Старое приложение для схемы Firestore: `RakhatWebDev/asia_championsip` (в облаке — клон `/home/user/asia_championsip`, только чтение). **Не открывать и не копировать** файлы с реальными данными (выгрузки, `tools/backups/`, CSV со списками людей); схема берётся из кода (`lib/`, `tools/*.mjs`).

---

### Task 1: Ядро — командный зачёт по сумме квалификации, несостоявшийся финал, пресеты

**Files:** `packages/core/lib/src/formats/team_params.dart`, `ranking/team_standing.dart`, `presets/altyn_orda.dart`, `version.dart`, тесты ядра; при необходимости `server/worker/lib/src/loop.dart` (источники зачёта).

**Contract:** `mode: qualification_total` — очко участника = сумма его попаданий в квалификации программы (из `QualificationState`, участник с `dsq` — 0 и не учитывается); команда = сумма `best_n` лучших. `tiebreak: best_member` (необязательный, для всех режимов с очками): при равной сумме сравниваются отсортированные по убыванию очки участников команды попарно; полное совпадение — общее место. Прежние режимы и поведение без параметра не меняются. `coreVersion` → `1.2.0`. Пресеты ALTYN ORDA по §2 спецификации: квалификация `protest_window {1800, unit_submitted}`, фазы перестрелки на границе квалификации и в дуэли, `openQuestions` пустые, `frozen: false`. Настройки турнира по умолчанию для импорта: `protest_board.quorum = majority`.

**Tests:** зачёт по сумме трёх лучших; равенство сумм разрешается лучшим участником, затем вторым; полное совпадение — общее место; `dsq` не приносит очков; команда из двух участников при `best_n: 3` — сумма двух; прежние режимы — без изменений (существующие тесты зелёные). Несостоявшийся финал (5c): 1-е место пусто, финалисты — 2-е оба, бой за 3-е → 4-е и 5-е. Воркер: сквозной тест агрегатного этапа с `qualification_total`.

- [ ] Commit `feat(core): team standing by qualification total, best-member tiebreak`.

### Task 2: Каркас `tools/atyrau`

**Files:** `tools/atyrau/pubspec.yaml`, `bin/atyrau.dart`, `lib/src/cli.dart`, `README.md` (заглушка), `.github/workflows/atyrau.yml`.

**Contract:** пакет чистого Dart, зависимости `nysana_core`, `nysana_worker` (path), `postgres`, `args`, `yaml`, `uuid`. Команды `precheck | import | recompute | compare | run | synth` с разбором аргументов и понятными ошибками; коды выхода: 0 — успех, 1 — ошибка, 2 — есть неописанные расхождения/нерешённые пункты precheck.

**Tests:** разбор аргументов каждой команды; неизвестная команда → код 1 и справка.

- [ ] Commit `feat(atyrau): tool scaffold and CI`.

### Task 3: Схема выгрузки Firestore

**Files:** `lib/src/firestore/model.dart`, `lib/src/firestore/reader.dart`, `test/firestore_test.dart`.

**Contract:** явные типы для документов всех коллекций выгрузки `backup_firestore.mjs --full` (`athletes`, `athletes/*/results`, `matches`, `judges`, `bracket_config`, `protests`, `settings`, `archives`, `archives/*/results`; `broadcast`, `judge_feedback` — только перечислить в отчёте). Поля — по коду старого приложения (в отчёте исполнителя — таблица «поле → где читается/пишется в старом коде»). `readExport(dir)` проверяет `manifest.json` (SHA-256 каждого файла, число документов) и возвращает `FirestoreExport`; ошибка манифеста — исключение с именем файла. Неизвестное поле — предупреждение с путём документа, не молчаливый пропуск; неверный тип — ошибка с путём.

**Tests:** разбор примера каждого типа (примеры — синтетические, написанные вручную по форме); искажённый манифест; неизвестное поле → предупреждение; неверный тип → ошибка с путём.

- [ ] Commit `feat(atyrau): typed firestore export reader`.

### Task 4: Синтетическая выгрузка

**Files:** `lib/src/synth.dart`, `test/synth_test.dart`, `fixtures/` (генерируется в тестах, не хранится, кроме маленького эталона для Task 3).

**Contract:** `synth(seed)` → детерминированная выгрузка той же формы с манифестом: 3 дисциплины × 2 категории, квалификация и сетка 32, делегации по странам, имена — псевдонимы. Заложенные случаи (каждый помечен в `synth_manifest.json`, чтобы тесты знали ожидаемое): равенство внутри топ-N, перестрелка на границе отбора, победитель без счёта, протест с решением, ввод итогом подхода, `shots` с недопустимым значением, сумма `shots` ≠ сохранённому итогу, несостоявшийся финал, тестовый архив (не импортируется). Плюс набор протоколов в формате шаблона Task 6 (две копии, с одним заложенным расхождением между копиями).

**Tests:** тот же seed → байт в байт та же выгрузка; разбор Task 3 проходит; все заложенные случаи присутствуют.

- [ ] Commit `feat(atyrau): deterministic synthetic export`.

### Task 5: `precheck`

**Files:** `lib/src/precheck.dart`, `test/precheck_test.dart`.

**Contract:** проверки §7.2 основной спецификации (только 0/1 в `shots`; длина подхода/раунда по пресету: 7×9 / 7×9 / 5×5 в квалификации, 3×9 / 3×9 / 3×5 в дуэли; ввод итогом 0–9; сумма `shots` = итог; перестрелки согласованы с `winnerId`) + манифест. Каждый пункт отчёта имеет стабильный id (от пути документа и вида проверки) и место для решения владельца в `precheck_decisions.yaml` (`data_error | format_param | fix`); `precheck` с нерешёнными пунктами → код 2. `precheck_report.md` — без имён.

**Tests:** на синтетике найдены ровно заложенные случаи; с файлом решений — код 0; id пунктов стабильны между запусками.

- [ ] Commit `feat(atyrau): precheck with owner decisions`.

### Task 6: Протоколы — шаблон и сверка копий

**Files:** `templates/protocol_qualification.csv`, `templates/protocol_bracket.csv`, `lib/src/protocols.dart`, `test/protocols_test.dart`.

**Contract:** CSV только с ключами: дисциплина, категория, мишень, позиция, (раунд/матч), суммы, место — без имён. `reconcile(copyA, copyB)` → совпавшие строки в `acceptance/atyrau/expected/` и список расхождений со ссылкой на строку обеих копий. Разбор строгий: неизвестная колонка, пустой ключ, нечисловая сумма — ошибка со строкой.

**Tests:** совпадающие копии → полный expected; заложенное расхождение → не попадает в expected и есть в отчёте; порядок строк в копиях не важен.

- [ ] Commit `feat(atyrau): protocol template and two-copy reconciliation`.

### Task 7: `import` — структура и реестр

**Files:** `lib/src/import/structure.dart`, `lib/src/import/registry.dart`, `test/it/import_structure_test.dart`.

**Contract:** §7.3–7.4 основной спецификации: организация ALTYN ORDA, `tournament` (`closed` в конце импорта), категории, 3 дисциплины × 2 категории на пресетах Task 1, этапы, делегации, `entry`/`entry_member`, `target_assignment` (`target_puta/_jamby/_qalqan`, иначе `targetAssignment`). Люди — через `person_claim` → `resolve_person_claim`; решения (`link`/`create`) сохраняются в `registry_decisions.yaml` и переиспользуются. Идентификаторы детерминированы: UUID v5 от ключей источника. Все записи — ролью, которой разрешено по подпроекту 2 (`nysana_import` / операции оператора организации); где прав не хватает — не обходить, а описать в отчёте исполнителя.

**Tests (it, локальный Supabase):** на синтетике структура создана; повторный запуск ничего не дублирует; сохранённые решения реестра применяются; `consent_status = unknown` у импортированных.

- [ ] Commit `feat(atyrau): import structure and registry`.

### Task 8: `import` — события

**Files:** `lib/src/import/events.dart`, `test/it/import_events_test.dart`.

**Contract:** §7.5 основной спецификации: `source: legacy_import`, роль `nysana_import`, без аренды и устройства, через `submit_events` (тот же триггер). `client_recorded_at` — из полей аудита, иначе ближайшее связанное событие с пометкой `time_inferred`. Квалификация: `score.entered` по подходам (стрелы или `end_total`) → `score.submitted` → подтверждение `legacy`; `tie.resolved(protocol)` для равенств внутри топ-N (порядок из протокола/expected); `tie.resolved(shootoff)` на границе; посев строит ядро (rank из Firestore не копируется); матчи: `roundScores`, `shootOff1/2`; победитель без счёта → `match.legacy_result(... flags: [legacy_no_score])`; протесты → `protest.filed` + `protest.legacy_decided`; этапы → `stage.legacy_certified`. Порядок: квалификация → воркер строит проекции → `stage.started` сетки (сверка посева, §13 подпроекта 2) → сетка. `event_id` — UUID v5 от ключа источника; повтор → `duplicate`. Каждый статус, кроме `accepted`/`duplicate`, — в `import_report.md`.

**Tests (it):** на синтетике все события приняты; заложенный победитель без счёта и `time_inferred` — в отчёте; повторный импорт — только `duplicate`; окна протеста импортированных единиц уже истекли.

- [ ] Commit `feat(atyrau): import events through the ingest trigger`.

### Task 9: `recompute` и `compare`

**Files:** `lib/src/recompute.dart`, `lib/src/compare.dart`, `lib/src/corrections.dart`, `test/it/compare_test.dart`.

**Contract:** `recompute` — воркер в процессе (`WorkerLoop` + `RecomputeQueue` из `nysana_worker`) до пустой очереди и курсора на горизонте. `compare` — таблица §7.6: места и суммы квалификации, пары сетки по раундам с позициями, счёт и победитель каждого матча, итоговые места, размер сетки; три источника (ядро / Firestore / expected) → вывод по таблице; `known_corrections.yaml` (что, почему, кто утвердил, категория из §7.6) снимает расхождение; неописанное → код 2. Отчёт без имён.

**Tests (it):** синтетика + синтетический `known_corrections.yaml` → код 0; удаление одной записи коррекций → код 2 и строка в отчёте; заложенная ошибка переноса протокола классифицируется как «ручная правка протокола или ошибка переноса».

- [ ] Commit `feat(atyrau): recompute and three-source compare`.

### Task 10: `run`, README, CI

**Files:** `lib/src/run.dart`, `tools/atyrau/README.md`, `.github/workflows/atyrau.yml`, раздел в корневом `README.md`.

**Contract:** `run --export <dir> --expected <dir>` на чистом локальном Supabase (`db reset` по флагу) — `precheck → import → recompute → compare`, остановка на первом шаге с кодом ≠ 0. README для владельца: выгрузка (`backup_firestore.mjs --full`), шифрование архива (`7z -p -mhe=on` или `age`), расшифровка во временную папку, прогон, решения по отчётам, повтор, удаление временной папки; псевдонимы и где хранится их таблица. CI: весь `run` на синтетике.

**Tests:** CI-прогон `run` на синтетике — код 0.

- [ ] Commit `feat(atyrau): one-command run, runbook and CI`.

### Task 11 (после реального прогона у владельца): фиксация пресетов @1

Не исполняется в облаке. После реального `precheck` и решений владельца: `frozen: true` у пресетов, при необходимости поправки параметров по решениям `format_param`, `coreVersion` по правилам, тесты.

- [ ] Commit `feat(core): freeze ALTYN ORDA presets @1`.
