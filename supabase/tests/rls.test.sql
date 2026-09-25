begin;
\ir _support/helpers.psql
select plan(78);

do $$
begin
  perform tests.world();
  perform tests.world('b');
  -- турнир B приватный: публичное чтение (задача 21) не должно смешиваться
  -- с проверкой изоляции арендаторов
  update public.tournament set visibility = 'private' where id = tests.wid('t', 'b');
  perform tests.force_start(tests.wid('s1'));
  perform tests.force_start(tests.wid('s1', 'b'));
end $$;

-- стороны подходов: e1 (мишень 1, делегация d1) и e3 (мишень 2, делегация d2)
do $$ begin perform tests.login(tests.wid('u_j1')); end $$;
set local role authenticated;
do $$ begin perform tests.submit(tests.ev('score.entered', jsonb_build_object('subject',
  jsonb_build_object('subject', 'end', 'entry_id', tests.wid('e1'), 'end', 1),
  'value', '{"kind": "total", "total": 5}'::jsonb), jsonb_build_object('stage_id', tests.wid('s1')))); end $$;
reset role;
do $$ begin perform tests.login(tests.wid('u_j2')); end $$;
set local role authenticated;
do $$ begin perform tests.submit(tests.ev('score.entered', jsonb_build_object('subject',
  jsonb_build_object('subject', 'end', 'entry_id', tests.wid('e3'), 'end', 1),
  'value', '{"kind": "total", "total": 5}'::jsonb), jsonb_build_object('stage_id', tests.wid('s1')))); end $$;
reset role;

-- 1) anon не читает служебных и сырых таблиц (20). Публичные таблицы
-- (турнир, этапы, заявки, проекции итогов, таймер) открывает задача 21.
set local role anon;
select throws_ok(format('select 1 from public.%I limit 1', t), '42501', null, 'anon cannot read ' || t)
from unnest(array[
  'organization', 'app_user', 'platform_staff', 'org_membership', 'person_identifier',
  'person_claim', 'claim_candidates', 'tournament_discipline', 'target_assignment',
  'stage_field', 'result_unit', 'result_unit_side', 'staff_assignment', 'scoring_lease',
  'event_log', 'quarantine_outcome', 'protest_case', 'proj_unit_score', 'config_audit',
  'device'
]) t;
reset role;

-- 2) чужой арендатор: главный судья A не видит ни одной строки турнира B (26)
do $$ begin perform tests.login(tests.wid('u_hj')); end $$;
set local role authenticated;
select is(tests.count_as(format('select 1 from public.%I where tournament_id = %L', t, tests.wid('t', 'b'))),
  0::bigint, 'tenant A sees nothing of tenant B in ' || t)
from unnest(array[
  'category', 'competition', 'stage', 'match', 'delegation', 'entry', 'entry_member',
  'target_assignment', 'stage_field', 'result_unit', 'result_unit_side', 'staff_assignment',
  'event_log', 'protest_case', 'live_timer', 'tournament_discipline',
  'quarantine_outcome', 'broadcast_state', 'proj_stage_status', 'proj_unit_score',
  'proj_standing', 'proj_match', 'proj_bracket_slot', 'proj_final_ranking',
  'proj_team_standing', 'proj_protest'
]) t;
select is(tests.count_as(format('select 1 from public.tournament where id = %L', tests.wid('t', 'b'))),
  0::bigint, 'tenant A does not see tournament B');
select is(tests.count_as(format('select 1 from public.tournament where id = %L', tests.wid('t'))),
  1::bigint, 'staff sees own tournament');
reset role;

-- чужой арендатор не пишет
do $$ begin perform tests.login(tests.wid('u_director')); end $$;
set local role authenticated;
update public.tournament set venue = 'hijacked' where id = tests.wid('t', 'b');
select throws_ok(format($f$insert into public.delegation (tournament_id, name, country)
    values (%L, '{"en": "X"}', 'KZ')$f$, tests.wid('t', 'b')),
  '42501', null, 'director of A cannot insert into tournament B');
select lives_ok(format($f$insert into public.delegation (tournament_id, name, country)
    values (%L, '{"en": "X"}', 'KZ')$f$, tests.wid('t')),
  'director configures own tournament');
