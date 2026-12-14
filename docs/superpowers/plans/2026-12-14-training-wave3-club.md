# Тренировки, третья волна, часть 1: клуб и клубное соревнование — план

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** клуб со вступлением по QR/коду и ролями; клубное соревнование (квалификация → таблица → перестрелка → сетка → матчи) с одного телефона без интернета; после финала копии результатов каждому члену клуба и страница соревнования в клубе.

**Architecture:** клуб — онлайн-таблицы `club`/`club_member` с RLS и RPC, клиент — новый пакет `packages/club`. Соревнование — новые таблицы канала тренировок (`training_comp*`, владелец — ведущий), логика сетки и таблицы — чистые функции в `packages/sync`. Копии участникам создаёт сервер внутри `training_push` при статусе `finished` (детерминированные id, пересборка при правке).

**Tech Stack:** Flutter/Dart (riverpod, go_router, drift), Supabase Postgres (plpgsql, RLS, pgTAP), gen-l10n (kk/ru/en).

**Spec:** `docs/superpowers/specs/2026-12-14-training-wave3-club-design.md`

## Global Constraints

- Каждая часть = миграционный PR, потом клиентский PR; клиентский — только после зелёного `migrate-cloud` (веб выходит сам при мердже).
- Миграции только расширяющие (первая строка `-- nysana:migration expand`, тест `migration_labels_test`), `schema_version` по одной: часть 1 → `"4.14"`, часть 2 → `"4.15"`, часть 3 → `"4.16"`; в той же миграции правятся `server/worker/lib/src/config.dart` (`expectedSchemaVersion`), `supabase/tests/worker_role.test.sql`, `supabase/tests/name_hide.test.sql`. Новые таблицы воркер и импорт не читают — добавить их в инвариант `worker_role`.
- `training_push` — копия последней версии (`20261218000100_training_mood_scale.sql`) плюс новые разделы.
- Вступление в клуб только с Nysana ID (`app_user.person_id is not null`); имя в составе — из `person` (без отчества), `name_hide` уважается.
- Сетка: варианты 1/2 (4 места), 1/4 (8), 1/8 (16). Предложение по числу участников N: N ≤ 8 → 1/2, 9–16 → 1/4, ≥ 17 → 1/8. Матч сетки: 3 подхода, сумма, ничья → одна стрела ближе к центру (как матч волны 2). Матч за 3-е — переключатель, по умолчанию включён.
- Перестрелка только на границе прохода: круги по одной стреле, равные стрелы — ведущий отмечает ближнюю к центру. Равные выше границы делят место; порядок посева среди них — жребий с сидом `compId` (повторяемый).
- Тексты — kk, ru, en сразу (`apps/nysana/lib/l10n/app_*.arb`); цвета только из `packages/ui`.
- Flutter 3.38.6; `dart format`, `flutter analyze`, `dart test` (`packages/sync`, `packages/club`), `flutter test` (`apps/nysana`), `supabase test db`.
- Карта `docs/architecture/map.json`, фаза «Тренировки»: новые T32 «Клуб», T33 «Клубное соревнование», T34 «Результаты соревнования участникам»; PR части ставит статус своей задачи.
- Ревью-исправления — коммитами в ту же ветку; PR мерджится сам при зелёном CI.

## Review Focus

- Ведущего лишили роли (или он вышел из клуба), пока вечер шёл офлайн: сервер отклоняет `training_comp*` (`club_not_leader`), соревнование остаётся на телефоне с пометкой «не отправлено», остальные тренировки синхронизируются. Тест в задаче 5.
- Правка квалификации после построения сетки: если в матчах сетки ещё нет подходов — сетка пересобирается; если есть — правка запрещена (`CompError.bracketStarted`). Тест в задачах 4 и 6.
- Людей меньше, чем мест (6 человек, 1/4): 2 лучших проходят 1/4 без матча; 3 человека и 1/2: 1-й ждёт в финале. Тест в задаче 4.
- Перестрелка, где все промахиваются несколько кругов подряд, и мишень с зонами (Қалқан түрік, «Орта Азия»): кругов сколько угодно, сравниваются очки стрелы. Тест в задаче 4.
- Пересылка завершённого соревнования (повторный push, правка после финала): копии не дублируются, лишние удаляются. Тест в задаче 8.

