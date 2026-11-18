# Nysana Live

Nysana Live — одна платформа для традиционной стрельбы из лука: у человека один вход, один профиль (Nysana ID) и одна история; разделы «Турниры», «Лига» и «Тренировки» собраны в одном приложении. Спецификация платформы: `docs/superpowers/specs/2026-11-17-nysana-platform-design.md`. План этапа 1 (каркас приложения и Nysana ID): `docs/superpowers/plans/2026-11-17-nysana-stage1-shell-id.md`. Спецификация ядра (`nysana_core`): `docs/superpowers/specs/2026-09-23-nysanalive-core-design.md`.

## Карта репозитория

| Путь | Назначение | Статус |
|---|---|---|
| `packages/core` | `nysana_core`: правила и подсчёт (чистый Dart) | есть |
| `packages/sync` | офлайн-синхронизация клиента судьи | есть |
| `packages/ui` | тема, компоненты, тексты kk/ru/en | этап 1 |
| `packages/id` | вход, сессия, профиль, роли (Nysana ID) | этап 1 |
| `apps/nysana` | мобильное и веб-приложение: зритель, спортсмен, судья, тренировки | этап 1 |
| `apps/admin` | веб-админка организатора | этап 1 |
| `apps/tv` | экраны трансляции и табло | позже |
| `server/worker` | воркер: свёртка журнала ядром, проекции `proj_*` | есть |
| `server/db_it` | интеграционные тесты базы: конкурентность и сверка каталога | есть |
| `supabase` | схема, права, тесты | есть |
| `tools/atyrau` | импорт и приёмка ALTYN ORDA, Атырау | есть |

Правила работы:

- Новый код пишется только в этом репозитории; отдельные папки и репозитории под «ещё одну попытку» не создаются.
- Разделы внутри `apps/nysana` — отдельные модули; модуль не импортирует другой модуль напрямую, общее лежит в `packages/`.
- Состояние и навигация: `flutter_riverpod`, `go_router`.

## nysana_core — проверки

```
cd packages/core
dart pub get
dart analyze
dart test -p vm,chrome
dart run tool/export_schemas.dart build/schemas      # схемы для миграций (подпроект 2)
dart run tool/export_schemas.dart test/golden        # обновить снимок схем (осознанно!)
dart run tool/gen_golden_digests.dart                # обновить golden-дайджесты (только при намеренном изменении итогов)
```

## База данных (подпроект 2)

Схема, триггер приёма, RLS и тесты — в `supabase/`. Supabase CLI закреплён в `package.json` (версия 2.117.0) и вызывается только через `npx`.

```bash
npm ci
npx supabase start -x studio,imgproxy,storage-api,edge-runtime,logflare,vector,mailpit,postgres-meta
npx supabase db reset          # применить все миграции
npx supabase test db           # pgTAP
(cd server/db_it && dart pub get && dart test)   # конкурентность и сверка каталога
```

Каталог событий и случаи соответствия генерирует ядро:

```bash
(cd packages/core && dart run tool/export_sql.dart)
```

Сгенерированные файлы (`supabase/migrations/*_core_catalog_v*.sql`, `supabase/tests/generated/*`) руками не правятся; тест ядра `test/export/generated_files_test.dart` падает, если они устарели.

Один файл pgTAP локально, без `npx supabase test db` (например, в этом окружении сборки), можно прогнать напрямую через `psql`:

```bash
(cd supabase/tests && PGPASSWORD=postgres psql -h 127.0.0.1 -p 54322 -U postgres -f <file>.test.sql)
```

## Воркер (подпроект 3)

`server/worker` — процесс, который сворачивает журнал ядром и пишет проекции `proj_*` (спецификация: `docs/superpowers/specs/2026-09-25-nysana-worker-design.md`). Один активный экземпляр держит advisory lock; остальные ждут в `standby`.

Переменные окружения:

| Переменная | По умолчанию | Смысл |
|---|---|---|
| `NYSANA_DB_URL` | — (обязательна) | прямое подключение к Postgres, порт 5432, без пулера; `?sslmode=require` для TLS. Воркер сразу делает `set role nysana_worker` (в проде — роль `nysana_worker_login` с паролем) |
| `NYSANA_WORKER_HOLDER` | `worker` | метка экземпляра в `worker_lease.holder` — задавайте свою каждому экземпляру |
| `NYSANA_HTTP_PORT` | `8080` | `/health` (JSON, 503 без БД) и `/metrics` (Prometheus) |
| `NYSANA_POLL_MS` | `1000` | опрос блокировки и событий (плюс пробуждение по `LISTEN events`) |
| `NYSANA_RECOMPUTE_BUDGET_MS` | `200` | бюджет шага очереди пересчёта |
| `NYSANA_SELF_CHECK_EVERY` | `500` | самопроверка раз в столько итераций (0 — выключена) |

