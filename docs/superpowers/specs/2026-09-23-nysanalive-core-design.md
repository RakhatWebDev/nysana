# NysanaLive — ядро платформы: дизайн

- **Статус:** утверждена владельцем 2026-09-23 (редакция 3 — с четырьмя уточнениями при утверждении; редакция 4 — статусы заявки по моменту и счёт перестрелки в `tie.resolved`, при утверждении плана подпроекта 1)
- **Дата:** 2026-09-23
- **Дополнения:** подпроект 2 (схема, триггер приёма, RLS) — [2026-09-24-nysana-db-design.md](2026-09-24-nysana-db-design.md)
- **Область:** модель данных, многоарендность и доступ, ядро правил и подсчёта, воркер, офлайн-синхронизация, импорт ALTYN ORDA и приёмка, тестирование. Интерфейсы (судейский ввод, админка, TV/OBS, публичный сайт) — **вне** этой спецификации, проектируются последними отдельным циклом поверх ядра.
- **Предшественник:** приложение ALTYN ORDA (Flutter + Firebase), заморожено: только багфиксы, остаётся деплоябельным; Firebase-проект не удаляется и не отключается, пока новая система не проведёт хотя бы один реальный турнир.

---

## 0. Цель

Перейти от «одна организация, один активный турнир на весь бэкенд» к платформе, на которой несколько федераций и организаторов одновременно ведут свои турниры по своим регламентам без правки кода, с единым реестром людей, судейской сетью и официальными итогами, которые считает сервер.

Порядок работ (совпадает с §11): ядро (`nysana_core`) → схема, триггер приёма и доступ → воркер → синхронизация → импорт и приёмка → интерфейсы.

### Критерии успеха

1. Два турнира разных организаций идут одновременно на одном экземпляре; ни одна строка одного арендатора не видна и не изменяема другим, кроме явно разрешённых межорганизационных делегаций.
2. Новая дисциплина собирается администратором из шаблона и параметров без релиза, если её формат уже есть в ядре.
3. Судья вводит результаты без связи; ни одно введённое событие не теряется молча и не принимается молча.
4. Официальные итоги считает сервер; сертифицировать этап по устаревшим итогам невозможно физически.
5. Импорт ALTYN ORDA (Атырау, 11–15.09.2026) и пересчёт воркером совпадают с официальными протоколами один в один; каждое расхождение — либо баг ядра, либо утверждённая запись в `known_corrections`.

---

## 1. Принятые решения

| Вопрос | Решение |
|---|---|
| Бэкенд | Supabase: Postgres + RLS по `org_id`, Auth, Realtime. Обязательна возможность self-host в РК. |
| Клиенты | Flutter везде. Публичный сайт проектируется так, чтобы его можно было вынести на веб-фреймворк: он читает только публичные REST-снимки и Broadcast-каналы. |
| Ядро | Отдельный чистый Dart-пакет `nysana_core` без ввода-вывода. В БД — сырые данные, итоги считает ядро. |
| Официальный подсчёт | Dart-воркер на сервере (тот же `nysana_core`) пишет проекции. Клиенты считают тем же кодом локально — только для отклика и офлайна. |
| Модель результатов | Журнал событий (append-only) + проекции. Исправление — новое компенсирующее событие. |
| Люди | Единый реестр платформы (`person`); турнир ссылается через заявки и назначения. |
| Правила | Шаблоны форматов в ядре + параметры в БД. Новый тип формата — релиз ядра. |
| Устройства ввода | Установленное приложение Android/iOS; веб — запасной вариант с арендой не дольше 2 часов. |
| Переход | Новый monorepo `nysana`; старое приложение заморожено; импорт ALTYN ORDA через реестр с той же дедупликацией, что и новые записи. |

### Структура репозитория

```
nysana/
  packages/core/        nysana_core — форматы, свёртка, проверки (чистый Dart)
  packages/sync/        движок офлайн-синхронизации (чистый Dart, подменяемые транспорт и хранилище)
  server/worker/        Dart-воркер
  supabase/             миграции, функции, RLS, pgTAP-тесты
  acceptance/atyrau/    конвейер приёмки, expected/ (только ключи), known_corrections.yaml
  apps/                 Flutter-клиенты (вне этой спецификации)
  docs/
```

---

## 2. Доступ, роли, жизненный цикл результата

### 2.1 Граница арендатора

- `organization` — арендатор (`kind: federation | organizer`). У турнира ровно одна организация-хозяин.
- Каждая таблица уровня турнира несёт `tournament_id` и денормализованный `org_id` — RLS без join на каждую строку.
- `app_user` (учётная запись, `id = auth.uid`) и `person` (человек в реестре) — разные сущности; связь необязательна. У большинства атлетов учётной записи нет.
- `delegation(tournament_id, name, country, home_org_id NULL)` — команда на конкретном турнире. `home_org_id` может указывать на **другого** арендатора — это механизм межорганизационной подачи заявок.

### 2.2 Права и роли

Права — фиксированный enum в ядре:

```
tournament.configure  rules.approve        rules.reapprove      staff.manage
entry.submit          entry.approve        entry.status_change  draw.manage
score.write           score.correct        score.enter_on_behalf
confirmation.record   tie.resolve
stage.start           stage.protest_window stage.validate
result.certify        certification.revoke result.publish
bracket.override
protest.file          protest.sign         appeal.decide
timer.control         broadcast.control    quarantine.resolve
delegation.read       protocol.export
```

Роль — набор прав: `role(id, org_id NULL, key, name jsonb, permissions permission[])`. `org_id NULL` — неизменяемый системный пресет; организация может собрать свою роль из существующих прав, но не может создать новое право.

Назначение: `staff_assignment(tournament_id, person_id, role_id, scope jsonb, valid_from, valid_to, granted_by)`. `scope`: `{disciplines, categories, targets, delegation_id}`. Назначения не удаляются; отзыв ставит `valid_to` — история прав нужна для разбора офлайн-событий.

Системные пресеты ролей:

| Роль | Права | Область |
|---|---|---|
| `director` | tournament.configure, staff.manage, entry.approve, draw.manage, stage.start, result.publish, protocol.export | турнир |
| `technical_delegate` | rules.approve, rules.reapprove, stage.validate, result.certify, certification.revoke, quarantine.resolve | турнир |
| `head_judge` | score.correct, score.enter_on_behalf, tie.resolve, entry.status_change, bracket.override, stage.start, stage.protest_window, stage.validate, result.certify, certification.revoke, rules.reapprove, protest.sign, quarantine.resolve | турнир или дисциплина |
| `judge` | score.write, confirmation.record | дисциплины / категории / мишени |
| `jury` | appeal.decide | турнир |
| `chief_secretary` | protest.sign, entry.approve, draw.manage, protocol.export, result.publish | турнир |
| `secretary` | entry.approve, draw.manage, protocol.export | турнир |
| `credentials_chair` | protest.sign | турнир |
| `timekeeper` | timer.control | дисциплины / поле |
| `broadcast` | broadcast.control | турнир |
| `team_manager` | entry.submit, protest.file, delegation.read | своя `delegation_id` |

Уровень организации: `org_membership(org_id, user_id, role owner|admin)`. Уровень платформы: `platform_staff(user_id, role operator)`.

Проверка прав — одна функция `has_perm(tournament, perm, target_scope, at timestamptz DEFAULT now())`, используется RLS и приёмом событий.

**Тип события → требуемое право.** Триггер приёма отклоняет (`rejected`) событие неизвестного типа и событие, у автора которого нет права из этой таблицы на область события. «+ условие» проверяется там же, под блокировкой.

| Событие | Право | Дополнительное условие |
|---|---|---|
| `score.entered`, `score.submitted` | `score.write` в области | или `score.enter_on_behalf` с `on_behalf_of_person_id`, `reason`, `source: paper` |
| `match.completed` | `score.write` в области матча или `score.correct` | воркер сверяет с ядром: событие есть, а матч не решён → `match_completion_invalid`; матч решён, а события нет → `match_completion_missing` |
| `shootoff.measured` | `score.write` в области | — |
| `shootoff.judged` | `score.correct` | — |
| `score.corrected`, `score.voided` | свои события в entered/submitted — `score.write`; иначе `score.correct` | `authority_ref` по таблице §2.6 |
| `score.voided` события класса этапа (`bracket.override`, `seed.swapped`, `entry.status_changed`, `tie.resolved`, `match.legacy_result`) | `score.correct` (`head_judge`) | обязателен `authority_ref`; цель — событие того же этапа (§2.9) |
| `confirmation.recorded` | `confirmation.record` | атлет по QR-токену — после v1 |
| `protest.filed` | `protest.file` (только своя делегация) | в окне протеста; при `disputed` создаётся автоматически от автора подтверждения |
| `protest.decision_signed` | `protest.sign` | роль автора входит в `protest_board.roles`; один `person` — одна подпись |
| `appeal.filed` | `protest.file` | `appeals.enabled` |
| `appeal.decided` | `appeal.decide` | `appeals.enabled`; автор не подписывал решение коллегии |
| `tie.resolved` | `tie.resolve` | этап не `validated`; `method: draw` — только через серверную функцию жребия (§4.3) |
| `entry.status_changed` | `entry.status_change` | только после `stage.started`; до старта статус меняется в конфигурации с `entry.approve` |
| `target.reassigned` | `draw.manage` | только после `stage.started` |
| `seed.swapped`, `bracket.override` | `bracket.override` | обязателен `authority_ref` |
| `stage.started` | `stage.start` | предыдущий этап `certified`; все группы равных, влияющие на посев, разрешены |
| `stage.protest_window_changed` | `stage.protest_window` | только после старта; до старта — конфигурация с `tournament.configure` |
| `stage.scoring_closed` | `stage.validate` | все единицы этапа в `submitted` или дальше |
| `stage.validated` | `stage.validate` | проверка актуальности §2.8 |
| `stage.certified` | `result.certify` | роль автора — в списке подписантов; подписи от разных `person` |
| `certification.revoked` | `certification.revoke` | этап certified — `authority_ref` на решение окончательной инстанции; этап validated — без него |
| `stage.published` | `result.publish` | этап `certified` |
| `rules.approve` | `rules.approve` | `params_validated_hash = hash(params)` |
| `rules.reapproval_signed` | `rules.reapprove` | роль автора — в списке подписантов переутверждения; разные `person` |
| `quarantine.resolved` | `quarantine.resolve` | — |
| `timer.*` | `timer.control` в области | — |
| `stage.legacy_certified`, `match.legacy_result`, `protest.legacy_decided` | только `nysana_import` | `source: legacy_import` |

