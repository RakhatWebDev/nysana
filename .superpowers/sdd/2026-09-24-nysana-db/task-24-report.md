# Task 24 report: Синхронизация спецификации, README, полный прогон

## Что сделано

Документация подпроекта 2 синхронизирована с реализованным кодом (задачи 1–23) и его правками, зафиксированными в `progress.md`. Изменения — только в `docs/` и `README.md`, ни одна миграция/тест/код не тронуты.

### 1. `docs/superpowers/specs/2026-09-24-nysana-db-design.md` (дополнение подпроекта 2)

- §3 «Что генерирует ядро»: класс блокировки и уровень события в описании `event_type_rule` заменены с черновичного набора (`stage_exclusive | match_units | unit | none`, без `by_target`) на реализованный: `unit | match_units | stage_exclusive | discipline_row | discipline_stages | quarantine | timer | by_target` и `unit | match | stage | tournament | by_target` (решение Task 2).
- §6.1: причины `retry` дополнены `deadlock` (`deadlock_detected`, решение Task 12).
- Раздел 13 дописан в конец файла целиком:
  - **13.1** — 18 пунктов брифа, скопированы дословно (Markdown-блок брифа).
  - **13.2 «Решения при исполнении»** (новый) — по-русски, по темам, со ссылкой на номер задачи:
    - таблица кодов причин, добавленных при исполнении (`side_entry_mismatch`, `scoring_not_closed`, `resolution_not_releasable`, `redraw_requires_authority`, `deadlock`);
    - кворум и подписи коллегии протеста (Task 13, решение владельца: `all` = покрытие всех ролей, латест-подпись, `protest_board_disagreement` снимается новым `protest.decision_signed`);
    - повторный розыгрыш (Task 17/17b, решение владельца: `redraw_requires_authority` без действительного `authority_ref`);
    - личность прежде содержимого / приём событий (Task 8, 9: обработка ошибок вставки, UTC-хеш, перезапись серверных колонок, `set_result` no-op для внутренних событий, порядок проверки `client_recorded_at_required`);
    - стороны дуэли: право на ввод и видимость (Task 11, 12: правило «известного участника», создание `result_unit_side` только из `score.entered/submitted`, `side_entry_mismatch`, `unit_required`);
    - блокировки и взаимоблокировки (Task 12: `timer.*` → `stage FOR UPDATE` без апгрейда, `deadlock` → retry);
    - актуальность и подписи этапа (Task 15: `scoring_not_closed`, `protest_window_open` по null-дедлайну, own-tx исключение только для событий жизненного цикла);
    - отзыв сертификации / переутверждение правил (Task 15, 16: `authority_ref` обязан относиться к тому же этапу/той же дисциплине);
    - разбор карантина (Task 10, 12, 16: NULL-безопасный селектор, заморозка отбора, `resolution_not_releasable`, `supersedes_target_rejected`, tenant-scoped on-behalf);
    - WORKER CONTRACT дословно по смыслу (Task 16: освобождённые события хранят исходные счётчики, воркер обязан пересворачивать выше курсора);
    - снимок мест при старте сетки (Task 14: `stage.started` делает `target_assignment` = снимку, «предыдущий этап» = ближайший меньший `seq`);
    - SYNC CONTRACT дословно по смыслу (Task 18: курсор `events_since` = тройка `(eff_tx, eff_seq, own_seq)`, маркер только для читателей с правом в турнире);
    - аренды и устройства (Task 18: `revoke_lease`/`revoke_device` в турнире аренды);
    - права на колонки и запись через RLS (Task 7, 20, 22: колонко-ограниченные гранты `stage`/`tournament_discipline`/`tournament`/`app_user`, `nysana_import` наравне с `authenticated`, `scope_valid` grant, `REVOKE EXECUTE FROM PUBLIC` для всех функций `nysana_private`);
    - публичные представления и Realtime (Task 21: `entry_display`, отсутствие грантов `anon` на `person`/`entry_member`, `topic = realtime.topic()`, `apply_timer` только для публичных турниров);
    - импорт (Task 22: `import_mode` — односторонний выход);
    - границы арендатора и композитные FK (Task 4, 5: неизменяемый `org_id`, составные FK везде кроме `event_log`/`quarantine_outcome`);
    - реестр людей: слияние (Task 3: блокировка цели `FOR SHARE` под перепроверкой, включая `INSERT`);
    - открытые вопросы владельца — все 5 из списка (первое событие стороны до `proj_match`; `event_note` RPC; серверная линковка `app_user.person_id`; карантинные `stage.validated`/`stage.certified` неразбираемые; устаревшие ключи merged timer state).

### 2. `docs/superpowers/specs/2026-09-23-nysanalive-core-design.md` (основная спецификация)

- §2.6, таблица снятия флагов: добавлена строка `protest_board_disagreement` → новое `protest.decision_signed`, приводящее к совпадению исходов (ссылка на §13.2 дополнения) — этого не было в брифе дословно, но требовалось owner-решением Task 13 (ledger: «add protest_board_disagreement → protest.decision_signed to the §2.6 flag-clearing table»).
- §2.8, таблица блокировок: добавлена строка `quarantine.resolved` — точно по тексту брифа (со ссылкой на §13.1 п. 12).
- §3.4, блок `stage`: добавлены `scoring_closed_at, bracket_size` с общим комментарием `-- ведёт триггер; дополнение подпроекта 2` — по тексту брифа.
- §3.6, блок `event_log`: добавлена строка `side NULL, level NULL, uploaded_by NULL, -- дополнение подпроекта 2, §13.1 п. 8` — по тексту брифа (ссылка на пункт скорректирована на §13.1, поскольку раздел теперь состоит из 13.1/13.2).

