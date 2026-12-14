# T22 часть 1: конструктор турнира в админке — план

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** оператор в админке создаёт турнир, программы из пресетов, заявки, места на мишенях и назначения судей без SQL.

**Architecture:** запись конфигурации — серверными функциями `operator_*` (security definer, только `nysana_private.is_platform_operator()`), потому что RLS пускает к заявкам, мишеням и назначениям только персонал турнира с правами (`entry.approve`, `draw.manage`, `staff.manage`), а оператора — нет. Чтение экрана — одной функцией `operator_tournament_setup`. Параметры программ берутся из пресетов ядра (`altynOrdaPresetDrafts` в `packages/core`); сервер раскладывает `params.stages` в строки `stage`. События (старт этапа, счёт) — не в этой части.

**Tech Stack:** Postgres/Supabase (pgTAP), Flutter web (admin), Riverpod 3, go_router, `nysana_core`.

**Spec:** `docs/superpowers/specs/2026-12-15-tournament-engine-ui-design.md` (раздел «1. Конструктор»).

## Global Constraints

- Новая версия схемы 4.22: `schema_version`, `server/worker/lib/src/config.dart expectedSchemaVersion`, тесты `name_hide.test.sql`, `training_comp_publish.test.sql`, `worker_role.test.sql`.
- Функции в `nysana_private` — `revoke execute ... from public` (страж `util.test.sql`); публичные `operator_*` — `revoke ... from public, anon`, `grant ... to authenticated`, проверка оператора первой строкой.
- Структура турнира меняется только до старта квалификации программы (`stage.started_at is null`); иначе ошибка `already_started`.
- Новый турнир: `status = 'draft'`, `visibility = 'private'`, `settings` как у импорта без `import_mode` (`protest_board`, `certification`, `appeals: {enabled: false}`).
- Админка не называет цвета (`no_color_literals_test`); тексты в `apps/admin/lib/l10n/app_{en,ru,kk}.arb`, en — шаблон.
- Имена людей в админке — через уже принятые правила показа (`person_display_name`).

## Review Focus

- Один человек дважды в одной программе (повторный импорт списка) → вторая заявка не создаётся, счётчик «уже были».
- Список из Excel со смешанным полом → в мужскую программу попадают только `sex = 'm'`, остальные в «пропущено: пол»; пол не указан → тоже пропуск с отдельным счётчиком.
- Перестановка на занятое место (мишень/позиция) → два участника меняются местами, а не ошибка уникальности.
- Программа уже стартовала → любая правка структуры отказ `already_started`, экран показывает это словами.
- Судья на мишени, которых нет в программе → отказ `bad_targets` (номер больше числа мишеней программы или меньше 1).

---

### Task 1: миграция 4.22 — функции конструктора

**Files:**
- Create: `supabase/migrations/20261222000600_tournament_setup.sql`
- Create: `supabase/tests/tournament_setup.test.sql`
- Modify: `server/worker/lib/src/config.dart`, `supabase/tests/{name_hide,training_comp_publish,worker_role}.test.sql` (4.21 → 4.22)

