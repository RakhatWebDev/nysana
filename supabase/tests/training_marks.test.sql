begin;
\ir _support/helpers.psql
select plan(8);

-- Отметки стрел (T20, 20261222000400): колонка marks у training_end,
-- пишется через training_push, отдаётся training_pull.
create temp table w (k text primary key, v uuid) on commit drop;
grant all on w to authenticated, anon;
insert into w values
  ('a', tests.new_user('a')), ('s1', gen_random_uuid()), ('bo', gen_random_uuid()),
  ('e1', gen_random_uuid()), ('e2', gen_random_uuid()), ('e3', gen_random_uuid()),
  ('e4', gen_random_uuid()), ('e5', gen_random_uuid());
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
create function pg_temp.end_row(p_key text, p_hits int, p_marks jsonb, p_at text)
returns jsonb language sql as $$
  select jsonb_strip_nulls(jsonb_build_object('id', pg_temp.w(p_key),
    'block_id', pg_temp.w('bo'), 'position', 1, 'arrows', 5,
    'hits', p_hits, 'client_updated_at', p_at)) || case when p_marks is null then '{}'::jsonb
    else jsonb_build_object('marks', p_marks) end
$$;
create function pg_temp.reasons(r jsonb) returns text[] language sql as $$
  select coalesce(array_agg(x ->> 'reason' order by x ->> 'reason'), '{}')
    from jsonb_array_elements(r -> 'rejected') x
$$;

-- 1. Жамбы 5 стрел: отметки с «мимо» без места, без отметок (старый
-- клиент), слишком много отметок, точка далеко за краем, дробь.
select is(pg_temp.reasons(pg_temp.push(jsonb_build_object(
  'sessions', jsonb_build_array(jsonb_build_object('id', pg_temp.w('s1'),
    'started_at', '2026-12-14T05:00:00Z', 'client_updated_at', '2026-12-14T05:00:00Z')),
  'blocks', jsonb_build_array(jsonb_build_object('id', pg_temp.w('bo'),
    'session_id', pg_temp.w('s1'), 'position', 1, 'kind', 'ends',
    'discipline_key', 'jamby', 'distance_m', 30, 'scoring', 'hits',
    'arrows_per_end', 5, 'planned_ends', 5, 'client_updated_at', '2026-12-14T05:00:00Z')),
  'ends', jsonb_build_array(
    pg_temp.end_row('e1', 3, '[[0,0],[120,-340],null,[-1400,900]]', '2026-12-14T05:01:00Z'),
    pg_temp.end_row('e2', 5, null, '2026-12-14T05:02:00Z'),
    pg_temp.end_row('e3', 1, '[[0,0],[0,0],[0,0],[0,0],[0,0],[0,0]]', '2026-12-14T05:03:00Z'),
    pg_temp.end_row('e4', 1, '[[1600,0]]', '2026-12-14T05:03:00Z'),
    pg_temp.end_row('e5', 1, '[[1.5,0]]', '2026-12-14T05:03:00Z'))))),
  array['training_invalid', 'training_invalid', 'training_invalid'],
  'too many marks, a mark far off and a fraction are refused');

select is((select marks from public.training_end where id = pg_temp.w('e1')),
  '[[0,0],[120,-340],null,[-1400,900]]'::jsonb, 'the marks are kept');
select is((select marks from public.training_end where id = pg_temp.w('e2')), null,
  'no marks: an end without them');

-- 2. Правка: отметки меняются и снимаются; не массив — отказ.
select is(pg_temp.reasons(pg_temp.push(jsonb_build_object('ends', jsonb_build_array(
    pg_temp.end_row('e1', 3, '[[10,10]]', '2026-12-14T05:04:00Z'),
    pg_temp.end_row('e2', 5, '{"x":1}', '2026-12-14T05:04:00Z'))))),
  array['training_invalid'], 'marks can be changed; an object is refused');
select is((select marks from public.training_end where id = pg_temp.w('e1')), '[[10,10]]'::jsonb,
  'the new marks are kept');
select is(pg_temp.reasons(pg_temp.push(jsonb_build_object('ends', jsonb_build_array(
    pg_temp.end_row('e1', 3, null, '2026-12-14T05:05:00Z'),
    pg_temp.end_row('e2', 5, '[[7,7]]', '2026-12-14T05:05:00Z'))))),
  '{}'::text[], 'marks can be removed and added later');
select is((select marks from public.training_end where id = pg_temp.w('e1')), null,
  'removed');

-- 3. Получение отдаёт отметки.
create function pg_temp.pull() returns jsonb language plpgsql as $$
declare r jsonb;
begin
  perform tests.login(pg_temp.w('a'));
  set local role authenticated;
  r := public.training_pull(0, 500);
  reset role;
  return r;
end $$;
select is((select x -> 'row' -> 'marks'
             from jsonb_array_elements(pg_temp.pull() -> 'rows') x
            where x ->> 'table' = 'ends' and x -> 'row' ->> 'id' = pg_temp.w('e2')::text),
  '[[7,7]]'::jsonb, 'training_pull returns the marks');

select * from finish();
rollback;
