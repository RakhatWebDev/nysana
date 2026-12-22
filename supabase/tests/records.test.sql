begin;
\ir _support/helpers.psql
select plan(32);

-- Рекорды (20270101000100): страна — квалификация больших турниров, клуб —
-- доски и соревнования клуба; всё на лету.

-- Две квалификации Қалқан (казахский), мужчины. «a» — раньше, «b» — через
-- 10 дней; человек p1 мира b — дубль p1 мира a.
do $$
declare v_op uuid; v_u uuid;
begin
  perform tests.world('a');
  perform tests.world('b');
  update public.tournament set starts_on = current_date + 10, ends_on = current_date + 12
   where id = tests.wid('t', 'b');
  update public.discipline d set key = 'qalqan'
    from public.tournament_discipline td
   where td.discipline_id = d.id and td.id in (tests.wid('td', 'a'), tests.wid('td', 'b'));
  update public.stage set lifecycle = 'certified',
         params = '{"format": "qualification.ends@1",
                    "params": {"ends": 7, "arrows_per_end": 9, "arrow_values": [0, 1]}}'
   where id in (tests.wid('s1', 'a'), tests.wid('s1', 'b'));
  insert into public.proj_standing (stage_id, entry_id, tournament_id, org_id, rank, total,
                                    computed_at_seq, core_version)
  select tests.wid('s1', w), tests.wid('e' || i, w), tests.wid('t', w), tests.wid('org', w),
         r, tot, 1, '0.1.0'
  from (values ('a', 1, 1, 59), ('a', 3, 1, 59), ('a', 2, 3, 55), ('a', 4, 4, 40),
               ('b', 1, 1, 60), ('b', 2, 2, 59), ('b', 3, 3, 30), ('b', 4, 4, 20)) v (w, i, r, tot);
  update public.person set merged_into = tests.wid('p1', 'a') where id = tests.wid('p1', 'b');

  v_u := tests.new_user('archer');
  update public.app_user set person_id = tests.wid('p1', 'a') where id = v_u;
  perform tests.put('archer', v_u::text);
  perform tests.put('stranger', tests.new_user('stranger')::text);
  v_op := tests.new_user('operator');
  perform tests.put('op', v_op::text);
  perform tests.put('no', (select nysana_no from public.person where id = tests.wid('p1', 'a'))::text);
end $$;

-- Категории.
select is(nysana_private.record_category_of('qalqan',
  '{"params": {"ends": 7, "arrows_per_end": 9, "arrow_values": [0, 1]}}'), 'qalqan', 'kazakh qalqan');
select is(nysana_private.record_category_of('qalqan_tr',
  '{"params": {"ends": 7, "arrows_per_end": 9, "arrow_values": [0, 1, 2]}}'), 'qalqan_tr',
  'turkish qalqan is its own category');
select is(nysana_private.record_category_of('qalqan',
  '{"params": {"ends": 5, "arrows_per_end": 9, "arrow_values": [0, 1]}}'), null,
  'a shorter round is no record');
select is(nysana_private.record_category_of('qalqan',
  '{"params": {"ends": 7, "arrows_per_end": 9, "arrow_values": [0, 1, 2]}}'), null,
  'turkish values on the kazakh key are no record');

-- Пока турниры не большие — рекордов нет.
set local role anon;
select is(jsonb_array_length(public.public_country_records() -> 'records'), 0,
  'no major tournament, no record');
select is(jsonb_array_length(public.public_country_records() -> 'categories'), 5,
  'five categories');
reset role;

insert into nysana_private.major_tournament (tournament_id, marked_by)
values (tests.wid('t', 'a'), tests.val('op')::uuid);

set local role anon;
select is((select r -> 'total' from jsonb_array_elements(public.public_country_records() -> 'records') r),
  '59'::jsonb, 'the first record');
select is((select jsonb_array_length(r -> 'holders')
           from jsonb_array_elements(public.public_country_records() -> 'records') r), 2,
  'a tie on the same day: two holders');
select is((select count(*)::int from public.public_tournament_record_holders(tests.wid('t', 'a'))),
  2, 'two badges in the table');
reset role;

-- Второй большой турнир: дубль p1 бьёт рекорд.
insert into nysana_private.major_tournament (tournament_id, marked_by)
values (tests.wid('t', 'b'), tests.val('op')::uuid);
set local role anon;
select is((select r -> 'total' from jsonb_array_elements(public.public_country_records() -> 'records') r),
  '60'::jsonb, 'the record is broken');
select is((select jsonb_array_length(r -> 'holders')
           from jsonb_array_elements(public.public_country_records() -> 'records') r), 1,
  'the breaker holds it alone');
reset role;

-- Другая дистанция: исключённый результат не рекорд, только этот пол и
-- только эта категория.
insert into nysana_private.record_exclusion (tournament_id, category_key, sex, reason)
values (tests.wid('t', 'b'), 'qalqan', 'f', 'test'), (tests.wid('t', 'b'), 'puta', 'm', 'test');
set local role anon;
select is((select r -> 'total' from jsonb_array_elements(public.public_country_records() -> 'records') r),
  '60'::jsonb, 'another sex or category does not exclude');
