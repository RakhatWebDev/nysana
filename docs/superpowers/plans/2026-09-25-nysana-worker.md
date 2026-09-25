# nysana worker — план реализации (подпроект 3)

> **Для исполнителей:** задачи исполняются по одной (subagent-driven): исполнитель → проверка → исправления → следующая задача. Шаги — чекбоксы.

**Цель.** Dart-воркер `server/worker`: единственный активный экземпляр читает журнал ниже горизонта, заново сворачивает ядром изменившиеся этапы и пишет все `proj_*` с публикацией в каналы; ведёт очередь пересчёта с отчётом, проверку параметров, `/health` и метрики.

**Спецификация.** `docs/superpowers/specs/2026-09-25-nysana-worker-design.md` (утверждена владельцем 2026-09-25) поверх `2026-09-23-nysanalive-core-design.md` §5, §3.7, §8.4 и дополнения подпроекта 2 (`2026-09-24-nysana-db-design.md`, §13).

**Отличие формата от планов подпроектов 1–2.** Задачи заданы интерфейсами, SQL-контрактами и **конкретными тестовыми случаями**; полный код тела функций исполнитель пишет сам. Контракты с БД (SQL запросов, имена колонок, коды выхода, формат флагов) заданы точно и отступать от них нельзя.

## Global Constraints

- Пакет `server/worker`, `environment.sdk: ^3.10.0`, зависимости: `nysana_core` (path `../../packages/core`), `postgres: ^3.5.0`; тестовые — `test`. `dart format` и `dart analyze --fatal-infos` чистые.
- В БД воркер работает **только** как роль `nysana_worker` (после `set role nysana_worker`); пишет только в таблицы §5.1 и только внутри транзакции, начатой `select nysana_private.proj_begin($epoch)`.
- Никакой логики подсчёта в воркере: места, проход, посев, победители, флаги — только из ядра. Воркер переводит выход ядра в строки.
- Детерминизм записи: одинаковые события → байт-в-байт одинаковые строки проекций (канонический порядок ключей jsonb — через `canonicalJson` ядра там, где пишется jsonb).
- Время — только из БД/событий; в логике воркера `DateTime.now()` допускается только для метрик и сердцебиения.
- Коды выхода: 0 — штатная остановка, 2 — несовпадение `schema_version`, 3 — `stale_epoch`, 4 — потеря сессии блокировки, 1 — прочее.
- Флаги в `proj_stage_status.flags` — строки `'<code>:<ref>'` (их разбирает `stage_fresh` по `split_part(f, ':', 1)`).
- Действующие события: `nysana_private.admitted(l)` (принятые и принятые из карантина). Невыпущенные номера — пропуски, их не ждут.
- Миграции подпроекта: первая строка `-- nysana:migration expand`; каждая функция в `nysana_private` — `revoke execute … from public` сразу после создания.
- Коммиты — английский, трейлер сессии.

## Review Focus

1. **Ни одно событие не теряется молча:** курсор турнира не двигается за этап, свёртка которого не записана (успехом или `error`).
2. **Зомби-воркер не пишет:** после смены эпохи любая запись старого процесса падает на `proj_begin`, процесс выходит с кодом 3.
3. **Проекции = свёртка с нуля:** после любого сценария (исправления, карантин, жребий, переутверждение) строки воркера равны строкам, собранным из свёртки ядра всех действующих событий.
4. **Сообщение в канал только после коммита** и только публичным турнирам в публичный канал.
5. **Пересчёт не тормозит живой ввод** и не переписывает архив без `force`.

## File Structure

```
packages/core/lib/src/version.dart            coreVersion
supabase/migrations/20260925000100_worker.sql роль входа, schema_version, гранты
supabase/tests/worker_role.test.sql
server/worker/
  pubspec.yaml, analysis_options.yaml, dart_test.yaml, Dockerfile
  bin/worker.dart                             main: config → lease → loop → http
  lib/src/config.dart
  lib/src/log.dart                            JSON-логи
  lib/src/model.dart                          StoredEvent, StageInfo, ProjectionSet, rows
  lib/src/store.dart                          abstract WorkerStore
  lib/src/pg_store.dart                       Postgres
  lib/src/memory_store.dart                   подмена для модульных тестов (test/support)
  lib/src/lease.dart
  lib/src/snapshot.dart
  lib/src/fold.dart                           свёртка → ProjectionSet
  lib/src/projection.dart                     диф и запись
  lib/src/broadcast.dart
  lib/src/loop.dart
  lib/src/recompute.dart
  lib/src/params.dart
  lib/src/protests.dart
  lib/src/http.dart
  test/unit/*.dart
  test/it/*.dart                              живой Supabase, как server/db_it
```