reset role;
select is((select venue from public.tournament where id = tests.wid('t', 'b')), 'Venue',
  'an update of another tenant''s tournament changes nothing');

-- 2b) INSERT остаётся с полным набором колонок только там, где ни один из
-- них не подделывает конвейерное/триггерное поле; на stage/tournament_discipline
-- гранты сужены до тех же колонок, что уже разрешал UPDATE.
do $$ begin perform tests.login(tests.wid('u_director')); end $$;
set local role authenticated;
select throws_ok(format($f$insert into public.stage
    (competition_id, tournament_id, kind, seq, lifecycle)
    values (%L, %L, 'qualification', 9, 'certified')$f$, tests.wid('comp'), tests.wid('t')),
  '42501', null, 'a forged stage.lifecycle on insert is rejected');
select lives_ok(format($f$insert into public.stage (competition_id, tournament_id, kind, seq)
    values (%L, %L, 'qualification', 9)$f$, tests.wid('comp'), tests.wid('t')),
  'a normal stage insert still works');
select throws_ok(format($f$insert into public.tournament_discipline
    (tournament_id, discipline_id, params, format_version, rules_hash)
    values (%L, (select discipline_id from public.tournament_discipline where id = %L), '{}', 1, %L)$f$,
    tests.wid('t'), tests.wid('td'), repeat('a', 64)),
  '42501', null, 'a forged tournament_discipline.rules_hash on insert is rejected');
select lives_ok(format($f$insert into public.tournament_discipline
    (tournament_id, discipline_id, params, format_version)
    values (%L, (select discipline_id from public.tournament_discipline where id = %L), '{}', 1)$f$,
    tests.wid('t'), tests.wid('td')),
  'a normal tournament_discipline insert still works');
-- tournament_org больше не вызывается клиентом напрямую (утечка org_id
-- любого турнира); can_read по-прежнему работает и видно выше по строке
-- 'staff sees own tournament'.
select throws_ok(format('select nysana_private.tournament_org(%L)', tests.wid('t')),
  '42501', null, 'tournament_org is not callable directly by clients');
-- ревью раунда 2, #2: UPDATE тоже держал полный набор колонок — tournament_bi
-- на UPDATE защищает только org_id, import_owned оставался подделываемым.
select throws_ok(format('update public.tournament set import_owned = true where id = %L', tests.wid('t')),
  '42501', null, 'a forged import_owned on update is rejected');
update public.tournament set venue = 'New venue' where id = tests.wid('t');
select is((select venue from public.tournament where id = tests.wid('t')), 'New venue',
  'a normal tournament settings update still works');
reset role;

-- 3) руководитель делегации: сырые результаты только своей делегации
do $$ begin perform tests.login(tests.wid('u_tm1')); end $$;
set local role authenticated;
select is(tests.count_as(format('select 1 from public.result_unit_side where entry_id = %L', tests.wid('e1'))),
  1::bigint, 'team manager sees own delegation raw results');
select is(tests.count_as(format('select 1 from public.result_unit_side where entry_id = %L', tests.wid('e3'))),
  0::bigint, 'team manager of another delegation sees nothing');
reset role;

-- 4) судья вне области
do $$ begin perform tests.login(tests.wid('u_j1')); end $$;
set local role authenticated;
select is(tests.count_as(format('select 1 from public.result_unit_side where entry_id = %L', tests.wid('e3'))),
  0::bigint, 'judge does not see sides outside the assigned targets');
select is(tests.count_as(format('select 1 from public.event_log where tournament_id = %L', tests.wid('t'))),
  1::bigint, 'judge sees only own events in the log');
reset role;
do $$ begin perform tests.login(tests.wid('u_hj')); end $$;
set local role authenticated;
select is(tests.count_as(format('select 1 from public.event_log where tournament_id = %L', tests.wid('t'))),
  2::bigint, 'head judge sees all events');
reset role;

-- 5) персональные данные и колонки
do $$ begin perform tests.login(tests.wid('u_j1')); end $$;
set local role authenticated;
select throws_ok('select birth_date from public.person limit 1', '42501', null, 'birth dates are not readable');
select lives_ok('select family_name, given_name from public.person limit 1', 'names are readable to signed-in users');
select throws_ok('select value from public.person_identifier limit 1', '42501', null, 'identifiers are not readable');
select throws_ok('truncate public.event_log', '42501', null, 'truncate is not allowed');
select throws_ok(format($f$insert into public.result_unit (stage_id, tournament_id, kind, entry_id, seq)
    values (%L, %L, 'end', %L, 9)$f$, tests.wid('s1'), tests.wid('t'), tests.wid('e1')),
  '42501', null, 'clients never write result tables');
