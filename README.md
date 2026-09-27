# nysana

Monorepo платформы NysanaLive. Спецификация: `docs/superpowers/specs/2026-09-23-nysanalive-core-design.md`.

- `packages/core` — `nysana_core`: правила и подсчёт (чистый Dart).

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