Действия над реестром (`person.merged`, `person.unmerged`, обезличивание) не относятся к турниру. Это серверные функции только для `platform operator`, они пишутся в `config_audit`, а не в `event_log`.

**Служебная роль `nysana_import`** — роль Postgres, а не строка в `role`. Назначить её через интерфейс или `staff_assignment` нельзя, выдаёт её только оператор на время импорта.

- **Где действует:** только в турнирах с `settings.import_mode = true`, созданных ею же.
- **Что может писать:**
  - конфигурацию этих турниров: организация, турнир, категории, программы, этапы, делегации, заявки, мишени;
  - в журнал — только `source: legacy_import`, событие без аренды и устройства;
  - типы событий: `score.entered`, `score.submitted`, `confirmation.recorded`, `match.completed`, `entry.status_changed`, `tie.resolved` (кроме `method: draw`), `stage.started`, `match.legacy_result`, `protest.filed`, `protest.legacy_decided`, `stage.legacy_certified`.
  - `match.completed` добавлен подпроектом 5 (импорт Атырау, каталог событий v2): матч, решённый счётом или перестрелкой, без действующего `match.completed` несёт флаг `match_completion_missing`, а окно протеста сетки (якорь `match_completed`) без него не открывается и не истекает. Время события — время старой системы (`client_recorded_at`), поэтому окна импортированных матчей уже истекли (§7.5).
  - `entry.status_changed` добавлен подпроектом 5 (каталог событий v3): несостоявшийся финал (ответ владельца 5c) выражается как `dns` обоих финалистов на этапе сетки — финал становится `void`, 1-е место не присуждается, финалисты делят 2-е, бой за 3-е даёт 4-е и 5-е. Импорт пишет его только в этом случае и только со статусом `dns`; квалификационный статус и сумма участника не меняются. **Правило БД** (триггер приёма, `ingest_content`): `entry.status_changed` с `source: legacy_import` принимается только со статусом `dns` и только на этапе вида `elimination`; иначе отказ `legacy_status_not_dns` / `legacy_status_not_elimination`.
- **Что не может:** всё остальное, в том числе любые события без `source: legacy_import`, события вне своих турниров и `person.merged`.
- **Обратное правило:** `source: legacy_import` от любой другой роли отклоняется.
- **Выход из режима:** после импорта `import_mode` выключается, и роль теряет запись в турнир.

### 2.3 Межорганизационная подача заявок

1. Директор турнира организации A создаёт делегацию и либо приглашает организацию B (`home_org_id = B`), либо сам назначает `team_manager`.
2. `admin` организации B назначает `team_manager` на эту делегацию — единственное право B внутри турнира A.
3. `team_manager` подаёт `entry_request` на людей из реестра; нового человека — через `person_claim` (прямое создание `person` запрещено).
4. `secretary` / `chief_secretary` принимает или отклоняет. `team_manager` видит сырые результаты и протоколы только своей делегации и подаёт протесты только за своих.

### 2.4 Разбор `person_claim` и реестр

- **Связать заявку с существующим `person` или создать новый** (`verified = false`) — `secretary` турнира-хозяина; кандидатов-дублей предлагает воркер (§5.6).
- **Слияние двух существующих `person`** (`person.merged`) — только `platform operator`: затрагивает историю других арендаторов. Разъединение — `person.unmerged`, тоже только оператор.
- **Верификация** (`verified_by_org`) — `admin` федерации страны человека.

### 2.5 Жизненный цикл результата

Единица результата (`result_unit`) — подход квалификации или раунд дуэли. Состояние единицы (`authority_state`) и этапа (`stage.lifecycle`) ведёт **синхронно триггер приёма** (§2.8), не воркер.

```
entered → submitted → confirmed ─────────────────► (этап) validated → certified → published
              │           ▲
              ▼           │
          disputed → протест → решение коллегии → [апелляция → решение жюри]
```

| Переход | Событие | Кто |
|---|---|---|
| entered | `score.entered` (стрелы подхода, возможно частично) | судья |
| → submitted | `score.submitted` | судья |
| → confirmed | `confirmation.recorded(accepted)` | судья со своего устройства; позже атлет по QR-токену |
| → disputed | `confirmation.recorded(disputed)` — автоматически порождает `protest.filed` | судья / атлет |
| протест | `protest.filed` в пределах окна протеста этапа | `team_manager` |
| решение | `protest.decision_signed(outcome)` от разных `person`; вступает в силу при кворуме с одинаковым исходом | роли коллегии |
| апелляция | `appeal.filed` / `appeal.decided`, только если `appeals.enabled` | `team_manager` / `jury` |
| → validated | `stage.validated` | `head_judge` / `technical_delegate` |
| → certified | `stage.certified` — одна или две подписи | роли-подписанты |
| → published | `stage.published` | `director` / `chief_secretary` |

**Параметры турнира:**

- `certification.required_signers: 1 | 2` и список ролей-подписантов. Подписи — от **разных `person_id`**; один человек с двумя ролями не подписывает дважды.
- `protest_board: {roles: [credentials_chair, head_judge, chief_secretary], quorum: all | majority}`. Разные исходы подписей → флаг `protest_board_disagreement`. Коллегия из одной роли — частный случай.
- `appeals.enabled` (ALTYN ORDA: `false`). Независимость апелляции: триггер отклоняет `appeal.decided`, если его автор подписывал оспариваемое решение коллегии.
- **Окончательная инстанция турнира** — `jury`, если апелляции включены, иначе коллегия по протестам.

**Окно протеста — по этапам:** `stage.protest_window = {duration, anchor}`.
- Значение по умолчанию берётся из параметров формата. Директор переопределяет его до старта этапа, после старта — только событием `stage.protest_window_changed` (§2.2).
- `anchor` — от какого момента идёт отсчёт:

| `anchor` | Момент отсчёта | Кто ставит дедлайн |
|---|---|---|
| `unit_submitted` | `score.submitted` единицы | триггер, для этой единицы |
| `match_completed` | событие `match.completed` | триггер, для всех единиц матча |
| `stage_completed` | событие `stage.scoring_closed` | триггер, для всех единиц этапа |

- Момент отсчёта — **эффективное время** события `effective_at` (§3.6), а не часы устройства.
- `match.completed` пишет судья, когда по его локальной свёртке матч решён. Триггер не вычисляет победителя: он только ставит дедлайн по этому событию. Воркер сверяет событие с ядром (§2.2).
  - **`match_completion_missing`** — ядро считает матч решённым, а события нет. Окно протеста не открыто. `head_judge` может поставить `match.completed` сам (право `score.correct`).
  - **`match_completion_invalid`** — событие есть, а матч по ядру не решён. Когда матч решён, флаг снимается сам — действующим уже записанным `match.completed`; ошибочное событие снимает `score.voided`. Новое `match.completed` для снятия флага не нужно: оно только переносит начало окна протеста (действует последнее, см. ниже).
  - Действует последнее `match.completed` матча по порядку свёртки ядра (§5.2), не аннулированное `score.voided`; окно протеста отсчитывается от его `effective_at`. Триггер и ядро используют одно и то же правило: при новом `match.completed` или аннулировании действующего триггер **пересчитывает дедлайн** всех единиц матча. Ядро отдаёт действующее событие в результате матча (`completed_event_id`, `completed_at_ms`).
  - Оба флага блокируют `stage.validated`: они входят в проверку актуальности §2.8.
  - **Исключения.** `match_completion_missing` ставится только для матча, решённого на линии: по очкам, перестрелке, замеру или решением судьи. Матч, решённый без стрельбы (`walkover`, `bye`, `legacy`), в событии завершения не нуждается: окно протеста такого матча не открывается. `match_completion_invalid` не ставится, если матч `void` (двойное отсутствие): `match.completed` у такого матча не ошибка, а запись, что встреча закрыта.
- ALTYN ORDA в сетке: `{duration: 30 min, anchor: match_completed}` — по регламенту, 30 минут после окончания встречи. Для квалификации см. открытый вопрос в §10.

### 2.6 Компенсирующие события

События не изменяются и не удаляются. Исправление очков — новое событие `score.corrected` / `score.voided` с `supersedes_event_id`. Решение этапа (`bracket.override`, `seed.swapped`, `entry.status_changed`, `tie.resolved`, `match.legacy_result`) аннулируется событием `score.voided` от `head_judge` (с `authority_ref`) или заменяется новым решением.

Компенсирующие события:

| Событие | Смысл |
|---|---|
| `score.corrected(supersedes, new_value, reason, authority_ref)` | замена значения |
| `score.voided(supersedes, reason, authority_ref)` | аннулирование |
| `certification.revoked(stage, authority_ref)` | снятие validated/certified |
| `bracket.override(slot, entry, authority_ref)` | ручное решение по сетке |
| `seed.swapped(authority_ref)` | перестановка посева после старта |

Кто может исправлять — по состоянию на момент исправления (проверяет триггер под блокировкой):

| Состояние | Кто | `authority_ref` |
|---|---|---|
| entered / submitted, не подтверждён | тот же судья, только свои события | не нужен |
| confirmed / disputed | `head_judge` | решение коллегии или `quarantine.resolved` |
| этап validated | `head_judge` | сначала `certification.revoked` |
| этап certified / published | по решению окончательной инстанции | + `certification.revoked` и повторная сертификация |

- **Сетка:** исправление матча, после которого в следующем матче уже есть события, сетку автоматически не переписывает — воркер ставит `bracket_conflict`, решение человека: `bracket.override` или `score.voided`.
  - `bracket_conflict` по стороне матча ставится, когда участники, по которым на этой стороне есть очки, отличаются от «законного» участника: `bracket.override`, если он есть, иначе расчётного по сетке. На экране остаётся участник с очками («прилипание»), без тихой перезаписи.
  - `bracket_conflict` по участнику (`entry:<id>`) ставится, когда один участник занимает два живых слота: два матча одного круга или одновременно финал и бой за 3-е место. Пока такой флаг есть, итоговые места не считаются.
