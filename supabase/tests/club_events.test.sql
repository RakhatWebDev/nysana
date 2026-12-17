begin;
\ir _support/helpers.psql
select plan(30);

-- События и объявления клуба (20261230000300): события ведут глава и
-- ведущий, объявления пишут ещё и тренеры, читают активные члены,
-- «Иду / Не иду», одно закреплённое объявление, обезличивание.
create temp table w (k text primary key, v uuid) on commit drop;
grant all on w to authenticated, anon;
insert into w values
  ('head', tests.new_user('head')), ('lead', tests.new_user('lead')),
  ('coach', tests.new_user('coach')), ('b', tests.new_user('b')), ('x', tests.new_user('x'));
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

-- Клуб: head создаёт; lead (ведущий), coach (тренер) и b (член) вступают.
create temp table k (n text primary key, v uuid) on commit drop;
grant all on k to authenticated;
insert into k
  select 'club', (pg_temp.as_user('head', $$select public.club_create('Жебе', 'Алматы') as id$$) ->> 'id')::uuid;
create function pg_temp.club() returns uuid language sql as $$ select v from k where n = 'club' $$;
create function pg_temp.k(p text) returns uuid language sql as $$ select v from k where n = p $$;
create function pg_temp.code() returns text language sql as $$
  select join_code from public.club where id = pg_temp.club() $$;
do $$
declare u text;
begin
  foreach u in array array['lead', 'coach', 'b'] loop
    perform pg_temp.as_user(u, format($q$select public.club_join(%L) as id$q$, pg_temp.code()));
    perform pg_temp.as_user('head', format($q$select public.club_decide(%L, %L, true) as ok$q$, pg_temp.club(), pg_temp.w(u)));
  end loop;
  perform pg_temp.as_user('head', format($q$select public.club_set_roles(%L, %L, '{leader}') as ok$q$, pg_temp.club(), pg_temp.w('lead')));
  perform pg_temp.as_user('head', format($q$select public.club_set_roles(%L, %L, '{coach}') as ok$q$, pg_temp.club(), pg_temp.w('coach')));
end $$;
select is((select count(*)::int from public.club_member where club_id = pg_temp.club() and status = 'active'),
  4, 'four active members');

-- События.
create function pg_temp.ev(p_extra text) returns text language sql as $$
  select format($j$select public.club_event_save(%L::jsonb) as id$j$,
    jsonb_build_object('club_id', pg_temp.club(), 'kind', 'tournament', 'title', '  Кубок клуба ',
      'starts_at', (now() + interval '3 days')::text, 'place', 'Манеж',
      'packing', jsonb_build_array('Лук', ' ', 'Стрелы 12')) || p_extra::jsonb)
$$;
select is(pg_temp.err('b', pg_temp.ev('{}')), 'club_not_lead', 'a plain member cannot add an event');
select is(pg_temp.err('coach', pg_temp.ev('{}')), 'club_not_lead', 'a coach cannot add an event');
select is(pg_temp.err('x', pg_temp.ev('{}')), 'club_not_lead', 'a non-member cannot add an event');
insert into k select 'e1', (pg_temp.as_user('head', pg_temp.ev('{}')) ->> 'id')::uuid;
select isnt(pg_temp.k('e1'), null, 'the head adds an event');
select is((select title from public.club_event where id = pg_temp.k('e1')), 'Кубок клуба', 'the title is trimmed');
select is((select packing from public.club_event where id = pg_temp.k('e1')), '{Лук,"Стрелы 12"}'::text[],
  'empty packing lines are dropped');
select is(pg_temp.err('lead', pg_temp.ev('{"kind": "camp", "title": "Сборы"}')), null, 'a leader adds an event too');
select is(pg_temp.err('head', pg_temp.ev('{"kind": "party"}')), 'club_invalid', 'an unknown kind is invalid');
select is(pg_temp.err('head', pg_temp.ev('{"title": " "}')), 'club_invalid', 'an empty title is invalid');
select is(pg_temp.err('head', pg_temp.ev(jsonb_build_object('ends_at', (now() - interval '1 day')::text)::text)),
  'club_invalid', 'an end before the start is invalid');
