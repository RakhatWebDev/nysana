### Task 1: Каркас Supabase, закреплённый CLI, CI, утилиты

**Files:**
- Create: `package.json`, `package-lock.json` (генерирует npm)
- Create: `supabase/config.toml` (генерирует `supabase init`, затем правка)
- Create: `supabase/migrations/20260924000100_util.sql`
- Create: `supabase/tests/_support/helpers.psql`, `supabase/tests/util.test.sql`
- Create: `server/db_it/pubspec.yaml`, `server/db_it/analysis_options.yaml`, `server/db_it/test/migration_labels_test.dart`
- Create: `.github/workflows/core.yml`, `.github/workflows/db.yml`
- Modify: `.gitignore`

**Interfaces:**
- Produces: `nysana_private.uuid_v7() returns uuid`; `nysana_private.deny_mutation()` (триггерная функция: любая операция → исключение `P0001`); таблица `public.platform_setting(key text pk, value jsonb)` с ключами `ingest_rate_per_device` = `600`, `ingest_rate_per_user` = `1200`; схема `tests` с `tests.login(p_user uuid, p_session uuid default null)` и `tests.logout()`.

- [ ] **Step 1: Закрепить CLI и создать проект Supabase**

`package.json`:

```json
{
  "name": "nysana",
  "private": true,
  "devDependencies": {
    "supabase": "2.117.0"
  }
}
```

Run: `npm install` (создаст `package-lock.json` и `node_modules/`), затем `npx supabase --version`
Expected: `2.117.0`

Run: `npx supabase init`
Expected: создан `supabase/config.toml`. В нём заменить строку `project_id = "..."` на `project_id = "nysana"` и убедиться, что в секции `[db]` стоит `major_version = 17`.

Добавить в `.gitignore` строки:

```
node_modules/
supabase/.branches/
supabase/.temp/
```

- [ ] **Step 2: Тест меток миграций (Dart, без БД)**

`server/db_it/pubspec.yaml`:

```yaml
name: nysana_db_it
description: Integration tests against the local Supabase database.
publish_to: none

environment:
  sdk: ^3.10.0

dependencies:
  nysana_core:
    path: ../../packages/core
  postgres: ^3.5.17

dev_dependencies:
  lints: ^5.0.0
  test: ^1.25.0
```

`server/db_it/analysis_options.yaml`:

```yaml
include: package:lints/recommended.yaml
```

`server/db_it/test/migration_labels_test.dart`:

```dart
import 'dart:io';

import 'package:test/test.dart';

/// §9 дополнения: первая строка каждой миграции — метка класса.
void main() {
  test('every migration starts with a nysana:migration label', () {
    final files =
        Directory('../../supabase/migrations')
            .listSync()
            .whereType<File>()
            .where((f) => f.path.endsWith('.sql'))
            .toList();
    expect(files, isNotEmpty);
    final label = RegExp(
      r'^-- nysana:migration (expand|contract)( \+ strong_lock)?$',
    );
    for (final f in files) {
      final first = f.readAsLinesSync().first.trimRight();
      expect(label.hasMatch(first), isTrue, reason: f.path);
    }
  });
}
```

Run: `cd server/db_it && dart pub get && dart test`
Expected: FAIL — `Directory listing failed` (каталога `supabase/migrations` ещё нет) или `expect(files, isNotEmpty)`.

- [ ] **Step 3: pgTAP-тест утилит**

`supabase/tests/_support/helpers.psql`:

```sql
-- Помощники pgTAP. Подключаются из каждого теста через \ir и живут
-- только в транзакции теста (схема tests откатывается вместе с ним).
create extension if not exists pgtap with schema extensions;

-- Dart-тесты server/db_it фиксируют эту же схему в БД; в транзакции pgTAP
-- она пересоздаётся (и откатывается вместе с тестом).
drop schema if exists tests cascade;
create schema tests;
grant usage on schema tests to anon, authenticated;

-- Вход: подставляет JWT-claims, которые читает auth.uid().
create function tests.login(p_user uuid, p_session uuid default null)
returns void language sql as $$
  select set_config(
    'request.jwt.claims',
    jsonb_build_object(
      'sub', p_user,
      'role', 'authenticated',
      'session_id', coalesce(p_session, p_user)
    )::text,
    true);
$$;

create function tests.logout() returns void language sql as $$
  select set_config('request.jwt.claims', '', true);
$$;
```

`supabase/tests/util.test.sql`:

```sql
begin;
\ir _support/helpers.psql
select plan(5);

select is(substr(nysana_private.uuid_v7()::text, 15, 1), '7',
  'uuid_v7 carries version 7');
select ok(substr(nysana_private.uuid_v7()::text, 20, 1) in ('8', '9', 'a', 'b'),
  'uuid_v7 carries the RFC 9562 variant');

create temp table t_uuid (n int, v uuid);
insert into t_uuid values (1, nysana_private.uuid_v7());
do $$ begin perform pg_sleep(0.005); end $$;
insert into t_uuid values (2, nysana_private.uuid_v7());
select ok((select v from t_uuid where n = 1) < (select v from t_uuid where n = 2),
  'uuid_v7 is ordered by time');

select is(
  (select jsonb_object_agg(key, value) from public.platform_setting
    where key like 'ingest_rate_%'),
  '{"ingest_rate_per_device": 600, "ingest_rate_per_user": 1200}'::jsonb,
  'default ingest rate limits');

select ok(not exists (
  select 1 from information_schema.routine_privileges
  where routine_schema = 'nysana_private' and grantee = 'PUBLIC'),
  'nysana_private functions are not executable by PUBLIC');

select * from finish();
rollback;
```