**Interfaces (Produces, все `public`, `security definer`, `set search_path = ''`):**
- `operator_organizations() returns table (id uuid, name jsonb)`
- `operator_tournament_create(p_org uuid, p_slug text, p_name jsonb, p_starts date, p_ends date, p_venue text, p_tz text) returns uuid` — slug `^[a-z0-9-]{3,80}$`, занятый → `slug_taken`.
- `operator_tournament_update(p_tournament uuid, p_name jsonb, p_starts date, p_ends date, p_venue text, p_tz text, p_visibility public.visibility) returns void`
- `operator_program_add(p_tournament uuid, p_preset_key text, p_preset_name jsonb, p_params jsonb, p_category text) returns uuid` (id `competition`). `p_category in ('men','women')`; категория создаётся при первой программе (`key`, `name` kk/ru/en, `sex m|f`). Строка `discipline (org_id турнира, key = p_preset_key)` — upsert, `format_key = 'altyn_orda.' || key`. `tournament_discipline.params = p_params`. Этапы — `jsonb_array_elements(p_params->'stages') with ordinality`: `seq = ordinality`, `kind = 'qualification'` если `format like 'qualification.%'`, иначе `'elimination'`, `params = элемент`, `protest_window = элемент->'params'->'protest_window'`. Та же мишень и категория второй раз → `program_exists`.
- `operator_program_remove(p_competition uuid) returns void` — только без заявок, иначе `has_entries`.
- `operator_entry_add(p_competition uuid, p_person uuid) returns uuid` — делегация по `person.country` (создаётся по требованию, `name = {"en": country}`; страна пуста → делегация `'—'`); повтор → `entry_exists`.
- `operator_entries_from_list(p_competition uuid, p_list uuid) returns jsonb` → `{"added": n, "existing": n, "wrong_sex": n, "no_sex": n}`.
- `operator_entry_remove(p_entry uuid) returns void`
- `operator_targets_auto(p_competition uuid, p_per_target int default 4) returns int` (сколько мишеней занято) — заново раскладывает всех заявленных в порядке `entry` создания (`uuid v7` → по `id`): мишень 1 A, B, C, D, мишень 2 A …; `p_per_target between 1 and 4`.
- `operator_target_set(p_entry uuid, p_target int, p_position text) returns void` — `p_position in ('A','B','C','D')`; занято → обмен местами в одной транзакции.
- `operator_staff_assign(p_tournament uuid, p_person uuid, p_role text, p_competition uuid default null, p_targets int[] default null) returns uuid` — `p_role in ('director','head_judge','judge','secretary')`; `scope = {}` для всех, кроме `judge`: `{"disciplines":[td], "categories":[cat], "targets":[...]}` (оба аргумента обязательны → иначе `judge_scope_required`; номер вне `1..max(target_no)` программы → `bad_targets`).
- `operator_staff_revoke(p_assignment uuid) returns void` — `valid_to = now()`.
- `operator_tournament_setup(p_tournament uuid) returns jsonb` — `{tournament:{id,slug,name,starts_on,ends_on,venue,timezone,visibility,status}, programs:[{competition_id, preset_key, category, started, entries:[{entry_id, person_id, nysana_no, name, country, target_no, position}]}], staff:[{assignment_id, person_id, nysana_no, name, role, competition_id, targets}]}`; имя — `public.person_display_name`.
- Ошибки: не оператор — `42501 not_authorized` (как `operator_set_tournament_major`); остальное — `22023` с кодом в сообщении (коды выше и `already_started`, `not_found`, `bad_slug`, `bad_dates`, `bad_program`, `bad_role`).

- [ ] **Step 1: тесты pgTAP** в `tournament_setup.test.sql` (`tests.new_user`, оператор через `insert into public.platform_staff`, люди через `tests.world`): не оператор → `not_authorized`; создание турнира → `draft/private`; `program_add` Пута/мужчины → 2 этапа `qualification` seq 1 и `elimination` seq 2; повтор → `program_exists`; `entries_from_list` со списком из 3 мужчин, 1 женщины и 1 без пола → `{"added":3,"existing":0,"wrong_sex":1,"no_sex":1}`, повтор → `added 0, existing 3`; `targets_auto` для 5 заявок → `2`, места `1A 1B 1C 1D 2A`; `target_set` на занятое → обмен; `staff_assign` judge с `{3}` при двух мишенях → `bad_targets`; с `{1,2}` → scope содержит td, категорию и `[1,2]`; после `update stage set started_at = now()` квалификации → `entry_add`, `target_set`, `targets_auto`, `program_remove` дают `already_started`; `setup` отдаёт программу с заявками и местами.
- [ ] **Step 2:** `npx supabase test db` — новые тесты падают (функций нет).
- [ ] **Step 3:** миграция по интерфейсам выше; версия 4.22 в трёх тестах и воркере.
- [ ] **Step 4:** `npx supabase db reset && npx supabase test db` — все тесты зелёные.
- [ ] **Step 5:** коммит «T22 часть 1: функции конструктора турнира (схема 4.22)»; отдельный PR, мердж после зелёного CI, дождаться `migrate-cloud`.

### Task 2: данные конструктора в админке

**Files:**
- Modify: `apps/admin/pubspec.yaml` (`nysana_core: path: ../../packages/core`)
- Create: `apps/admin/lib/data/setup_types.dart`, `apps/admin/lib/data/setup_repository.dart`, `apps/admin/lib/data/supabase_setup_repository.dart`
- Modify: `apps/admin/lib/data/providers.dart` (`setupRepositoryProvider`)
- Create: `apps/admin/test/data/setup_types_test.dart`, `apps/admin/test/fixtures/tournament_setup.json`, `apps/admin/test/support/fake_setup_repository.dart`