---

### Task 1: `coreVersion` в ядре

**Files:** Create `packages/core/lib/src/version.dart`; Modify `packages/core/lib/nysana_core.dart`; Test `packages/core/test/version_test.dart`.

**Interfaces:** Produces `const String coreVersion = '1.0.0';` (семвер; комментарий: меняется при любом изменении результатов свёртки; golden-дайджесты ядра — сигнал).

- [ ] Тест: `coreVersion` соответствует `^\d+\.\d+\.\d+$`; экспортируется из `package:nysana_core/nysana_core.dart`.
- [ ] Реализация, `dart test -p vm,chrome`, format/analyze. Commit `feat(core): coreVersion`.

### Task 2: Миграция воркера

**Files:** Create `supabase/migrations/20260925000100_worker.sql`, `supabase/tests/worker_role.test.sql`.

**Contract:**
- `create role nysana_worker_login login noinherit;` (если нет) и `grant nysana_worker to nysana_worker_login;` — без пароля.
- `insert into public.platform_setting (key, value) values ('schema_version', '"3.1"') on conflict (key) do update set value = excluded.value;` (сверить реальные колонки `platform_setting`).
- Для каждой таблицы `public`, у которой нет `select` для `nysana_worker`, — `grant select` и политика `worker_read … using (true)` (сверить с задачей 22 подпроекта 2; для новых таблиц: `organization`-уровень уже есть — не дублировать).
- Воркеру нужно читать `pg_snapshot_xmin`/`pg_current_snapshot` (доступно всем) и вызывать `nysana_private.admitted(public.event_log)` — `grant execute` роли `nysana_worker`, если нет.

**Tests (pgTAP):** роль `nysana_worker_login` существует с `rolcanlogin`, член `nysana_worker`; `schema_version = "3.1"`; каждая таблица `public` читается ролью `nysana_worker` (`has_table_privilege` по списку из `pg_tables`); `nysana_worker` может выполнить `nysana_private.admitted`; `nysana_worker` не может вставить в `event_log` (42501).

- [ ] Тест (RED), миграция (GREEN), весь pgTAP. Commit `feat(db): worker login role, schema_version, worker read grants`.

### Task 3: Каркас пакета, конфиг, логи, CI

**Files:** `server/worker/{pubspec.yaml, analysis_options.yaml, dart_test.yaml}`, `lib/src/config.dart`, `lib/src/log.dart`, `test/unit/config_test.dart`, `test/unit/log_test.dart`; Modify `.github/workflows/*` — добавить шаг `server/worker`: `dart pub get && dart format --output=none --set-exit-if-changed . && dart analyze --fatal-infos && dart test test/unit` на каждый push и `dart test test/it` в задании с Supabase (как db_it).

**Interfaces:**
- `final class WorkerConfig { dbUrl, holder, httpPort, pollMs, recomputeBudgetMs, selfCheckEvery }`; `WorkerConfig.fromEnv(Map<String,String> env)` — бросает `ConfigError` с именем переменной при отсутствии `NYSANA_DB_URL`; значения по умолчанию из §2 спецификации.
- `final class Log { void info/warn/error/alarm(String msg, {String? tournamentId, String? stageId, int? seq, Object? error, StackTrace? stack}); }` пишет одну JSON-строку в `IOSink` (в тестах — буфер) с полями `ts, level, msg, tournament_id, stage_id, seq, epoch` (null-поля опускаются).

**Tests:** fromEnv с минимумом → значения по умолчанию; без `NYSANA_DB_URL` → `ConfigError('NYSANA_DB_URL')`; нечисловой `NYSANA_POLL_MS` → ошибка; лог: одна строка, валидный JSON, `level=alarm` для alarm, null-поля отсутствуют.

- [ ] Commit `feat(worker): package scaffold, config, json logs, ci`.

### Task 4: Модель и `WorkerStore`

**Files:** `lib/src/model.dart`, `lib/src/store.dart`, `test/support/memory_store.dart`, `test/unit/model_test.dart`.