- **Аннулирование аннулирования:** `score.voided`, цель которого — сам `score.voided`, ничего не меняет (no-op).
- **Отмена ошибочного аннулирования очков:** `score.corrected`, цель которого — `score.voided` события очков, заменяет значение; так и отменяется ошибочный void. Правило действует только для void уровня очков. Аннулирование решения этапа отменяется только новым решением; `score.corrected` аннулирующего void триггер отклоняет (§2.9).
- **Два автора одной стрелы** без `supersedes` в режиме `single` — оба события принимаются, проекция ставит `score_conflict`, единица не считается подтверждённой до `score.corrected` от `head_judge`.

**Инвариант снятия флагов.** У каждого блокирующего флага ядра (`FlagCode.blocking`) есть снимающее его событие человека. CI проверяет это табличным тестом (`test/stage/flag_clearing_test.dart`): ключи таблицы совпадают с `FlagCode.blocking`, поэтому новый флаг без пути снятия роняет сборку.

| Флаг | Снимающее событие |
|---|---|
| `score_conflict` | `score.corrected` от `head_judge` |
| `invalid_value` по субъекту | `score.corrected` (или `score.voided` негодного ввода) |
| `invalid_value` по id события | `score.voided` этого события |
| `incomplete_value` | `score.corrected` полным значением |
| `tie_unresolved` | `tie.resolved` |
| `tie_resolution_stale` | новое `tie.resolved` с текущим составом группы |
| `tie_order_contradicts_score` | `score.voided` этого `tie.resolved` или новое непротиворечивое `tie.resolved` |
| `bracket_conflict` по стороне | `bracket.override` |
| `bracket_conflict` по участнику | `bracket.override` второго слота (например, боя за 3-е место) |
| `match_completion_missing` | `match.completed` |
| `match_completion_invalid` | `score.voided` ошибочного `match.completed` (либо флаг снимается сам, когда матч решён) |
| `shootoff_exhausted` | `shootoff.judged` |
| `protest_board_disagreement` | новое `protest.decision_signed`, приводящее к совпадению исходов (дополнение подпроекта 2, §13.2) |

Правила, на которых держится инвариант:

- **Флаг по id события.** `invalid_value` с `ref = eventId` ставится событию с неизвестной ссылкой: исправлению без известной цели («сироте»), неверному `tie.resolved`, `entry.status_changed` на чужого участника, `match.completed` / `shootoff.measured` / `shootoff.judged` / `match.legacy_result` на неизвестный матч, `bracket.override` на неизвестный матч или участника, `seed.swapped` вне сетки. `score.voided` такого события снимает флаг; сам void сиротой не считается, а void от него — no-op.
- **Аннулирование решения этапа.** `score.voided`, цель которого — событие класса этапа того же этапа, аннулирует его целиком: свёртка пропускает это событие, как отсутствующее. Аннулирование не зависит от порядка: ядро сначала собирает цели всех таких void этапа, затем сворачивает без них. Void от аннулирующего void — no-op (как и любой void-of-void), поэтому аннулирование решения этапа отменяется только новым решением. Повторный void той же цели (сироты, события с флагом по id или решения этапа) — тоже no-op, а не сирота. Последствия: после аннулирования override сторона снова считается по сетке (или «прилипает» по очкам с `bracket_conflict`); после аннулирования `entry.status_changed(dns)` участник снова активен; после аннулирования `tie.resolved` группа снова не разрешена.

### 2.7 Бумажный резерв

- **Ввод за другого:** право `score.enter_on_behalf`; онлайн-событие с `on_behalf_of_person_id`, обязательными `reason` и `source: paper`. В режиме `double` засчитывается как ввод названного человека; два ввода единицы по-прежнему от двух разных названных людей. В протоколе помечается «с бумажной карточки».
- **Ручная выгрузка очереди** с устройства — §6.8.

### 2.8 Приём событий, аренда и офлайн

**Аренда** `scoring_lease(id, tournament_id, org_id, person_id, device_id, scope, issued_at, expires_at, revoked_at)` выдаётся онлайн при «Начать работу»; область — пересечение запроса и назначения; срок — до конца соревновательного дня плюс запас (веб-устройства — не дольше 2 часов). Аренда — серверная правда о том, что устройству разрешено вводить без связи.

**Отправка** — RPC `submit_events(batch)`; на каждое событие статус `accepted | quarantined | rejected | duplicate | duplicate_mismatch`; транзиентный `retry` (истёк `lock_timeout` или превышен лимит частоты; событие не записано) не хранится. RLS на вставку проверяет только то, что честно проверяемо всегда: автор = `auth.uid()`, устройство принадлежит автору, аренда (если указана) принадлежит автору и устройству. Поэтому очередь устройства всегда опустошается.

**Онлайн-события** (решения, конфигурация, ввод за другого) идут с `lease_id NULL`: права — `has_perm(now())`; нет прав → `rejected` сразу.

**Решение о приёме** принимает триггер `BEFORE INSERT` — не воркер:

| Статус | Условие |
|---|---|
| `accepted` | аренда действует на серверный момент получения, событие в её области, проверки §2.6 пройдены |
| `quarantined` | аренда истекла/отозвана до получения; устройство отозвано (`device_revoked`); событие вне текущего назначения, но в области аренды; исправление без нужного `authority_ref`; ручная загрузка очереди (`manual_import`) |
| `rejected` | структурно негодное: чужая аренда, неизвестная сущность, область целиком вне аренды |

- **Время:** официальное время события — `effective_at`. Для всех источников, кроме `legacy_import`, это `server_received_at`; для `legacy_import` — `client_recorded_at` из полей аудита старой системы (§7.5). `client_recorded_at` живых событий служит только для разбора; выход его за отрезок [выдача аренды, получение] — повод для карантина. В ядре `Event.effectiveAtMs` (JSON `effective_at_ms`) — это колонка `effective_at`, переведённая в миллисекунды UTC.
- **Карантин** разбирает `head_judge` / `technical_delegate` событием `quarantine.resolved`, в том числе **массово**: `event_ids[]` или фильтр `{device_id, lease_id, client_seq от–до, reason}`; исход по каждому событию — `quarantine_outcome`.
- **Проекции** строятся из `accepted` и из принятых после карантина.

**Блокировки** (порядок захвата всегда «этап → единица»):

| Класс события | Блокировки |
|---|---|
| lifecycle: `stage.started/scoring_closed/validated/certified/published`, `certification.revoked`, `stage.protest_window_changed`, `bracket.override`, `seed.swapped`, `tie.resolved`, `rules.reapproval_signed`, `score.voided` события класса этапа (аннулирование) | `stage FOR UPDATE` |
| `match.completed` | `stage FOR SHARE` + все `result_unit` матча `FOR UPDATE` в порядке `id` |
| очки, исправления, подтверждения, протесты, решения по единице | `stage FOR SHARE` + `result_unit FOR UPDATE` |
| `quarantine.resolved` | этапы выбранных событий `FOR UPDATE`, затем их единицы `FOR UPDATE` по `id` (дополнение подпроекта 2, §13.1 п. 12) |

Под блокировками триггер присваивает `unit_event_no` (счётчик единицы), `stage_event_no` (счётчик этапа) и записывает в обычное событие `stage_event_no_seen`.

**Проверка актуальности перед `stage.validated` / `stage.certified`** (под `stage FOR UPDATE`, т. е. все предыдущие события этапа уже зафиксированы):

- нет событий этапа (`accepted`/`quarantined`) с `(tx_id, seq)` выше курсора проекции `proj_stage_status`, кроме собственной транзакции;
- нет неразобранного карантина по этапу;
- флаги этапа пусты: `score_conflict`, `tie_unresolved`, `tie_resolution_stale`, `tie_order_contradicts_score`, `invalid_value`, `incomplete_value`, `bracket_conflict`, `protest_board_disagreement`, `match_completion_missing`, `match_completion_invalid`, `shootoff_exhausted`.

**Двойной ввод слепой:** в режиме `double` значения второго автора по той же единице скрыты от автора, пока его собственный `score.submitted` по ней не принят — в `events_since` (security definer), в RLS на `proj_unit_score` и в служебном канале (только id и статусы). `head_judge` видит оба.

### 2.9 Что обязан отклонять триггер приёма (контракт с ядром)

Ядро проверяет событие без БД и без состояния этапа (§4.4). Следующее может проверить только триггер приёма, и он обязан это делать:

1. `tie.resolved`:
   - `order` — перестановка `members`;
   - `shootoff_scores` допустим только при `method: shootoff` и содержит тех же людей, что `members`;
   - `method: draw` — только из `draw_lots`.
2. `entry.status_changed` / `bracket.override` / `target.reassigned`: участник принадлежит полю этого этапа (а не просто существует в турнире).
3. `seed.swapped`: `seed_a` / `seed_b` в пределах 1..фактический размер сетки.
4. `score.corrected` / `score.voided`: `supersedes_event_id` обязателен и указывает на событие того же этапа. Для цели уровня очков — ещё и той же единицы (для событий уровня матча — той же единицы матча).
   - `score.voided`, цель которого — событие класса этапа (`bracket.override`, `seed.swapped`, `entry.status_changed`, `match.legacy_result`, `tie.resolved`), допускается только от `head_judge` с `authority_ref` и аннулирует это событие (§2.6); триггер проверяет право и то, что цель — событие того же этапа. Это событие уровня этапа (без единицы). Override можно и заменить новым override.
   - `score.voided` аннулирующего void принимается на уровне этапа и ничего не меняет (no-op).
   - `score.corrected`, цель которого — аннулирующий void, отклоняется: аннулирование решения этапа отменяется только новым решением.
5. `quarantine.resolved`:
   - нужен `event_ids` или `filter`;
   - `client_seq_from <= client_seq_to`.
6. `rules.reapproval_signed`: `to_version > from_version`.
7. События уровня матча (`match.completed`, `shootoff.measured`, `shootoff.judged`) получают отдельную `result_unit` уровня матча и `unit_event_no` под её блокировкой; каждое событие несёт `seq`.
8. События о неизвестных сущностях отклоняются (`rejected`).

Ядро помечает такие события флагом `invalid_value` по `eventId`. Триггер — первая линия защиты; если такое событие всё же принято, флаг снимает `score.voided` этого события (§2.6, инвариант снятия флагов).

