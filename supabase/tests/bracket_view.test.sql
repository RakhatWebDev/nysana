begin;
\ir _support/helpers.psql
select plan(9);

-- Сетка: судья программы и чтение сетки (T22 часть 4, 20261222000900).
do $$
declare v_op uuid; v_u uuid;
begin
  perform tests.world('a');
  v_op := tests.new_user('operator');
  insert into public.platform_staff (user_id, role) values (v_op, 'operator');
  perform tests.put('op', v_op::text);
  v_u := tests.wid('u_none');
  perform tests.put('pj', tests.person_of(v_u)::text);
  insert into public.match (id, stage_id, tournament_id, kind, round, position)
  values (gen_random_uuid(), tests.wid('s2'), tests.wid('t'), 'main', 1, 1);
end $$;

-- Оператор назначает судью на всю программу: без мишеней.
do $$ begin perform tests.login(tests.val('op')::uuid); end $$;
set local role authenticated;
select lives_ok(format('select tests.put(''aj'', public.operator_staff_assign(%L, %L, ''judge'', %L)::text)',
  tests.wid('t'), tests.val('pj'), tests.wid('comp')), 'a judge for the whole programme');
select is((select a.scope ? 'targets' from public.staff_assignment a where a.id = tests.val('aj')::uuid),
  false, 'no targets in the scope');
select is((select jsonb_array_length(a.scope -> 'categories') from public.staff_assignment a
           where a.id = tests.val('aj')::uuid), 1, 'scoped to the category');
select is(public.console_competition(tests.wid('comp')) -> 'bracket' ->> 'stage_id', tests.wid('s2')::text,
  'console: the bracket stage');
select is(jsonb_array_length(public.console_competition(tests.wid('comp')) -> 'bracket' -> 'matches'), 1,
  'console: its match');
select ok(public.console_competition(tests.wid('comp')) -> 'qualification' -> 'entries' -> 0 ? 'seed',
  'console: seeds of the qualification');
reset role;

-- Судья программы видит всех участников и сетку.
do $$ begin perform tests.login(tests.wid('u_none')); end $$;
set local role authenticated;
select is(jsonb_array_length(public.judge_work() -> 0 -> 'competitions' -> 0 -> 'entries'), 4,
  'programme judge: every archer');
select is(public.judge_work() -> 0 -> 'competitions' -> 0 -> 'bracket' ->> 'phase', 'waiting',
  'programme judge: bracket not started');
select is(public.judge_work() -> 0 -> 'competitions' -> 0 -> 'bracket' -> 'matches' -> 0 ->> 'status',
  'pending', 'programme judge: match pending');
reset role;

select * from finish();
