begin;
\ir _support/helpers.psql
select plan(14);

-- Трофеи (T17, 20261222000300): медали 1–3 и значок большого турнира.
do $$
declare v_op uuid; v_u uuid; v_dup uuid; v_e uuid;
begin
  perform tests.world();
  insert into public.proj_final_ranking (competition_id, entry_id, tournament_id, org_id, place,
                                         computed_at_seq, core_version)
  select tests.wid('comp'), tests.wid('e' || i), tests.wid('t'), tests.wid('org'), p, 1, '0.1.0'
  from (values (1, 1), (2, 3), (3, 4)) v (i, p);
  -- p1 — с аккаунтом; дубль p1 тоже стрелял (его заявка e2 — бронза).
  v_u := tests.new_user('archer');
  update public.app_user set person_id = tests.wid('p1') where id = v_u;
  update public.person set merged_into = tests.wid('p1') where id = tests.wid('p2');
  v_op := tests.new_user('operator');
  insert into public.platform_staff (user_id, role) values (v_op, 'operator');
  perform tests.put('op', v_op::text);
  perform tests.put('archer', v_u::text);
  perform tests.put('stranger', tests.new_user('stranger')::text);
  perform tests.put('no', (select nysana_no from public.person where id = tests.wid('p1'))::text);
end $$;

do $$ begin perform tests.login(tests.val('archer')::uuid); end $$;
set local role authenticated;
select is((select array_agg(place order by place) from public.person_trophies()),
  array[1, 3], 'gold and the merged duplicate''s bronze, no 4th place');
select is((select count(*)::int from public.person_trophies() where kind = 'major'),
  0, 'no badge while the tournament is not major');
select throws_ok(format('select * from public.person_trophies(%L)', tests.wid('p3')),
  '42501', 'not_authorized', 'not someone else''s');
select throws_ok('select public.operator_set_tournament_major(gen_random_uuid(), true)',
  '42501', 'not_authorized', 'only the operator marks a major tournament');
reset role;

do $$ begin perform tests.login(tests.val('op')::uuid); end $$;
set local role authenticated;
select lives_ok(format('select public.operator_set_tournament_major(%L, true)', tests.wid('t')),
  'the operator marks the tournament major');
select lives_ok(format('select public.operator_set_tournament_major(%L, true)', tests.wid('t')),
  'twice is safe');
select is((select (x ->> 'major')::boolean from jsonb_array_elements(public.operator_tournaments()) x
           where x ->> 'id' = tests.wid('t')::text), true, 'the list shows the mark');
select throws_ok('select public.operator_set_tournament_major(gen_random_uuid(), true)',
  '22023', 'unknown_tournament', 'unknown tournament');
reset role;

do $$ begin perform tests.login(tests.val('archer')::uuid); end $$;
set local role authenticated;
select is((select count(*)::int from public.person_trophies() where kind = 'major'),
  1, 'one badge per tournament, even with two entries');
reset role;

-- Публичная страница: только при открытой странице.
set local role anon;
select is((select count(*)::int from public.public_person_trophies(
             null::bigint)), 0, 'no number, nothing');
reset role;
select is((select count(*)::int from public.public_person_trophies(
             tests.val('no')::bigint)),
  0, 'a closed page shows no trophies');
update public.person set consent_status = 'granted', consent_scope = '{results_publication}'
  where id = tests.wid('p1');
set local role anon;
select is((select count(*)::int from public.public_person_trophies(
             tests.val('no')::bigint)),
  3, 'an open page shows two medals and the badge');
reset role;
insert into nysana_private.name_hide (person_id, hidden_by) values (tests.wid('p1'), tests.val('op')::uuid);
set local role anon;
select is((select count(*)::int from public.public_person_trophies(
             tests.val('no')::bigint)),
  0, 'a hidden name shows no trophies');
reset role;

-- Снятие отметки.
do $$ begin perform tests.login(tests.val('op')::uuid); end $$;
set local role authenticated;
select public.operator_set_tournament_major(tests.wid('t'), false);
reset role;
select is((select count(*)::int from nysana_private.major_tournament), 0, 'the mark is removed');

select * from finish();
rollback;