---

## 3. Схема БД

Сквозные принципы: id — UUID v7; тексты для людей — `jsonb {kk, ru, en, …}`; «архивировать и обнулить» не существует — турнир переходит в `status = archived`; два класса данных — **конфигурация** (изменяемые таблицы, каждое изменение пишется в `config_audit` общим триггером) и **результаты** (только журнал и проекции); все представления — `security_invoker = true`.

### 3.1 Платформа и доступ

```
organization     (id, kind, name jsonb, country, default_locale, created_at)
app_user         (id = auth.uid, person_id NULL, locale)
platform_staff   (user_id, role)
org_membership   (org_id, user_id, role owner|admin)
device           (id, user_id, label, platform android|ios|web, session_id, registered_at, revoked_at, revoked_by)
role             (id, org_id NULL, key, name jsonb, permissions permission[], scope_required bool)
staff_assignment (id, tournament_id, org_id, person_id, role_id, scope jsonb, valid_from, valid_to, granted_by)
scoring_lease    (id, tournament_id, org_id, person_id, device_id, scope jsonb, issued_at, expires_at, revoked_at)
```

### 3.2 Реестр людей (общий для платформы, без `org_id`)

```
person             (id, family_name, given_name, patronymic NULL, latin_name, name_order,
                    birth_date, sex, country, merged_into NULL, verified_by_org NULL,
                    consent_status granted|withdrawn|unknown, consent_scope text[],
                    consent_source paper_form|delegation|federation|app|legacy,
                    consent_recorded_by, consent_at, anonymized_at NULL, created_at)
person_identifier  (person_id, kind federation_id|wa_id|doc_hash, value, key_version)  UNIQUE(kind, value)
person_claim       (id, tournament_id, delegation_id, submitted_by,
                    family_name, given_name, patronymic NULL, latin_name, birth_date, sex, country,
                    doc_hash NULL, key_version NULL,
                    status pending|linked|created|rejected, resolved_person_id, resolved_by, purged_at NULL)
event_note         (event_id, text, anonymized_at NULL)   -- свободный текст к событию, вне журнала
claim_candidates   (claim_id, person_id, score, reasons jsonb)          -- пишет воркер
judge_accreditation(id, person_id, issuer_org_id NULL, country NULL, level, valid_from, valid_until)
```

- Вошедшие пользователи читают ограниченный набор полей через представление (без даты рождения и идентификаторов); полные данные — `secretary` турниров, где человек заявлен, и `admin` его федерации.
- `doc_hash = HMAC-SHA256(key, normalize(номер))`; ключ — в Vault/окружении сервера, не в таблицах; вычисление только в серверной функции; номер документа открытым текстом не хранится нигде.
- `merged_into` без цепочек: при слиянии A→B все `merged_into = A` переписываются на B; слияние в уже слитую запись запрещено триггером. Ссылки из заявок остаются на исходный id; чтение — `resolve_person(id)` / представление `person_resolved`.

### 3.3 Правила

```
discipline            (id, org_id NULL, key, name jsonb, format_key, format_version, params jsonb, based_on NULL)
tournament_discipline (id, tournament_id, org_id, discipline_id, params jsonb, format_version,
                       rules_hash, params_validated_hash NULL, params_errors jsonb NULL, approved_event_id NULL)
```

`rules.approve` фиксирует `rules_hash` и требует `params_validated_hash = hash(params)` — хеш пишет воркер после проверки ядром (§4.4).

### 3.4 Структура турнира

```
tournament   (id, org_id, slug, name jsonb, starts_on, ends_on, venue, timezone,
              visibility public|unlisted|private, status draft|entries_open|running|closed|archived,
              settings jsonb)   -- подписанты, коллегия, апелляции, окна по умолчанию, локали, device_revoke_grace
category     (id, tournament_id, org_id, key, name jsonb, sex, age_class)
competition  (id, tournament_id, org_id, tournament_discipline_id, category_id, kind individual|team)
stage        (id, competition_id, tournament_id, org_id, kind qualification|elimination|aggregate, seq,
              params jsonb, protest_window jsonb {duration, anchor}, started_at NULL,
              lifecycle open|validated|certified|published,   -- ведёт триггер
              stage_event_no, scoring_closed_at, bracket_size)  -- ведёт триггер; дополнение подпроекта 2
match        (id, stage_id, tournament_id, org_id, round, position)   -- только структура
result_unit  (id, stage_id, tournament_id, org_id, kind end|round|shootoff|match,
              entry_id NULL, match_id NULL, seq,
              authority_state, unit_event_no, submitted_at, protest_deadline)  -- ведёт триггер
result_unit_side (unit_id, side, entry_id, authority_state, submitted_at, protest_deadline)
                                                   -- ведёт триггер; дополнение подпроекта 2, §5
```

### 3.5 Заявки и поле

```
delegation        (id, tournament_id, org_id, name jsonb, country, home_org_id NULL)
entry_request     (id, tournament_id, org_id, delegation_id, competition_id, person_id NULL, claim_id NULL,
                   status, submitted_by, decided_by)
entry             (id, tournament_id, org_id, competition_id, delegation_id, kind individual|team,
                   name jsonb NULL, bib, status active|withdrawn|dns|dsq)
entry_member      (entry_id, person_id, role athlete|reserve, seq)
target_assignment (entry_id, stage_id, tournament_id, org_id, target_no, position)
```

- Индивидуальная заявка — ровно один `entry_member` (проверка триггером).
- **Снимок при старте:** `stage.started` несёт замороженный состав, места на мишенях и посев. После старта `entry` и `target_assignment` соответствующей программы закрыты для изменения триггером; изменения — только событиями: `entry.status_changed(dns|dsq|withdrawn)` (`head_judge`), `target.reassigned` (`secretary`), `seed.swapped` / `bracket.override` (`head_judge` с `authority_ref`).
- Поздняя заявка до старта — новая строка `target_assignment`, чужие места не пересчитываются.

### 3.6 Журнал событий

```
event_log (
  seq                  bigserial PRIMARY KEY,
  tx_id                xid8 NOT NULL DEFAULT pg_current_xact_id(),
  event_id             uuid NOT NULL UNIQUE,
  tournament_id, org_id, stage_id NULL, unit_id NULL,
  device_id NULL, lease_id NULL, author_user_id, author_person_id,
  on_behalf_of_person_id NULL, source text,          -- device|paper|manual_import|legacy_import
  side NULL, level NULL, uploaded_by NULL,     -- дополнение подпроекта 2, §13.1 п. 8
  client_seq           bigint NULL,
  unit_event_no NULL, stage_event_no NULL, stage_event_no_seen NULL,
  type text, payload jsonb, payload_hash bytea,
  supersedes_event_id uuid NULL, authority_ref uuid NULL,
  client_recorded_at NULL, server_received_at timestamptz NOT NULL DEFAULT now(),
  effective_at         timestamptz NOT NULL,   -- ставит триггер: legacy_import → client_recorded_at, иначе server_received_at
  ingest_status accepted|quarantined|rejected, ingest_reason text,
  UNIQUE (device_id, client_seq)
)
INDEX (tournament_id, tx_id, seq), (stage_id, tx_id, seq), (unit_id, unit_event_no),
      (tournament_id, ingest_status) WHERE ingest_status <> 'accepted'

quarantine_outcome (resolution_event_id, event_id, outcome accept|reject)
live_timer         (stage_id, state jsonb, updated_at)   -- зеркалит триггер
```

- События таймера (`timer.*`) пишутся в журнал (доказательство при протесте «стрела после сигнала»); последнее состояние триггер синхронно зеркалит в `live_timer` и публикует через `realtime.send()` — таймер не зависит от воркера.
- Секционирование не вводится: объём турнира — сотни тысяч строк. Секционирование по `tournament_id` можно ввести позже без изменения контракта.

### 3.7 Проекции (пишет только воркер)

Каждая строка несёт `computed_at_seq` и `core_version`.

```
proj_stage_status   (stage_id, cursor_tx, cursor_seq, computed_at_stage_event_no, flags text[], error NULL)
proj_unit_score     (unit_id, side, arrows jsonb, total, flags jsonb)
proj_standing       (stage_id, entry_id, rank, total, tiebreak jsonb, tie_group NULL, qualified bool, seed NULL)
proj_match          (match_id, entry1, entry2, state jsonb, status, winner_entry, live jsonb)
proj_bracket_slot   (stage_id, round, position, entry_id, source, conflict bool)
proj_final_ranking  (competition_id, entry_id, place)
proj_team_standing  (stage_id, group_key, rank, points, breakdown jsonb)
proj_protest        (protest_event_id, unit_id, status, deadline, signatures jsonb, appeal_status)
worker_cursor       (tournament_id, cursor_tx, cursor_seq, core_version, rebuilt_at)
worker_lease        (singleton, epoch bigint, holder, heartbeat_at)
recompute_job       (id, scope, reason, priority, status, requested_by, report jsonb)
```

### 3.8 Публичное чтение и realtime

- `broadcast_state(tournament_id, program jsonb, updated_by)` — конфигурация, запись только с `broadcast.control`.
- **Публичные снимки:** представления `public_*` поверх проекций, справочников и `live_timer`, с RLS-политиками для `anon` «турнир публичный». К `event_log`, `result_unit` и полным данным `person` у `anon` доступа нет.
- **Публичный realtime — Broadcast-каналы, не Postgres Changes:** воркер после записи проекций в той же транзакции публикует `realtime.send()` в `t:{tournament_id}:public` сообщение `{kind, ids, computed_at_seq}`. Клиент, заметивший пропуск по `computed_at_seq`, перечитывает снимок через REST.
- **Служебный канал** `t:{tournament_id}:staff` — приватный, доступ через RLS на `realtime.messages`, содержимое фильтруется по области.

### 3.9 Персональные данные