Коды выхода: 0 — остановка по `SIGTERM`/`SIGINT`, 1 — прочее, 2 — `schema_version` не совпадает, 3 — `stale_epoch` (главным стал другой экземпляр), 4 — потеряна сессия блокировки.

Запуск локально (стек Supabase поднят, миграции применены):

```bash
cd server/worker
dart pub get
NYSANA_DB_URL=postgres://postgres:postgres@127.0.0.1:54322/postgres dart run bin/worker.dart
curl localhost:8080/health
```

Контейнер (контекст сборки — корень репозитория, ядро подключено по пути):

```bash
docker build -f server/worker/Dockerfile -t nysana-worker .
docker run -e NYSANA_DB_URL=... -p 8080:8080 nysana-worker
```

Проверки:

```bash
cd server/worker
dart analyze --fatal-infos
dart format --output=none --set-exit-if-changed lib bin test
dart test test/unit        # без БД
dart test                  # unit + it (it — на локальном Supabase, 127.0.0.1:54322)
```

Интеграционные тесты делят `worker_lease` и мир `tests.world` локальной БД и идут последовательно (`dart_test.yaml`: `concurrency: 1`). Сквозная сверка — `test/it/parity_test.dart`, проверка актуальности — `test/it/freshness_test.dart`.

## Синхронизация (подпроект 4)

`packages/sync` — движок синхронизации клиента судьи: очередь отправки, получение журнала, локальная свёртка ядром и статусы экрана (спецификация: `docs/superpowers/specs/2026-09-27-nysana-sync-design.md`). Чистый Dart, без Flutter: хранилище, секреты сессий, часы и транспорт — интерфейсы, их даёт приложение.

| Модуль | Что делает |
|---|---|
| `SyncStore` (`MemoryStore`, `DriftStore`) | очередь, полученные события, курсор, снимок области, метаданные, сессии; атомарно |
| `Outbox` / `Sender` | запись события с `client_seq` в одной транзакции; пачки до 100, статус каждого события ровно один раз, задержка 0,5–30 с |
| `Receiver` | `events_since` по курсору `(eff_tx, eff_seq, own_seq)`, страницы до 1000, маркер |
| `LocalState` / `screen_status` | свёртка «полученное + своя очередь» ядром, сверка с `proj_unit_score` |
| `LeaseManager` / `Sessions` | устройство, «Начать работу», автопродление за 30 мин; общий планшет — до 4 сохранённых сессий |
| `Revocation` | смена прав, отзыв аренды и устройства, `device_revoke_grace` |
| `export` / `signing` | ручная выгрузка очереди, запечатанная на ключ федерации (X25519 + HKDF + AES-256-GCM); события подписаны ключом устройства (Ed25519), `openExport` проверяет подписи по ключам с сервера (`SupabaseDeviceKeys`) |
| `SyncEngine` | цикл «отправить → права → получить → продлить → стереть досланное»; пробуждение по записи, каналу, таймеру 15 с |
| `SupabaseTransport` | Auth, RPC, PostgREST под RLS, служебный канал `t:{tid}:staff` |

Сборка в приложении:

```dart
final vault = KeychainVault();                       // SessionVault приложения
final client = SupabaseClient(url, anonKey);
await client.auth.signInWithPassword(email: e, password: p);
final transport = SupabaseTransport(url: url, anonKey: anonKey, vault: vault)
  ..attach(client.auth.currentUser!.id, client);
final engine = SyncEngine(
  tournamentId: tid,
  store: await DriftStore.open(NativeDatabase(file)), // или соединение sqlcipher
  transport: transport,
  vault: vault,
);
await engine.signIn(userId, scope: {'targets': [1]}, deviceLabel: 'Tablet 3', platform: 'android');
await engine.start();
await engine.record(stageId: sid, type: 'score.entered', payload: {...});
```