---

## Часть 1. Клуб (T32)

### Задача 1. Миграция клуба

**Files:**
- Create: `supabase/migrations/20261219000100_club.sql`, `supabase/tests/club.test.sql`
- Modify: `server/worker/lib/src/config.dart`, `supabase/tests/worker_role.test.sql`, `supabase/tests/name_hide.test.sql`

**Interfaces:**
- Produces (таблицы): `club(id uuid pk, name text 1..80, city text 1..60, logo_url text null, join_code text unique ~ '^[A-Z2-9]{6}$', created_by uuid → app_user, created_at)`; `club_member(club_id, user_id → app_user, roles text[] ⊂ {'head','leader','coach'}, status text in ('pending','active','left','removed'), requested_at, decided_at, pk (club_id,user_id))`. Ровно один `head` среди `active` (частичный unique index).
- Produces (RPC, `security definer`, `authenticated`):
  - `club_create(p_name text, p_city text) returns uuid` — требует `person_id`; создатель `active` с `{head,leader}`.
  - `club_preview(p_code text) returns table(club_id uuid, name text, city text)` — по коду, без состава.
  - `club_join(p_code text) returns uuid` — заявка `pending` (повтор — без ошибки; `removed` — `club_removed`).
  - `club_decide(p_club uuid, p_user uuid, p_accept boolean)` — только head.
  - `club_set_roles(p_club uuid, p_user uuid, p_roles text[])` — только head; передача `head` снимает его с прежнего.
  - `club_leave(p_club uuid)` — head не может выйти, пока он единственный head (`club_head_must_transfer`).
  - `club_rotate_code(p_club uuid) returns text`, `club_update(p_club uuid, p_name text, p_city text, p_logo_url text)` — head.
  - `club_roster(p_club uuid) returns table(user_id uuid, nysana_no text, display_name text, roles text[], status text)` — только `active` член; заявки видит только head.
  - `my_clubs() returns table(club_id uuid, name text, city text, roles text[], status text)`.
- RLS: прямой `select` на `club` — только активным членам; на `club_member` — нет (только RPC). Коды ошибок `P0001`: `no_person`, `club_not_found`, `club_not_head`, `club_removed`, `club_head_must_transfer`, `club_invalid`.

- [ ] pgTAP `club.test.sql`: без `person_id` `club_create` → `no_person`; создатель — `active` `{head,leader}`; `club_preview` по коду отдаёт имя и город и не отдаёт состав; `club_join` → `pending`, не head не может `club_decide` → `club_not_head`; после `accept` второй видит `club_roster`, посторонний — `club_not_found`; head передаёт head → у прежнего `head` снят; единственный head `club_leave` → `club_head_must_transfer`; `removed` повторный `club_join` → `club_removed`; имя скрытого (`name_hide`) в `club_roster` — «Скрыто» по правилу `name_hide`.
- [ ] `supabase test db` — падает.
- [ ] Миграция; `schema_version` `"4.14"`; правка `config.dart` и двух тестов.
- [ ] `supabase test db` и `dart test` в `server/worker` — зелёные; коммит. **PR «миграция клуба», мердж, ждать `migrate-cloud`.**

### Задача 2. Пакет `packages/club`

**Files:**
- Create: `packages/club/pubspec.yaml` (имя `nysana_club`, зависит от `supabase_flutter` как `packages/id`), `lib/nysana_club.dart`, `lib/src/club_models.dart`, `lib/src/club_repository.dart`, `lib/src/supabase_club_repository.dart`, `lib/src/roster_cache.dart`
- Test: `packages/club/test/club_repository_test.dart`, `test/roster_cache_test.dart`
- Modify: CI workflow, где перечислены пакеты для `dart test` (по образцу `packages/competitions`)

