# NysanaLive — подпроект 2: схема БД, триггер приёма, RLS, pgTAP. Дополнение к спецификации

- **Статус:** утверждено владельцем 2026-09-24 (с правками: личность раньше содержимого, размер и частота, сверка посева, срок аренды по дням)
- **Дата:** 2026-09-24
- **Основная спецификация:** [2026-09-23-nysanalive-core-design.md](2026-09-23-nysanalive-core-design.md), редакция 4. Здесь только то, чего там нет или что уточняется для подпроекта 2. Где этот документ молчит, действует основная спецификация.
- **Входы:** журнал подпроекта 1 ([sdd/2026-09-23-nysana-core-progress.md](../sdd/2026-09-23-nysana-core-progress.md)) с требованиями к триггеру; долг ядра ([debt/2026-09-24-nysana-core-polish.md](../debt/2026-09-24-nysana-core-polish.md), Issue #2) — в подпроект 2 не входит, кроме п. 1.6.

---

## 1. Решения владельца (2026-09-24)

| # | Вопрос | Решение |
|---|---|---|
| 1.1 | Граница подпроекта | Схема — полностью по §3 основной спецификации. Реализуются: `submit_events` и триггер приёма, `has_perm`, RLS, `config_audit`, устройства и аренда, `draw_lots`, `events_since`, `person_claim` с HMAC, разбор заявок и слияние `person`, `proj_begin` и гранты воркера, `public_*`, RLS каналов Realtime и `live_timer`. **Вне подпроекта:** обезличивание и `reapply_anonymizations` (нужен внешний write-once журнал; переносятся в подпроект «эксплуатация»), скрипт деплоя с классификацией миграций (здесь — только метка в файле, §9). |
| 1.2 | Паритет с `validateEvent` | Схема payload — `pg_jsonschema` по таблице, сгенерированной ядром. Прочие проверки ядра — на SQL. Ядро выгружает **случаи соответствия**; pgTAP прогоняет их через триггер (§8.2). |
| 1.3 | Права | В ядре появляются enum `Permission` и таблица «тип события → право»; выгружаются в миграцию так же, как схемы payload (§3). |
| 1.4 | Конкурентность | Небольшой набор Dart-тестов с двумя соединениями (§8.3). Тесты воркера — подпроект 3. |
| 1.5 | CI | Ядро vm+chrome — на каждый push. pgTAP и конкурентность — на PR и push в `main`. Образы Docker кешируются. Версия Supabase CLI закреплена в репозитории и одна локально и в CI (§9). |
| 1.6 | Долг Issue #2 | Не входит. Исключение — контракт триггера: ключ фильтра `quarantine.resolved` `reason` переименовывается в `reason_code` (как во всех payload). |
| 1.7 | Область назначения | У роли признак `scope_required` (§4.1). |
| 1.8 | Раунд дуэли | Одна единица на обе стороны; состояние и права — по сторонам (§5). |

Приняты умолчания: единицы создаёт триггер по ключу из `subject`; `device.platform`; своя функция UUID v7 (в Postgres 17 нет `uuidv7()`); флаги воркера в pgTAP подставляют фикстуры; открытые вопросы §10 п. 1–5a подпроект не блокируют; worktree `nysana-wt/db`, ветка `feat/db-schema`.

---

## 2. Структура в репозитории

```
package.json, package-lock.json   закреплённый supabase CLI (devDependency, точная версия)
supabase/
  config.toml
  migrations/                     <timestamp>_<name>.sql, в каждом файле метка (§9)
  tests/                          pgTAP: *.test.sql, запуск `npx supabase test db`
  tests/generated/                сгенерировано ядром, руками не править
server/db_it/                     Dart-пакет: конкурентность и сверка каталога с живой БД
packages/core/tool/export_sql.dart  генерация SQL из ядра
.github/workflows/                core.yml, db.yml
```

---

## 3. Что генерирует ядро

`dart run tool/export_sql.dart` пишет три артефакта. Руками они не правятся; тест ядра (`@TestOn('vm')`, как golden-тесты) падает, если артефакт в репозитории не совпадает с выгрузкой.

| Артефакт | Содержимое |
|---|---|
| миграция каталога `supabase/migrations/<ts>_core_catalog_v<N>.sql` | `insert … on conflict do update` в `event_payload_schema(type, version, schema, enabled_in_v1, legacy_only)`, `permission` (значения enum), `event_type_rule(type, permission, alt_permission NULL, lock_class, level)` |
| `supabase/tests/generated/conformance.test.sql` | случаи соответствия: событие → ожидаемый результат `validateEvent` |
| `supabase/tests/generated/catalog.test.sql` | pgTAP: содержимое таблиц каталога в БД = выгрузка ядра (хеш канонического JSON) |

- **Изменение каталога** (новая версия типа события, новое право) — новая миграция каталога с большим `N`; старые миграции не переписываются. Тест ядра сверяет с выгрузкой **последнюю** миграцию каталога.
- **`permission`** в Postgres — enum-тип, значения из ядра; `role.permissions permission[]`.
- **`event_type_rule`** кодирует таблицу §2.2: основное право, альтернативное (`score.enter_on_behalf`, `score.correct` для `match.completed`), класс блокировки §2.8 (`stage_exclusive | match_units | unit | none`) и уровень события (`unit | match | stage | tournament`). Дополнительные условия («+ условие») — в коде триггера, по одной функции на тип (§6.4).
- **Случаи соответствия:** на каждый тип — корректное событие (из `EventBuilder` ядра) и нарушения каждой проверки `validateEvent`: лишнее поле, неверный тип, неизвестный тип, `not_enabled_in_v1`, `legacy_only`, `supersedes_required/not_allowed`, правила бумажного ввода и импорта. Для каждого случая pgTAP проверяет: ядро `EventOk` ⇔ триггер не отклонил по причине этого класса; ядро `EventInvalid(reasons)` ⇔ триггер `rejected` и его причина входит в `reasons`.

---

## 4. Доступ

### 4.1 Роли и область назначения

- `role` получает колонку `scope_required bool NOT NULL`. Системные пресеты: `judge`, `timekeeper` — `true`; `team_manager` — область обязана содержать `delegation_id` (тоже `true`); остальные — `false`.
- **`scope_required = true`:** назначение с пустой областью не создаётся (триггер на `staff_assignment` отклоняет вставку); если такая строка всё же есть, `has_perm` по ней прав не даёт.
- **`scope_required = false`:** пустая область — весь турнир.
- **Пустой ключ** внутри непустой области (`disciplines` отсутствует) — без ограничения по этому измерению.
- Тесты — оба случая (§8.2).

### 4.2 `has_perm(tournament_id, perm, area jsonb, at timestamptz DEFAULT now())`

- Автор — `app_user.person_id` вызывающего. Пользователь без `person` событий турнира не пишет (`rejected: no_person`).
- **Область события** `area` вычисляет триггер: `{discipline_id, category_id, target_no, delegation_id}` из этапа, программы и заявки. Для событий по стороне дуэли `target_no` и `delegation_id` берутся из заявки **этой стороны** (`target_assignment` заявки на этапе сетки).
- Назначение подходит, если `valid_from <= at < coalesce(valid_to, ∞)`, роль содержит `perm`, и каждое непустое измерение области назначения содержит соответствующее значение `area`.
- `security definer`, `stable`; используется RLS и триггером.

### 4.3 Уровни организации и платформы

`is_org_admin(org_id)`, `is_platform_operator()` — функции `security definer` для RLS. В v1 одна организация, но RLS и тесты — на двух (§11).

### 4.4 Роли Postgres

| Роль | Назначение |
|---|---|
| `anon` | только `public_*` публичных турниров |
| `authenticated` | RLS по `org_id` и `has_perm`; запись в журнал — только через `submit_events` |
| `nysana_worker` | §5.1 основной спецификации; `proj_begin(epoch)` |
| `nysana_import` | §2.2; `NOLOGIN`, выдаётся оператором на время импорта |
| `service_role` | служебные операции; не используется воркером и клиентами |

Таймауты §9 выставляются `ALTER ROLE … SET` в миграции.

---

## 5. Единица результата и стороны

### 5.1 Ключ единицы

Клиент `unit_id` не передаёт. Триггер находит или создаёт единицу по ключу из `subject`:

| Источник | `result_unit.kind` | Ключ | Стороны |
|---|---|---|---|
| `subject.kind = end` | `end` | `(stage_id, entry_id, seq = end)` | одна: сторона 1 = заявка |
| `subject.kind = round` | `round` | `(match_id, seq = round)` | 1 и 2 |
| `subject.kind = shootoff` | `shootoff` | `(match_id, seq = phase)` | 1 и 2 |
| `match.completed`, `shootoff.measured`, `shootoff.judged` | `match` | `(match_id, seq = 0)` | — |
| `score.corrected`, `score.voided` уровня очков | единица цели | — | сторона цели |
| прочие | нет единицы (`unit_id NULL`) | — | — |

Уникальность: `UNIQUE (stage_id, entry_id, seq) WHERE kind = 'end'`, `UNIQUE (match_id, kind, seq) WHERE match_id IS NOT NULL`. Единица создаётся под `stage FOR SHARE` через `insert … on conflict do nothing` и затем блокируется `FOR UPDATE`.

### 5.2 Состояние по сторонам

Новая таблица (результаты, пишет только триггер):

```
result_unit_side (unit_id, side 1|2, entry_id, authority_state, submitted_at, protest_deadline)
```

- `entry_id` стороны — из первого события по ней. Событие с другой заявкой на ту же сторону принимается (если заявка в поле этапа): «законного» участника знает только ядро, оно ставит `bracket_conflict` (§2.6).
- **Состояние стороны** ведётся по §2.5: `entered → submitted → confirmed | disputed`.
- **Состояние единицы** `result_unit.authority_state` выводится из сторон:

| Единица | Условие |
|---|---|
| `entered` | хотя бы одна сторона не `submitted` |
| `submitted` | **все** стороны `submitted` или дальше |
| `disputed` | хотя бы одна сторона `disputed` — спор одной стороны блокирует раунд |
| `confirmed` | все стороны `confirmed` |

- **Подтверждение и спор — по стороне:** `confirmation.recorded` меняет только сторону своего `subject`; `disputed` порождает `protest.filed` по этой стороне.
- **Права судьи — по стороне:** область для `score.write` вычисляется по заявке стороны (§4.2). Стороны одного раунда могут вводить разные судьи.
- **Окно протеста `unit_submitted`** — от момента, когда единица стала `submitted` (последняя сторона), для всех её сторон; `match_completed` и `stage_completed` — §2.5.
- **Слепой двойной ввод — по стороне** (правило модели; двойной ввод после v1, §11): значения второго автора по стороне скрыты от автора, пока его собственный `score.submitted` **по этой стороне** не принят. В v1 `entry_mode: double` отклоняется при проверке параметров (ядро), в триггере путей двойного ввода нет; тест v1 — что параметры с `double` не проходят `rules.approve` (§8.2).

---

## 6. Приём событий

### 6.1 `submit_events(batch jsonb) returns jsonb`

- `security invoker`; до 100 событий; каждое — в своей подтранзакции (`BEGIN … EXCEPTION`), ошибка одного не откатывает пачку.
- Вставка в `event_log` через RLS (§2.8: автор, устройство, аренда); решение принимает триггер `BEFORE INSERT`.
- **Ответ** на событие: `{event_id, status, reason, retry_after_ms?}`. К статусам §2.8 добавляется транзиентный **`retry`**: событие не записано, клиент повторяет молча, не раньше `retry_after_ms` (§6.3 основной спецификации). Причины `retry`: `lock_timeout` (`lock_not_available`) и `rate_limited`. Статус `retry` в `event_log` не хранится.
- **Повтор:** проверяется после личности (§6.2, шаг 5). `event_id` уже есть → сравнение `payload_hash` (SHA-256 канонического JSON конверта и payload) → `duplicate` или `duplicate_mismatch`; новая строка не пишется. Повтор той же пары `(device_id, client_seq)` с другим `event_id` → `duplicate_mismatch`. Если существующая строка другого автора — всегда `duplicate_mismatch`, без подробностей.
- **Где хранится `rejected`:** отказ по **содержимому** (шаги 6 и дальше в §6.2) пишется в `event_log` со статусом и причиной — очередь устройства опустошается, разбор возможен. Отказ по **личности, размеру или лимиту** (шаги 1–4) в журнал не пишется: только ответ. Так посторонний не может ни писать в журнал чужого турнира, ни узнать, существует ли он.

**Размер и частота.**
- `payload` не больше **16 КБ** (`octet_length` канонического текста) → `rejected: payload_too_large`, без записи. Окончательный отказ, а не `retry`: повтор того же события не пройдёт никогда. Пачка — не больше 100 событий, иначе ошибка вызова целиком.
- **Лимит частоты** — окно в 1 минуту, отдельно на устройство и на пользователя: `ingest_rate(key, window_start, count)`, `insert … on conflict do update … returning count`. Сверх лимита → `retry: rate_limited` с `retry_after_ms` до конца окна, без записи в журнал. Значения — в `platform_setting` (`ingest_rate_per_device`, `ingest_rate_per_user`); по умолчанию 600 и 1200 событий в минуту. Досылка дневной очереди после обрыва сети (§8.7 основной спецификации) растягивается на несколько окон, но не теряется. Счётчик растёт и для отклонённых событий. `nysana_import` и `nysana_worker` лимитом не ограничены.

### 6.2 Порядок проверок триггера

**Сначала личность, потом содержимое.** Пока не установлено, что автор вправе писать в этот турнир, триггер не смотрит ни на payload, ни на сущности турнира. Первая сработавшая проверка определяет статус и `ingest_reason`; дальнейшие не выполняются.

| # | Проверка | Исход | Пишется в журнал |
|---|---|---|---|
| 1 | лимит частоты (§6.1) | `retry: rate_limited` | нет |
| 2 | размер `payload` ≤ 16 КБ | `rejected: payload_too_large` | нет |
| 3 | **личность:** вызывающий = автор (`auth.uid()`), у него есть `person` (иначе `no_person`); устройство (если указано) принадлежит автору; аренда (если указана) принадлежит автору и устройству и выдана на этот турнир | `rejected: not_authorized` / `no_person` | нет |
| 4 | **членство в турнире:** на `server_received_at` у автора есть назначение в турнире (действующее или отозванное не раньше выдачи указанной аренды), либо он `nysana_import` в турнире с `import_mode`; источник `legacy_import` ⇔ роль `nysana_import` | `rejected: not_authorized` / `legacy_source_mismatch` | нет |
| 5 | повтор `event_id` / `(device_id, client_seq)` (§6.1) | `duplicate` / `duplicate_mismatch` | нет (уже есть) |
| 6 | устройство отозвано | `quarantined: device_revoked` | да |
| 7 | аренда истекла или отозвана к `server_received_at` | `quarantined: lease_expired` | да |
| 8 | тип есть в `event_payload_schema` | `rejected: unknown_type` | да |
| 9 | `enabled_in_v1` | `rejected: not_enabled_in_v1` | да |
| 10 | `pg_jsonschema` | `rejected: payload_schema` | да |
| 11 | проверки `validateEvent` без БД (`supersedes_*`, `paper_*`, `on_behalf_requires_paper`, `legacy_only`, `not_allowed_for_legacy_import`, `draw_not_allowed_for_legacy_import`) | `rejected: <код ядра>` | да |
| 12 | сущности **этого турнира**: этап, матч, заявка в поле этапа, цель `supersedes` (§6.3) | `rejected: unknown_entity` / `not_in_stage_field` / `supersedes_target_*` | да |
| 13 | структурные проверки §2.9 | `rejected: <код>` (§6.3) | да |
| 14 | область события в аренде: целиком вне → `rejected: outside_lease` | | да |
| 15 | права: с арендой — `has_perm(server_received_at)`; вне назначения, но в аренде → `quarantined: outside_assignment`; без аренды — `has_perm(now())`, нет → `rejected: no_permission` | | да |
| 16 | блокировки по классу (§6.4), затем дополнительные условия §2.2 | `rejected: <код условия>`; исправление без нужного `authority_ref` → `quarantined: authority_required` | да |
| 17 | `client_recorded_at` вне [выдача аренды, получение] | `quarantined: client_time_out_of_lease` | да |
| 18 | принято: счётчики, `effective_at`, переходы состояния (§6.5), `live_timer`, `pg_notify('events', tournament_id)` | `accepted` | да |

**Причины не раскрывают чужой турнир:**
- на шагах 3–4 неизвестный турнир, чужой турнир, чужая аренда и чужое устройство дают **одну и ту же** причину `not_authorized` без подробностей;
- все поиски сущностей на шаге 12 ограничены `tournament_id` события: этап, матч, заявка или цель `supersedes` из другого турнира неотличимы от несуществующих (`unknown_entity`, `supersedes_target_unknown`);
- ответ содержит только код причины; в `ingest_reason` и ответе нет id, имён и значений из чужих строк;
- pgTAP проверяет это отдельно (§10.1): для каждой причины шагов 3–4 и 12 ответ на «чужое» и «несуществующее» совпадает побайтно.

Ручная загрузка очереди (`source: manual_import`) проходит 1–13 и затем всегда `quarantined: manual_import`.

**Счётчики** (`unit_event_no`, `stage_event_no`, `stage_event_no_seen`) присваиваются событиям `accepted` и `quarantined` — оба входят в проверку актуальности §2.8. `rejected` счётчиков не получает. Переходы состояния — только от `accepted`; от `quarantined` — при `quarantine.resolved(accept)` (§6.5).

### 6.3 Структурные проверки (§2.9) — коды

| Событие | Проверка | Код |
|---|---|---|
| `tie.resolved` | `order` — перестановка `members` | `tie_order_not_permutation` |
| | `shootoff_scores` только при `shootoff` и те же заявки, что `members` | `tie_shootoff_scores_invalid` |
| | `method: draw` вне `draw_lots` | `draw_outside_draw_lots` |
| | участники — в поле этапа | `not_in_stage_field` |
| `entry.status_changed`, `bracket.override`, `target.reassigned` | заявка в поле этапа (снимок `stage.started`) | `not_in_stage_field` |
| `bracket.override`, `match.*`, `shootoff.*` | матч принадлежит этапу | `unknown_entity` |
| `seed.swapped` | `1 <= seed_a, seed_b <=` размер сетки | `seed_out_of_range` |
| `score.corrected` / `score.voided` | цель есть | `supersedes_target_unknown` |
| | цель того же этапа | `supersedes_target_other_stage` |
| | цель уровня очков — той же единицы | `supersedes_target_other_unit` |
| | цель — `rejected` событие | `supersedes_target_rejected` |
| `score.voided` класса этапа | право `score.correct` и `authority_ref` (иначе `quarantined: authority_required`) | — |
| `score.corrected` аннулирующего void | всегда | `correct_of_stage_annulment` |
| `quarantine.resolved` | `event_ids` или `filter`; `client_seq_from <= client_seq_to` | `quarantine_selector_invalid` |
| `rules.reapproval_signed` | `to_version > from_version` | `reapproval_version_order` |

«Цель уровня очков» — `score.entered/submitted/corrected` и `score.voided` таких событий. «Класс этапа» — `bracket.override`, `seed.swapped`, `entry.status_changed`, `tie.resolved`, `match.legacy_result`. `score.voided` события класса этапа, аннулирующего void или события уровня матча — уровень этапа или матча, без единицы очков.

### 6.4 Блокировки

По §2.8, порядок всегда «этап → единица», единицы — по `id`. Уточнения:

| Событие | Блокировки |
|---|---|
| `rules.reapproval_signed` | все этапы программ этой `tournament_discipline` `FOR UPDATE` по `id` |
| `quarantine.resolved` | этапы затронутых событий `FOR SHARE` по `id`, затем их единицы `FOR UPDATE` по `id`; целиком одна транзакция, до 10 000 событий (§8.7 основной спецификации — массовое разрешение, замер в подпроекте 3) |
| `timer.*` | `live_timer` строки этапа `FOR UPDATE` |
| `stage.started` | этап `FOR UPDATE`; предыдущий этап программы `FOR SHARE` |

### 6.5 Переходы состояния и дополнительные условия

- **Этап:** `open → validated → certified → published`; `certification.revoked` возвращает в `open` (из `validated`) или в `open` с требованием повторной сертификации (из `certified`/`published`, с `authority_ref`).
- **`stage.started`:** предыдущий этап программы `certified` (из сертификации следует, что группы равных разрешены: флаги пусты); `entries` — заявки программы, не повторяются, места на мишенях не повторяются; `seeds` — подмножество `entries`; `matches` — полная структура сетки по размеру. Триггер создаёт строки `match` из `matches` и ставит `started_at`. После этого `entry` и `target_assignment` программы закрыты для изменения (§3.5).
- **`stage.started` сетки — сверка посева с сертифицированной квалификацией.** Воркер пишет номер посева в `proj_standing.seed` (новая колонка, `NULL` — не проходит): это `QualificationState.seeds` ядра. Под блокировкой предыдущего этапа (`FOR SHARE`, он `certified`) триггер требует: длина `seeds` = размер сетки; `seeds[i]` = заявка с `seed = i + 1`, а `NULL` — там, где такой заявки нет; ни одна заявка с `seed` не пропущена. Иначе `rejected: seeds_mismatch`. Сверка надёжна: сертификация прошла проверку актуальности (§2.8), а новые события квалификации после неё возможны только через `certification.revoked`, который снимает `certified` — и `stage.started` сетки тогда отклоняется раньше (`previous_stage_not_certified`). Следствие для импорта (подпроект 5): воркер должен построить проекции квалификации до `stage.started` сетки.
- **Проверка актуальности** (`stage.validated`, `stage.certified`) — §2.8: курсор `proj_stage_status`, неразобранный карантин, пустые флаги.
- **Подписи:** `stage.certified` — роль автора в списке подписантов турнира, `person` автора ещё не подписывал текущую сертификацию; переход в `certified` — по `required_signers`-й подписи. Так же `rules.reapproval_signed` и `protest.decision_signed` (кворум `all | majority`, расхождение исходов → запись в состояние протеста, флаг `protest_board_disagreement` ставит воркер).
- **Окно протеста:** `protest.filed` — только если `now() < protest_deadline` стороны; дедлайны по §2.5 и §5.2. При новом `match.completed` или аннулировании действующего триггер пересчитывает дедлайны всех сторон всех единиц матча: действует последнее по `unit_event_no` неаннулированное `match.completed` единицы уровня матча.
- **`quarantine.resolved(accept)`:** для каждого события применяет его переход состояния под блокировками; пишет `quarantine_outcome`.
- **`draw_lots(stage_id, group_keys[])`:** `security definer`, право `tie.resolve`; порядок из `gen_random_bytes`, `draw_entropy` — hex этих байтов; группы берутся из `proj_stage_status` (флаги `tie_unresolved` с составом); пишет `tie.resolved(method: draw)` через тот же триггер с внутренним признаком транзакции (`set_config('nysana.draw_lots', …, true)`), который триггер проверяет для `method: draw`.
- **Таймер:** `timer.*` → `live_timer` + `realtime.send()` в публичный канал турнира.

---

## 7. Устройства, аренда, реестр

- **`device.platform`** `android | ios | web` — новая колонка. `start_work` для `web` в v1 отказывает `not_enabled_in_v1` (веб-ввод после v1).
- **`register_device(label, platform)`** → `device_id`; `session_id` — из JWT (`auth.jwt()->>'session_id'`).
- **`start_work(tournament_id, scope)`** → аренда: область = пересечение запроса и действующих назначений; требует `core_version` клиента ≥ минимальной турнира (аргумент).
- **Срок аренды вычисляется для каждой аренды.** Настройки турнира: `settings.lease_day_end_local` (локальное время конца соревновательного дня, `HH:MM`, по `tournament.timezone`) и `settings.lease_grace` (интервал).
  - Для локальной даты `d` конец дня — `(d + lease_day_end_local) AT TIME ZONE timezone`.
  - `expires_at` = самый ранний момент «конец дня `d` + `lease_grace`», который позже `issued_at`, где `d` пробегает дни турнира `starts_on..ends_on`. Выдача после конца дня, но до конца запаса, даёт аренду до конца запаса; позже — до конца следующего дня.
  - После `ends_on` + запас аренда не выдаётся (`tournament_ended`).
  - Многодневный турнир работает по дням: утром каждого дня «Начать работу» выдаёт новую аренду; продление — та же функция.
  - Переходы на летнее время учитываются через `AT TIME ZONE`; тест — с часовым поясом, где переход есть.
  - Веб — не дольше 2 часов (после v1; в v1 веб-аренда не выдаётся).
- **`revoke_lease(lease_id)`**, **`revoke_device(device_id)`** — `revoked_at`, `revoked_by`; `revoke_device` также удаляет сессию из `auth.sessions` и отзывает аренды устройства.
- **`events_since(scope, cursor)`** — `security definer`: события `accepted` и принятые из карантина в области назначения вызывающего, после курсора `(tx_id, seq)`, ниже горизонта.
- **`submit_person_claim(...)`** — `doc_hash = HMAC-SHA256(ключ из Vault 'doc_hash_key', normalize(номер))`; номер не пишется никуда, включая `config_audit` и логи ошибок.
- **`resolve_person_claim(claim_id, link|create|reject, person_id)`** — `secretary` турнира; очищает личные поля и ставит `purged_at`.
- **`merge_person(from, into)` / `unmerge_person(id)`** — только оператор; без цепочек `merged_into` (§3.2); пишет `config_audit`.
- **`person_public`** — представление без даты рождения и идентификаторов для вошедших; полные данные — по §3.2.

---

## 8. RLS, Realtime, аудит

### 8.1 RLS

- Каждая таблица уровня турнира: `USING (org_id …)` + право. Чтение персоналом — `has_perm` любого права в турнире; `team_manager` — только своя делегация (сырые результаты, протоколы).
- `event_log`: `INSERT` — §2.8 (автор = `auth.uid()`, устройство автора, аренда автора и устройства); `UPDATE`/`DELETE` — никому (и триггером-запретом, на случай `service_role`).
- Проекции — чтение персоналом и через `public_*`; запись — только `nysana_worker`.
- Все представления — `security_invoker = true`, кроме явно помеченных `security definer`-функций.

### 8.2 Каналы Realtime

- `t:{tid}:public` — подписка разрешена для публичных турниров (`anon` и все); публикация — только `nysana_worker` и триггер.
- `t:{tid}:staff` — приватный: подписка — персоналу турнира. **Фильтрация по области** в v1 реализуется содержимым: в служебный канал идут только id и статусы (события, единицы, аренды, назначения), без значений; значения клиент получает через `events_since`, который фильтрует по области. Отдельные каналы по области — после v1, если понадобятся.

### 8.3 `config_audit`

Общий триггер на все конфигурационные таблицы: `(table, row_id, op, old jsonb, new jsonb, actor_user_id, at)`. Исключения: `person_claim` пишется в аудит без личных полей; `person_identifier` — без `value`.

---

## 9. Миграции и CI

- **Метка миграции** — первая строка файла: `-- nysana:migration expand` или `contract` (`+ strong_lock`, если берёт `ACCESS EXCLUSIVE` на таблицах §9). pgTAP-тест (через `supabase_migrations.schema_migrations`) проверяет, что метка есть у каждой применённой миграции. Скрипт деплоя, который по метке принимает решение, — вне подпроекта.
- **Supabase CLI** — `devDependencies.supabase` точной версии в корневом `package.json`, `package-lock.json` в git; везде вызывается `npx supabase …` (после `npm ci`).
- **`core.yml`** — каждый push: `dart analyze`, `dart format --set-exit-if-changed`, `dart test -p vm,chrome` в `packages/core`, проверка актуальности сгенерированных артефактов (§3).
- **`db.yml`** — PR и push в `main`: `npm ci`, восстановление кеша образов Docker (ключ — версия CLI + хеш `supabase/config.toml`; `docker save`/`docker load`), `npx supabase start`, `npx supabase test db`, `dart test` в `server/db_it`.

---

## 10. Тесты

### 10.1 pgTAP (`supabase/tests`)

- **Каталог и соответствие** — сгенерированные файлы (§3).
- **Триггер приёма** — таблица случаев по §6.2 и §6.3: для каждой строки ожидаемый статус и причина.
- **Права событий** — для каждой строки `event_type_rule`: событие от роли без права → `rejected: no_permission`; с правом, но без дополнительного условия → отказ с кодом условия; `nysana_import` вне `import_mode` → `legacy_source_mismatch`; `tie.resolved(draw)` не из `draw_lots` → `draw_outside_draw_lots`.
- **Область:** `judge` без области — назначение не создаётся, и строка, вставленная в обход, прав не даёт; `head_judge` без области — весь турнир; судья стороны 1 не вводит сторону 2 на чужой мишени.
- **Стороны раунда:** `submitted` только после обеих сторон; спор одной стороны → единица `disputed`; подтверждение одной стороны не подтверждает раунд.
- **Жизненный цикл:** разные подписанты, один `person` с двумя ролями не подписывает дважды, кворум и расхождение коллегии, заморозка после `stage.started`, проверка актуальности (курсор, карантин, флаги), `certification.revoked`.
- **Окно протеста:** три `anchor`; дедлайн от `effective_at`; пересчёт при новом и при аннулированном `match.completed`; `legacy_import` — от `client_recorded_at`.
- **Срез v1:** `appeal.*` → `not_enabled_in_v1`; аренда для `web` → отказ; параметры с `entry_mode: double` и `match.sets` — `rules.approve` отклоняется (нет `params_validated_hash`, фикстура воркера с `params_errors`).
- **RLS:** матрица роль × таблица × операция на двух организациях (`anon`, чужой арендатор, `team_manager` чужой делегации, судья вне области); представления `security_invoker`; каналы Realtime `public`/`staff`.
- **Реестр и ПДн:** схлопывание `merged_into`, запрет слияния в слитую запись; номер документа нигде не хранится открытым текстом (поиск по всем текстовым колонкам и `config_audit`); после разбора заявки личных полей нет; `consent_status = withdrawn | unknown` скрывает имя в `public_*`.
- **Личность раньше содержимого:** событие постороннего с заведомо негодным payload получает `not_authorized`, а не `payload_schema`; ответы на чужой и несуществующий турнир, этап, заявку, аренду совпадают; отказы шагов 1–4 не оставляют строк в `event_log`.
- **Размер и частота:** payload 16 КБ + 1 байт → `payload_too_large`, без записи; событие сверх лимита устройства и сверх лимита пользователя (два устройства одного пользователя) → `retry: rate_limited` с `retry_after_ms`, без записи; в следующем окне проходит.
- **Посев сетки:** совпадающие `seeds` принимаются; перестановка двух посевов, лишний или пропущенный участник, неверная длина → `seeds_mismatch`; квалификация не `certified` → `previous_stage_not_certified`.
- **Срок аренды:** выдача днём, после конца дня в пределах запаса, после запаса, в последний день, после окончания турнира, многодневный турнир, часовой пояс с переходом на летнее время.
- **Повторы:** `duplicate`, `duplicate_mismatch` (тот же `event_id`, другой payload; та же `(device_id, client_seq)`, другой `event_id`).

### 10.2 `server/db_it` (Dart, `package:postgres`, два соединения)

- исправление против сертификации: либо исправление до `stage FOR UPDATE` и сертификация падает проверкой актуальности, либо исправление ждёт и уходит в карантин / требует `authority_ref` — третьего исхода нет;
- параллельный ввод по разным единицам не блокируется;
- `lock_timeout` → ответ `retry`, событие не записано; повтор проходит;
- `unit_event_no` без дыр при откате транзакции;
- сверка каталога БД с выгрузкой ядра без генерации (прямой вызов `exportPayloadSchemas`).

---

## 11. Правки основной спецификации (внесены в том же коммите, кроме переименования в ядре — оно в плане)

- §3.1: `device(…, platform android|ios|web, …)`; `role(…, scope_required bool, …)`.
- §3.4: `result_unit(…, kind end|round|shootoff|match, …)` и новая таблица `result_unit_side` (§5.2 здесь).
- §2.8: транзиентный статус ответа `retry`.
- §3.7: `proj_standing(…, seed NULL, …)` — номер посева по свёртке ядра.
- `quarantine.resolved.filter.reason` → `reason_code` (ядро, payload v1 — до релиза, golden перегенерируется).
- В шапке основной спецификации — ссылка на это дополнение.

## 12. Вне подпроекта 2

Обезличивание и `reapply_anonymizations`; скрипт деплоя; воркер и всё, что пишет проекции (кроме фикстур тестов); синхронизация; импорт; интерфейсы; нагрузочные тесты; долг Issue #2 (кроме п. 1.6).
