begin;
\ir _support/helpers.psql
select plan(7);

select ok(
  (select rolcanlogin from pg_roles where rolname = 'nysana_worker_login'),
  'nysana_worker_login exists and can log in');
select ok(
  pg_has_role('nysana_worker_login', 'nysana_worker', 'member'),
  'nysana_worker_login is a member of nysana_worker');

select is(
  (select value from public.platform_setting where key = 'schema_version'),
  '"3.2"'::jsonb,
  'schema_version is set for this subproject');

-- задача 14: воркер сам ставит задания пересчёта (id по умолчанию — uuid_v7)
select lives_ok($$
  set local role nysana_worker;
  insert into public.recompute_job (scope, reason) values ('{"stages": []}', 'self_check');
  reset role;
$$, 'nysana_worker can enqueue a recompute job');

select is(
  (select count(*)::int from pg_tables t
    where t.schemaname = 'public'
      and not has_table_privilege('nysana_worker', t.schemaname || '.' || t.tablename, 'select')),
  0,
  'nysana_worker can select from every table in public');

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