Run: `npx supabase start -x studio,imgproxy,storage-api,edge-runtime,logflare,vector,mailpit,postgres-meta` (первый раз долго), затем `npx supabase db reset && npx supabase test db`
Expected: FAIL — `schema "nysana_private" does not exist`.

- [ ] **Step 4: Миграция утилит**

`supabase/migrations/20260924000100_util.sql`:

```sql
-- nysana:migration expand
-- Утилиты: расширения, закрытая схема, UUID v7, настройки платформы.

create extension if not exists pg_jsonschema with schema extensions;
create extension if not exists pgcrypto with schema extensions;

create schema if not exists nysana_private;
revoke all on schema nysana_private from public;
grant usage on schema nysana_private to anon, authenticated;
alter default privileges in schema nysana_private
  revoke execute on functions from public;

-- UUID v7 (RFC 9562): 48 бит миллисекунд Unix, версия 7, вариант 10.
-- В Postgres 17 встроенной uuidv7() нет.
create function nysana_private.uuid_v7() returns uuid
language plpgsql volatile set search_path = '' as $$
declare
  v_ms bigint := floor(extract(epoch from clock_timestamp()) * 1000)::bigint;
  v_b bytea := extensions.gen_random_bytes(16);
begin
  v_b := set_byte(v_b, 0, ((v_ms >> 40) & 255)::int);
  v_b := set_byte(v_b, 1, ((v_ms >> 32) & 255)::int);
  v_b := set_byte(v_b, 2, ((v_ms >> 24) & 255)::int);
  v_b := set_byte(v_b, 3, ((v_ms >> 16) & 255)::int);
  v_b := set_byte(v_b, 4, ((v_ms >> 8) & 255)::int);
  v_b := set_byte(v_b, 5, (v_ms & 255)::int);
  v_b := set_byte(v_b, 6, (get_byte(v_b, 6) & 15) | 112);
  v_b := set_byte(v_b, 8, (get_byte(v_b, 8) & 63) | 128);
  return encode(v_b, 'hex')::uuid;
end $$;
revoke execute on function nysana_private.uuid_v7() from public;
grant execute on function nysana_private.uuid_v7() to authenticated;

-- Журналы и счётчики только дописываются.
create function nysana_private.deny_mutation() returns trigger
language plpgsql set search_path = '' as $$
begin
  raise exception '% is append-only (%)', tg_table_name, tg_op
    using errcode = 'P0001';
end $$;
revoke execute on function nysana_private.deny_mutation() from public;

create table public.platform_setting (
  key text primary key,
  value jsonb not null
);
alter table public.platform_setting enable row level security;

insert into public.platform_setting (key, value) values
  ('ingest_rate_per_device', '600'),
  ('ingest_rate_per_user', '1200');
```

Run: `npx supabase db reset && npx supabase test db`
Expected: `Result: PASS` (5 тестов).

Run: `cd server/db_it && dart test`
Expected: PASS.

- [ ] **Step 5: CI**

`.github/workflows/core.yml`:

```yaml
name: core
on: push

jobs:
  core:
    runs-on: ubuntu-latest
    defaults:
      run:
        working-directory: packages/core
    steps:
      - uses: actions/checkout@v4
      - uses: dart-lang/setup-dart@v1
        with:
          sdk: 3.10.7
      - run: dart pub get
      - run: dart format --output=none --set-exit-if-changed .
      - run: dart analyze --fatal-infos
      - run: dart test -p vm,chrome
```

`.github/workflows/db.yml`:

```yaml
name: db
on:
  push:
    branches: [main]
  pull_request:

jobs:
  db:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - uses: actions/setup-node@v4
        with:
          node-version: 22
          cache: npm
      - run: npm ci
      - uses: dart-lang/setup-dart@v1
        with:
          sdk: 3.10.7
      - name: Restore Docker image cache
        id: images
        uses: actions/cache@v4
        with:
          path: ~/docker-images
          key: supabase-images-${{ runner.os }}-${{ hashFiles('package-lock.json', 'supabase/config.toml') }}
      - name: Load cached images
        if: steps.images.outputs.cache-hit == 'true'
        run: for f in ~/docker-images/*.tar; do docker load -i "$f"; done
      - name: Start Supabase
        run: npx supabase start -x studio,imgproxy,storage-api,edge-runtime,logflare,vector,mailpit,postgres-meta
      - name: pgTAP
        run: npx supabase test db
      - name: db_it
        working-directory: server/db_it
        run: dart pub get && dart test
      - name: Save Docker images for the cache
        if: steps.images.outputs.cache-hit != 'true'
        run: |
          mkdir -p ~/docker-images
          docker images --format '{{.Repository}}:{{.Tag}}' | grep supabase | while read -r img; do
            docker save "$img" -o ~/docker-images/"$(echo "$img" | tr '/:' '__')".tar
          done
```

(Образ `pg_prove` скачивается при первом `supabase test db`, поэтому сохранение идёт после тестов; кеш пишет post-шаг `actions/cache`.)

- [ ] **Step 6: Commit**

```bash
git add package.json package-lock.json .gitignore supabase .github server/db_it
git commit -m "chore(db): pin supabase CLI, scaffold migrations, pgTAP helpers and CI

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

