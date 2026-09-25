### Task 2: Миграция воркера

**Files:** Create `supabase/migrations/20260925000100_worker.sql`, `supabase/tests/worker_role.test.sql`.

**Contract:**
- `create role nysana_worker_login login noinherit;` (если нет) и `grant nysana_worker to nysana_worker_login;` — без пароля.
- `insert into public.platform_setting (key, value) values ('schema_version', '"3.1"') on conflict (key) do update set value = excluded.value;` (сверить реальные колонки `platform_setting`).
- Для каждой таблицы `public`, у которой нет `select` для `nysana_worker`, — `grant select` и политика `worker_read … using (true)` (сверить с задачей 22 подпроекта 2; для новых таблиц: `organization`-уровень уже есть — не дублировать).
- Воркеру нужно читать `pg_snapshot_xmin`/`pg_current_snapshot` (доступно всем) и вызывать `nysana_private.admitted(public.event_log)` — `grant execute` роли `nysana_worker`, если нет.

**Tests (pgTAP):** роль `nysana_worker_login` существует с `rolcanlogin`, член `nysana_worker`; `schema_version = "3.1"`; каждая таблица `public` читается ролью `nysana_worker` (`has_table_privilege` по списку из `pg_tables`); `nysana_worker` может выполнить `nysana_private.admitted`; `nysana_worker` не может вставить в `event_log` (42501).

- [ ] Тест (RED), миграция (GREEN), весь pgTAP. Commit `feat(db): worker login role, schema_version, worker read grants`.