Смена пользователя на общем планшете (один `SupabaseClient` на всех) — строго в таком порядке:

```dart
final previous = SupabaseTransport.secretOf(client);  // 1. сессия A — ДО входа B
await client.auth.signInWithPassword(email: eB, password: pB); // 2. B входит в тот же клиент
transport.attach(userB, client);                        // 3. клиент теперь B
await engine.signIn(userB, scope: {...}, deviceLabel: 'Tablet 3', platform: 'android',
    previousSecret: previous);                          // 4. очередь A досылается под его сессией
```

Секрет, снятый после входа B, был бы уже сессией B. Транспорт сам не отправит очередь A под чужой сессией: клиент, в котором сейчас другой пользователь, для A не используется (поднимается сессия A из `SessionVault`), а ответ на пачку, во время отправки которой в клиент вошёл другой, отбрасывается — пачка остаётся в очереди и уходит повторно.

Проверки:

```bash
cd packages/sync
dart analyze --fatal-infos
dart format --output=none --set-exit-if-changed .
dart test test/unit                 # без сети; хаос-тест — 400 прогонов
CHAOS_RUNS=3000 dart test test/unit/chaos_test.dart
dart test test/it                   # локальный Supabase: настоящие пользователи Auth, канал, воркер
```

Интеграционные тесты берут адрес и ключи из `NYSANA_API_URL`/`NYSANA_ANON_KEY`/`NYSANA_SERVICE_ROLE_KEY` или из `npx supabase status -o env`. Тест `server_confirmed` запускает воркер (`dart run bin/worker.dart` в `server/worker`). pgTAP ожидает свежую БД (`npx supabase db reset`): IT воркера двигают эпоху его аренды.

## Импорт и приёмка ALTYN ORDA, Атырау (подпроект 5)

`tools/atyrau` — инструмент на чистом Dart: выгрузка Firestore старого приложения → события NysanaLive через `submit_events` (роль `nysana_import`, `source: legacy_import`) → пересчёт настоящим воркером → сравнение трёх источников (ядро / Firestore / протоколы) по §7.6 ядра (спецификация: `docs/superpowers/specs/2026-09-29-nysana-import-design.md`).

| Команда | Что делает |
|---|---|
| `synth --seed N` | синтетическая выгрузка той же формы, две копии протоколов, синтетические решения и `known_corrections.yaml` |
| `precheck <выгрузка>` | проверки §7.2 и манифеста → `precheck_report.md`, решения владельца в `precheck_decisions.yaml` |
| `reconcile <копия A> <копия B>` | сверка двух переносов протоколов → `acceptance/atyrau/expected` и `unreconciled.csv` |
| `import <выгрузка> --db … --operator …` | структура, реестр, события → `import_report.md`; повтор — только `duplicate` |
| `recompute --db …` | воркер в процессе до пустой очереди и курсоров на горизонте |
| `compare <выгрузка> <expected> --db …` | сравнение по §7.6 с `known_corrections.yaml` → `compare_report.md`; код 2 при неописанном расхождении |
| `run --export … --expected … [--reset]` | всё подряд на чистом локальном Supabase, остановка на первом шаге с кодом ≠ 0 |

Реальный прогон делает владелец у себя по шагам из `tools/atyrau/README.md` («Owner's runbook»): выгрузка `backup_firestore.mjs --full` → зашифрованный архив (`7z -p -mhe=on` или `age`) → расшифровка во временную папку → две копии протоколов и `reconcile` → `run --reset` (в `tools/atyrau`) → решения по отчётам → повтор до нуля неописанных расхождений → утверждение `known_corrections.yaml` → удаление временной папки. Локальный прогон заканчивается приёмкой; загрузка в целевую базу — вне этого подпроекта (задача 11 или позже), и `import_mode` выключается на целевой базе после приёмки там → фиксация пресетов @1. Только чистый локальный стек: `recompute` сворачивает все турниры в базе. Таблица «псевдоним → человек» хранится только в архиве.

```bash
cd tools/atyrau
dart pub get
dart format --output=none --set-exit-if-changed . && dart analyze --fatal-infos
dart test -x it            # модульные
dart test -t it            # интеграционные, на локальном Supabase (после npx supabase db reset)
```

CI: `.github/workflows/atyrau.yml` — модульные тесты и весь `run` на синтетике на свежем стеке Supabase (код 0); интеграционные — в `db.yml`.
