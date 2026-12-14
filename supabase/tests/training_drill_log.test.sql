begin;
\ir _support/helpers.psql
select plan(6);

-- Отметка «Сделал» упражнения библиотеки (20261217000100, волна 2,
-- часть 3): training_drill_log через training_push/training_pull.
create temp table w (k text primary key, v uuid) on commit drop;
grant all on w to authenticated, anon;
insert into w values
  ('a', tests.new_user('a')), ('b', tests.new_user('b')), ('s1', gen_random_uuid()),
  ('d1', gen_random_uuid()), ('d2', gen_random_uuid()), ('d3', gen_random_uuid()),
  ('d4', gen_random_uuid());
create function pg_temp.w(p text) returns uuid language sql as $$ select v from w where k = p $$;
create function pg_temp.push(p_user text, p jsonb) returns jsonb language plpgsql as $$
declare r jsonb;
begin
  perform tests.login(pg_temp.w(p_user));
  set local role authenticated;
  r := public.training_push(p);
  reset role;
  return r;
end $$;
create function pg_temp.pull(p_user text) returns jsonb language plpgsql as $$
declare r jsonb;
begin
  perform tests.login(pg_temp.w(p_user));
  set local role authenticated;
  r := public.training_pull(0, 1000);
  reset role;
  return r;
end $$;
create function pg_temp.reasons(r jsonb) returns text[] language sql as $$
  select coalesce(array_agg(x ->> 'reason' order by x ->> 'reason'), '{}')
    from jsonb_array_elements(r -> 'rejected') x
$$;
create function pg_temp.log(p_key text, p_drill text, p_session uuid) returns jsonb
language sql as $$
  select jsonb_build_object('id', pg_temp.w(p_key), 'drill_id', p_drill,
    'done_on', '2026-12-17', 'session_id', p_session,
    'client_updated_at', '2026-12-17T05:00:00Z')
$$;

select is(pg_temp.reasons(pg_temp.push('a', jsonb_build_object(
  'sessions', jsonb_build_array(jsonb_build_object('id', pg_temp.w('s1'),
    'started_at', '2026-12-17T05:00:00Z', 'client_updated_at', '2026-12-17T05:00:00Z')),
  'drill_log', jsonb_build_array(
    pg_temp.log('d1', 'box_breathing', null),
    pg_temp.log('d2', 'pyramid', pg_temp.w('s1')))))),
  '{}'::text[], 'a drill done alone and one done in a training are accepted');

select is((select session_id from public.training_drill_log where id = pg_temp.w('d2')),
  pg_temp.w('s1'), 'the training is kept');

select is(pg_temp.reasons(pg_temp.push('a', jsonb_build_object('drill_log',
    jsonb_build_array(pg_temp.log('d3', 'Box Breathing!', null))))),
  '{training_invalid}'::text[], 'a bad drill id is refused');

select is(pg_temp.reasons(pg_temp.push('b', jsonb_build_object('drill_log',
    jsonb_build_array(pg_temp.log('d4', 'pyramid', pg_temp.w('s1')))))),
  '{training_parent_missing}'::text[], 'another account''s training cannot be named');

select is((select count(*)::int from jsonb_array_elements(pg_temp.pull('a') -> 'rows') x
            where x ->> 'table' = 'drill_log'), 2,
  'training_pull gives them back under drill_log');

select is((select count(*)::int from jsonb_array_elements(pg_temp.pull('b') -> 'rows') x
            where x ->> 'table' = 'drill_log'), 0, 'another account does not see them');

select * from finish();
rollback;
