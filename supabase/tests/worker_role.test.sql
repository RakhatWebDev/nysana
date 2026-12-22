begin;
\ir _support/helpers.psql
select plan(9);

select ok(
  (select rolcanlogin from pg_roles where rolname = 'nysana_worker_login'),
  'nysana_worker_login exists and can log in');
select ok(
  pg_has_role('nysana_worker_login', 'nysana_worker', 'member'),
  'nysana_worker_login is a member of nysana_worker');

select is(
  (select value from public.platform_setting where key = 'schema_version'),
  '"4.47"'::jsonb,
  'schema_version is set for this subproject');

-- helpers.psql выдаёт служебным ролям USAGE на extensions (для pgTAP);
-- в проде его нет — снимаем до проверок uuid_v7 (откатывается с тестом).
revoke usage on schema extensions from nysana_import, nysana_worker;

-- финальное ревью подпроекта 5: uuid_v7 — security definer, иначе без USAGE
-- на extensions (gen_random_bytes) любой вызов от служебной роли падает 42501.
select lives_ok($$
  set local role nysana_worker;
  select nysana_private.uuid_v7();
  reset role;
$$, 'nysana_worker can call uuid_v7 without usage on schema extensions');
select lives_ok($$
  set local role nysana_import;
  select nysana_private.uuid_v7();
  reset role;
$$, 'nysana_import can call uuid_v7 without usage on schema extensions');

-- задача 14: воркер сам ставит задания пересчёта (id по умолчанию — uuid_v7)
select lives_ok($$
  set local role nysana_worker;
  insert into public.recompute_job (scope, reason) values ('{"stages": []}', 'self_check');
  reset role;
$$, 'nysana_worker can enqueue a recompute job');
-- дальше pgTAP вызывается от имени nysana_worker — ему нужен USAGE снова
grant usage on schema extensions to nysana_import, nysana_worker;

-- Кроме личного дневника тренировок (20261211001000_training.sql): его
-- видит только владелец, воркеру он не нужен.
select is(
  (select count(*)::int from pg_tables t
    where t.schemaname = 'public'
      and t.tablename not like 'training\_%'
      and t.tablename not like 'club%'
      and t.tablename not like 'coach\_%'
      and not has_table_privilege('nysana_worker', t.schemaname || '.' || t.tablename, 'select')),
  0,
  'nysana_worker can select from every table in public except trainings, clubs and coaching');

set local role nysana_worker;
select lives_ok(
  $$ select nysana_private.admitted(l) from public.event_log l limit 1 $$,
  'nysana_worker can call nysana_private.admitted');
select throws_ok(
  $f$insert into public.event_log (event_id, tournament_id, org_id, author_user_id,
      author_person_id, source, type, payload, payload_hash, effective_at, ingest_status)
      values (gen_random_uuid(), gen_random_uuid(), gen_random_uuid(), gen_random_uuid(),
      gen_random_uuid(), 'device', 'timer.stopped', '{}', '\x00', now(), 'accepted')$f$,
  '42501', null, 'nysana_worker never writes the event log');
reset role;

select * from finish();
rollback;