**Interfaces:**
- Produces:
  - `enum ClubRole { head, leader, coach }`, `enum MemberStatus { pending, active, left, removed }` (wire = имя).
  - `final class ClubSummary { String id, name, city; Set<ClubRole> roles; MemberStatus status; bool get canLead => roles.contains(head) || roles.contains(leader); }`
  - `final class ClubMember { String userId, nysanaNo, displayName; Set<ClubRole> roles; MemberStatus status; }`
  - `abstract interface class ClubRepository { Future<String> create(String name, String city); Future<({String id, String name, String city})?> preview(String code); Future<void> join(String code); Future<void> decide(String clubId, String userId, bool accept); Future<void> setRoles(String clubId, String userId, Set<ClubRole> roles); Future<void> leave(String clubId); Future<String> rotateCode(String clubId); Future<List<ClubSummary>> myClubs(); Future<List<ClubMember>> roster(String clubId); }`
  - `sealed class ClubError implements Exception` с вариантами по кодам задачи 1.
  - `final class RosterCache { RosterCache(KeyValue store); Future<void> save(String clubId, List<ClubMember>); List<ClubMember>? load(String clubId); }` — `KeyValue` = `get(String)/set(String,String)`; в приложении — SharedPreferences.

- [ ] Тесты: `SupabaseClubRepository` на фейковом RPC-клиенте мапит `P0001 club_not_head` → `ClubError.notHead`; `roster` разбирает роли и статусы; `RosterCache` round-trip и `load` неизвестного клуба → `null`.
- [ ] Прогнать — падают; реализовать; зелёные; коммит.

### Задача 3. Экраны клуба

**Files:**
- Create: `apps/nysana/lib/features/training/club/club_providers.dart`, `my_club_screen.dart`, `club_create_sheet.dart`, `club_invite_sheet.dart`, `club_join_screen.dart`, `club_member_sheet.dart`
- Modify: `apps/nysana/lib/app/router.dart` (маршруты `/training/club`, `/training/club/:id`, `/club/join/:code`), `training_screen.dart` (вход «Мой клуб»), `l10n/app_{kk,ru,en}.arb`, `apps/nysana/pubspec.yaml` (`nysana_club`)
- Test: `apps/nysana/test/features/training/club_test.dart`

**Interfaces:**
- Consumes: `ClubRepository`, `RosterCache` (задача 2).
- Produces: `clubRepositoryProvider`, `myClubsProvider`, `clubRosterProvider(clubId)` (сеть, при ошибке — кеш с пометкой «нет связи»); QR кодирует `NYSANA_PUBLIC_URL/club/join/<code>`.

- [ ] Виджет-тесты на фейковом репозитории: без клубов — «Создать клуб» и «Вступить по коду»; создание → экран клуба с head; у head есть «Пригласить» (QR + код) и заявки с «Принять/Отклонить»; у члена этих кнопок нет; `/club/join/ABC234` показывает имя клуба и «Отправить заявку», после — «Заявка отправлена»; без Nysana ID — переход к получению ID; офлайн — состав из кеша и плашка.
- [ ] Прогнать — падают; реализовать; `flutter test`, `flutter analyze` — зелёные.
- [ ] `map.json`: T32 → done; коммит. **PR «клуб», мердж.**

## Часть 2. Соревнование на телефоне ведущего (T33)

### Задача 4. Логика соревнования

**Files:**
- Create: `packages/sync/lib/src/training/club_comp.dart` (экспорт в `nysana_sync.dart`)
- Test: `packages/sync/test/unit/club_comp_test.dart`