reset role;
insert into nysana_private.record_exclusion (tournament_id, category_key, sex, reason)
values (tests.wid('t', 'b'), 'qalqan', 'm', 'test');
set local role anon;
select is((select r -> 'total' from jsonb_array_elements(public.public_country_records() -> 'records') r),
  '59'::jsonb, 'an excluded result is no record');
select is((select count(*)::int from public.public_tournament_record_holders(tests.wid('t', 'b'))
           where total = 60), 0, 'and gives no badge');
reset role;
delete from nysana_private.record_exclusion;
set local role anon;
select is((select jsonb_agg(h -> 'kind' order by ord)
           from jsonb_array_elements(public.public_country_records() -> 'records') r,
                jsonb_array_elements(r -> 'history') with ordinality h (h, ord)),
  '["set", "set", "set"]'::jsonb,
  'history: 60, then the two 59s; the 59 shot the day of the 60 is no record');
select is((select (h ->> 'until')::date
           from jsonb_array_elements(public.public_country_records() -> 'records') r,
                jsonb_array_elements(r -> 'history') h where h ->> 'total' = '59' limit 1),
  current_date + 10, 'the old record held until the new one');
select is((select h -> 'nysana_no'
           from jsonb_array_elements(public.public_country_records() -> 'records') r,
                jsonb_array_elements(r -> 'holders') h),
  'null'::jsonb, 'a closed page gives no link');
select is((select count(*)::int from public.public_tournament_record_holders(tests.wid('t', 'a'))),
  1, 'in the old tournament only the current holder has the badge');
select is((select count(*)::int from public.public_person_record_titles(tests.val('no')::bigint)),
  0, 'a closed page shows no title');
reset role;

do $$ begin perform tests.login(tests.val('archer')::uuid); end $$;
set local role authenticated;
select is((select total from public.person_record_titles()), 60, 'my title, through the merge');
select is((select max from public.person_record_titles()), 63, 'out of 63');
select is((select total from public.person_official_bests() where category_key = 'qalqan'), 60,
  'my best official result');
select throws_ok(format('select * from public.person_record_titles(%L)', tests.wid('p3', 'a')),
  '42501', 'not_authorized', 'not someone else''s titles');
reset role;

-- Неподписанная квалификация не идёт в рекорд.
update public.stage set lifecycle = 'open' where id = tests.wid('s1', 'b');
set local role anon;
select is((select r -> 'total' from jsonb_array_elements(public.public_country_records() -> 'records') r),
  '59'::jsonb, 'an unsigned stage does not count');
reset role;
update public.stage set lifecycle = 'certified' where id = tests.wid('s1', 'b');

-- Открытая страница: звание видно публично.
update public.person set consent_status = 'granted', consent_scope = '{results_publication}'
  where id = tests.wid('p1', 'a');
set local role anon;
select is((select total from public.public_person_record_titles(tests.val('no')::bigint)), 60,
  'an open page shows the title');
reset role;

-- Клуб: две доски Жамбы 30 м 5×5, член клуба m, гость и человек без пола.
do $$
declare v_club uuid := gen_random_uuid(); v_lead uuid; v_m uuid; v_c1 uuid := gen_random_uuid();
        v_c2 uuid := gen_random_uuid(); v_x uuid; v_g uuid; v_y uuid; i int;
        v_n int; v_w uuid; v_c uuid;