### 3. `README.md`

Добавлен раздел «## База данных (подпроект 2)» — текст брифа дословно (npm ci / supabase start / db reset / test db / db_it / export_sql.dart), плюс одна дополнительная заметка (не из брифа, но по инструкции контроллера): как прогнать один файл pgTAP локально через `psql` напрямую (обходя `npx supabase test db <file>`, которое в этом облачном окружении не работает — см. `cloud-environment.md`).

## Отклонения от брифа

1. Ссылки на пункты §13 брифа переименованы в «§13.1 п. N» (а не «§13 п. N»), так как раздел 13 теперь состоит из 13.1 (уточнения плана) и 13.2 (решения исполнения) — механическая правка перекрёстных ссылок, не меняющая смысл.
2. Добавлена строка в §2.6 основной спецификации (`protest_board_disagreement` → `protest.decision_signed`), которой нет в тексте брифа (брифа §13-блок её тоже не требовал явно) — сделано по прямому owner-решению Task 13, зафиксированному в ledger, и по явной инструкции диспетчера этой задачи.
3. В README добавлена одна лишняя строка-примечание об одиночном pgTAP-файле через `psql` (её не было в тексте брифа, взята из `cloud-environment.md` по инструкции диспетчера «README section per the brief (Supabase CLI via npx, local single-file pgTAP via psql from supabase/tests is optional note)»).
4. `13.2` — целиком новый раздел сверх дословного текста брифа, по прямой инструкции диспетчера (бриф §13 писался до исполнения и не мог содержать пост-фактум решения).

Все три файла, изменённые в этой задаче, — ровно те, что перечислены в брифе (`docs/superpowers/specs/2026-09-24-nysana-db-design.md`, `docs/superpowers/specs/2026-09-23-nysanalive-core-design.md`, `README.md`).

## Полный прогон (Step 4)

Все команды выполнены из `/home/user/nysana` с `export PATH=/opt/dart-sdk/bin:$PATH` и `export CHROME_EXECUTABLE=/opt/chrome-nosandbox` (cloud-environment.md).

### `packages/core`

```
dart pub get                                    → OK
dart format --output=none --set-exit-if-changed .   → "Formatted 71 files (0 changed)", exit 0
dart analyze --fatal-infos                      → "No issues found!", exit 0
dart test -p vm,chrome                          → "All tests passed!" (339 tests), exit 0
```

### `export_sql` / сгенерированные файлы

```
cd packages/core && dart run tool/export_sql.dart
  wrote supabase/migrations/20260924000600_core_catalog_v1.sql
  wrote supabase/tests/generated/catalog.test.sql
  wrote supabase/tests/generated/conformance.test.sql
git status --porcelain supabase   → (пусто)
```
Ожидание брифа выполнено: перегенерированные файлы побайтно совпадают с закоммиченными.

### Корень: pgTAP

```
npx supabase db reset   → все 23 миграции применены без ошибок
npx supabase test db    → All tests successful. Files=23, Tests=841. Result: PASS
```

### `server/db_it`

```
dart pub get                                    → OK
dart format --output=none --set-exit-if-changed .   → "Formatted 4 files (0 changed)", exit 0
dart analyze --fatal-infos                      → "No issues found!", exit 0
dart test                                       → "All tests passed!" (14 tests: 10 concurrency + 1 labels + 3 catalog parity)
```

Все пять прогонов Step 4 — PASS, ровно как ожидал бриф.

## Файлы, изменённые в этой задаче

- `/home/user/nysana/docs/superpowers/specs/2026-09-24-nysana-db-design.md`
- `/home/user/nysana/docs/superpowers/specs/2026-09-23-nysanalive-core-design.md`
- `/home/user/nysana/README.md`

Код, миграции и тесты не менялись (задача — только документация и финальный прогон существующего кода).

## Самопроверка

- Сверено построчно: все 18 пунктов брифового §13.1 присутствуют дословно; все must-have пункты диспетчерской инструкции (owner decisions, controller rulings с влиянием на контракт, WORKER CONTRACT, SYNC CONTRACT, открытые вопросы владельца) присутствуют в 13.2 — проверено построчной сверкой со списком в задании и с ledger.
- §3 addendum и таблица кодов причин обновлены под implemented-набор (проверено сверкой с `packages/core/lib/src/events/payloads.dart`-эквивалентами — enum `LockClass`/`EventLevel` из плана задачи 2 и фактическим SQL `lock_class`/`level` check-constraint в миграции `structure`/`ingest_pipeline`, значения совпадают: `unit, match_units, stage_exclusive, discipline_row, discipline_stages, quarantine, timer, by_target`).
- Пять реализованных кодов причин (`side_entry_mismatch`, `scoring_not_closed`, `resolution_not_releasable`, `redraw_requires_authority`, `deadlock`) добавлены в новую таблицу дополнения; ни один не потерян.
- README-раздел сверен посимвольно с текстом брифа (плюс одна разрешённая инструкцией допстрока).
- Полный прогон (core format/analyze/test, export_sql no-diff, pgTAP после db reset, db_it format/analyze/test) выполнен целиком, все пять команд — PASS.
- `git status --porcelain` после коммита — чисто (нет незакоммиченных изменений).

## Замечания / concerns

- Не найдено. Единственная содержательная (не механическая) добавка сверх дословного текста брифа — строка в §2.6 основной спецификации про `protest_board_disagreement`; она прямо предписана диспетчерской инструкцией этой задачи и owner-решением Task 13 в ledger, поэтому не является отклонением от намерения, а закрывает явно указанный пробел брифа (бриф писался до этого owner-решения).
- Ветку не пушил (по `cloud-environment.md`: «Do not push; the controller pushes»).