**Interfaces:**
- Produces:
  - `enum BracketSize { semi(4), quarter(8), eighth(16) }` с `slots`; `BracketSize suggestBracket(int entrants)` (≤ 8 → semi, 9–16 → quarter, ≥ 17 → eighth).
  - `final class QualRow { String entryId; int total; int centre; }` (`centre` — стрел в старшей зоне мишени; для мишеней «1 за попадание» = 0).
  - `final class Standing { String entryId; int place; int total; bool tiedAtCut; }`; `List<Standing> standings(List<QualRow> rows, {required int cut})` — сортировка по `total`, потом `centre`; равные делят `place`; `tiedAtCut` у группы, которая пересекает границу `cut`.
  - `final class ShootoffRound { Map<String,int> arrows; String? closest; }`; `List<String> resolveCut(List<Standing> s, int cut, List<ShootoffRound> rounds)` — id прошедших в порядке посева, бросает `CompError.shootoffNeeded(group, places)` пока группа не разрешена.
  - `List<int> seedOrder(int slots)` — классический порядок (для 8: `[1,8,4,5,2,7,3,6]`); `List<BracketMatch> buildBracket(List<String> seeds, BracketSize size)` — пустые места = пропуск (`bye`), матчей с `bye` не стреляют.
  - `String? winner(BracketMatchState m)` — сумма трёх подходов, ничья → `shootoffWinner`; `List<FinalPlace> places(...)`: 1, 2, 3 (без бронзы — два третьих), дальше по кругу вылета, внутри — по месту в таблице, потом не прошедшие по таблице.
  - Жребий: `List<String> drawOrder(List<String> tied, String seed)` — детерминированный от `seed`.

- [ ] Тесты: `suggestBracket(8) == semi`, `(12) == quarter`, `(16) == quarter`, `(17) == eighth`; `seedOrder(8) == [1,8,4,5,2,7,3,6]`, `seedOrder(4) == [1,4,2,3]`; 6 человек в `quarter` → посевы 1 и 2 проходят 1/4 без матча; 3 человека в `semi` → 1-й в финале без матча; 4 равных на 3 места → `shootoffNeeded(group: 4, places: 3)`; круг `{a:1,b:1,c:0,d:1}` → `c` выбыл; два круга всех промахов → всё ещё не решено; зоны: стрелы `{a:2,b:1}` → `a` выше; равные стрелы и `closest: 'b'` → `b` выше; ничья в матче без `shootoffWinner` → `winner == null`; места без бронзы → два третьих.
- [ ] Прогнать — падают; реализовать; зелёные; коммит.

### Задача 5. Миграция соревнования

**Files:**
- Create: `supabase/migrations/20261220000100_training_comp.sql`, `supabase/tests/training_comp.test.sql`
- Modify: `config.dart`, `worker_role.test.sql`, `name_hide.test.sql`

**Interfaces:**
- Produces (владелец `owner_id`, `server_seq`, `client_updated_at`, `deleted` — как остальные `training_*`):
  - `training_comp(id, owner_id, session_id null, club_id → club, discipline_key, discipline_label, distance_m, ends, arrows, scoring, bracket_size smallint in (4,8,16), bronze bool, status text in ('qual','shootoff','bracket','finished'), shootoffs jsonb, started_at, finished_at)`.
  - `training_comp_entry(id, owner_id, comp_id, member_user_id uuid null, display_name text 1..100, guest bool, seed smallint null)` — `guest` ⇔ `member_user_id is null`.
  - `training_comp_end(id, owner_id, entry_id, end_no, hits smallint | scores smallint[])` — проверки как `training_end` (одно из двух по `scoring`).
  - `training_comp_match(id, owner_id, comp_id, round smallint, slot smallint, entry_a, entry_b null, ends_a jsonb, ends_b jsonb, shootoff_winner text in ('a','b') null)`.
