begin;
\ir _support/helpers.psql
select plan(33);

-- Клуб (20261219000100): создание, вступление по коду с одобрением, роли,
-- выход, состав. Всё через функции; таблицы закрыты.
create temp table w (k text primary key, v uuid) on commit drop;
grant all on w to authenticated, anon;
insert into w values
  ('head', tests.new_user('head')), ('b', tests.new_user('b')),
  ('c', tests.new_user('c')), ('x', tests.new_user('x'));
-- Вошедший без Nysana ID: app_user без person.
insert into auth.users (id, email, aud, role)
  values ('00000000-0000-0000-0000-0000000000a1', 'noid@test.local', 'authenticated', 'authenticated');
insert into public.app_user (id) values ('00000000-0000-0000-0000-0000000000a1');
insert into w values ('noid', '00000000-0000-0000-0000-0000000000a1');
create function pg_temp.w(p text) returns uuid language sql as $$ select v from w where k = p $$;

-- Вызов от имени пользователя: SQL-текст выполняется под authenticated.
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

select is(pg_temp.err('noid', $$select public.club_create('Тест', 'Алматы')$$),
  'no_person', 'without a Nysana ID a club cannot be created');

create temp table club_id (v uuid) on commit drop;
grant all on club_id to authenticated;
insert into club_id
  select (pg_temp.as_user('head', $$select public.club_create('  Жебе  ', 'Алматы') as id$$) ->> 'id')::uuid;
create function pg_temp.club() returns uuid language sql as $$ select v from club_id $$;
create function pg_temp.code() returns text language sql as $$
  select join_code from public.club where id = pg_temp.club() $$;

select is((select name from public.club where id = pg_temp.club()), 'Жебе', 'the name is trimmed');
select is((select roles from public.club_member where club_id = pg_temp.club() and user_id = pg_temp.w('head')),
  '{head,leader}'::text[], 'the creator is head and leader');
select ok(pg_temp.code() ~ '^[A-Z2-9]{6}$', 'the club gets a six-character code');

select is(pg_temp.as_user('b', format($$select name, city from public.club_preview(%L)$$, lower(pg_temp.code()))),
  '{"name": "Жебе", "city": "Алматы"}'::jsonb, 'preview by code (any case) shows name and city only');

select is(pg_temp.err('b', $$select * from public.club_roster((select v from club_id))$$),
  'club_not_found', 'a non-member cannot read the roster');
select is(pg_temp.as_user('b', $$select count(*)::int as n from public.club$$) ->> 'n', '0',
  'a non-member cannot select the club');

select is(pg_temp.err('b', format($$select public.club_join(%L) as id$$, pg_temp.code())), null, 'b asks to join');
select is((select status from public.club_member where club_id = pg_temp.club() and user_id = pg_temp.w('b')),
  'pending', 'joining by code makes a pending request');
select is(pg_temp.err('noid', format($$select public.club_join(%L)$$, pg_temp.code())),
  'no_person', 'without a Nysana ID one cannot join');

select is(pg_temp.err('c', format($$select public.club_decide(%L, %L, true)$$, pg_temp.club(), pg_temp.w('b'))),
  'club_not_head', 'only the head decides');
select is((pg_temp.as_user('head', $$select count(*)::int as n from public.club_roster((select v from club_id)) where status = 'pending'$$) ->> 'n'),
  '1', 'the head sees the pending request');

select is(pg_temp.err('head', format($$select public.club_decide(%L, %L, true)$$, pg_temp.club(), pg_temp.w('b'))), null, 'the head accepts b');
select is((pg_temp.as_user('b', $$select count(*)::int as n from public.club_roster((select v from club_id))$$) ->> 'n'),
  '2', 'an accepted member reads the roster of active members');
select is((pg_temp.as_user('b', $$select count(*)::int as n from public.club$$) ->> 'n'), '1',
  'a member can select the club');
select is((pg_temp.as_user('b', $$select join_code from public.my_clubs()$$) ->> 'join_code'), null,
  'a plain member does not get the join code');