**Interfaces:**
- `StoredEvent` — строка журнала: `seq, txId (BigInt/String), eventId, tournamentId, stageId?, unitId?, type, level, payload, supersedesEventId?, authorityRef?, authorPersonId, onBehalfOfPersonId?, source, unitEventNo?, stageEventNo?, stageEventNoSeen?, effectiveAt (UTC), ingestStatus, admitted (bool)`; `Event toCoreEvent()` → `Event` ядра (`effectiveAtMs` = миллисекунды UTC, `seq`, счётчики).
- `Cursor(txId, seq)` с порядком.
- `abstract interface class WorkerStore`:
  - `Future<List<String>> tournamentsWithWork()` — турниры, у которых есть события выше `worker_cursor` ниже горизонта или нет строки `worker_cursor`;
  - `Future<(List<StoredEvent>, Cursor?)> readAbove(String tournamentId, Cursor? after, {int limit})` — SQL §5.2, только ниже горизонта;
  - `Future<List<StoredEvent>> admittedEventsOfStage(String stageId)`;
  - `Future<StageInputs?> stageInputs(String stageId)` — всё для снимка (§6), `null`, если нет действующего `stage.started`;
  - `Future<ProjectionSet> currentProjections(String stageId)`;
  - `Future<void> writeStage(int epoch, StageWrite w)` — одна транзакция: `proj_begin`, диф, `proj_stage_status`, сообщения;
  - `Future<void> advanceCursor(int epoch, String tournamentId, Cursor c, String coreVersion)`;
  - очередь, параметры, протесты — методы задач 11–13.
- `MemoryStore` в `test/support` реализует интерфейс поверх списков.

**Tests:** `toCoreEvent` сохраняет все поля, `effectiveAtMs` из UTC; `Cursor` сравнение `(tx, seq)`; `MemoryStore.readAbove` не отдаёт события выше заданного «горизонта» и отдаёт по порядку.

- [ ] Commit `feat(worker): event model and store interface`.

### Task 5: `PgStore` — чтение

**Files:** `lib/src/pg_store.dart`, `test/it/support/db.dart` (как `server/db_it/test/support/db.dart`: мир `tests.world`, `actAs`, `submit`), `test/it/pg_store_read_test.dart`.

**SQL-контракт `readAbove`:**
```sql
select l.*, nysana_private.admitted(l) as admitted
from public.event_log l
where l.tournament_id = @t
  and (l.tx_id, l.seq) > (@tx::xid8, @seq)
  and l.tx_id < pg_snapshot_xmin(pg_current_snapshot())
  and l.ingest_status <> 'rejected'
order by l.tx_id, l.seq
limit @limit
```
`admittedEventsOfStage`: `where l.stage_id = @s and nysana_private.admitted(l)`, порядок `(tx_id, seq)`.

Подключение: `Connection.open` с `NYSANA_DB_URL`, сразу `set role nysana_worker`.

**Tests (it):** события, закоммиченные в другой транзакции, отдаются по порядку; незакоммиченная транзакция держит горизонт — её события и события после неё не отдаются, пока она открыта; отклонённые не отдаются; `admitted` = true для принятого и для выпущенного из карантина, false для невыпущенного; `stageInputs` для неначатого этапа — `null`.

- [ ] Commit `feat(worker): postgres store — horizon reads and stage inputs`.

### Task 6: Lease и fencing

**Files:** `lib/src/lease.dart`, `test/it/lease_test.dart`.

**Interfaces:** `final class Lease { Future<bool> tryAcquire(); int get epoch; Future<void> heartbeat(); Future<void> release(); }` — advisory lock (`pg_try_advisory_lock(7201)` в собственной сессии), после захвата `update worker_lease set epoch = epoch + 1, holder = @h, heartbeat_at = now() returning epoch` (внутри `proj_begin` не нужно: эпоха меняется до записи); `StaleEpoch` — исключение, когда `proj_begin` падает с `stale_epoch`; обработчик в `main` выходит с кодом 3.

**Tests (it):** первый `tryAcquire` → true, второй экземпляр → false, пока первый держит; после `release` второй захватывает, эпоха +1; запись первого с его старой эпохой → `StaleEpoch`, строки не записаны; heartbeat обновляет `heartbeat_at`.

- [ ] Commit `feat(worker): advisory lease with epoch fencing`.

### Task 7: Снимки этапов

**Files:** `lib/src/snapshot.dart`, `test/unit/snapshot_test.dart`.

**Interfaces:** `sealed class StageSnapshot`: `QualSnap(QualificationSnapshot core)`, `ElimSnap(EliminationSnapshot core, QualificationStateRef? feeding)`, `AggregateSnap(TeamStandingParams, sources)`; `StageSnapshot? buildSnapshot(StageInputs inputs)` по §6: параметры — `parseDisciplineParams(tournament_discipline.params)`, этап `stages[seq-1]`; `advanceCount` — размер сетки следующего этапа (`bracket_size` fixed или правило по числу участников снимка); `dsqEffect` — из параметров сетки; сетка: `size`, `seeds` из действующего `stage.started`, `matchSlots` из таблицы `match` (`kind, round, position` → ключ слота ядра).

