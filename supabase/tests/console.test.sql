begin;
\ir _support/helpers.psql
select plan(14);

-- Пульт главного судьи (T22 часть 2, 20261222000700).
do $$
declare v_op uuid;
begin
  perform tests.world('a');
  perform tests.world('b');
  v_op := tests.new_user('operator');
  insert into public.platform_staff (user_id, role) values (v_op, 'operator');
  perform tests.put('op', v_op::text);
  perform tests.put('none_person', tests.person_of(tests.wid('u_none'))::text);
end $$;

-- Главный судья видит свой турнир, не чужой.
do $$ begin perform tests.login(tests.wid('u_hj')); end $$;
set local role authenticated;
select is(jsonb_array_length(public.console_tournaments()), 1, 'head judge: one tournament');
select is(public.console_tournaments() -> 0 ->> 'id', tests.wid('t')::text, 'head judge: own tournament');
select is(public.console_tournaments() -> 0 -> 'roles', '["head_judge"]'::jsonb, 'head judge: roles');
select is(jsonb_array_length(public.console_tournaments() -> 0 -> 'competitions'), 1, 'one programme');
select ok(public.console_competition(tests.wid('comp')) -> 'permissions' ? 'stage.start',
  'head judge may start');
select ok(not (public.console_competition(tests.wid('comp')) -> 'permissions' ? 'result.publish'),
  'head judge may not publish');
select throws_ok(format('select public.console_competition(%L)', tests.wid('comp', 'b')),
  '42501', 'not_authorized', 'head judge: not another tournament');
reset role;

-- Судья мишени: пульт не его.
do $$ begin perform tests.login(tests.wid('u_j1')); end $$;
set local role authenticated;
select is(public.console_tournaments(), '[]'::jsonb, 'judge: no console tournaments');
reset role;

-- Человек без ролей.
do $$ begin perform tests.login(tests.wid('u_none')); end $$;
set local role authenticated;
select throws_ok(format('select public.console_competition(%L)', tests.wid('comp')),
  '42501', 'not_authorized', 'no role: no console');
reset role;

-- Оператор видит всё, без прав на события.
do $$ begin perform tests.login(tests.val('op')::uuid); end $$;
set local role authenticated;
select ok(jsonb_array_length(public.console_tournaments()) >= 2, 'operator: every tournament');
select is(public.console_competition(tests.wid('comp')) -> 'permissions', '[]'::jsonb,
  'operator: no permissions');
select is(jsonb_array_length(public.console_competition(tests.wid('comp')) -> 'qualification' -> 'entries'),
  4, 'four entries in the qualification');
select is((public.console_competition(tests.wid('comp')) -> 'stages' -> 0 ->> 'kind'),
  'qualification', 'first stage is the qualification');
-- Технический делегат назначается в конструкторе.
select isnt(public.operator_staff_assign(tests.wid('t'), tests.val('none_person')::uuid,
  'technical_delegate'), null, 'technical delegate can be assigned');
reset role;

select * from finish();
rollback;