- `training_push` разделы `comps`, `comp_entries`, `comp_ends`, `comp_matches`; строка `comps` отклоняется (`rejected`, причина `club_not_leader`), если у владельца сейчас нет `head`/`leader` в `active` членстве клуба; `member_user_id` должен быть членом этого клуба (иначе `club_not_member`). `training_pull` отдаёт новые таблицы. `schema_version` `"4.15"`.

- [ ] pgTAP: ведущий пушит соревнование с одним членом и одним гостем — принято; не ведущий — `rejected club_not_leader`; ведущий, у которого роль сняли, повторный push — `rejected`; посторонний `member_user_id` — `club_not_member`; `hits > arrows` — `training_invalid`; `training_pull` отдаёт все четыре таблицы только владельцу.
- [ ] `supabase test db` — падает; миграция; зелёный; коммит. **PR «миграция соревнования», мердж, ждать `migrate-cloud`.**

### Задача 6. Соревнование в дневнике

**Files:**
- Modify: `packages/sync/lib/src/training/model.dart` (`TrainingTable.comps`, `compEntries`, `compEnds`, `compMatches`; wire `comps`, `comp_entries`, `comp_ends`, `comp_matches`), `diary.dart`, `store_drift.dart`
- Create: `packages/sync/lib/src/training/club_comp_diary.dart`
- Test: `packages/sync/test/unit/club_comp_diary_test.dart` (Memory и Drift в памяти)

**Interfaces:**
- Consumes: функции задачи 4.
- Produces: `extension ClubCompDiary on TrainingDiary`: `Future<String> startComp(CompSetup s)` (`CompSetup {clubId, target, distanceM, ends, arrows, bracket, bronze, List<CompEntrant> entrants}`; `CompEntrant {memberUserId?, displayName}`), `setCompEnd(entryId, endNo, {int? hits, List<int>? scores})`, `addShootoffRound(compId, ShootoffRound)`, `buildCompBracket(compId)`, `setMatchEnd(matchId, endNo, side, {hits|scores})`, `setMatchShootoff(matchId, 'a'|'b')`, `finishComp(compId)`, `deleteComp(compId)`; `Stream<CompView> watchComp(compId)` (`CompView`: строки таблицы, группа перестрелки, сетка, места, `rejected`).
- Правка квалификации при сетке с подходами → `CompError.bracketStarted`; без подходов — сетка пересобирается.

- [ ] Тесты: полный вечер на 6 участников (1 гость) в `semi` → места 1–6; правка подхода после `buildCompBracket` без матчей → сетка новая, после подхода в матче → `bracketStarted`; `finishComp` при недоигранном матче → `CompError.matchesOpen`; round-trip через Drift сохраняет `shootoffs`.
- [ ] Прогнать — падают; реализовать; зелёные; коммит.

### Задача 7. Экраны соревнования

**Files:**
- Create: `apps/nysana/lib/features/training/club/comp_setup_screen.dart`, `comp_entry_screen.dart`, `comp_table_sheet.dart`, `comp_shootoff_sheet.dart`, `comp_bracket_screen.dart`, `comp_match_screen.dart`
- Modify: `router.dart` (`/training/comp/:id`), `my_club_screen.dart` и `training_screen.dart` (кнопка «Клубное соревнование» у `canLead`), `l10n`
- Test: `apps/nysana/test/features/training/club_comp_test.dart`

**Interfaces:**
- Consumes: `ClubCompDiary` (задача 6), `clubRosterProvider` (задача 3), каталог мишеней `TrainingTarget`, ввод подхода из `block_sheet.dart`/матча волны 2 (переиспользовать виджеты ввода попаданий и зон, не копировать).

- [ ] Виджет-тесты: настройка предлагает 1/2 при 8 отмеченных и 1/4 при 12; экран ввода «Подход 3 из 5» — строка на участника, итог пересчитывается; таблица показывает черту прохода; при равенстве на черте — лист «Перестрелка: 4 человека на 3 места»; сетка 1/2 с переходом в матч; «Завершить» неактивна, пока есть открытые матчи; без сети всё работает (фейковый транспорт падает).
- [ ] Прогнать — падают; реализовать; `flutter test`, `flutter analyze` — зелёные.
- [ ] `map.json`: T33 → done; коммит. **PR «клубное соревнование», мердж.**