**Tests (unit):** на пресетах ALTYN ORDA (из ядра) — квалификация: параметры, состав, advanceCount = 32, dsqEffect `annul_all`; сетка: size 32, seeds из payload, matchSlots для всех 31 основных матчей + матча за 3-е; ошибка параметров → `SnapshotError` (этап получит `error`), не падение цикла.

- [ ] Commit `feat(worker): stage snapshots from db inputs`.

### Task 8: Свёртка → `ProjectionSet`

**Files:** `lib/src/fold.dart`, `test/unit/fold_test.dart`.

**Interfaces:** `ProjectionSet foldStage(StageSnapshot snap, List<StoredEvent> admitted, {required String coreVersion})` — `orderEvents` + `foldQualification`/`foldElimination`, затем строки: `stageStatus` (flags `code:ref`, `computedAtStageEventNo`), `unitScores`, `standings`, `matches`, `bracketSlots`, `finalRanking` (для сетки, если `finalRanking(...)` не null), `teamStandings`; все с `computedAtSeq` = max `seq` среди свёрнутых и `coreVersion`. Исключение ядра → `ProjectionSet.error(stageId, text, stack)` (без строк, только статус с `error`).

**Tests (unit):** сценарии ядра (`test/support/scenarios.dart` можно импортировать через path) → строки совпадают с ожидаемыми, собранными прямо из состояния ядра; флаги в формате `код:ссылка`; перестановка событий разных единиц не меняет строки; `tie_group` = ключ группы ядра; `seed` заполнен только у прошедших; исключение → error-набор.

- [ ] Commit `feat(worker): fold stages into projection rows`.

### Task 9: Запись проекций и каналы

**Files:** `lib/src/projection.dart`, `lib/src/broadcast.dart`, `test/unit/projection_test.dart`, `test/it/write_test.dart`.

**Interfaces:** `StageWrite diffStage(ProjectionSet next, ProjectionSet current)` — upsert изменившихся строк, delete исчезнувших; `PgStore.writeStage` — одна транзакция: `select nysana_private.proj_begin(@epoch)`, delete/upsert по таблицам, upsert `proj_stage_status`, затем `realtime.send(payload, 'projection', 't:<tid>:public', false)` только если турнир `public` и `realtime.send(..., 't:<tid>:staff', true)` — форматы §8 спецификации.

**Tests:** unit — диф: неизменная строка не пишется; исчезнувшая удаляется; jsonb-поля сравниваются канонически. it — после записи строки видны; сообщение в `realtime.messages` появляется только после коммита (вторая сессия до коммита не видит); приватный турнир — нет сообщения в публичном канале; `stale_epoch` откатывает всё.

- [ ] Commit `feat(worker): diffed projection writes with commit-bound broadcasts`.

### Task 10: Цикл

**Files:** `lib/src/loop.dart`, `test/unit/loop_test.dart`, `test/it/loop_test.dart`.

**Interfaces:** `final class WorkerLoop { Future<void> iterate(); }` — §5 спецификации: турниры с работой → `readAbove` пачками → грязные этапы (события этапа; `quarantine.resolved` — этапы его выбранных событий; `rules.approve`/`rules.reapproval_signed` — этапы дисциплины) → для каждого: `stageInputs` → снимок → `admittedEventsOfStage` → `foldStage` → `diffStage` → `writeStage`; затем `advanceCursor` до последней прочитанной позиции **только если** все грязные этапы турнира записаны (успехом или error). Ожидание: `LISTEN events` или таймер.

**Tests:** unit (MemoryStore) — событие этапа делает этап грязным; `quarantine.resolved` делает грязными этапы выпущенных событий; при исключении записи курсор не сдвигается и повторная итерация дописывает; этап с ошибкой ядра получает error-статус, курсор идёт дальше. it — живой сценарий: судья вводит подход → через одну итерацию `proj_unit_score` и `proj_standing` обновлены; «падение посреди записи» (подменить соединение, закрыть посреди `writeStage`) → курсор не сдвинут, следующая итерация доводит до конца.

- [ ] Commit `feat(worker): main loop with dirty stages and safe cursor`.

### Task 11: Пересчёт и версия ядра

**Files:** `lib/src/recompute.dart`, `test/unit/recompute_test.dart`, `test/it/recompute_test.dart`.

