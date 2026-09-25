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
