begin;
\ir _support/helpers.psql
select plan(25);

-- Расписание клуба (20261223000100): правят руководитель и ведущий, читают
-- активные члены, отмена одного дня, «мои расписания» для напоминаний.
create temp table w (k text primary key, v uuid) on commit drop;
grant all on w to authenticated, anon;
insert into w values
  ('head', tests.new_user('head')), ('lead', tests.new_user('lead')),
  ('b', tests.new_user('b')), ('x', tests.new_user('x'));
create function pg_temp.w(p text) returns uuid language sql as $$ select v from w where k = p $$;

create function pg_temp.as_user(p_user text, p_sql text) returns jsonb language plpgsql as $$
declare r jsonb;
begin
  perform tests.login(pg_temp.w(p_user));
  set local role authenticated;
  execute 'select to_jsonb(t) from (' || p_sql || ') t' into r;
  reset role;
  return r;
exception when others then
  reset role;
  return jsonb_build_object('error', sqlerrm);
end $$;
create function pg_temp.err(p_user text, p_sql text) returns text language sql as $$
  select pg_temp.as_user(p_user, p_sql) ->> 'error'
$$;

-- Клуб: head создаёт, lead (ведущий) и b (член) вступают.
create temp table k (n text primary key, v uuid) on commit drop;
grant all on k to authenticated;
insert into k
  select 'club', (pg_temp.as_user('head', $$select public.club_create('Жебе', 'Алматы') as id$$) ->> 'id')::uuid;
create function pg_temp.club() returns uuid language sql as $$ select v from k where n = 'club' $$;
create function pg_temp.code() returns text language sql as $$
  select join_code from public.club where id = pg_temp.club() $$;
select is(pg_temp.err('lead', format($$select public.club_join(%L) as id$$, pg_temp.code())), null, 'lead asks to join');
select is(pg_temp.err('b', format($$select public.club_join(%L) as id$$, pg_temp.code())), null, 'b asks to join');
select is(pg_temp.err('head', format($$select public.club_decide(%L, %L, true) as ok$$, pg_temp.club(), pg_temp.w('lead'))), null, 'lead accepted');
select is(pg_temp.err('head', format($$select public.club_decide(%L, %L, true) as ok$$, pg_temp.club(), pg_temp.w('b'))), null, 'b accepted');
select is(pg_temp.err('head', format($$select public.club_set_roles(%L, %L, '{leader}') as ok$$, pg_temp.club(), pg_temp.w('lead'))), null, 'lead becomes a leader');

select is(pg_temp.err('b', format($$select public.club_schedule_save(%L, null, '{2,4}', '19:00', 'Манеж', '') as id$$, pg_temp.club())),
  'club_not_lead', 'a plain member cannot edit the schedule');
select is(pg_temp.err('x', format($$select public.club_schedule_save(%L, null, '{2,4}', '19:00', 'Манеж', '') as id$$, pg_temp.club())),
  'club_not_lead', 'a non-member cannot edit the schedule');

insert into k
  select 's1', (pg_temp.as_user('head', format($$select public.club_schedule_save(%L, null, '{4,2,2}', '19:00', '  Манеж ', 'Жамбы 30 м') as id$$, pg_temp.club())) ->> 'id')::uuid;
create function pg_temp.s1() returns uuid language sql as $$ select v from k where n = 's1' $$;
select isnt(pg_temp.s1(), null, 'the head adds a schedule row');
select is((select weekdays from public.club_schedule where id = pg_temp.s1()), '{2,4}'::smallint[],
  'weekdays are sorted and deduplicated');
select is((select place from public.club_schedule where id = pg_temp.s1()), 'Манеж', 'the place is trimmed');

select is(pg_temp.err('lead', format($$select public.club_schedule_save(%L, null, '{6}', '10:30', '', '') as id$$, pg_temp.club())),
  null, 'a leader adds a schedule row too');
select is(pg_temp.err('head', format($$select public.club_schedule_save(%L, null, '{}', '10:30', '', '') as id$$, pg_temp.club())),
  'club_invalid', 'no weekdays is invalid');
select is(pg_temp.err('head', format($$select public.club_schedule_save(%L, null, '{8}', '10:30', '', '') as id$$, pg_temp.club())),
  'club_invalid', 'weekday 8 is invalid');
select is(pg_temp.err('head', format($$select public.club_schedule_save(%L, null, '{1}', '25:00', '', '') as id$$, pg_temp.club())),
  'club_invalid', 'a bad time is invalid');

select is(pg_temp.as_user('b', format($$select jsonb_array_length(public.club_schedule(%L)) as n$$, pg_temp.club())) ->> 'n',
  '2', 'a member reads the schedule');
select is(pg_temp.as_user('b', format($$select public.club_schedule(%L) -> 0 ->> 'start_time' as hm$$, pg_temp.club())) ->> 'hm',
  '10:30', 'rows come ordered by time, as HH:MI');
select is(pg_temp.err('x', format($$select public.club_schedule(%L)$$, pg_temp.club())),
  'club_not_found', 'a non-member cannot read the schedule');

-- Отмена одного дня: ближайший вторник (isodow 2) не раньше завтра.
create function pg_temp.next_tue() returns date language sql as $$
  select d::date from generate_series(current_date + 1, current_date + 7, '1 day') d
   where extract(isodow from d) = 2 limit 1 $$;
select is(pg_temp.err('b', format($$select public.club_schedule_skip(%L, %L, %L, true)$$, pg_temp.club(), pg_temp.s1(), pg_temp.next_tue())),
  'club_not_lead', 'a plain member cannot cancel a day');
select is(pg_temp.err('head', format($$select public.club_schedule_skip(%L, %L, %L, true)$$, pg_temp.club(), pg_temp.s1(), pg_temp.next_tue() + 1)),
  'club_invalid', 'a day that is not a training day cannot be cancelled');
select is(pg_temp.err('head', format($$select public.club_schedule_skip(%L, %L, %L, true)$$, pg_temp.club(), pg_temp.s1(), pg_temp.next_tue())),
  null, 'the head cancels the next Tuesday');
select is(pg_temp.as_user('b', $$select public.my_club_schedules() as s$$) -> 's'
            -> 1 -> 'skips' ->> 0,
  to_char(pg_temp.next_tue(), 'YYYY-MM-DD'), 'members see the cancelled day in my_club_schedules');
select is(pg_temp.as_user('b', $$select public.my_club_schedules() -> 0 ->> 'club_name' as n$$) ->> 'n',
  'Жебе', 'my_club_schedules carries the club name');

-- Ушедший член больше не получает расписание.
select is(pg_temp.err('b', format($$select public.club_leave(%L) as ok$$, pg_temp.club())), null, 'b leaves the club');
select is(pg_temp.as_user('b', $$select jsonb_array_length(public.my_club_schedules()) as n$$) ->> 'n',
  '0', 'after leaving the club its schedule is gone');

select is(pg_temp.err('head', format($$select public.club_schedule_delete(%L, %L)$$, pg_temp.club(), pg_temp.s1())),
  null, 'the head deletes a row (and its cancelled days)');

select * from finish();
rollback;