**Interfaces:**
- Consumes: функции Task 1; `altynOrdaPresetDrafts` (`key`, `name`, `params`) из `nysana_core`.
- Produces:
  - `class TournamentSetup { SetupTournament tournament; List<SetupProgram> programs; List<SetupStaff> staff; static TournamentSetup fromJson(Map<String, Object?>) }`, `SetupProgram { competitionId, presetKey, category ('men'|'women'), started, entries }`, `SetupEntry { entryId, personId, nysanaNo, name, country, int? target, String? position }`, `SetupStaff { assignmentId, personId, nysanaNo, name, role, competitionId?, List<int> targets }`, `ListImportResult { added, existing, wrongSex, noSex }`.
  - `abstract interface class SetupRepository` с методами один-в-один к функциям Task 1, возвращающими `OpResult<…>` (тот же тип, что `OperatorRepository`), плюс `Future<OpResult<String>> addProgram(String tournamentId, String presetKey, String category)` — сам берёт пресет из `altynOrdaPresetDrafts` и шлёт `name` и `params`.
  - Коды ошибок сервера → `OpError` с `code` (`slug_taken`, `program_exists`, `entry_exists`, `already_started`, `bad_targets`, `judge_scope_required`, `has_entries`, `not_authorized`, `not_found`).
- [ ] **Step 1:** тест `setup_types_test.dart`: разбор `fixtures/tournament_setup.json` (2 программы, участник без места → `target == null`, судья с мишенями `[1, 2]`); неизвестная категория → `FormatException`.
- [ ] **Step 2:** `cd apps/admin && flutter test test/data/setup_types_test.dart` — падает.
- [ ] **Step 3:** типы, интерфейс, Supabase-реализация (`rpc` по именам Task 1), фейк в памяти для виджет-тестов.
- [ ] **Step 4:** тест зелёный, `flutter analyze` чистый.
- [ ] **Step 5:** коммит.

### Task 3: экраны конструктора

**Files:**
- Modify: `apps/admin/lib/features/tournaments/tournaments_screen.dart` (кнопка «Новый турнир», строка турнира ведёт в `/tournaments/:id`)
- Create: `apps/admin/lib/features/tournaments/new_tournament_dialog.dart`, `apps/admin/lib/features/tournaments/setup_screen.dart` (вкладки «Программы», «Участники», «Мишени», «Судьи»)
- Modify: `apps/admin/lib/app/router.dart` (`/tournaments/:id`), `apps/admin/lib/l10n/app_{en,ru,kk}.arb`
- Test: `apps/admin/test/features/setup_test.dart`

**Interfaces:**
- Consumes: `SetupRepository`, `TournamentSetup` (Task 2); поиск человека — существующий `OperatorRepository.findPeople`; списки — `ParticipantListsRepository`.
- Produces: маршрут `/tournaments/:id`; ключи виджетов `setup-new-tournament`, `setup-add-program`, `setup-add-person`, `setup-from-list`, `setup-targets-auto`, `setup-add-staff`.
- Поведение: «Программы» — список с «Добавить программу» (мишень из пресетов × мужчины/женщины), удалить без заявок; «Участники» — по программе: «Из списка» (выбор загруженного Excel-списка → итог «добавлено N, уже были N, не тот пол N, пол не указан N»), «Добавить по Nysana ID», удалить; «Мишени» — сетка мишень × A–D, «Раздать по порядку» (по 4 или по 2 на мишень), тап по участнику → лист выбора места; «Судьи» — роль, человек, для судьи программа и мишени чипами. Стартовавшая программа — только чтение с пометкой.
- [ ] **Step 1:** виджет-тесты на фейке: создать турнир → открывается экран турнира; добавить программу Пута/мужчины; «Из списка» показывает итог с четырьмя числами; «Раздать по порядку» → 5 участников на мишенях 1–2; перестановка на занятое место меняет двоих; судья на мишени `3` при двух мишенях → текст ошибки `bad_targets`; стартовавшая программа — кнопки скрыты.
- [ ] **Step 2:** тесты падают.
- [ ] **Step 3:** экраны и тексты (en/ru/kk), `flutter gen-l10n`.
- [ ] **Step 4:** `flutter test` в `apps/admin` зелёный, `flutter analyze` чистый.
- [ ] **Step 5:** проверка вживую на локальном Supabase (оператор, 6 тестовых людей, список); снимок экрана турнира 390×844 → `docs/screens/shots/a_constructor.webp`, в `screens.json` карточка `constructor` → `built`, `shot: a_constructor`; `node docs/screens/build_screens.mjs`.
- [ ] **Step 6:** `docs/architecture/map.json`: T22 `todo` → `partial` (`why`: «Конструктор в админке готов; дальше пульт и судейский режим»), `node docs/architecture/build_map.mjs`; коммит, PR, мердж после зелёного CI, переопубликовать карты.
