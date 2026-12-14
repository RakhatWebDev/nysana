begin;
\ir _support/helpers.psql
select plan(6);

-- Самочувствие 1–5 до и после тренировки (20261218000100, волна 2,
-- часть 4): training_session.mood_before / mood_after через push/pull.
create temp table w (k text primary key, v uuid) on commit drop;
grant all on w to authenticated, anon;
insert into w values
  ('a', tests.new_user('a')), ('s1', gen_random_uuid()), ('s2', gen_random_uuid()),
  ('s3', gen_random_uuid()), ('s4', gen_random_uuid());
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
create function pg_temp.session(p_key text, p_before int, p_after int) returns jsonb
language sql as $$
  select jsonb_build_object('id', pg_temp.w(p_key),
    'started_at', '2026-12-18T05:00:00Z', 'mood_before', p_before,
    'mood_after', p_after, 'client_updated_at', '2026-12-18T05:00:00Z')
$$;

select is(pg_temp.reasons(pg_temp.push('a', jsonb_build_object('sessions',
    jsonb_build_array(pg_temp.session('s1', 1, 5), pg_temp.session('s2', null, null))))),
  '{}'::text[], '1 and 5 are accepted, and so is no answer');

select is((select array[mood_before, mood_after]::int[] from public.training_session
            where id = pg_temp.w('s1')), array[1, 5], 'both are kept');

select is(pg_temp.reasons(pg_temp.push('a', jsonb_build_object('sessions',
    jsonb_build_array(pg_temp.session('s3', 0, null))))),
  '{training_invalid}'::text[], '0 before is refused');

select is(pg_temp.reasons(pg_temp.push('a', jsonb_build_object('sessions',
    jsonb_build_array(pg_temp.session('s4', null, 6))))),
  '{training_invalid}'::text[], '6 after is refused');

select is((select x -> 'row' ->> 'mood_after' from jsonb_array_elements(pg_temp.pull('a') -> 'rows') x
            where x ->> 'table' = 'sessions' and x -> 'row' ->> 'id' = pg_temp.w('s1')::text),
  '5', 'training_pull gives the scale back');

select is((select value from public.platform_setting where key = 'schema_version'),
  '"4.13"'::jsonb, 'schema 4.13');

select * from finish();
rollback;