**Interfaces:** `Future<bool> recomputeStep(Duration budget)` — берёт одно задание (`status = queued`, по `priority desc, created_at`) через `update … set status='running' … returning` (`for update skip locked`), пересчитывает этапы `scope`, сравнивает **официальные итоги** (места/позиции, `qualified`, `seed`, победители матчей, итоговые места) старых и новых проекций → `report = {changes: [...]}`; изменения → лог `alarm`; архив (`closed/archived`) — без записи, если нет `scope.force = true` и `scope.reason`. Смена `coreVersion` относительно `worker_cursor.core_version` → задание `reason='core_version'` на открытые этапы турнира. Самопроверка — раз в `selfCheckEvery` итераций случайный открытый этап: свёртка с нуля ≠ записанным строкам → задание + `alarm`.

**Tests:** unit — отчёт перечисляет только официальные изменения; архив без `force` не пишет. it — задание `rules_reapproved` от триггера (переутверждение правил во всех подписях) пересчитывается и получает `done`; при одновременных живых событиях и длинной очереди живые проекции обновляются в той же итерации до шага очереди.

- [ ] Commit `feat(worker): recompute queue with official-change reports`.

### Task 12: Проверка параметров

**Files:** `lib/src/params.dart`, `test/it/params_test.dart`.

**Contract:** выбор `select id, params from tournament_discipline where params_validated_hash is null and params_errors is null`; `validateParams`/`parseDisciplineParams` ядра; запись `update … set params_validated_hash = @h where id = @id and params = @p::jsonb` (или `params_errors = @e`), в транзакции с `proj_begin`. Хеш = `digestOf(params)` ядра — и именно его затем сверяет `rules.approve` (`params_validated_hash = payload.rules_hash`).

**Tests (it):** валидные параметры → хеш записан и `rules.approve` с этим хешем принимается; невалидные → `params_errors`; параметры изменились между чтением и записью → ничего не записано.

- [ ] Commit `feat(worker): discipline params validation`.

### Task 13: `proj_protest`

**Files:** `lib/src/protests.dart`, `test/it/protests_test.dart`.

**Contract:** для грязного этапа — строки `proj_protest` из `protest_case` этапа: `protest_event_id` (событие подачи), `unit_id`, `status`, `deadline` (дедлайн стороны), `signatures` = последние подписи по людям (`[{person_id, outcome, event_id}]`, канонически отсортированы), `appeal_status` null.

**Tests (it):** протест подан → строка `open` с дедлайном; две подписи разных исходов → `disagreement` и обе подписи; переподпись → решение.

- [ ] Commit `feat(worker): protest mirror projection`.

### Task 14: HTTP, main, Dockerfile

**Files:** `lib/src/http.dart`, `bin/worker.dart`, `Dockerfile`, `test/unit/http_test.dart`.

**Contract:** §11 спецификации: `/health` JSON (`role, epoch, horizon_age_ms, tournaments[{id, cursor_lag_ms}], stages_with_error, quarantine_open, recompute_queued`), 503 без БД; `/metrics` — текст Prometheus. `main`: config → проверка `schema_version` (≠ ожидаемой → код 2) → lease (standby ждёт) → цикл; сигнал `SIGTERM` → штатный выход 0. Dockerfile: `dart compile exe` в образе `dart:3.10`, запуск из `scratch`/`debian-slim`.

**Tests:** unit — формат `/health` и `/metrics` на подменных данных; 503 при недоступном store.

- [ ] Commit `feat(worker): health, metrics, entrypoint and container`.

### Task 15: Сквозная сверка

**Files:** `test/it/parity_test.dart`, `test/it/freshness_test.dart`.

**Tests (it):**
- Сценарий на мире `tests.world`: квалификация с исправлениями, карантином и выпуском, равенство и `draw_lots`, закрытие ввода, валидация, сертификация, старт сетки со сверкой посева, матчи, `bracket.override`, итоговые места. После каждой фазы — воркер догоняет, затем **проекции = `foldStage` с нуля по `admittedEventsOfStage`** для каждого этапа (сравнение наборов строк).
- `stage.validated` отклоняется (`not_fresh`), пока воркер не догнал, и принимается после итерации воркера.
- Два воркера параллельно на этом сценарии: пишет только один; после убийства первого второй пересобирает и результат тот же.

- [ ] Commit `test(worker): end-to-end parity and freshness`.

### Task 16: Синхронизация документации

**Files:** Modify `docs/superpowers/specs/2026-09-25-nysana-worker-design.md` (раздел «Решения исполнения»), `README.md` (раздел «Воркер»: запуск локально, переменные, тесты).

- [ ] Полный прогон: ядро vm+chrome; pgTAP; `server/db_it`; `server/worker` unit + it. Commit `docs: worker — execution rulings, readme`.