**Журнал содержит только идентификаторы.** В `payload` событий нет персональных данных открытым текстом: только id (`entry_id`, `person_id`, `unit_id`), значения стрел, коды причин и решения.
- Свободный текст к событию (пояснение к `reason`, текст протеста) хранится в `event_note`, а событие ссылается на заметку. Журнал остаётся неизменным, а заметку можно обезличить.
- **Проверка `payload` — по списку разрешённых полей, а не по чёрному списку ключей.**
  - Для каждого типа события в `nysana_core` описан свой класс `payload`: разрешённые поля, их типы и допустимые значения.
  - Из этих описаний генерируется JSON Schema с `additionalProperties: false`. Она попадает в миграцию как таблица `event_payload_schema(type, version, schema)`.
  - Триггер приёма проверяет `payload` через `pg_jsonschema`. Лишнее поле, неверный тип или неизвестный тип события → `rejected` с причиной `payload_schema`.
  - Источник схем один — ядро, так что клиент, воркер и триггер не расходятся.
  - Тесты — в §8.1 и §8.2.

**`person_claim` — типизированные колонки вместо свободного `payload`.**
- Номер документа хешируется **сразу** в RPC `submit_person_claim`: в `doc_hash` через HMAC (§3.2). Открытым текстом он не хранится ни в заявке, ни в логах, ни в журнале.
- После разбора заявки её личные поля очищаются (`purged_at`), остаются связь с `person` и решение.

**Согласие атлета** — поля `consent_*` у `person`:
- статус, область (`results_publication`, `photo`, `broadcast`), источник и кто его записал;
- при импорте ALTYN ORDA — `consent_source: legacy`, `consent_status: unknown`;
- при `consent_status = withdrawn` для области `results_publication` **только публичные страницы** (представления `public_*`, публичный канал, сайт, TV) показывают «Участник № <bib>» вместо имени. Результаты остаются в таблицах;
- **протоколы организатора** (`protocol.export`) и служебные экраны персонала **сохраняют имена** и при `withdrawn`: это документы соревнования, а не публикация;
- `consent_status = unknown` (в том числе весь импорт Атырау): показывать ли имена публично — отдельное решение владельца, открытый вопрос в §10. Пока решения нет, публичные страницы турнира с `unknown` ведут себя как при `withdrawn`.

**Удаление — это обезличивание `person`.** Серверная функция, только для `platform operator`, по обращению человека. Записывается в `config_audit` и в **журнал обезличиваний** (см. ниже):
- имена, дата рождения и страна заменяются обезличенными значениями;
- `person_identifier` удаляется;
- связанные `person_claim` и `event_note` очищаются;
- ставится `anonymized_at`.

Журнал и заявки ссылаются только на id, поэтому остаются целыми, итоги не меняются. В протоколах и проекциях человек отображается как «обезличено».

**Бэкапы** содержат персональные данные до истечения срока хранения. Это прописано в политике бэкапов (§9).

**Журнал обезличиваний.** `config_audit` лежит в той же БД и после восстановления на момент до обезличивания его теряет. Поэтому у обезличиваний свой журнал.
- **Где хранится:** вне основной БД и её цепочки бэкапов — во write-once хранилище объектов (append-only, с блокировкой удаления) на обеих площадках.
- **Что в записи:** `person_id`, время, основание (номер обращения), оператор. Персональных данных в записи нет.
- **Как пишется:** функция обезличивания фиксирует свою транзакцию только после успешной записи в журнал. Если журнал недоступен, обезличивание не выполняется и возвращает ошибку. Молча не записаться оно не может.
- **Повторное применение:** шаг `reapply_anonymizations` применяет все записи журнала к восстановленной БД. Шаг идемпотентен: уже обезличенные `person` пропускаются. Он обязателен в процедуре восстановления (§9) и в учении (§8.9).

---

## 4. Форматы и правила

### 4.1 Дисциплина — конвейер этапов

```json
{
  "stages": [
    { "format": "qualification.ends@1", "params": { },
      "advance": { "count": { "from": "bracket_size" }, "boundary_tie": "resolve" } },
    { "format": "bracket.single_elimination@1", "params": { "bracket_size": { "fixed": 32 } },
      "match": { "format": "match.cumulative@1", "params": { } } }
  ]
}
```

### 4.2 Шаблоны первой версии

**`qualification.ends`** — `ends`, `arrows_per_end`, `arrow_values`, `input: per_arrow | end_total`, `entry_mode: single | double`, `end_time_s`, `end_schedule` (метки подходов, например поза), `arrows_per_member` (командные программы), `tiebreak`, `shootoff`.

**`match.cumulative`** — `rounds`, `arrows_per_round`, `arrow_values`, `input`, `entry_mode`, `end_time_s`, `shootoff`. Итог по сумме.

**`match.sets`** — сетовая система (2/1/0, `win_at`); появляется **после** прохождения приёмки по Атырау.

**`bracket.single_elimination`** — `bracket_size: {fixed: N} | {rule: [...]}`, `third_place`, `byes: top_seeds`, `dsq_effect: forfeit_remaining | annul_all`. Таблица посева генерируется алгоритмом, не хранится в коде. Правило по числу участников (`{rule: [{lt: 50, size: 8}, {lte: 100, size: 16}, {size: 32}]}`) — вид параметра для других регламентов (например, молодёжного чемпионата); число участников считается по снимку `stage.started` квалификации без `dns` до первого подхода; директор переопределяет размер только событием с причиной.

**`aggregate.team_standing`** — источники, группировка `delegation | country`, `best_n`, таблица очков. **Обязателен в первой версии**; правило подсчёта для ALTYN ORDA — открытый вопрос.

**Перестрелка** — последовательность фаз, общая для границы отбора и дуэли:

```json
"shootoff": [
  { "arrows": 9, "arrow_values": [0, 1] },
  { "arrows": 1, "arrow_values": [0, 1] },
  { "decider": "closest_to_center", "measure": "mm" }
]
```

Решающая фаза: `shootoff.measured(entry, distance_mm)` или `shootoff.judged(order)`.

**Walkover.** Если на момент матча у заявки `dns | dsq | withdrawn`, соперник проходит со статусом `walkover` (не идёт в статистику); при двойном отсутствии слот пуст и правило применяется в следующем раунде. Выбывший по walkover занимает место проигравшего в своём раунде.

**`dsq_effect: annul_all`** (пресеты ALTYN ORDA): результаты заявки исключаются из таблиц и итоговых мест, места ниже сдвигаются; уже сыгранные матчи не переигрываются; если дисквалифицированный стоит в следующем раунде — соперник проходит по walkover. Прочтение подлежит сверке с текстом регламента (открытый вопрос).

### 4.3 Тай-брейки и равенства

Элементы цепочки: `total`, `shootoff`, `count_end_value(v)`, `count_arrow_value(v)`, `tie`. Порядка «по фамилии» в ядре нет.

**`tie.resolved(stage_id, groups: [{group_key, members, order, method, reason}])`** — единственный способ упорядочить группы равных, влияющие на посев или отбор: и границу отбора, и равенства внутри топ-N.
- Одно событие разрешает **одну или несколько** групп, у каждой свой `method: shootoff | draw | protocol | other`. Типичный случай — все группы этапа сразу перед `stage.validated`.
- `members` — состав группы на момент решения.
- Право — `tie.resolve`.
- Пока все такие группы не разрешены, блокируются `stage.validated` квалификации и `stage.started` сетки.
- Если после решения исправили очки и состав группы изменился, воркер ставит флаг `tie_resolution_stale` на эту группу.
- **Счёт перестрелки.** При `method: shootoff` группа может нести `shootoff_scores: [{entry_id, total, arrows?}]` — для протокола (колонка Repeated Shooting). Ядро счёт не пересчитывает, но проверяет, что в `order` никто не стоит выше участника с бо́льшим счётом. Иначе флаг `tie_order_contradicts_score`, и решение не применяется. Равный счёт допускает любой порядок: его решает следующая фаза.

**Статусы заявки в квалификации учитывают момент:**
- `dns` (не вышел на первый подход) не ранжируется;
- `withdrawn` (снялся после квалификации) остаётся в таблице квалификации со своим итогом, но исключается из отбора и посева: граница и номера посева считаются только по допущенным, и вместо снявшегося проходит следующий;
- `dsq` — по `dsq_effect`: при `annul_all` не ранжируется, при `forfeit_remaining` остаётся в таблице со своим итогом, но не проходит в отбор.
- Статус квалификации сильнее статуса сетки: `dsq`, записанный на этапе квалификации, не снимается событием `entry.status_changed` этапа сетки. Отменить такую дисквалификацию можно только аннулированием (`score.voided`) исходного события квалификации.

**Жребий (`method: draw`)** проводит только сервер. Клиент не может передать порядок для жребия.
- Серверная функция `draw_lots(stage_id, group_keys[])` (security definer, право вызывающего — `tie.resolve`) генерирует порядок через `gen_random_bytes` и сама пишет событие `tie.resolved`.
- Автор события — вызывающий. В каждой группе сохраняются полученный порядок и `draw_entropy`: байты, из которых выведен порядок, для проверки.
- Ядро только читает записанный порядок, поэтому свёртка остаётся детерминированной.
- Событие `tie.resolved` с `method: draw`, пришедшее не из `draw_lots`, триггер отклоняет.

Будущее правило федерации станет значением `method` по умолчанию, а не зашитым порядком.

### 4.4 API ядра

```dart
FormatRegistry.resolve(key, version)       -> Format
Format.validateParams(json)                -> Params | List<ParamError>   // основная проверка
Format.jsonSchema                          -> Map                         // страховка через pg_jsonschema
fold(StageSnapshot, Iterable<Event>)       -> StageState                  // детерминированно, чисто
validateEvent(Event e, {ValueValidator? values}) -> EventOk | EventInvalid(reasons)
StageState.standings / .bracket / .matches / .flags
```

`validateEvent` работает без БД и без состояния этапа: схема payload, срез v1, правила импорта и бумажного ввода, наличие `supersedes_event_id`, значение стрел (если передан `values`). Проверки, зависящие от этапа, выполняют свёртки (флаги) и триггер приёма (§2.9).

### 4.5 Детерминизм (VM и JS)

- только целые числа в подсчёте; при необходимости — рациональные дроби, без `double`;
- собственная устойчивая сортировка (стандартная `List.sort` не гарантирует устойчивость);
- только упорядоченные коллекции, никакого `hashCode` в логике;
- никакого времени, случайности и ввода-вывода — время только из событий;
- целые не выходят за 2⁵³ (assert в отладке).

### 4.6 Версии