select is(pg_temp.err('head', pg_temp.ev('{"starts_at": "завтра"}')), 'club_invalid', 'a bad date is invalid');

select is(pg_temp.as_user('b', format($$select count(*)::int as n from public.club_events(%L)$$, pg_temp.club())) ->> 'n',
  '2', 'a member reads the club events');
select is(pg_temp.err('x', format($$select count(*) from public.club_events(%L)$$, pg_temp.club())),
  'club_not_found', 'a non-member cannot read the club events');
select is(pg_temp.as_user('b', $$select e ->> 'club_name' as n from public.my_club_events() e limit 1$$) ->> 'n',
  'Жебе', 'my_club_events carries the club name');

-- «Иду / Не иду».
select is(pg_temp.err('b', format($$select public.club_event_rsvp(%L, true)$$, pg_temp.k('e1'))), null, 'b is going');
select is(pg_temp.err('coach', format($$select public.club_event_rsvp(%L, false)$$, pg_temp.k('e1'))), null, 'the coach is not going');
select is(pg_temp.err('x', format($$select public.club_event_rsvp(%L, true)$$, pg_temp.k('e1'))),
  'club_event_not_found', 'a non-member cannot answer');
select is((pg_temp.as_user('b', format($$select e from public.club_events(%L) e where e ->> 'id' = %L$$, pg_temp.club(), pg_temp.k('e1'))) -> 'e')
            - 'id'::text - 'club_id' - 'starts_at' - 'ends_at' - 'created_at' - 'updated_at' - 'title' - 'place'
            - 'note' - 'packing' - 'kind' - 'club_name' - 'cancelled_at',
  '{"my_going": true, "going": 1, "not_going": 1, "can_edit": false}'::jsonb,
  'the event carries my answer and the counts');
select is(pg_temp.as_user('head', format($$select count(*)::int as n from public.club_event_people(%L)$$, pg_temp.k('e1'))) ->> 'n',
  '2', 'the people list has both answers');

-- Отмена и удаление.
select is(pg_temp.err('b', format($$select public.club_event_cancel(%L, true)$$, pg_temp.k('e1'))),
  'club_event_not_found', 'a plain member cannot cancel an event');
select is(pg_temp.err('lead', format($$select public.club_event_cancel(%L, true)$$, pg_temp.k('e1'))), null, 'a leader cancels it');
select isnt((select cancelled_at from public.club_event where id = pg_temp.k('e1')), null, 'the event is marked cancelled');
select is(pg_temp.err('head', format($$select public.club_event_delete(%L)$$, pg_temp.k('e1'))), null, 'the head deletes it');
select is(pg_temp.as_user('b', format($$select count(*)::int as n from public.club_events(%L)$$, pg_temp.club())) ->> 'n',
  '1', 'a deleted event is gone');

-- Объявления: одно закреплённое.
select is(pg_temp.err('b', format($$select public.club_post_save(%L, null, 'Привет', false) as id$$, pg_temp.club())),
  'club_not_lead', 'a plain member cannot post');
insert into k select 'p1', (pg_temp.as_user('coach', format($$select public.club_post_save(%L, null, 'Сбор в 9', true) as id$$, pg_temp.club())) ->> 'id')::uuid;
insert into k select 'p2', (pg_temp.as_user('head', format($$select public.club_post_save(%L, null, 'Взносы до пятницы', true) as id$$, pg_temp.club())) ->> 'id')::uuid;
select is((select array_agg(id order by id) from public.club_post where club_id = pg_temp.club() and pinned),
  array[pg_temp.k('p2')], 'pinning a new post unpins the old one');
select is(pg_temp.as_user('b', format($$select body from public.club_posts(%L) limit 1$$, pg_temp.club())) ->> 'body',
  'Взносы до пятницы', 'the pinned post comes first');

-- Обезличивание: ответы удаляются, объявление остаётся без автора.
update auth.users set deleted_at = now() where id = pg_temp.w('coach');
select is((select count(*)::int from public.club_event_rsvp where user_id = pg_temp.w('coach')), 0,
  'a deleted account loses its answers');
select is((select author_id from public.club_post where id = pg_temp.k('p1')), null,
  'its posts stay without an author');

select * from finish();
rollback;
