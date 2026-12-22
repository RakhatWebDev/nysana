begin;
\ir _support/helpers.psql
select plan(11);

-- «Твой рекорд побит» (20270110000100): рекорды страны и клуба, которые
-- держал пользователь и побил другой в окне недели.

-- Страна: Қалқан, мужчины. Турнир «a» сегодня: p1 и p3 по 59; «b» через
-- 10 дней: дубль p1 — 60. Рекорд p3 побит, p1 улучшил свой.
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
  v_op := tests.new_user('operator');
  insert into nysana_private.major_tournament (tournament_id, marked_by)
  values (tests.wid('t', 'a'), v_op), (tests.wid('t', 'b'), v_op);

  v_u := tests.new_user('archer');
  update public.app_user set person_id = tests.wid('p1', 'a') where id = v_u;
  perform tests.put('archer', v_u::text);
  v_u := tests.new_user('beaten');
  update public.app_user set person_id = tests.wid('p3', 'a') where id = v_u;
  perform tests.put('beaten', v_u::text);
end $$;

-- Окно недели, в которую попал турнир «b», и окно до неё.
do $$ begin
  perform tests.put('from', (current_date + 7)::timestamp::text);
  perform tests.put('to', (current_date + 14)::timestamp::text);
end $$;

do $$ begin perform tests.login(tests.val('beaten')::uuid); end $$;
set local role authenticated;
select is((select row(scope, category_key, sex, total, beaten_by, max)::text
           from public.my_records_beaten(tests.val('from')::timestamptz, tests.val('to')::timestamptz)),
  '(country,qalqan,m,59,60,63)', 'my country record is beaten by 60');
select is((select beaten_at::date
           from public.my_records_beaten(tests.val('from')::timestamptz, tests.val('to')::timestamptz)),
  current_date + 10, 'on the day of the new record');
select is((select count(*)::int
           from public.my_records_beaten(now() - interval '7 days', now())),
  0, 'another week: nothing');
select throws_ok('select * from public.my_records_beaten(now(), now() - interval ''1 day'')',
  '22023', 'bad_window', 'the window goes forward');
select throws_ok('select * from public.my_records_beaten(now() - interval ''60 days'', now())',
  '22023', 'bad_window', 'the window is a week or so');
reset role;

do $$ begin perform tests.login(tests.val('archer')::uuid); end $$;
set local role authenticated;
select is((select count(*)::int
           from public.my_records_beaten(tests.val('from')::timestamptz, tests.val('to')::timestamptz)),
  0, 'beating my own record is no news');
reset role;

set local role anon;
select throws_ok('select * from public.my_records_beaten(now() - interval ''7 days'', now())',
  '42501', null, 'not for a guest');
reset role;

-- Клуб: Жамбы 30 м 5×5. m — 22 позавчера; lead повторяет 22 вчера (не
-- «побит»), потом выбивает 23 час назад.
do $$
declare v_w uuid; v_w1 uuid; v_w2 uuid;
        v_club uuid := gen_random_uuid(); v_lead uuid; v_m uuid; v_x uuid; v_c uuid;
        v_total int; v_at timestamptz; v_who uuid; i int;
begin
  v_lead := tests.new_user('lead');
  v_m := tests.new_user('m');
  update public.person set sex = 'm' where id in (tests.person_of(v_lead), tests.person_of(v_m));
  perform tests.put('lead', v_lead::text);
  perform tests.put('m', v_m::text);
  perform tests.put('club', v_club::text);
  insert into public.club (id, name, city, join_code, created_by)
    values (v_club, 'Жебе', 'Алматы', 'TEST57', v_lead);
  insert into public.club_member (club_id, user_id, roles, status) values
    (v_club, v_lead, '{head,leader}', 'active'), (v_club, v_m, '{}', 'active');
  -- Свидетели: рекорд клуба требует трёх полных раундов.
  v_w1 := tests.new_user('w1');
  v_w2 := tests.new_user('w2');
  update public.person set sex = 'm' where id in (tests.person_of(v_w1), tests.person_of(v_w2));
  insert into public.club_member (club_id, user_id, status) values
    (v_club, v_w1, 'active'), (v_club, v_w2, 'active');
  for v_who, v_total, v_at in
    values (v_m, 22, now() - interval '2 days'), (v_lead, 22, now() - interval '1 day'),
           (v_lead, 23, now() - interval '1 hour')
  loop
    v_c := gen_random_uuid(); v_x := gen_random_uuid();
    insert into public.training_comp (id, owner_id, club_id, kind, discipline_key, distance_m, ends,
      arrows, scoring, rounds, status, started_at, finished_at, client_updated_at)
    values (v_c, v_lead, v_club, 'board', 'jamby', 30, 5, 5, 'hits', 1, 'finished',
            v_at, v_at, now());
    insert into public.training_comp_entry (id, owner_id, comp_id, member_user_id, display_name,
      guest, client_updated_at) values (v_x, v_lead, v_c, v_who, 'X', false, now());
    for i in 1..5 loop
      insert into public.training_comp_end (id, owner_id, entry_id, round_no, end_no, arrows, hits,
        client_updated_at)
      values (gen_random_uuid(), v_lead, v_x, 1, i, 5,
              case when i <= v_total - 20 then 5 else 4 end, now());
    end loop;
    for v_w in select unnest(array[v_w1, v_w2]) loop
      v_x := gen_random_uuid();
      insert into public.training_comp_entry (id, owner_id, comp_id, member_user_id, display_name,
        guest, client_updated_at) values (v_x, v_lead, v_c, v_w, 'W', false, now());
      insert into public.training_comp_end (id, owner_id, entry_id, round_no, end_no, arrows, hits,
        client_updated_at)
      select gen_random_uuid(), v_lead, v_x, 1, k, 5, 1, now() from generate_series(1, 5) k;
    end loop;
  end loop;
end $$;

do $$ begin perform tests.login(tests.val('m')::uuid); end $$;
set local role authenticated;
select is((select row(scope, club_name, category_key, total, beaten_by)::text
           from public.my_records_beaten(now() - interval '7 days', now() + interval '1 minute')),
  '(club,Жебе,jamby,22,23)', 'my club record is beaten by 23');
select is((select count(*)::int
           from public.my_records_beaten(now() - interval '7 days', now() - interval '2 hours')),
  0, 'equalled is not beaten');
select is((select jsonb_array_length(r -> 'holders')
           from jsonb_array_elements(public.club_records(tests.val('club')::uuid)) r),
  1, 'club_records still works on the shared log');
reset role;

do $$ begin perform tests.login(tests.val('lead')::uuid); end $$;
set local role authenticated;
select is((select count(*)::int
           from public.my_records_beaten(now() - interval '7 days', now() + interval '1 minute')),
  0, 'the new holder has no news');
reset role;

select * from finish();
rollback;
