## Global Constraints

- Работа в worktree `C:\Users\rzhus\nysana-wt\db`, ветка `feat/db-schema`. Все пути ниже — от корня worktree. Shell — Git Bash (инструмент Bash) или PowerShell; команды даны в синтаксисе bash.
- Supabase CLI — только `npx supabase …`; версия 2.117.0 закреплена в `package.json` + `package-lock.json`.
- Первая строка каждой миграции — ровно `-- nysana:migration expand` или `-- nysana:migration contract` (§9 дополнения). В этом подпроекте все миграции — `expand`.
- Миграцию, закоммиченную задачей, следующие задачи не переписывают; изменение — новая миграция или `create or replace` в миграции своей задачи. Исключение — задачи-исправления по итогам проверки до слияния ветки.
- Все таблицы — в `public`, внутренние функции — в `nysana_private` (у `PUBLIC` отозван `EXECUTE`, выдаётся точечно). RPC для клиентов — только в `public`.
- RLS включается **в той же миграции, где создаётся таблица** (`enable row level security`). Политики (кроме вставки в `event_log`, задача 8) добавляют задачи 18–19.
- Функции `security definer` — всегда `set search_path = ''`, все имена полностью квалифицированы (`public.x`, `extensions.y`, `nysana_private.z`).
- id — `uuid default nysana_private.uuid_v7()`; тексты для людей — `jsonb`; время — `timestamptz`.
- В `payload` и в тестах нет имён людей: только uuid, номера мишеней, коды.
- Коды причин (`ingest_reason`) — ровно из таблицы «Коды причин» ниже.
- Dart: `sdk: ^3.10.0`; `dart format` и `dart analyze` чистые; в `packages/core/lib` действуют правила подпроекта 1 (нет `double`, `DateTime.now`, `Random`, `dart:io`, `.sort(`, `hashCode` в логике).
- Коммиты — в ветку `feat/db-schema`, сообщения на английском, трейлер `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`.
- Проверка: `npx supabase db reset` (применяет все миграции), затем `npx supabase test db` (все pgTAP). Нужен запущенный `npx supabase start` (задача 1). Ожидаемый итог каждого прогона — `Result: PASS`.

### Коды причин (единый список)

| Шаг §6.2 | Статус | Коды |
|---|---|---|
| 1 | retry | `rate_limited` |
| 2 | rejected, не пишется | `payload_too_large` |
| 3–4 | rejected, не пишется | `malformed_envelope`, `not_authorized`, `no_person`, `legacy_source_mismatch` |
| 5 | duplicate / duplicate_mismatch | — |
| 8–11, ядро | rejected | `unknown_type`, `not_enabled_in_v1`, `payload_schema`, `legacy_only`, `not_allowed_for_legacy_import`, `draw_not_allowed_for_legacy_import`, `supersedes_required`, `supersedes_not_allowed`, `paper_requires_on_behalf_of`, `paper_requires_reason`, `on_behalf_requires_paper` |
| 8–11, только БД | rejected | `client_recorded_at_required` |
| 12 | rejected | `unknown_entity`, `not_in_stage_field`, `stage_not_started`, `supersedes_target_unknown`, `supersedes_target_other_stage`, `supersedes_target_rejected`, `supersedes_target_invalid`, `correct_of_stage_annulment` |
| 13 | rejected | `tie_order_not_permutation`, `tie_shootoff_scores_invalid`, `draw_outside_draw_lots`, `seed_out_of_range`, `quarantine_selector_invalid`, `reapproval_version_order` |
| 14–15 | rejected | `outside_lease`, `no_permission` |
| 16 | rejected | `stage_not_open`, `stage_already_started`, `scoring_closed`, `side_submitted`, `side_not_submitted`, `unit_locked`, `side_entry_mismatch` (задача 12, ревью), `protest_exists`, `protest_window_not_open`, `protest_not_open`, `not_board_member`, `duplicate_signature`, `previous_stage_not_certified`, `seeds_mismatch`, `snapshot_invalid`, `target_occupied`, `units_not_submitted`, `scoring_not_closed` (задача 15, ревью), `not_fresh`, `open_protests`, `protest_window_open`, `not_signer`, `stage_not_validated`, `stage_not_certified`, `not_elimination_stage`, `params_not_validated`, `rules_already_approved`, `rules_not_approved`, `reapproval_from_mismatch`, `nothing_to_resolve`, `redraw_requires_authority` (решение владельца, задача 17б), `resolution_not_releasable` (задача 16, ревью), `authority_required` (переутверждение правил без решения окончательной инстанции — отказ, решение плана 13) |
| любой | retry, не пишется | `lock_timeout`, `concurrent_duplicate` |
| кандидаты карантина | quarantined | в порядке приоритета: `manual_import`, `device_revoked`, `lease_expired`, `outside_assignment`, `authority_required`, `client_time_out_of_lease` |

### Решения плана (уточняют дополнение; при передаче плана вынесены владельцу)

