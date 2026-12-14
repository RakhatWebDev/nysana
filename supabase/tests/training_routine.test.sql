begin;
\ir _support/helpers.psql
select plan(9);

-- Ритуал перед выстрелом (20261216000100, волна 2 тренировок, часть 2):
-- training_routine — шаги и фраза-якорь, через training_push/training_pull.
create temp table w (k text primary key, v uuid) on commit drop;
grant all on w to authenticated, anon;
insert into w values
  ('a', tests.new_user('a')), ('b', tests.new_user('b')),
  ('r1', gen_random_uuid()), ('r2', gen_random_uuid()), ('r3', gen_random_uuid()),
  ('r4', gen_random_uuid());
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
create function pg_temp.routine(p_key text, p_steps jsonb) returns jsonb language sql as $$
  select jsonb_build_object('routines', jsonb_build_array(jsonb_build_object(
    'id', pg_temp.w(p_key), 'steps', p_steps, 'anchor_phrase', 'Одна стрела',
    'client_updated_at', '2026-12-16T05:00:00Z')))
$$;

select is(pg_temp.reasons(pg_temp.push('a', pg_temp.routine('r1', '[
    {"title": "Стойка", "seconds": 3},
    {"title": "Хват", "seconds": null},
    {"title": "Дыхание"}]'::jsonb))),
  '{}'::text[], 'a routine of three steps is accepted');

select is((select jsonb_array_length(steps) from public.training_routine
            where id = pg_temp.w('r1')), 3, 'its steps are kept');

select is((select count(*)::int from jsonb_array_elements(pg_temp.pull('a') -> 'rows') x
            where x ->> 'table' = 'routines'
              and x -> 'row' ->> 'anchor_phrase' = 'Одна стрела'), 1,
  'training_pull gives it back under routines');

select is(pg_temp.reasons(pg_temp.push('a', pg_temp.routine('r2',
    (select jsonb_agg(jsonb_build_object('title', 'Шаг ' || i)) from generate_series(1, 9) i)))),
  '{training_invalid}'::text[], 'nine steps are refused');

select is(pg_temp.reasons(pg_temp.push('a', pg_temp.routine('r3', '[{"title": ""}]'::jsonb))),
  '{training_invalid}'::text[], 'an empty step title is refused');

select is(pg_temp.reasons(pg_temp.push('a', pg_temp.routine('r4',
    '[{"title": "Стойка", "seconds": 0}]'::jsonb))),
  '{training_invalid}'::text[], 'zero seconds are refused');

select is(pg_temp.reasons(pg_temp.push('a', pg_temp.routine('r4', '[]'::jsonb))),
  '{training_invalid}'::text[], 'a routine without steps is refused');

select is((select count(*)::int from jsonb_array_elements(pg_temp.pull('b') -> 'rows') x
            where x ->> 'table' = 'routines'), 0,
  'another account does not see it');

select is(pg_temp.reasons(pg_temp.push('b', pg_temp.routine('r1', '[{"title": "Чужое"}]'::jsonb))),
  '{training_foreign_id}'::text[], 'another account cannot overwrite it');

select * from finish();
rollback;