- `format_version` фиксируется при `rules.approve`. Выпущенная версия не меняется по смыслу никогда; исправление — новая версия.
- Смена `core_version` без смены версий форматов обязана давать тот же результат на всех архивных турнирах (регрессия, §8.7).
- **Аварийная смена версии — `rules.reapproved`:** два события `rules.reapproval_signed(tournament_discipline, from, to, reason)` от разных `person` (по умолчанию `technical_delegate` + `head_judge`); вступает в силу по второй подписи; затронутые `validated` этапы откатываются автоматически; если хоть один затронутый этап `certified` — нужен `authority_ref` на решение окончательной инстанции. Воркер пересчитывает и пишет `rules_change_report` (изменившиеся места, проходы, победители) до повторной сертификации.

### 4.7 Пресеты ALTYN ORDA — черновик, версия @1 не зафиксирована

| | Пута | Қалқан | Жамбы |
|---|---|---|---|
| Квалификация | 7 подходов × 9 стрел, `[0,1]` | 7 × 9, `[0,1]` | 5 × 5, `[0,1]` |
| Дуэль | `match.cumulative`, 3 раунда × 9 | 3 × 9 | 3 × 5 |
| `end_time_s` | 180 | 180 | 100 |
| Перестрелка, фаза 1 | 9 стрел `[0,1]` | 9 стрел `[0,1]` | 5 стрел `[0,1]` |
| Перестрелка, фаза 2 | 1 стрела `[0,1]` | 1 стрела `[0,1]` | 1 стрела по мишени Орта Азия, `[0..5]` |
| Решающая фаза | ближе к центру, замер в мм | ближе к центру, решение судьи | открытый вопрос |
| countback / порядок по фамилии | нет | нет | нет |
| Сетка | фиксированная 32 (1/16), бой за 3-е | то же | то же |
| `dsq_effect` | `annul_all` | то же | то же |

Условия фиксации @1: отчёт `precheck` разобран владельцем (§7.2) и закрыты открытые вопросы, помеченные «блокирует @1» (§10).

**Орта Азия** (запланирована, не в первой версии): 9 подходов × 7 стрел, `arrow_values [0..5]`, максимум 315; `end_schedule`: 3 подхода классика, 3 спиной, 3 на коленях; формат дуэли — открытый вопрос.

---

## 5. Воркер

### 5.1 Процесс

- Dart-приложение (`dart compile exe`) в контейнере рядом с Supabase.
- Прямое подключение к Postgres (порт 5432) **без пулера** — сессионный advisory lock и `LISTEN` несовместимы с пулером в режиме транзакций.
- Роль `nysana_worker` (не `service_role`): чтение журнала, конфигурации и справочников; запись только в `proj_*`, `worker_cursor`, `worker_lease`, `recompute_job`, `params_validated_hash/params_errors`, `claim_candidates`; `realtime.send()`.
- Один активный экземпляр через `pg_try_advisory_lock`; резервный ждёт блокировку.
- **Fencing:** получив блокировку, воркер делает `UPDATE worker_lease SET epoch = epoch + 1 RETURNING epoch`. Каждая пишущая транзакция начинается с `proj_begin(:epoch)`, которая берёт `worker_lease FOR SHARE` и бросает исключение при несовпадении эпохи — процесс завершается. Новый держатель эпохи пересобирает открытые этапы с нуля.
- При старте сверяет `schema_version` и `core_version`; при несовпадении не запускается.

### 5.2 Цикл

1. Пробуждение по `pg_notify('events', tournament_id)` из триггера приёма; запасной опрос раз в секунду.
2. Чтение событий выше курсора и **ниже горизонта завершённых транзакций**:
   ```sql
   WHERE (tx_id, seq) > (:cursor_tx, :cursor_seq)
     AND tx_id < pg_snapshot_xmin(pg_current_snapshot())
   ORDER BY tx_id, seq
   ```
3. Упорядочивание внутри этапа по счётчикам триггера: события единицы — строго подряд по `unit_event_no` (дыра = ждать; постоянной дыры не бывает — откат транзакции откатывает счётчик); события этапа — по `stage_event_no`; событие этапа k применяется после всех событий единиц с `stage_event_no_seen < k`. Порядок между разными единицами не важен.
4. Пошаговая свёртка кешированного `StageState`; в памяти только **открытые** этапы (начатые и не `published`), остальные поднимаются по запросу и выгружаются.
5. Запись: одна короткая транзакция на этап — `proj_begin(epoch)`, изменившиеся строки `proj_*`, `proj_stage_status`, курсор, `realtime.send()` в публичный и служебный каналы (сообщение уходит только при коммите).

Снимки состояния на диск в первой версии не делаются.

### 5.3 Пересчёт

- Фоновая очередь `recompute_job`. Каждая итерация цикла: сначала все живые события ниже горизонта, затем **один этап** из очереди с бюджетом ~200 мс.
- Поводы: смена `core_version`, `rules.reapproved`, команда оператора, расхождение самопроверки (периодическая свёртка выборочного этапа с нуля и сравнение с кешем).
- Изменение официального итога (место, проход, победитель) → `recompute_report` + тревога; тихой перезаписи нет.
- **Архив** (`closed`/`archived`) — регрессионная проверка: свёртка в памяти, сравнение, без записи; перезапись архивных проекций — только явной командой оператора с причиной.

### 5.4 Если воркер недоступен

| Функция | Работает |
|---|---|
| ввод, досылка, карантин | да (триггер) |
| жизненный цикл, блокировки, окна протеста | да (триггер) |
| таймер и его трансляция | да (триггер + `realtime.send`) |
| табло, сайт, TV | последнее официальное с отметкой «обновлено N с назад» |
| планшет судьи | локальная свёртка с пометкой «неофициально» |
| `stage.validated` / `certified` | **заблокированы** проверкой актуальности (§2.8) |

### 5.5 Ошибки

- Смысловая ошибка события (значение вне `arrow_values`) — флаг `invalid_value`, не падение.
- Исключение ядра — `proj_stage_status.error` с трассировкой, этап остановлен, остальные продолжают, тревога. Событие не пропускается молча.

### 5.6 Прочие обязанности

- Проверка параметров дисциплин через `validateParams` → `params_validated_hash` или `params_errors`.
- Кандидаты-дубли для `person_claim` (нормализация, транслитерация кириллица↔латиница, дата рождения, `doc_hash`) → `claim_candidates`.
- Статусы окон протеста в `proj_protest` — для отображения; дедлайн проверяет триггер.

### 5.7 Наблюдаемость

Метрики: возраст горизонта, отставание курсора по турнирам, время свёртки, этапы с `error`, размер карантина, эпоха. `/health`. Структурные логи с `tournament_id`, `stage_id`, `seq`.

---

## 6. Клиент и офлайн

### 6.1 Платформы

- Ввод — установленное приложение Android/iOS; SQLite через `drift`, на Android/iOS зашифровано (`sqlcipher`, ключ в Keystore/Keychain).
- Веб — запасной вариант: `drift` на `sqlite3.wasm` + OPFS, `navigator.storage.persist()`; устройство помечено «ненадёжное хранилище», аренда не дольше 2 часов.
- **Релиз приложения к турниру — не позже T−7.** В тот же день фиксируется минимальная `core_version` турнира; старые клиенты не получат аренду.

### 6.2 Локальные данные

```
local_outbox  (event_id, client_seq, lease_id, author_user_id, type, payload, created_at,
               send_state pending|sent|acked, server_status, server_reason)
local_scope   (снимок stage.started, заявки и мишени области, формат и параметры)
local_events  (подтверждённые сервером события области, в т. ч. чужие)
local_meta    (device_id, next_client_seq, lease, clock_offset, core_version)
```

`client_seq` увеличивается в той же локальной транзакции, что и вставка в outbox. Локальное состояние = `fold(snapshot, local_events + pending outbox)`.

### 6.3 Синхронизация

- Отправка пачками до 100 через `submit_events`; экспоненциальная задержка; ошибки `lock_timeout` повторяются молча.
- Получение: служебный канал (изменения `result_unit`, аренды, назначения, свой карантин) + `events_since(scope, cursor)` по сигналу.
- JWT живёт час; без сети события копятся; после сети — обновление токена и досылка.

### 6.4 Устройство, аренда, общий планшет

- Первый вход: `register_device(label)` → `device_id` (+ `session_id` Supabase Auth).
- «Начать работу» (онлайн) → аренда; автопродление при сети; остаток срока на экране. Истёкшая аренда без сети **не блокирует ввод**: красная полоса «ввод уйдёт на проверку главному судье», события попадут в карантин.
- **Общий планшет:** при смене пользователя сессия предыдущего автора хранится зашифрованной (Keystore/Keychain; в вебе — неэкспортируемый ключ WebCrypto) и используется **только** для фоновой досылки его очереди от его имени; после опустошения очереди стирается. Не больше 4 сохранённых сессий; срок — не дольше срока refresh-токена. Интерфейс от имени сохранённой сессии не действует.

### 6.5 Смена прав посреди работы

По `assignment.changed` / `lease.revoked` клиент закрывает ввод в изъятой части области, очередь не удаляет, показывает, что изменилось и кем.

### 6.6 Отзыв устройства

- Отзыв завершает `session_id` устройства (refresh не сработает) и все его аренды.
- `submit_events` отвечает кодом `device_revoked`.
- JWT ещё жив → остаток очереди досылается (всё в карантин с причиной `device_revoked`), затем локальные данные стираются.
- JWT истёк → досылка только после повторного входа **того же автора**; такой вход даёт право только на `submit_events` в карантин, без аренды и интерфейса ввода.
- Автор не вошёл за `device_revoke_grace` (по умолчанию 72 ч, настройка турнира; отсчёт с получения `device_revoked`) → локальные данные стираются автоматически. До этого возможна ручная выгрузка (§6.8).

### 6.7 Статусы на экране судьи

| Статус | Отображение |
|---|---|
| не отправлено | серое облако, счётчик в шапке |
| принято, проекция ещё не совпала | «неофициально» |
| проекция сервера совпала с локальной свёрткой | «подтверждено сервером» |
| этап `published` | «опубликовано» (только для этого случая) |
| карантин / отклонено | жёлтая / красная плашка с причиной |
| `score_conflict` / `invalid_value` | подсветка подхода, «ждёт решения главного судьи» |
| расхождение локального и серверного | показывается серверное, отчёт в телеметрию |

