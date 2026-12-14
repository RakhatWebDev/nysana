begin;
\ir _support/helpers.psql
select plan(6);

-- Положение подхода «Орта Азия» (20261214000100): колонка stance у
-- training_end, пишется через training_push, отдаётся training_pull.
create temp table w (k text primary key, v uuid) on commit drop;
grant all on w to authenticated, anon;
insert into w values
  ('a', tests.new_user('a')), ('s1', gen_random_uuid()), ('bo', gen_random_uuid()),
  ('e1', gen_random_uuid()), ('e2', gen_random_uuid()), ('e3', gen_random_uuid());
create function pg_temp.w(p text) returns uuid language sql as $$ select v from w where k = p $$;
create function pg_temp.push(p jsonb) returns jsonb language plpgsql as $$
declare r jsonb;
begin
  perform tests.login(pg_temp.w('a'));
  set local role authenticated;
  r := public.training_push(p);
  reset role;
  return r;
end $$;
create function pg_temp.end_row(p_key text, p_scores jsonb, p_stance text, p_at text)
returns jsonb language sql as $$
  select jsonb_strip_nulls(jsonb_build_object('id', pg_temp.w(p_key),
    'block_id', pg_temp.w('bo'), 'position', 1, 'arrows', jsonb_array_length(p_scores),
    'scores', p_scores, 'stance', p_stance, 'client_updated_at', p_at))
$$;
create function pg_temp.reasons(r jsonb) returns text[] language sql as $$
  select coalesce(array_agg(x ->> 'reason' order by x ->> 'reason'), '{}')
    from jsonb_array_elements(r -> 'rejected') x
$$;

-- 1. «Орта Азия»: подход с положением, подход без него (старый клиент) и
-- неизвестное положение.
select is(pg_temp.reasons(pg_temp.push(jsonb_build_object(
  'sessions', jsonb_build_array(jsonb_build_object('id', pg_temp.w('s1'),
    'started_at', '2026-12-14T05:00:00Z', 'client_updated_at', '2026-12-14T05:00:00Z')),
  'blocks', jsonb_build_array(jsonb_build_object('id', pg_temp.w('bo'),
    'session_id', pg_temp.w('s1'), 'position', 1, 'kind', 'ends',
    'discipline_key', 'orta_asia', 'distance_m', 40, 'scoring', 'zones',
    'arrows_per_end', 7, 'planned_ends', 9, 'client_updated_at', '2026-12-14T05:00:00Z')),
  'ends', jsonb_build_array(
    pg_temp.end_row('e1', '[5,4,3,0,1,2,5]', 'turning', '2026-12-14T05:01:00Z'),
    pg_temp.end_row('e2', '[5,5]', null, '2026-12-14T05:02:00Z'),
    pg_temp.end_row('e3', '[1]', 'lying', '2026-12-14T05:03:00Z'))))),
  array['training_invalid'], 'only an unknown stance is refused');

select is((select stance from public.training_end where id = pg_temp.w('e1')), 'turning',
  'the stance is kept');
select is((select stance from public.training_end where id = pg_temp.w('e2')), null,
  'no stance: the app derives it from the end number');

-- 2. Правка: положение меняется и снимается.
select is(pg_temp.reasons(pg_temp.push(jsonb_build_object('ends', jsonb_build_array(
    pg_temp.end_row('e1', '[5,4,3,0,1,2,5]', 'kneeling', '2026-12-14T05:04:00Z'))))),
  '{}'::text[], 'a stance can be changed');
select is((select stance from public.training_end where id = pg_temp.w('e1')), 'kneeling',
  'the new stance is kept');

-- 3. Получение отдаёт положение.
create function pg_temp.pull() returns jsonb language plpgsql as $$
declare r jsonb;
begin
  perform tests.login(pg_temp.w('a'));
  set local role authenticated;
  r := public.training_pull(0, 500);
  reset role;
  return r;
end $$;
select is((select x -> 'row' ->> 'stance'
             from jsonb_array_elements(pg_temp.pull() -> 'rows') x
            where x ->> 'table' = 'ends' and x -> 'row' ->> 'id' = pg_temp.w('e1')::text),
  'kneeling', 'training_pull returns the stance');

select * from finish();
rollback;