## Часть 3. Результаты участникам (T34)

### Задача 8. Миграция раздачи копий

**Files:**
- Create: `supabase/migrations/20261221000100_training_comp_publish.sql`, `supabase/tests/training_comp_publish.test.sql`
- Modify: `config.dart`, `worker_role.test.sql`, `name_hide.test.sql`

**Interfaces:**
- Produces:
  - `training_session.origin_comp_id uuid null`, `training_session.stats_hidden bool default false`; `training_block`/`training_end` копий — `origin_comp_id` тоже.
  - `nysana_private.training_comp_publish(p_comp uuid)` — вызывается в конце `training_push`, если в пачке была любая строка соревнования со статусом `finished` (или удаление): для каждого `entry` с `member_user_id` upsert сессии (название «Клубное соревнование · <клуб>», `started_at` соревнования), блока `ends` квалификации, подходов, блоков `match` (соперник — `display_name`, `opponent_kind 'person'`, `opponent_person_id` по `nysana_no` члена) и их подходов; id — `nysana_private.uuid_from_text(comp_id || ':' || user_id || ':' || slot)` (md5 → uuid); строки копии, которых больше нет, — `deleted`. Новые `server_seq`, чтобы `training_pull` участника их получил.
  - `training_push` владельца копии: изменения строк с `origin_comp_id` отклоняются (`training_read_only`), кроме `stats_hidden` у сессии.
  - `club_competitions(p_club uuid) returns table(comp_id uuid, finished_at timestamptz, discipline_key text, distance_m int, entrants int, winner text)` и `club_competition(p_comp uuid) returns jsonb` (таблица, сетка, места) — только активным членам клуба; незавершённые не видны.
  - `schema_version` `"4.16"`.

- [ ] pgTAP: завершённое соревнование (2 члена + гость) → у каждого члена одна сессия с квалификацией и матчами, у гостя — ничего; повторный push того же → копий столько же; правка подхода квалификации после финала → копия обновилась; удаление соревнования → копии `deleted`; член правит блок копии → `training_read_only`; `stats_hidden` меняется; `club_competition` не члену → `club_not_found`, член видит места.
- [ ] `supabase test db` — падает; миграция; зелёный; коммит. **PR «миграция раздачи», мердж, ждать `migrate-cloud`.**

### Задача 9. Копии и страница соревнования в приложении

**Files:**
- Modify: `packages/sync/lib/src/training/diary.dart` (`TrainingSessionInfo.originCompId`, `statsHidden`, `readOnly`; команды правки на `readOnly` → `TrainingError.readOnly`; `setStatsHidden`), `progress.dart`, `journal.dart` (пропускать `statsHidden`), `session_screen.dart` (метка «Клубное соревнование», без правки, переключатель «Не учитывать в статистике»), `packages/club` (`competitions(clubId)`, `competition(compId)`), `my_club_screen.dart` (список соревнований)
- Create: `apps/nysana/lib/features/training/club/club_comp_result_screen.dart` (таблица, сетка, места)
- Test: `packages/sync/test/unit/training_comp_copy_test.dart`, `apps/nysana/test/features/training/club_comp_result_test.dart`

- [ ] Тесты: копия из `training_pull` (строки с `origin_comp_id`) попадает в «Мой прогресс» (стрелы, % по мишени) и в «Матчи»; `statsHidden` убирает её из обоих; правка блока копии → `TrainingError.readOnly`, экран не показывает кнопок правки; экран клуба показывает список и места.
- [ ] Прогнать — падают; реализовать; все тесты, `flutter analyze` — зелёные.
- [ ] `map.json`: T34 → done; коммит. **PR «результаты участникам», мердж.**