«Подтверждено сервером» — статус синхронизации; не путать с `confirmed` (подтверждение результата атлетом). Приложение содержит все версии форматов; `core_version` ниже минимальной турнира блокирует получение аренды. Сдвиг часов > 2 минут — предупреждение.

### 6.8 Ручная выгрузка очереди

Действие «Выгрузить очередь» (вход автора или `head_judge` на устройстве) → зашифрованный файл с событиями как есть (`event_id`, `device_id`, `client_seq`). `head_judge` загружает его в админке → все события `quarantined` с причиной `manual_import`, разбор массово; повторы с устройства получают `duplicate`.

### 6.9 Прочие клиенты

TV/OBS/сайт — без офлайна: Broadcast + REST-снимок. Админка — онлайн: онлайн-события и правка конфигурации.

---

## 7. Импорт ALTYN ORDA и приёмка по Атырау

### 7.1 Источники

- **Полная выгрузка боевого Firestore** после турнира (все коллекции, включая подколлекции `archives/*/results`), только чтение, с манифестом SHA-256. Хранится вне git в зашифрованном хранилище.
- **Эталон — официальные протоколы**, составленные организаторами вручную (не приложением) — независимый источник. Оригиналы вне репозитория; в `acceptance/atyrau/expected/` — только версии с ключами (мишень, позиция, раунд, суммы), без имён.
- Листы сетки переносятся вручную двумя людьми независимо, без OCR; в `expected/` попадает только совпавшее.
- **Ключ сопоставления** заявок протокола и Firestore — `Turn + №` = `target_assignment` по дисциплине (мишень + позиция). Имя — только вторичная проверка (нормализованная транслитерация, несовпадение — предупреждение).
- Чемпионат РК 15–20.09 в системе не проводился и в приёмку не входит.

### 7.2 Проверка до фиксации @1 (`precheck`)

- `shots` содержат только 0 и 1;
- длина подхода/раунда совпадает с пресетом (7×9 / 7×9 / 5×5 в квалификации; 3×9 / 3×9 / 3×5 в дуэли); ввод итогом подхода 0–9 учитывается;
- сумма `shots` равна сохранённому итогу;
- перестрелки согласованы с `winnerId`.

Результат — `precheck_report.md`; каждое расхождение получает решение владельца (ошибка данных с пометкой / параметр формата / исправление) до фиксации @1.

### 7.3 Реестр

Атлеты и судьи проходят ту же процедуру `person_claim`, что и новые записи; решения фиксируются и переиспользуются при повторном запуске. Учётные записи судей не переносятся — приглашение по email заново.

### 7.4 Структура

`organization` организатора ALTYN ORDA; `tournament` (статус `closed`); категории мужчины/женщины; 3 дисциплины × 2 категории; этапы квалификация + сетка 32; делегации по стране; `entry` + `entry_member`; `target_assignment` из `target_puta/_jamby/_qalqan`, иначе `targetAssignment`.

### 7.5 События

Синтезируются из итогового состояния: роль `nysana_import` (права и ограничения — §2.2), `source: legacy_import`, без аренды и устройства. **Импорт идёт через тот же триггер приёма**, что и живые события.

**Эффективное время.** `client_recorded_at` берётся из полей аудита старой системы (`updatedAt` / `openedAt` и т. п.; если поля нет — время ближайшего связанного события с пометкой `time_inferred`), и триггер ставит `effective_at = client_recorded_at`. Окна протеста и дедлайны импортированных единиц считаются от этого времени. Поэтому к моменту импорта все они давно истекли, и импорт не открывает окна протеста задним числом.

- Квалификация: `score.entered` по подходам (стрелы из `shots`, иначе `input: end_total`) → `score.submitted` → подтверждение с пометкой `legacy`.
- Равенства внутри топ-N: `tie.resolved(method: protocol)` — порядок из протокола.
- Граница отбора: `tie.resolved(method: shootoff)` из `shootOffScore_*`.
- Посев сетки строит ядро по свёрнутой квалификации; `athlete1Data.rank` не копируется.
- Матчи: `roundScores`, `shootOff1/2` → события.
- **Победитель без счёта** → `match.legacy_result(match_id, winner_entry, flags: [legacy_no_score])`. Ядро принимает его как итог матча без очков: в статистику он не идёт, в сетке победитель продвигается. Каждый такой случай попадает в отчёт. Статус заявки не меняется: неизвестно, был ли это walkover.
- **Протесты** → `protest.filed` + `protest.legacy_decided(outcome)`. Решение переносится как есть, без кворума коллегии: в старой системе его принимал один админ-аккаунт. В протоколе отметка «решение перенесено из ALTYN ORDA 2026».
- Этапы → `stage.legacy_certified` (только `nysana_import`; в протоколе «перенесено из ALTYN ORDA 2026»).
- Прочие `archives` (тестовые прогоны и очистки) не импортируются, перечисляются в отчёте.

### 7.6 Сравнение трёх источников

Пересчитывает настоящий воркер.

| Совпадение | Вывод |
|---|---|
| ядро = протокол = Firestore | ✓ |
| ядро ≠ Firestore = протокол | баг ядра |
| ядро = Firestore ≠ протокол | ручная правка протокола или ошибка переноса |
| все различаются | ручной разбор |

Сравниваются: места и суммы квалификации всех заявок; пары сетки по раундам с позициями; счёт и победитель каждого матча; итоговые места; размер сетки (с протоколом и `bracket_config`).

**Категории `known_corrections`:** порядок равных внутри топ-N взят из протокола; порядок на границе отбора сверен только с Firestore (в протоколах нет постреловых данных, колонка Repeated Shooting пуста); правило старого приложения, отсутствующее в регламенте (countback, порядок по фамилии).

**Критерий приёмки:** ноль расхождений или каждое описано в `known_corrections.yaml` (что, почему, кто утвердил) и файл утверждён владельцем.

### 7.7 Повторяемость

Одна команда `precheck → import → recompute → compare` на чистом локальном Supabase (`supabase start`) с воркером; постоянно в CI; данные обезличены (стабильные псевдонимы, связь с реальными — вне репозитория).

---

## 8. Тестирование

### 8.1 Ядро

- Модульные тесты форматов: подходы, дуэль, фазы перестрелки (замер в мм, решение судьи), walkover и двойной walkover, `annul_all`, `tie.resolved` и `tie_resolution_stale`, двойной ввод, командный зачёт.
- Свойства на случайных журналах: пошаговая свёртка = свёртка с нуля; перестановка событий разных единиц не меняет результат; повтор события ничего не меняет; цепочки `supersedes` сворачиваются к последнему действующему значению.
- Посев: алгоритм совпадает с нынешними таблицами для 4/8/16/32/64 включая позиции.
- Детерминизм: эталонные фикстуры на `-p vm,chrome` (и `wasm`, если веб-сборка на нём), совпадение SHA-256 канонического JSON.
- Перенос нынешних тестов как спецификаций поведения — только утверждения, совпадающие с регламентом.
- Схемы `payload`: для каждого типа события сгенерированная JSON Schema принимает все события, созданные ядром, и отклоняет лишние поля; снимок схем закреплён тестом (изменение схемы без новой версии типа события — ошибка).

### 8.2 База данных (pgTAP)

- Матрица RLS роль × таблица × операция: `anon`, чужой арендатор, `team_manager` чужой делегации, судья вне области, слепота двойного ввода, представления `security_invoker`.
- **RLS Realtime-каналов:** `t:{tid}:staff` — доступ только персоналу турнира и только с фильтрацией по области; `t:{tid}:public` — только для публичных турниров; попытки подписки/публикации посторонних отклоняются.
- Триггер приёма: таблица случаев с ожидаемым статусом и причиной.
- Жизненный цикл: разные подписанты, кворум и расхождение коллегии, независимость апелляции, `appeals.enabled = false`, заморозка после `stage.started`, проверка актуальности.
- Реестр: схлопывание `merged_into`; номер документа не хранится открытым текстом.
- Персональные данные:
  - для каждого типа события: `payload` с лишним полем, неверным типом или неизвестным типом события отклоняется с `payload_schema`;
  - обезличивание не выполняется при недоступном журнале обезличиваний;
  - после разбора в `person_claim` не остаётся личных полей;
  - после обезличивания журнал и итоги не меняются, а публичные представления не показывают данные человека;
  - `consent_status = withdrawn` и `unknown` (пока нет решения §10) скрывают имя в публичных представлениях, но не в `protocol.export`.
- Права событий: для каждой строки таблицы «событие → право» (§2.2) — событие от роли без права отклоняется; событие с правом, но без дополнительного условия, тоже отклоняется; `nysana_import` вне `import_mode` отклоняется; `tie.resolved(method: draw)` не из `draw_lots` отклоняется.
- Окно протеста: для каждого `anchor` дедлайн ставится от нужного события и от `effective_at`.

### 8.3 Конкурентность

Исправление против сертификации; параллельный ввод по разным единицам; инверсия порядка коммитов (воркер не пропускает висящую транзакцию и соблюдает `unit_event_no`); `lock_timeout` и повторы.

### 8.4 Воркер

Fencing (два воркера, зомби отклоняется); падение посреди записи; очередь пересчёта не задерживает живые события; Broadcast только после коммита; пересчёт архива без записи.

### 8.5 Синхронизация

Движок — чистый Dart с подменяемыми транспортом и хранилищем. Сценарии: обрывы, повторы, перестановки, частичное подтверждение пачки; истечение JWT; `device_revoked` (живой JWT / истёкший / таймаут); аренда истекла без сети; общий планшет с 2–4 авторами; убийство процесса между вставкой в outbox и отправкой; ручная выгрузка + досылка с устройства. Хаос-тест с инвариантами: каждое событие получает серверный статус ровно один раз, ничего не теряется, проекции = свёртка принятых, `client_seq` без пропусков.

### 8.6 Миграции и совместимость

- **Клиент N−1 против схемы после expand:** предыдущая версия приложения и воркера работает на схеме после каждой expand-миграции (тест в CI на каждую миграцию).
- **Классификация миграций в скрипте деплоя:** тест подаёт скрипту миграции с каждой меткой (expand / contract / сильная блокировка) и неверной или отсутствующей меткой; проверяет отказ при открытых этапах и отказ при отсутствии метки.

### 8.7 Сквозные тесты и нагрузка

