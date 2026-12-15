begin;
\ir _support/helpers.psql
select plan(30);

-- Конструктор турнира (T22 часть 1, 20261222000600).
do $$
declare v_op uuid; v_list uuid := gen_random_uuid(); v_p uuid; i int;
begin
  v_op := tests.new_user('operator');
  insert into public.platform_staff (user_id, role) values (v_op, 'operator');
  perform tests.put('op', v_op::text);
  perform tests.put('stranger', tests.new_user('stranger')::text);
  perform tests.put('org', tests.new_org()::text);
  insert into nysana_private.participant_list (id, title, created_by) values (v_list, 'L', v_op);
  perform tests.put('list', v_list::text);
  -- 3 мужчины, 1 женщина, 1 без пола
  for i in 1..5 loop
    insert into public.person (family_name, given_name, sex, country)
    values ('P-' || i, 'x', case when i <= 3 then 'm' when i = 4 then 'f' end, 'KZ')
    returning id into v_p;
    insert into nysana_private.participant_list_row (list_id, row_no, person_id, outcome)
    values (v_list, i, v_p, 'linked');
    perform tests.put('p' || i, v_p::text);
  end loop;
  insert into public.person (family_name, given_name, sex, country)
  values ('P-6', 'x', 'm', 'KG') returning id into v_p;
  perform tests.put('p6', v_p::text);
  perform tests.put('params', '{"stages": [
    {"format": "qualification.ends@1", "params": {}},
    {"format": "bracket.single_elimination@1", "params": {}}]}');
end $$;

-- Чужой не может ничего.
do $$ begin perform tests.login(tests.val('stranger')::uuid); end $$;
set local role authenticated;
select throws_ok(format('select public.operator_tournament_create(%L, ''t-x'', ''{}'', current_date, current_date, '''', '''')',
  tests.val('org')), '42501', 'not_authorized', 'not an operator: no tournament');
select throws_ok('select * from public.operator_organizations()', '42501', 'not_authorized',
  'not an operator: no organizations');
select throws_ok(format('select public.operator_tournament_setup(%L)', gen_random_uuid()),
  '42501', 'not_authorized', 'not an operator: no setup');
reset role;

do $$ begin perform tests.login(tests.val('op')::uuid); end $$;
set local role authenticated;
select ok((select count(*) from public.operator_organizations()) >= 1, 'organizations listed');
select lives_ok(format($q$select tests.put('t', public.operator_tournament_create(%L, 'cup-2027',
  '{"ru": "Кубок"}', '2027-03-01', '2027-03-02', 'Astana', 'Asia/Almaty')::text)$q$, tests.val('org')),
  'the operator creates a tournament');
select throws_ok(format($q$select public.operator_tournament_create(%L, 'cup-2027', '{}',
  '2027-03-01', '2027-03-02', '', '')$q$, tests.val('org')), '22023', 'slug_taken', 'slug is unique');
select throws_ok(format($q$select public.operator_tournament_create(%L, 'cup-x', '{}',
  '2027-03-02', '2027-03-01', '', '')$q$, tests.val('org')), '22023', 'bad_dates', 'end before start');
select is((public.operator_tournament_setup(tests.val('t')::uuid) -> 'tournament' ->> 'status'),
  'draft', 'a new tournament is a draft');
select is((public.operator_tournament_setup(tests.val('t')::uuid) -> 'tournament' ->> 'visibility'),
  'private', 'and private');

select lives_ok(format($q$select tests.put('comp', public.operator_program_add(%L, 'puta',
  '{"ru": "Пута"}', %L, 'men')::text)$q$, tests.val('t'), tests.val('params')),
  'a programme from a preset');
reset role;
select is((select array_agg(kind::text || seq order by seq) from public.stage
           where competition_id = tests.val('comp')::uuid),
  array['qualification1', 'elimination2'], 'stages laid out from params.stages');
do $$ begin perform tests.login(tests.val('op')::uuid); end $$;
set local role authenticated;
select throws_ok(format($q$select public.operator_program_add(%L, 'puta', '{}', %L, 'men')$q$,
  tests.val('t'), tests.val('params')), '22023', 'program_exists', 'the same programme twice');