1. **Карантин не обрывает конвейер.** Причины карантина (устройство отозвано, аренда истекла, вне назначения, нет `authority_ref`, время клиента, `manual_import`) копятся как кандидаты, а проверки на отказ продолжаются: если сработала хоть одна — `rejected`, иначе `quarantined` с первой причиной по приоритету. Структурно негодное событие с отозванного устройства отклоняется, а не висит в карантине. Шаги 1–5 (без записи) по-прежнему обрывают конвейер.
2. **`quarantine.resolved(accept)` заново проверяет дополнительные условия** каждого события на момент разрешения; не прошедшее получает `quarantine_outcome.outcome = 'reject'` с причиной, само разрешение не отклоняется.
3. **`manual_import`**: загружает человек с правом `quarantine.resolve` (колонка `event_log.uploaded_by`), автор события — исходный судья; шаги прав 14–15 не выполняются (событие всё равно в карантине).
4. **Код `supersedes_target_other_unit` не нужен**: единица исправления берётся из цели. Проверяются этап цели (`supersedes_target_other_stage`) и класс цели (`supersedes_target_invalid`).
5. **`stage.validated`** дополнительно к проверке актуальности §2.8 требует: нет открытых протестов этапа (`open_protests`) и ни одно окно протеста не открыто (`protest_window_open`).
6. **`stage.scoring_closed`** проверяет существующие стороны: ни одна не в `entered` (`units_not_submitted`). Раунд, у которого есть только одна сторона, закрытие не блокирует.
7. **Размер `payload`** — `octet_length(payload::text)` (текст jsonb).
8. **Добавления к схеме §3:** `event_log.side`, `event_log.level`, `event_log.uploaded_by`; `event_payload_schema.legacy_import_allowed`; `stage.scoring_closed_at`, `stage.bracket_size`; `tournament.import_owned`; таблицы `stage_field` (поле этапа из снимка `stage.started`), `protest_case`, `ingest_rate`, `draw_ticket`, `platform_setting`, `event_type_rule`; у проекций — `tournament_id`, `org_id` для RLS.
9. **Внутреннее событие** — вставка из `AFTER`-триггера журнала (`pg_trigger_depth() > 1` внутри `ingest`), например автопротест при `disputed`: не проверяется на права и окно протеста.
10. **`draw_lots` подтверждает своё событие билетом** в `draw_ticket` (писать туда клиент не может); признак в GUC подделываем, билет — нет.
11. **Счётчики** (`unit_event_no`, `stage_event_no`) присваиваются только событиям `accepted` и `quarantined`, после проверки условий; у `rejected` их нет.
12. **`quarantine.resolved` блокирует этапы выбранных событий `FOR UPDATE`** (в дополнении §6.4 — `FOR SHARE`): среди разбираемых бывают события уровня этапа (аннулирование, `seed.swapped`, `certification.revoked` в карантине `authority_required`), их применение меняет этап. Разбор редкий, короткий и под одной блокировкой; единицы — `FOR UPDATE` по `id`.
13. **Переутверждение правил** (§4.6): если затронут этап `certified`/`published`, `authority_ref` обязан указывать на решение окончательной инстанции (`final_instance_ok`: жюри при включённых апелляциях, иначе решённый протест коллегии или перенесённое решение); без него — **отказ** `authority_required`, не карантин. Вступившее (вторая подпись) переутверждение возвращает затронутые этапы `validated`/`certified`/`published` в `open` — опубликованный этап публикуется заново только после новой сертификации — и ставит `recompute_job(reason = rules_reapproved)` со списком этапов и их состоянием до отката; по нему воркер (подпроект 3) пишет `rules_change_report`. Отзыв сертификации из `certified`/`published` проверяет ту же `final_instance_ok` (без неё — карантин, §2.8).
14. **Исторический протест (`legacy_import`) переносится мимо окна протеста**: дедлайны импортированных единиц давно истекли, а решение переносится как есть (`protest.legacy_decided`, §7.5).
15. **Видимость в `events_since`**: события стороны — по области заявки стороны; события уровня матча — по области любой стороны матча; события уровня этапа (например, снимок `stage.started`) — по дисциплине и категории области назначения, без мишени и делегации; события уровня турнира не отдаются.
16. **`person_public` из дополнения §7 — не отдельное представление**, а гранты колонок `person` для `authenticated` (без даты рождения и идентификаторов); полные данные — функция `person_full`.
17. **Блокировки разбора карантина — строго в порядке `stage_id`**, затем единицы в порядке `id`. Тесты задачи 23: два пересекающихся массовых разбора (без взаимной блокировки, каждое событие разобрано ровно один раз) и разбор одновременно с сертификацией (в обоих порядках сертификация не проходит мимо события карантина).
18. **Права на колонки `person` действуют для роли целиком, а не по строкам**: `authenticated` не читает `birth_date` вообще (тест — задача 20). Полные данные — только `person_full` (`security definer`) для секретаря турнира, где человек заявлен, администратора федерации его страны и оператора; секретарь чужого турнира получает отказ (тест — задача 19).

## Review Focus

1. **Досылка дневной очереди после обрыва сети упирается в лимит частоты** — ожидание: сверх лимита устройство получает `retry: rate_limited` с `retry_after_ms`, ничего не записано; в следующем окне проходит; каждое событие получает окончательный статус ровно один раз. Тест — задача 8.
2. **Повтор пачки, половина которой уже записана** (ответ потерялся) — ожидание: записанные дают `duplicate`, новые принимаются, лишних строк нет; изменённое событие с тем же `event_id` — `duplicate_mismatch`. Тест — задача 8.
3. **Назначение судьи отозвано посреди дня, его офлайн-очередь с живой арендой приходит позже** — ожидание: `quarantined: outside_assignment`, не `rejected` и не потеряно; онлайн-событие того же судьи без аренды — `rejected: no_permission`. Тест — задача 11.
4. **Протест за секунду до и после дедлайна; дедлайн импортированной единицы** — ожидание: до — принят, после — `protest_window_not_open`; дедлайн от `effective_at`, а не от часов устройства; у импорта дедлайн в прошлом. Тест — задача 13.
5. **Исправление против сертификации и два судьи на двух сторонах одного раунда одновременно** — ожидание: не бывает, чтобы прошли оба «исправление» и «сертификация по старому состоянию»; стороны не теряют и не дублируют `unit_event_no`. Тест — задача 21.

---

