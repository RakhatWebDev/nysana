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
