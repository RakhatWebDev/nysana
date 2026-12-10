begin;
\ir _support/helpers.psql
select plan(13);

-- Мир a — публичный турнир, мир b — приватный. Учётка u_athlete — это
-- человек p1 мира a; в p1 слит p2 (его заявка тоже «моя»). u_athlete_b —
-- человек p1 приватного мира b. u_parent управляет профилем p3.
do $$
declare v_user uuid;
begin
  perform tests.world();
  perform tests.world('b');
  update public.tournament set visibility = 'private' where id = tests.wid('t', 'b');
  update public.person set merged_into = tests.wid('p1') where id = tests.wid('p2');
  v_user := gen_random_uuid();
  insert into auth.users (id, email, aud, role)
  values (v_user, 'athlete-' || v_user || '@test.local', 'authenticated', 'authenticated');
  insert into public.app_user (id, person_id) values (v_user, tests.wid('p1'));
  perform tests.put('u_athlete', v_user::text);
  v_user := gen_random_uuid();
  insert into auth.users (id, email, aud, role)
  values (v_user, 'athlete-b-' || v_user || '@test.local', 'authenticated', 'authenticated');
  insert into public.app_user (id, person_id) values (v_user, tests.wid('p1', 'b'));
  perform tests.put('u_athlete_b', v_user::text);
  v_user := tests.new_user('u_parent');
  insert into public.person_manager (person_id, user_id, relation)
  values (tests.wid('p3'), v_user, 'parent');
  perform tests.put('u_parent', v_user::text);
  perform tests.force_start(tests.wid('s2'));
  perform tests.force_start(tests.wid('s2', 'b'));
end $$;

-- Гость: программы и сетка публичного турнира, ничего от приватного.
do $$ begin perform tests.logout(); end $$;
set local role anon;
select is(
  (select jsonb_build_object('d', discipline_name, 'c', category_key, 'k', kind)
   from public.tournament_programs(tests.wid('t'))),
  '{"d": {"en": "Puta"}, "c": "men", "k": "individual"}'::jsonb,
  'anon reads the programs of a public tournament');
select is((select count(*) from public.tournament_programs(tests.wid('t', 'b'))), 0::bigint,
  'anon reads no programs of a private tournament');
select is(tests.count_as(format('select 1 from public.public_bracket_match where stage_id = %L',
  tests.wid('s2'))), 4::bigint, 'anon reads every bracket match, even before it has a result');
select is(tests.count_as(format('select 1 from public.public_bracket_match where stage_id = %L',
  tests.wid('s2', 'b'))), 0::bigint, 'anon reads no bracket of a private tournament');
select throws_ok('select * from public.person_competition_entries()', '42501', null,
  'a guest has no entries of their own');
reset role;

-- Спортсмен: свои заявки, включая слитую запись.
do $$ begin perform tests.login(tests.val('u_athlete')::uuid); end $$;
set local role authenticated;
select is(
  (select array_agg(entry_id order by entry_id) from public.person_competition_entries()),
  (select array_agg(id order by id) from (values (tests.wid('e1')), (tests.wid('e2'))) v (id)),
  'the athlete gets their entry and the entry of a record merged into them');
select is((select count(*) from public.tournament_programs(tests.wid('t'))), 1::bigint,
  'a signed-in user reads the programs too');
select throws_ok(format('select * from public.person_competition_entries(%L)', tests.wid('p3')),
  '42501', null, 'nobody reads the entries of a profile they do not manage');
reset role;

-- Спортсмен приватного турнира: его заявки там не отдаются.
do $$ begin perform tests.login(tests.val('u_athlete_b')::uuid); end $$;
set local role authenticated;
select is((select count(*) from public.person_competition_entries()), 0::bigint,
  'entries in a private tournament are not returned');
reset role;

-- Управляющий: заявки подопечного; своих у него нет.
do $$ begin perform tests.login(tests.val('u_parent')::uuid); end $$;
set local role authenticated;
select is(
  (select entry_id from public.person_competition_entries(tests.wid('p3'))),
  tests.wid('e3'), 'a parent gets the entries of their ward');
select is((select count(*) from public.person_competition_entries()), 0::bigint,
  'a user without entries gets none');
reset role;

-- Пользователь без профиля в реестре: пусто, без ошибки.
do $$
declare v_user uuid := gen_random_uuid();
begin
  insert into auth.users (id, email, aud, role)
  values (v_user, 'noprofile-' || v_user || '@test.local', 'authenticated', 'authenticated');
  insert into public.app_user (id) values (v_user);
  perform tests.login(v_user);
end $$;
set local role authenticated;
select is((select count(*) from public.person_competition_entries()), 0::bigint,
  'signed in without a profile: no entries');
reset role;

select ok((select string_to_array(value #>> '{}', '.')::int[] >= '{4,4}'
           from public.platform_setting where key = 'schema_version'),
  'schema_version is at least 4.4');

select * from finish();
rollback;
