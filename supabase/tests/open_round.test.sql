begin;
\ir _support/helpers.psql
select plan(35);

-- Открытый тур недели и кубок областей (20261231000100): доска тура —
-- Жамбы 30 м 5×5, засчитана первая попытка недели на завершённой доске с
-- тремя полными результатами членов клуба; сезон — сумма лучших недель;
-- кубок — число засчитанных участий по области клуба.
create temp table w (k text primary key, v uuid) on commit drop;
grant all on w to authenticated, anon;
insert into w values
  ('lead', tests.new_user('lead')), ('a', tests.new_user('a')), ('b', tests.new_user('b')),
  ('c', tests.new_user('c')), ('d', tests.new_user('d')), ('e', tests.new_user('e')), ('x', tests.new_user('x')),
  ('op', tests.new_user('op')),
  ('club', gen_random_uuid()), ('club2', gen_random_uuid()), ('club3', gen_random_uuid()),
  ('b1', gen_random_uuid()), ('b2', gen_random_uuid()), ('b3', gen_random_uuid()),
  ('b4', gen_random_uuid()), ('bad', gen_random_uuid());
create function pg_temp.w(p text) returns uuid language sql as $$ select v from w where k = p $$;
insert into public.platform_staff (user_id, role) select v, 'operator' from w where k = 'op';

update public.person set sex = 'm' where id in (tests.person_of(pg_temp.w('lead')),
  tests.person_of(pg_temp.w('a')), tests.person_of(pg_temp.w('b')),
  tests.person_of(pg_temp.w('e')));
update public.person set sex = 'f' where id = tests.person_of(pg_temp.w('c'));
update public.person set sex = null where id = tests.person_of(pg_temp.w('d'));

insert into public.club (id, name, city, join_code, created_by)
  values (pg_temp.w('club'), 'Жебе', 'Алматы', 'TESTA2', pg_temp.w('lead')),
         (pg_temp.w('club2'), 'Сарыарқа', 'Астана', 'TESTA3', pg_temp.w('lead')),
         (pg_temp.w('club3'), 'Қыран', 'Шымкент', 'TESTA4', pg_temp.w('lead'));
insert into public.club_member (club_id, user_id, roles, status)
  select pg_temp.w('club'), v, case when k = 'lead' then '{head,leader}'::text[] else '{}' end,
         'active'
    from w where k in ('lead', 'a', 'b', 'c', 'd', 'e');

create temp table wk (k text primary key, d date) on commit drop;
grant all on wk to authenticated, anon;
insert into wk values ('W', nysana_private.kz_monday(now())),
                      ('P', nysana_private.kz_monday(now()) - 7);
create function pg_temp.wk(p text) returns date language sql as $$ select d from wk where k = p $$;
-- Полдень понедельника недели по Казахстану.
create function pg_temp.at(p text) returns text language sql as $$
  select to_char((pg_temp.wk(p)::timestamp + interval '7 hours') at time zone 'UTC',
                 'YYYY-MM-DD"T"HH24:MI:SS"Z"') $$;

create function pg_temp.push(p_user text, p jsonb) returns jsonb language plpgsql as $$
declare r jsonb;
begin
  perform tests.login(pg_temp.w(p_user));
  set local role authenticated;
  r := public.training_push(p);
  reset role;
  return r;
end $$;
create function pg_temp.call(p_user text, p_sql text) returns jsonb language plpgsql as $$
declare r jsonb;
begin
  perform tests.login(pg_temp.w(p_user));
  set local role authenticated;
  execute 'select to_jsonb((' || p_sql || '))' into r;
  reset role;
  return r;
exception when others then
  reset role;
  return jsonb_build_object('error', sqlerrm, 'state', sqlstate);
end $$;
create function pg_temp.reasons(r jsonb) returns text[] language sql as $$
  select coalesce(array_agg(x ->> 'reason' order by x ->> 'reason'), '{}')
    from jsonb_array_elements(r -> 'rejected') x
