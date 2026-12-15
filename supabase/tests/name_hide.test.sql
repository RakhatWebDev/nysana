begin;
\ir _support/helpers.psql
select plan(17);

-- «Скрыть имя» в админке (задача T07): скрытие сильнее основания
-- организатора и согласия человека; дерево слияний; права оператора.
-- p1 согласен, p2/p3 — согласия нет; турнир по основанию организатора.
do $$
declare v_op uuid;
begin
  perform tests.world();
  update public.person set consent_status = 'granted', consent_scope = '{results_publication}'
    where id = tests.wid('p1');
  update public.tournament
     set settings = jsonb_set(settings, '{results_publication}', '"organizer"')
   where id = tests.wid('t');
  v_op := tests.new_user('operator');
  insert into public.platform_staff (user_id, role) values (v_op, 'operator');
  perform tests.put('op', v_op::text);
  perform tests.put('stranger', tests.new_user('stranger')::text);
end $$;

-- Не оператор не может.
do $$ begin perform tests.login(tests.val('stranger')::uuid); end $$;
set local role authenticated;
select throws_ok(
  format('select public.operator_set_name_hidden(%L, true)', tests.wid('p1')),
  '42501', 'not_authorized', 'a stranger cannot hide a name');
reset role;
set local role anon;
select throws_ok(
  format('select public.operator_set_name_hidden(%L, true)', tests.wid('p1')),
  '42501', null, 'a guest cannot hide a name');
reset role;

-- Оператор скрывает p1 (согласие) и p3 (основание организатора).
do $$ begin perform tests.login(tests.val('op')::uuid); end $$;
set local role authenticated;
select lives_ok(
  format('select public.operator_set_name_hidden(%L, true, %L)', tests.wid('p1'), ' попросил тренер '),
  'the operator hides a consenting person');
select lives_ok(
  format('select public.operator_set_name_hidden(%L, true)', tests.wid('p3')),
  'the operator hides a person shown on the organizer basis');
select lives_ok(
  format('select public.operator_set_name_hidden(%L, true)', tests.wid('p3')),
  'hiding twice is safe');
select is(
  (public.operator_person(tests.wid('p1')) -> 'name_hide' ->> 'note'),
  'попросил тренер', 'the card shows the hide and its trimmed note');
select is(
  (public.operator_person(tests.wid('p2')) -> 'name_hide'),
  'null'::jsonb, 'a person who is not hidden has no hide on the card');
reset role;

set local role anon;
select is((select display from public.public_entry where entry_id = tests.wid('e1')),
  '{"placeholder": true, "bib": "1"}'::jsonb, 'hide beats the person''s own consent');
select is((select display from public.public_entry where entry_id = tests.wid('e3')),
  '{"placeholder": true, "bib": "3"}'::jsonb, 'hide beats the organizer basis');
select is((select display ->> 'family_name' from public.public_entry where entry_id = tests.wid('e2')),
  'A-2', 'others in the tournament keep their names');
select is((select count(*)::int from public.person_public where person_id = tests.wid('p1')),
  0, 'a hidden person has no personal page even with consent');
select throws_ok('select count(*) from nysana_private.name_hide', '42501', null,
  'the hide table is closed to guests');
reset role;

-- Показать имя снова: согласие не стёрлось.
do $$ begin perform tests.login(tests.val('op')::uuid); end $$;
set local role authenticated;
select lives_ok(
  format('select public.operator_set_name_hidden(%L, false)', tests.wid('p1')),
  'the operator shows the name again');
reset role;
set local role anon;
select is((select display ->> 'family_name' from public.public_entry where entry_id = tests.wid('e1')),
  'A-1', 'after showing, the consent works again');
reset role;

-- Дерево слияний: p4 слит в p3 (скрытого) — запись p4 тоже скрыта;
-- у слитого дубля кнопки нет (ошибка), «показать» у выжившего снимает всё.
do $$ begin perform tests.login(tests.val('op')::uuid); end $$;
set local role authenticated;
select public.merge_person(tests.wid('p4'), tests.wid('p3'));
reset role;
set local role anon;
select is((select display from public.public_entry where entry_id = tests.wid('e4')),
  '{"placeholder": true, "bib": "4"}'::jsonb, 'a duplicate merged into a hidden person is hidden');
reset role;
do $$ begin perform tests.login(tests.val('op')::uuid); end $$;
set local role authenticated;
select throws_ok(
  format('select public.operator_set_name_hidden(%L, true)', tests.wid('p4')),
  '22023', 'merge_source_merged', 'a merged duplicate cannot be hidden by itself');
reset role;

select is((select value from public.platform_setting where key = 'schema_version'),
  '"4.26"'::jsonb, 'schema_version 4.14');

select * from finish();
rollback;
