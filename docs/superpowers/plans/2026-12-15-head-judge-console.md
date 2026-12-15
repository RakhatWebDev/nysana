# T22 часть 2: пульт главного судьи — план

> Для исполнителя: `superpowers:executing-plans`. Шаги — чекбоксы.

**Цель:** в админке пульт квалификации одной программы: правила → старт → ход по мишеням → закрыть ввод → проверить → утвердить → опубликовать.

**Архитектура:** решения пульта — обычные события журнала (`submit_events`, `source: device`, без устройства), подписанные тем, кто вошёл; права — роли турнира (`has_perm`). Чтение — одна функция `console_competition`, собранная из таблиц структуры и проекций воркера. Итоги считает воркер (на ПК до сервера в РК).

**Спецификация:** `docs/superpowers/specs/2026-12-15-tournament-engine-ui-design.md`, раздел 3; ядро — `2026-09-23-nysanalive-core-design.md`; порядок событий — сценарий `server/worker/test/it/support/scenario.dart`.

## Глобальные ограничения

- Схема 4.23; `expectedSchemaVersion`, `name_hide`, `training_comp_publish`, `worker_role` — тоже 4.23. Первая строка миграции `-- nysana:migration expand`.
- Права событий не меняем: `rules.approve` — технический делегат; старт, закрытие, проверка, утверждение — главный судья; публикация — директор (или главный секретарь).
- Оператор платформы видит пульт любого турнира только для чтения: без роли событие отклонит сервер (`not_authorized`), кнопки ему не показываем.
- Сетка, спорные подходы и протесты — части 4–5.

## Review Focus

1. Воркер не запущен: после «Старт» кнопки дальше не зависают молча — пульт показывает «Итоги считает воркер: последняя свёртка N мин назад / ещё не было».
2. Ответ сервера `rejected` с причиной (`rules_not_approved`, `previous_stage_not_certified`, `snapshot_invalid`, `stage_not_open`) — текст причины, а не «ошибка».
3. У участника нет мишени — «Старт» недоступен с подсказкой «Расставь всех по мишеням».
4. Повторное нажатие (двойной клик, сеть моргнула) — один `event_id` на нажатие; дубликат сервер возвращает как `duplicate`, пульт считает его успехом.
5. Человек с ролью, но без своего входа (нет `app_user.person_id`) — в пульт не попадает; это не ошибка, а пустой список.

## Task 1: миграция 4.23

**Files:** `supabase/migrations/20261222000700_console.sql`, `supabase/tests/console.test.sql`, версии 4.23.

- `operator_staff_assign`: роль `technical_delegate` тоже можно назначить.
- `console_tournaments()` → jsonb: турниры, где у вызывающего действует роль `director|technical_delegate|head_judge|chief_secretary`; оператору — все. Поля: `id, slug, name, starts_on, roles[], competitions[{competition_id, preset_name, category}]`.
- `console_competition(p_competition, p_locale default 'ru')` → jsonb: `permissions[]` вызывающего в турнире; `rules {tournament_discipline_id, validated_hash, approved, errors}`; `stages[{stage_id, kind, seq, lifecycle, started_at, params, flags, error, computed_at}]`; `qualification {stage_id, entries[{entry_id, nysana_no, name, target_no, position, ends_entered, ends_submitted, total, rank, tie_group}]}`; `quarantined` — число событий в карантине. Доступ: оператор или любая роль турнира; иначе `not_authorized` 42501.
- Тесты pgTAP: роли видят свой турнир, чужой — нет; оператор видит всё; поля после старта и подходов из `tests.world`; TD назначается.

## Task 2: данные пульта в админке

**Files:** `apps/admin/lib/data/console_types.dart`, `console_repository.dart` (+ фейк в тестах), фикстура из локального ответа.

- `ConsoleRepository`: `tournaments()`, `competition(id)`, `send(tournamentId, type, payload, {stageId, eventId})` → `ConsoleSendResult` (`accepted|duplicate|quarantined|rejected(reason)`).
- Кнопка = `event_id` создаётся при открытии подтверждения и переживает повтор.

## Task 3: экраны

**Files:** `apps/admin/lib/features/console/*`, шлюз входа, router `/console`, `/console/:competition`, ARB en/ru/kk, `test/features/console_test.dart`.

- Вход в админку: оператор — как раньше; человек без оператора, но с ролью пульта — видит только раздел «Пульт».
- Экран программы: лента шагов (Правила, Старт, Ввод, Закрыть ввод, Проверка, Утверждение, Публикация) с кнопкой текущего шага, если есть право; таблица мишень/лучник/подходов/сумма/место; плашка воркера; число в карантине.
- Виджет-тесты на фейке: шаги и права; отказ с причиной; нет мишени → старт недоступен; оператор без роли — без кнопок.
- Вживую: локальный Supabase + воркер (`dart run server/worker/bin/worker.dart`), подходы судьи — RPC; квалификация до публикации. Снимок `a_console.webp`, карточка экранов `head_judge` → built; карта системы: T22 остаётся partial, `why` обновить.