$$;
create function pg_temp.board(p_id text, p_week text, p_status text, p_ends int default 5)
returns jsonb language sql as $$
  select jsonb_build_object('id', pg_temp.w(p_id), 'club_id', pg_temp.w('club'),
    'kind', 'board', 'discipline_key', 'jamby', 'distance_m', 30, 'ends', p_ends,
    'arrows', 5, 'rounds', 1, 'scoring', 'hits', 'status', p_status,
    'open_week', pg_temp.wk(p_week), 'started_at', pg_temp.at(p_week),
    'finished_at', case when p_status = 'finished' then pg_temp.at(p_week) end,
    'client_updated_at', pg_temp.at(p_week))
$$;
-- Человек с сериями: hits — попадания по сериям.
create function pg_temp.shooter(p_board text, p_member text, p_name text, p_hits int[])
returns jsonb language plpgsql as $$
declare
  v_entry uuid := gen_random_uuid();
  v_ends jsonb := '[]';
  i int;
begin
  for i in 1 .. coalesce(array_length(p_hits, 1), 0) loop
    v_ends := v_ends || jsonb_build_object('id', gen_random_uuid(), 'entry_id', v_entry,
      'round_no', 1, 'end_no', i, 'arrows', 5, 'hits', p_hits[i],
      'client_updated_at', pg_temp.at('W'));
  end loop;
  return jsonb_build_object(
    'entries', jsonb_build_array(jsonb_build_object('id', v_entry,
      'comp_id', pg_temp.w(p_board), 'member_user_id', pg_temp.w(p_member),
      'display_name', p_name, 'client_updated_at', pg_temp.at('W'))),
    'ends', v_ends);
end $$;
create function pg_temp.board_push(p_user text, p_board jsonb, p_shooters jsonb[])
returns text[] language plpgsql as $$
declare
  v_entries jsonb := '[]';
  v_ends jsonb := '[]';
  s jsonb;
begin
  foreach s in array p_shooters loop
    v_entries := v_entries || (s -> 'entries');
    v_ends := v_ends || (s -> 'ends');
  end loop;
  return pg_temp.reasons(pg_temp.push(p_user, jsonb_build_object(
    'comps', jsonb_build_array(p_board), 'comp_entries', v_entries, 'comp_ends', v_ends)));
end $$;
create function pg_temp.week(p_user text, p_week text) returns jsonb language sql as $$
  select pg_temp.call(p_user, format('public.open_round_week(%L)', pg_temp.wk(p_week))) $$;
create function pg_temp.row_of(p jsonb, p_user text) returns jsonb language sql as $$
  select r from jsonb_array_elements(p -> 'rows') r
   where r ->> 'nysana_no' = (select public.nysana_no_text(p.nysana_no) from public.person p
                               where p.id = tests.person_of(pg_temp.w(p_user)))
$$;

-- 1. Доска тура: формат и неделя проверяет сервер.
select is(pg_temp.board_push('lead', pg_temp.board('b1', 'W', 'finished'), array[
    pg_temp.shooter('b1', 'lead', 'Рахат', '{4,4,4,4,4}'),
    pg_temp.shooter('b1', 'a', 'Азамат', '{5,5,4,4,4}'),
    pg_temp.shooter('b1', 'b', 'Берик', '{4,4,4,4,4}'),
    pg_temp.shooter('b1', 'c', 'Сая', '{4,4,4,3,3}'),
    pg_temp.shooter('b1', 'd', 'Данияр', '{3,3,3,3,3}')]),
  '{}'::text[], 'a club member runs an open round board');
select is((select open_week from public.training_comp where id = pg_temp.w('b1')),
  pg_temp.wk('W'), 'the board keeps its week');
select is(pg_temp.reasons(pg_temp.push('a', jsonb_build_object('comps', jsonb_build_array(
    pg_temp.board('bad', 'W', 'qual', 6))))),
  '{open_week_invalid}'::text[], 'only the standard 5x5 format');
select is(pg_temp.reasons(pg_temp.push('a', jsonb_build_object('comps', jsonb_build_array(
    pg_temp.board('bad', 'W', 'qual') || jsonb_build_object('discipline_key', 'qalqan'))))),
  '{open_week_invalid}'::text[], 'only Zhamby');