- Синтетический турнир (~200 атлетов, 3 дисциплины), полный цикл от заявок через `team_manager` до `published`.
- **Устройства:** ~120 одновременно вводящих устройств (с учётом двойного ввода). Цель: p95 «событие → сообщение в публичном канале» < 1 с; возраст горизонта < 1 с.
- **Всплеск после обрыва сети:** все устройства одновременно досылают накопленные очереди; цели — очередь каждого устройства опустошена, живые события не задерживаются сверх цели, горизонт восстанавливается.
- **Массовое разрешение карантина:** `quarantine.resolved` на тысячи событий одним решением во время живого ввода; время решения и влияние на латентность ввода измеряются.
- **Публичная нагрузка:** сотни подписчиков Broadcast одного турнира и пиковые REST-снимки (например, все зрители перечитывают снимок одновременно); цели — доставка сообщений без роста латентности ввода, снимки в пределах бюджета.

### 8.8 Приёмка и регрессия

- Конвейер Атырау (§7).
- **Идемпотентность повторного импорта:** второй запуск импорта на уже импортированный турнир не создаёт ни одного нового события и `person`, решения `person_claim` переиспользуются, проекции не меняются.
- Пересчёт архива (§5.3).

### 8.9 Учение по восстановлению

Регулярное учение по процедуре восстановления §9:
1. Восстановить БД из бэкапа на чистый экземпляр. Бэкап берётся **до** хотя бы одного тестового обезличивания.
2. Выполнить `reapply_anonymizations`. Проверка: все `person` из журнала обезличены, повторный запуск ничего не меняет.
3. Воркер пересобирает все проекции из журнала событий.
4. Сравнить проекции с проекциями исходного экземпляра: ноль расхождений, кроме имён обезличенных.
5. Замерить время восстановления. Выполняется до первого реального турнира и после каждого изменения схемы бэкапа.

### 8.10 CI и гейт релиза

| Когда | Что |
|---|---|
| каждый push | ядро vm+chrome, линтеры, pgTAP |
| каждый PR | + конкурентность, воркер, синхронизация, совместимость N−1, классификация миграций |
| каждую ночь | + хаос, нагрузка, приёмка Атырау, идемпотентность импорта, регрессия архива |
| гейт T−7 | ночная сборка зелёная на коммите релиза; `known_corrections` без новых записей; учение по восстановлению пройдено |

### 8.11 Генеральная репетиция (не автотест)

На настоящих устройствах до первого реального турнира: режим полёта посреди подхода; **слабый Wi-Fi** (потери, высокая задержка); **отключение питания** устройства и точки доступа посреди ввода; общий планшет; отзыв устройства; бумажный резерв с выгрузкой очереди; смена эпохи воркера во время ввода.

**Первый реальный турнир на новой системе — небольшой старт, не чемпионат.**

---

## 9. Эксплуатация

- **Миграции:** expand (новые таблицы, nullable-колонки, функции, `CREATE INDEX CONCURRENTLY`, ограничения `NOT VALID` + `VALIDATE CONSTRAINT`) разрешены всегда, с `SET lock_timeout = '2s'` и повторами. При наличии хотя бы одного открытого этапа на экземпляре запрещены contract (удаление/переименование колонок, смена типа, ужесточение ограничений с немедленной проверкой) и любые операции с `ACCESS EXCLUSIVE` на `event_log`, `result_unit`, `stage`, `proj_*`, `worker_lease`. Скрипт деплоя классифицирует миграцию по метке в файле и проверяет открытые этапы.
- **Таймауты:** роли приложения — `statement_timeout = 5s`, `idle_in_transaction_session_timeout = 10s`, `lock_timeout = 3s`; воркер — `lock_timeout = 2s` с повтором и экспоненциальной задержкой. Импорт и массовые операции — пачками коротких транзакций.
- **Алерты:** возраст горизонта > 5 с — предупреждение, > 30 с — тревога; этапы с `error`; рост карантина; `recompute_report` с изменением итогов.
- **Старая система:** Firebase-проект не удаляется и не отключается до первого реального турнира на новой системе; бэкапы Firestore хранятся отдельно от репозиториев.
- **Политика бэкапов** (предлагаемые значения, утверждаются владельцем вместе с §10 п. 8):

| Что | Значение |
|---|---|
| Непрерывный архив WAL (PITR) | всегда включён, окно восстановления на любой момент — 14 дней |
| Полный бэкап | ежедневно; на время турнира дополнительно в конце каждого соревновательного дня |
| Хранение полных бэкапов | ежедневные — 30 дней, помесячные — 12 месяцев |
| Копия на другой площадке | каждая полная копия и архив WAL уходят на вторую площадку в РК; хранилище шифруется, ключи хранятся отдельно от данных |
| Проверка | учение по восстановлению §8.9 на копии со второй площадки |
| Персональные данные в бэкапах | удаляются по истечении срока хранения |
| Журнал обезличиваний | write-once хранилище объектов на обеих площадках, вне цепочки бэкапов БД; хранится бессрочно (§3.9) |

**Процедура восстановления:**
1. Восстановить БД (полный бэкап + WAL до нужного момента).
2. **`reapply_anonymizations`** — применить журнал обезличиваний. Пока этот шаг не выполнен, экземпляр не открывается для клиентов.
3. Воркер пересобирает все проекции из журнала событий.
4. Сверка проекций (§8.9), затем открытие для клиентов.

---

## 10. Открытые вопросы

| # | Вопрос | Блокирует |
|---|---|---|
| 1 | Где действует цепочка перестрелки: граница квалификации, дуэль, обе | @1 |
| 2 | Жамбы: что после фазы «1 стрела по Орта Азия» при новом равенстве | @1 |
| 3 | Кворум коллегии по протестам ALTYN ORDA: все или большинство | @1 |
| 4 | Совпадает ли прочтение `annul_all` (§4.2) с текстом регламента | @1 |
| 5 | Правило командного зачёта ALTYN ORDA | командный зачёт в v1 |
| 5a | Окно протеста в квалификации ALTYN ORDA: длительность и `anchor` (в сетке — 30 минут от `match_completed`) | @1 |
| 5b | Публичный показ имён участников Атырау при `consent_status = unknown` (решение владельца) | публикация импортированного турнира с именами; до решения имена на публичных страницах скрыты |
| 5c | Несостоявшийся финал (оба финалиста отсутствуют): 1-е место не присуждается, финалисты делят 2-е, бой за 3-е даёт 4 и 5 — подтвердить; в медальном зачёте золото тогда не выдаётся | итоговые места в этом редком случае |
| 6 | Правило порядка равных внутри топ-N для будущих турниров (вопрос к федерации) | значение `tie.resolved.method` по умолчанию; не блокирует @1 — порядок задаётся событием |
| 7 | Формат дуэли Орта Азия | пресет Орта Азия |
| 8 | Зашифрованное хранилище для выгрузки Firestore и оригиналов протоколов | начало импорта |
| 9 | Удаление бэкапов с персональными данными из `tools/backups/` старого репозитория и его истории | решение владельца; вне этой спецификации |

---

## 11. Порядок реализации (для плана)

Подпроекты, каждый — свой план и цикл:

1. `nysana_core`: форматы, свёртка, посев, тай-брейки, детерминизм.
2. Схема, триггер приёма, RLS, pgTAP.
3. Воркер.
4. Движок синхронизации.
5. Импорт и приёмка Атырау.
6. Интерфейсы — последними, отдельной спецификацией.

### Срез v1 — первый небольшой старт

Модель данных, схема и права строятся **полностью** по этой спецификации. Отложенные функции не выбрасываются из модели: их таблицы, поля, события и права есть с первой миграции. Не реализуются только их пути в коде и интерфейсах. Триггер отклоняет события отложенных функций с причиной `not_enabled_in_v1`.

**Входит в v1:**
- одна организация и её турниры; при этом RLS проверяется pgTAP на двух организациях, критерий успеха 1;
- три дисциплины ALTYN ORDA (Пута, Қалқан, Жамбы) на пресетах @1: квалификация, сетка 32, `match.cumulative`, перестрелки по фазам, `tie.resolved` с жребием;
- офлайн-ввод на установленном приложении Android/iOS: аренда, очередь, карантин, отзыв устройства, бумажный резерв;
- жизненный цикл результата и подписи сертификации;
- коллегия по протестам (апелляции выключены);
- командный зачёт (`aggregate.team_standing`);
- воркер, публичные снимки и Broadcast;
- импорт Атырау и приёмка;
- персональные данные (§3.9) и политика бэкапов (§9).

**После v1 (в модели есть, реализация позже):**

| Функция | Что остаётся выключенным |
|---|---|
| Межорганизационные заявки | `delegation.home_org_id`, `team_manager` от другого арендатора |
| Апелляции | `appeal.*`, `appeals.enabled` всегда `false` |
| Двойной ввод | `entry_mode: double` |
| Общий планшет | сохранённые сессии нескольких авторов; в v1 одно устройство — один автор |
| Веб-ввод | аренда в вебе; веб в v1 — только админка, TV и сайт |
| `match.sets` | шаблон |
| Орта Азия | пресет |
| Подтверждение атлетом по QR | `confirmation.recorded` от атлета |

Тесты отложенных функций (§8) пишутся вместе с их реализацией. Тесты, которые проверяют, что в v1 они выключены, входят в v1.

**Блокеры v1** из §10: пункты 1–5a и 8.

---

## 12. Глоссарий

- **Единица результата** — подход квалификации или раунд дуэли.
- **Этап** — квалификация или сетка одной соревновательной программы.
- **Соревновательная программа (`competition`)** — дисциплина × категория.
- **Аренда** — выданное онлайн право устройства вводить в заданной области без связи.
- **Карантин** — принятое, но не засчитанное событие, ждущее решения человека.
- **Проекция** — таблица итогов, вычисленная воркером из журнала.
- **Горизонт** — `pg_snapshot_xmin`: все транзакции ниже него завершены.
- **Эффективное время (`effective_at`)** — официальное время события: `server_received_at`, а для импорта из старой системы — время из её аудита.
- **Срез v1** — функции первого небольшого старта (§11); остальное есть в модели, но выключено.
- **Эпоха воркера** — номер активного воркера для fencing.
- **Окончательная инстанция** — жюри, если апелляции включены, иначе коллегия по протестам.