select throws_ok(format($f$insert into public.staff_assignment (tournament_id, person_id, role_id, scope)
    values (%L, %L, (select id from public.role where org_id is null and key = 'jury'), '{}')$f$,
    tests.wid('t'), tests.person_of(tests.wid('u_j1'))),
  '42501', null, 'a judge cannot assign staff');
reset role;

-- 5b) app_user: person_id связывает только сервер (ревью раунда 3) —
-- самообслуживание ограничено locale; иначе пользователь мог бы
-- переставить себя на чужую персону и присвоить её назначения.
do $$ begin perform tests.put('j2_person', tests.person_of(tests.wid('u_j2'))::text); end $$;
do $$
declare v_user uuid := gen_random_uuid(); v_person uuid;
begin
  insert into auth.users (id, email, aud, role)
  values (v_user, 'newu-' || v_user || '@test.local', 'authenticated', 'authenticated');
  insert into public.person (family_name, given_name) values ('New', 'U') returning id into v_person;
  perform tests.put('new_user', v_user::text);
  perform tests.put('new_person', v_person::text);
end $$;
do $$ begin perform tests.login(tests.val('new_user')::uuid); end $$;
set local role authenticated;
select throws_ok(format($f$insert into public.app_user (id, person_id, locale)
    values (%L, %L, 'kk')$f$, tests.val('new_user'), tests.val('new_person')),
  '42501', null, 'a client cannot self-link person_id on insert');
select lives_ok(format($f$insert into public.app_user (id, locale) values (%L, 'kk')$f$,
    tests.val('new_user')),
  'a client can create their own app_user row without person_id');
reset role;
do $$ begin perform tests.login(tests.wid('u_j1')); end $$;
set local role authenticated;
select throws_ok(format('update public.app_user set person_id = %L where id = %L',
    tests.val('j2_person'), tests.wid('u_j1')),
  '42501', null, 'a client cannot re-link their own person_id');
update public.app_user set locale = 'ru' where id = tests.wid('u_j1');
select is((select locale from public.app_user where id = tests.wid('u_j1')), 'ru',
  'a client can update their own locale');
reset role;

-- 6) этап меняется только до старта и только в разрешённых колонках
-- person_of(u_none) читает чужую строку app_user — под RLS её видит только
-- сам пользователь или администратор, поэтому берём её как postgres, до
-- входа под директором (задача 20: policy app_user_self ограничивает select
-- своей строкой; director её не видит — это не ослабление политики, а
-- минимальная правка теста).
do $$ begin perform tests.put('none_person', tests.person_of(tests.wid('u_none'))::text); end $$;
do $$ begin perform tests.login(tests.wid('u_director')); end $$;
set local role authenticated;
update public.stage set params = '{"x": 1}' where id = tests.wid('s1');
update public.stage set params = '{"x": 1}' where id = tests.wid('s2');
select throws_ok(format('update public.stage set lifecycle = ''published'' where id = %L', tests.wid('s2')),
  '42501', null, 'lifecycle is not writable by clients');
select lives_ok(format($f$insert into public.staff_assignment (tournament_id, person_id, role_id, scope)
    values (%L, %L, (select id from public.role where org_id is null and key = 'jury'), '{}')$f$,
    tests.wid('t'), tests.val('none_person')),
  'director assigns staff');
reset role;
select is((select params from public.stage where id = tests.wid('s1')), '{}'::jsonb,
  'a started stage is not reconfigured');
select is((select params from public.stage where id = tests.wid('s2')), '{"x": 1}'::jsonb,
  'a stage is configured before its start');

-- 7) представления — security_invoker
select is((select count(*)::int from pg_class c join pg_namespace n on n.oid = c.relnamespace
           where n.nspname = 'public' and c.relkind = 'v'
             and not coalesce(c.reloptions @> array['security_invoker=true'], false)),
  0, 'every public view is security_invoker');

select * from finish();
rollback;