select is(pg_temp.reasons(pg_temp.push('a', jsonb_build_object('comps', jsonb_build_array(
    pg_temp.board('bad', 'W', 'qual')
      || jsonb_build_object('open_week', pg_temp.wk('W') - 14,
                            'started_at', pg_temp.at('W')))))),
  '{open_week_invalid}'::text[], 'the week is the week the board started');
select is(pg_temp.reasons(pg_temp.push('lead', jsonb_build_object('comps', jsonb_build_array(
    pg_temp.board('b1', 'W', 'finished', 6))))),
  '{open_week_invalid}'::text[], 'no extra series on an open round board');
update public.training_comp set client_updated_at = client_updated_at where id = pg_temp.w('b1');
select throws_ok(format($$update public.training_comp set open_week = null where id = %L$$,
    pg_temp.w('b1')),
  'P0001', 'open_week_invalid', 'the week never changes');

-- 2. Таблица недели: места у мужчин и женщин отдельно, равные делят место,
-- без пола в таблицу не попасть.
select is(jsonb_array_length(pg_temp.week('a', 'W') -> 'rows'), 4, 'four rows in the week');
select is(array[(pg_temp.row_of(pg_temp.week('a', 'W'), 'a') ->> 'place')::int,
                (pg_temp.row_of(pg_temp.week('a', 'W'), 'lead') ->> 'place')::int,
                (pg_temp.row_of(pg_temp.week('a', 'W'), 'b') ->> 'place')::int,
                (pg_temp.row_of(pg_temp.week('a', 'W'), 'c') ->> 'place')::int],
  array[1, 2, 2, 1], 'ties share a place, women apart');
select is(pg_temp.week('a', 'W') -> 'me',
  jsonb_build_object('hits', 22, 'counted', true, 'reason', null, 'sex', 'm',
                     'place', 1, 'of', 3), 'my result, place and field');
select is(pg_temp.week('d', 'W') -> 'me' ->> 'reason', 'no_sex', 'no sex, no table');
select is(pg_temp.row_of(pg_temp.week('a', 'W'), 'a') ->> 'club', 'Жебе', 'the club is shown');
select ok((pg_temp.week('a', 'W') ->> 'club_shot')::boolean, 'my club has shot this week');
select ok(not (pg_temp.week('x', 'W') ->> 'club_shot')::boolean,
  'no club, nothing shot');

-- 3. Первая попытка: вторая доска недели не меняет результат.
select is(pg_temp.board_push('lead', pg_temp.board('b2', 'W', 'finished')
      || jsonb_build_object('started_at', pg_temp.at('W')::timestamptz + interval '1 hour'),
    array[pg_temp.shooter('b2', 'lead', 'Рахат', '{5,5,5,5,5}'),
          pg_temp.shooter('b2', 'a', 'Азамат', '{5,5,5,5,5}'),
          pg_temp.shooter('b2', 'b', 'Берик', '{5,5,5,5,5}')]),
  '{}'::text[], 'a second board in the same week');
select is((pg_temp.row_of(pg_temp.week('a', 'W'), 'a') ->> 'hits')::int, 22,
  'only the first attempt counts');

-- 4. Свидетели и незавершённая доска (прошлая неделя).
select is(pg_temp.board_push('c', pg_temp.board('b3', 'P', 'finished'), array[
    pg_temp.shooter('b3', 'c', 'Сая', '{5,5,5,5,5}'),
    pg_temp.shooter('b3', 'd', 'Данияр', '{5,5,5,5,5}')]),
  '{}'::text[], 'a board of two last week');
select is(pg_temp.week('c', 'P') -> 'me' ->> 'reason', 'few_witnesses',
  'fewer than three full results do not count');
select is(pg_temp.board_push('lead', pg_temp.board('b4', 'P', 'qual'), array[
    pg_temp.shooter('b4', 'lead', 'Рахат', '{1,1,1,1,1}'),
    pg_temp.shooter('b4', 'a', 'Азамат', '{2,2,2,2,2}'),
    pg_temp.shooter('b4', 'b', 'Берик', '{3,3,3,3}'),
    pg_temp.shooter('b4', 'e', 'Ербол', '{1,1,1,1,1}')]),
  '{}'::text[], 'an open board last week');