select lives_ok(format($q$select tests.put('compw', public.operator_program_add(%L, 'puta',
  '{}', %L, 'women')::text)$q$, tests.val('t'), tests.val('params')), 'the women''s programme');

select is(public.operator_entries_from_list(tests.val('comp')::uuid, tests.val('list')::uuid),
  '{"added": 3, "existing": 0, "wrong_sex": 1, "no_sex": 1}'::jsonb, 'men from the list');
select is(public.operator_entries_from_list(tests.val('comp')::uuid, tests.val('list')::uuid),
  '{"added": 0, "existing": 3, "wrong_sex": 1, "no_sex": 1}'::jsonb, 'a second import adds nobody');
select lives_ok(format('select tests.put(''e6'', public.operator_entry_add(%L, %L)::text)',
  tests.val('comp'), tests.val('p6')), 'one more by Nysana ID');
select throws_ok(format('select public.operator_entry_add(%L, %L)', tests.val('comp'), tests.val('p6')),
  '22023', 'entry_exists', 'not twice');
select lives_ok(format('select public.operator_entry_add(%L, %L)', tests.val('compw'), tests.val('p4')),
  'a woman in the women''s programme');
select throws_ok(format('select public.operator_program_remove(%L)', tests.val('compw')),
  '22023', 'has_entries', 'a programme with entries stays');

select is(public.operator_targets_auto(tests.val('comp')::uuid), 1, '4 archers on one target');
select is(public.operator_targets_auto(tests.val('comp')::uuid, 2), 2, '2 per target: two targets');
select is((select string_agg((e ->> 'target_no') || (e ->> 'position'), ' ')
           from jsonb_array_elements(public.operator_tournament_setup(tests.val('t')::uuid) -> 'programs') pr,
                jsonb_array_elements(pr -> 'entries') e
           where pr ->> 'competition_id' = tests.val('comp')),
  '1A 1B 2A 2B', 'places in order');
select lives_ok(format('select public.operator_target_set(%L, 1, ''A'')', tests.val('e6')),
  'move the last one onto a taken place');
select is((select string_agg((e ->> 'target_no') || (e ->> 'position'), ' ' order by e ->> 'entry_id')
           from jsonb_array_elements(public.operator_tournament_setup(tests.val('t')::uuid) -> 'programs') pr,
                jsonb_array_elements(pr -> 'entries') e
           where pr ->> 'competition_id' = tests.val('comp')
             and e ->> 'entry_id' = tests.val('e6')), '1A', 'the mover is on 1A');
select is((select count(*)::int from jsonb_array_elements(public.operator_tournament_setup(tests.val('t')::uuid) -> 'programs') pr,
                jsonb_array_elements(pr -> 'entries') e
           where pr ->> 'competition_id' = tests.val('comp') and e ->> 'target_no' = '2'
             and e ->> 'position' = 'B'), 1, 'the one who sat there took the mover''s place');

select throws_ok(format('select public.operator_staff_assign(%L, %L, ''judge'', %L, array[3])',
  tests.val('t'), tests.val('p6'), tests.val('comp')), '22023', 'bad_targets', 'no target 3');
select throws_ok(format('select public.operator_staff_assign(%L, %L, ''judge'')',
  tests.val('t'), tests.val('p6')), '22023', 'judge_scope_required', 'a judge needs targets');
select lives_ok(format('select tests.put(''a1'', public.operator_staff_assign(%L, %L, ''judge'', %L, array[2, 1])::text)',
  tests.val('t'), tests.val('p6'), tests.val('comp')), 'a judge on targets 1 and 2');
select is((public.operator_tournament_setup(tests.val('t')::uuid) -> 'staff' -> 0 -> 'targets'),
  '[1, 2]'::jsonb, 'the judge''s targets in order');
reset role;

-- Стартовавшая квалификация закрывает структуру.
update public.stage set started_at = now()
where competition_id = tests.val('comp')::uuid and kind = 'qualification';
do $$ begin perform tests.login(tests.val('op')::uuid); end $$;
set local role authenticated;
select throws_ok(format('select public.operator_targets_auto(%L)', tests.val('comp')),
  '22023', 'already_started', 'after the start: no new places');
reset role;

select * from finish();
rollback;