begin
  v_lead := tests.new_user('lead');
  v_m := tests.new_user('m');
  update public.person set sex = 'm' where id in (tests.person_of(v_lead), tests.person_of(v_m));
  perform tests.put('lead', v_lead::text);
  perform tests.put('m', v_m::text);
  perform tests.put('club', v_club::text);
  insert into public.club (id, name, city, join_code, created_by)
    values (v_club, 'Жебе', 'Алматы', 'TEST56', v_lead);
  insert into public.club_member (club_id, user_id, roles, status) values
    (v_club, v_lead, '{head,leader}', 'active'), (v_club, v_m, '{}', 'active');
  insert into public.training_comp (id, owner_id, club_id, kind, discipline_key, distance_m, ends,
    arrows, scoring, rounds, status, started_at, finished_at, client_updated_at)
  values (v_c1, v_lead, v_club, 'board', 'jamby', 30, 5, 5, 'hits', 2, 'finished',
          now() - interval '2 days', now() - interval '2 days', now()),
         (v_c2, v_lead, v_club, 'board', 'jamby', 30, 5, 5, 'hits', 1, 'finished',
          now() - interval '1 day', now() - interval '1 day', now());
  -- Доска 1: m — круг 1 = 20, круг 2 = 22; гость — 25; lead — неполный круг 24.
  v_x := gen_random_uuid(); v_g := gen_random_uuid(); v_y := gen_random_uuid();
  insert into public.training_comp_entry (id, owner_id, comp_id, member_user_id, display_name,
    guest, client_updated_at) values
    (v_x, v_lead, v_c1, v_m, 'M', false, now()),
    (v_g, v_lead, v_c1, null, 'Guest', true, now()),
    (v_y, v_lead, v_c1, v_lead, 'Lead', false, now());
  for i in 1..5 loop
    insert into public.training_comp_end (id, owner_id, entry_id, round_no, end_no, arrows, hits,
      client_updated_at) values
      (gen_random_uuid(), v_lead, v_x, 1, i, 5, 4, now()),
      (gen_random_uuid(), v_lead, v_x, 2, i, 5, case when i <= 2 then 5 else 4 end, now()),
      (gen_random_uuid(), v_lead, v_g, 1, i, 5, 5, now());
    if i <= 4 then
      insert into public.training_comp_end (id, owner_id, entry_id, round_no, end_no, arrows, hits,
        client_updated_at) values (gen_random_uuid(), v_lead, v_y, 1, i, 5, 5, now());
    end if;
  end loop;
  -- Свидетели: ещё двое с полным раундом на каждой доске, ниже рекорда.
  for v_n in 1..2 loop
    v_w := tests.new_user('wit' || v_n);
    update public.person set sex = 'm' where id = tests.person_of(v_w);
    insert into public.club_member (club_id, user_id, status) values (v_club, v_w, 'active');
    foreach v_c in array array[v_c1, v_c2] loop
      v_y := gen_random_uuid();
      insert into public.training_comp_entry (id, owner_id, comp_id, member_user_id, display_name,
        guest, client_updated_at) values (v_y, v_lead, v_c, v_w, 'W' || v_n, false, now());
      insert into public.training_comp_end (id, owner_id, entry_id, round_no, end_no, arrows, hits,
        client_updated_at)
      select gen_random_uuid(), v_lead, v_y, 1, k, 5, 1, now() from generate_series(1, 5) k;
    end loop;
  end loop;
  -- Доска 2: lead повторяет 22.
  v_y := gen_random_uuid();
  insert into public.training_comp_entry (id, owner_id, comp_id, member_user_id, display_name,
    guest, client_updated_at) values (v_y, v_lead, v_c2, v_lead, 'Lead', false, now());
  for i in 1..5 loop
    insert into public.training_comp_end (id, owner_id, entry_id, round_no, end_no, arrows, hits,
      client_updated_at)
    values (gen_random_uuid(), v_lead, v_y, 1, i, 5, case when i <= 2 then 5 else 4 end, now());
  end loop;
end $$;

do $$ begin perform tests.login(tests.val('m')::uuid); end $$;
set local role authenticated;
select is((select r -> 'total' from jsonb_array_elements(public.club_records(tests.val('club')::uuid)) r),
  '22'::jsonb, 'the club record: best full round of a member, the guest does not count');
select is((select jsonb_array_length(r -> 'holders')
           from jsonb_array_elements(public.club_records(tests.val('club')::uuid)) r), 2,
  'equalled later: two holders');
select is((select r -> 'holders' -> 0 ->> 'display_name'
           from jsonb_array_elements(public.club_records(tests.val('club')::uuid)) r), 'M',
  'the first holder first');
select is((select jsonb_agg(h ->> 'kind' order by ord)
           from jsonb_array_elements(public.club_records(tests.val('club')::uuid)) r,
                jsonb_array_elements(r -> 'history') with ordinality h (h, ord)),
  '["equal", "set"]'::jsonb, 'history: equal, set (round 1 = 20 is beaten on the same board)');
reset role;

do $$ begin perform tests.login(tests.val('stranger')::uuid); end $$;
set local role authenticated;
select throws_ok(format('select public.club_records(%L)', tests.val('club')),
  '42501', 'not_authorized', 'only members see club records');
reset role;

-- Два полных раунда — не рекорд: третьего свидетеля убрали.
savepoint two;
update public.training_comp_entry set deleted_at = now()
 where display_name = 'W2' and comp_id in (select id from public.training_comp
                                            where club_id = tests.val('club')::uuid);
do $$ begin perform tests.login(tests.val('m')::uuid); end $$;
set local role authenticated;
select is(public.club_records(tests.val('club')::uuid), '[]'::jsonb,
  'a round with fewer than three full results is not a record');
reset role;
rollback to savepoint two;

-- Без пола — не в рекордах клуба.
update public.person set sex = null where id = tests.person_of(tests.val('lead')::uuid);
do $$ begin perform tests.login(tests.val('m')::uuid); end $$;
set local role authenticated;
select is((select jsonb_array_length(r -> 'holders')
           from jsonb_array_elements(public.club_records(tests.val('club')::uuid)) r), 1,
  'a person without sex is left out');
reset role;

select * from finish();
rollback;