select is(pg_temp.week('a', 'P') -> 'me' ->> 'reason', 'not_finished',
  'an unfinished board does not count yet');

-- 5. Сезон: даты и число недель задаёт оператор.
select is(pg_temp.call('a', $$public.operator_open_round_seasons()$$) ->> 'state', '42501',
  'seasons are for the operator');
select ok(pg_temp.call('op', format($$public.operator_open_round_season_save(null, 'Сезон 2026–2027', %L, %L, 1)$$,
    pg_temp.wk('P'), pg_temp.wk('W') + 60)) ->> 'error' is null, 'the operator sets a season');
select is(pg_temp.call('op', format($$public.operator_open_round_season_save(null, 'Ещё', %L, %L, 3)$$,
    pg_temp.wk('W'), pg_temp.wk('W') + 90)) ->> 'error', 'season_overlap', 'seasons do not overlap');
update public.training_comp set status = 'finished', finished_at = now()
 where id = pg_temp.w('b4');
select is(array[(pg_temp.row_of(pg_temp.call('a', 'public.open_round_season()'), 'a') ->> 'points')::int,
                (pg_temp.row_of(pg_temp.call('a', 'public.open_round_season()'), 'a') ->> 'weeks')::int],
  array[22, 2], 'best one of two weeks');
select is(pg_temp.week('b', 'P') -> 'me' ->> 'reason', 'not_full', 'four series are not a result');

-- 6. Оператор снимает результат и возвращает.
select ok(pg_temp.call('op', format($$public.operator_open_round_exclude(%L, %L, true, 'жалоба')$$,
    pg_temp.w('b1'), pg_temp.w('a'))) ->> 'error' is null, 'the operator removes a result');
select is(pg_temp.week('a', 'W') -> 'me' ->> 'reason', 'excluded', 'a removed result');
select is((select r ->> 'exclusion_reason' from jsonb_array_elements(
             pg_temp.call('op', format('public.operator_open_round_week(%L)', pg_temp.wk('W'))) -> 'rows') r
            where r ->> 'user_id' = pg_temp.w('a')::text and (r ->> 'attempt')::int = 1),
  'жалоба', 'the operator sees why');
select ok(pg_temp.call('op', format($$public.operator_open_round_exclude(%L, %L, false)$$,
    pg_temp.w('b1'), pg_temp.w('a'))) ->> 'error' is null, 'and brings it back');

-- 7. Область клуба и кубок областей.
create function pg_temp.same_month() returns boolean language sql as $$
  select date_trunc('month', pg_temp.wk('P')) = date_trunc('month', pg_temp.wk('W')) $$;
select is(pg_temp.call('a', format($$public.club_set_region(%L, 'almaty')$$, pg_temp.w('club'))) ->> 'error',
  'club_not_head', 'only the head sets the region');
select is(pg_temp.call('lead', format($$public.region_cup(%L)$$, pg_temp.wk('W'))) -> 'visible',
  'false'::jsonb, 'the cup is hidden with fewer than three regions');
update public.club set region = 'astana' where id = pg_temp.w('club2');
update public.club set region = 'shymkent' where id = pg_temp.w('club3');
select is(pg_temp.call('lead', format($$public.club_set_region(%L, 'almaty')$$, pg_temp.w('club'))) ->> 'error',
  null, 'the head sets the region');
select is((select r -> 0 ->> 'region' from (select pg_temp.call('lead',
             'array(select to_jsonb(m) from public.my_clubs() m)') r) x),
  'almaty', 'my clubs show the region');
select is(pg_temp.call('lead', format($$public.club_set_region(%L, 'mars')$$, pg_temp.w('club'))) ->> 'error',
  'club_invalid', 'only known regions');
select is((select r -> 'rows' -> 0 from (select pg_temp.call('lead',
             format($$public.region_cup(%L)$$, pg_temp.wk('W'))) r) x),
  jsonb_build_object('region', 'almaty', 'place', 1,
    'people', 5 + case when pg_temp.same_month() then 1 else 0 end,
    'points', 5 + case when pg_temp.same_month() then 3 else 0 end,
    'top5_avg', 19.0),
  'one point per archer per week');

select * from finish();
rollback;
