begin;
\ir _support/helpers.psql
select plan(11);

-- Судейский режим в приложении (T22 часть 3, 20261222000800).
do $$ begin perform tests.world('a'); perform tests.world('b'); end $$;

-- Судья мишени 1 видит свой турнир, свою мишень и только её участников.
do $$ begin perform tests.login(tests.wid('u_j1')); end $$;
set local role authenticated;
select is(jsonb_array_length(public.judge_work()), 1, 'judge 1: one assignment');
select is(public.judge_work() -> 0 ->> 'tournament_id', tests.wid('t')::text, 'judge 1: own tournament');
select is(public.judge_work() -> 0 -> 'targets', '[1]'::jsonb, 'judge 1: target 1');
select is(public.judge_work() -> 0 -> 'competitions' -> 0 ->> 'stage_id', tests.wid('s1')::text,
  'qualification stage');
select is(jsonb_array_length(public.judge_work() -> 0 -> 'competitions' -> 0 -> 'entries'), 2,
  'two archers on target 1');
select is((select array_agg(x ->> 'target_no')
           from jsonb_array_elements(public.judge_work() -> 0 -> 'competitions' -> 0 -> 'entries') x),
  array['1', '1'], 'only target 1');
select ok(public.judge_work() -> 0 -> 'competitions' -> 0 ? 'category_name', 'category name');
select is(public.judge_work() -> 0 -> 'competitions' -> 0 ->> 'phase', 'waiting',
  'stage not started yet');
reset role;

-- Главный судья не судья мишени: пусто.
do $$ begin perform tests.login(tests.wid('u_hj')); end $$;
set local role authenticated;
select is(public.judge_work(), '[]'::jsonb, 'head judge: no target work');
reset role;

-- Пользователь без профиля: пусто; без входа — отказ.
do $$ begin perform tests.login(tests.new_user('nobody')); end $$;
set local role authenticated;
select is(public.judge_work(), '[]'::jsonb, 'no person: empty');
reset role;
set local role anon;
select throws_ok('select public.judge_work()', '42501', null, 'anon: refused');
reset role;

select * from finish();
