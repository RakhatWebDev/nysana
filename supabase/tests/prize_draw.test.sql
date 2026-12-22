begin;
\ir _support/helpers.psql
select plan(16);

-- Розыгрыш призов (20270109000100, T54). Мир: 4 лучника; профиль забран
-- у p1, p2, p3 (учётки привязаны), p4 — без учётки; у p3 заявка снята.
do $$
declare v_op uuid; v_u uuid;
begin
  perform tests.world('a');
  v_op := tests.new_user('operator');
  insert into public.platform_staff (user_id, role) values (v_op, 'operator');
  perform tests.put('op', v_op::text);
  for i in 1..3 loop
    v_u := gen_random_uuid();
    insert into auth.users (id, email, aud, role)
    values (v_u, 'owner' || i || '-' || v_u || '@test.local', 'authenticated', 'authenticated');
    insert into public.app_user (id, person_id) values (v_u, tests.wid('p' || i));
    perform tests.put('u' || i, v_u::text);
  end loop;
  update public.entry set status = 'withdrawn' where id = tests.wid('e3');
end $$;

-- Не оператор — отказ.
do $$ begin perform tests.login(tests.wid('u_hj')); end $$;
set local role authenticated;
select throws_ok(format('select public.operator_prize_pool(%L)', tests.wid('t')),
  '42501', 'not_authorized', 'only the operator sees the pool');
select throws_ok(format('select public.operator_prize_draw(%L, %L)', tests.wid('t'), 'Кепка'),
  '42501', 'not_authorized', 'only the operator draws');
reset role;

do $$ begin perform tests.login(tests.val('op')::uuid); end $$;
set local role authenticated;
select is(public.operator_prize_pool(tests.wid('t')),
  '{"eligible": 2, "participants": 3, "owned": 2}'::jsonb,
  'two in the drum: active, own profile (p3 withdrew, p4 has no profile)');
select throws_ok(format('select public.operator_prize_draw(%L, %L)', tests.wid('t'), '  '),
  '22023', 'invalid_prize', 'a prize needs a name');
select throws_ok(format('select public.operator_prize_pool(%L, %L)', tests.wid('t'), gen_random_uuid()),
  '22023', 'unknown_competition', 'the programme must be the tournament''s');

select tests.put('d1', public.operator_prize_draw(tests.wid('t'), ' Кепка ', null, 'ru')::text);
select ok(tests.val('d1')::jsonb ->> 'person_id' in (tests.wid('p1')::text, tests.wid('p2')::text),
  'the winner is one of the drum');
select is(tests.val('d1')::jsonb ->> 'prize', 'Кепка', 'the prize, trimmed');
select is((tests.val('d1')::jsonb ->> 'pool')::int, 2, 'the drum size is kept');
select is(tests.val('d1')::jsonb ->> 'status', 'won', 'won');

select tests.put('d2', public.operator_prize_draw(tests.wid('t'), 'Колчан', tests.wid('comp'))::text);
select isnt(tests.val('d2')::jsonb ->> 'person_id', tests.val('d1')::jsonb ->> 'person_id',
  'nobody wins twice');
select throws_ok(format('select public.operator_prize_draw(%L, %L)', tests.wid('t'), 'Стрелы'),
  '22023', 'prize_pool_empty', 'an empty drum is refused');

select lives_ok(format('select public.operator_prize_not_handed(%L)',
  tests.val('d1')::jsonb ->> 'id'), 'not handed');
select throws_ok(format('select public.operator_prize_not_handed(%L)',
  tests.val('d1')::jsonb ->> 'id'), '22023', 'unknown_draw', 'only once');
select is(jsonb_array_length(public.operator_prize_draws(tests.wid('t'))), 2, 'both draws listed');
reset role;

-- Победитель видит свой приз; невручённый — нет.
do $$ begin
  perform tests.login(tests.val(case
    when tests.val('d2')::jsonb ->> 'person_id' = tests.wid('p1')::text then 'u1' else 'u2' end)::uuid);
end $$;
set local role authenticated;
select is((select array_agg(prize) from public.person_prizes()), array['Колчан'],
  'the winner sees the prize in «Я в турнире»');
reset role;

select is((select value from public.platform_setting where key = 'schema_version'),
  '"4.48"'::jsonb, 'schema 4.48');

select * from finish();
rollback;