select is(pg_temp.err('head', format($$select public.club_set_roles(%L, %L, '{coach,head}')$$, pg_temp.club(), pg_temp.w('b'))), null, 'the head hands over head');
select is((select roles from public.club_member where club_id = pg_temp.club() and user_id = pg_temp.w('head')),
  '{leader}'::text[], 'handing over head removes it from the previous head');
select is((select roles from public.club_member where club_id = pg_temp.club() and user_id = pg_temp.w('b')),
  '{coach,head}'::text[], 'the new head has the given roles');

select is(pg_temp.err('b', format($$select public.club_leave(%L)$$, pg_temp.club())),
  'club_head_must_transfer', 'the head cannot leave without handing over');

select is(pg_temp.err('c', format($$select public.club_join(%L) as id$$, pg_temp.code())), null, 'c asks to join');
select is(pg_temp.err('b', format($$select public.club_decide(%L, %L, false)$$, pg_temp.club(), pg_temp.w('c'))), null, 'the new head declines c');
select is(pg_temp.err('c', format($$select public.club_join(%L)$$, pg_temp.code())),
  'club_removed', 'a declined person cannot request again');

insert into nysana_private.name_hide (person_id, hidden_by) values (tests.person_of(pg_temp.w('head')), pg_temp.w('x'));
select is((pg_temp.as_user('b', format($$select display_name, name_hidden from public.club_roster(%L) where user_id = %L$$,
             pg_temp.club(), pg_temp.w('head')))),
  '{"display_name": null, "name_hidden": true}'::jsonb, 'a hidden name is not given out');


-- Отклонённого возвращает руководитель.
select is(pg_temp.err('c', format($$select * from public.club_removed(%L)$$, pg_temp.club())),
  'club_not_head', 'only the head sees the removed');
select is((pg_temp.as_user('b', format($$select user_id::text as u from public.club_removed(%L)$$, pg_temp.club())) ->> 'u'),
  pg_temp.w('c')::text, 'the head sees the declined person');
select is(pg_temp.err('head', format($$select public.club_restore(%L, %L)$$, pg_temp.club(), pg_temp.w('c'))),
  'club_not_head', 'only the head brings back');
select is(pg_temp.err('b', format($$select public.club_restore(%L, %L)$$, pg_temp.club(), pg_temp.w('c'))),
  null, 'the head brings the person back');
select is((select status from public.club_member where club_id = pg_temp.club() and user_id = pg_temp.w('c')),
  'active', 'the person is a member again');

-- Код приглашения таблица не отдаёт.
select is(pg_temp.err('c', 'select join_code from public.club') like '%permission denied%', true,
  'the join code is not readable from the table');

-- Метка доски, которой нет, прав ведущего не даёт.
select is((pg_temp.as_user('c', format($$select public.training_push(jsonb_build_object('comps',
    jsonb_build_array(jsonb_build_object('id', gen_random_uuid(), 'club_id', %L::uuid, 'kind', 'comp',
      'origin_board_id', gen_random_uuid(), 'discipline_key', 'jamby', 'distance_m', 30, 'ends', 5,
      'arrows', 5, 'scoring', 'hits', 'bracket_size', 4, 'started_at', now(),
      'client_updated_at', now())))) -> 'rejected' -> 0 ->> 'reason' as r$$, pg_temp.club())) ->> 'r'),
  'club_not_leader', 'a competition from a board needs a real board');

-- Строка руководителя исчезла: руководит ведущий.
delete from public.club_member where club_id = pg_temp.club() and user_id = pg_temp.w('b');
select is((select user_id from public.club_member where club_id = pg_temp.club() and 'head' = any (roles)),
  pg_temp.w('head'), 'the leader takes over');
delete from public.club_member where club_id = pg_temp.club() and user_id = pg_temp.w('head');
select is((select user_id from public.club_member where club_id = pg_temp.club() and 'head' = any (roles)),
  pg_temp.w('c'), 'then the oldest member');

select * from finish();
rollback;
