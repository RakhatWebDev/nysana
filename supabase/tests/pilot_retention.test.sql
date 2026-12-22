begin;
\ir _support/helpers.psql
select plan(8);

-- «Возвращаются ли» (20270113000100): телефоны по неделе первого запуска.
create temp table w (k text primary key, v uuid) on commit drop;
grant all on w to authenticated, anon;
insert into w values
  ('a', tests.new_user('a')), ('op', tests.new_user('op')),
  ('i1', gen_random_uuid()), ('i2', gen_random_uuid()),
  ('i3', gen_random_uuid()), ('i4', gen_random_uuid()), ('old', gen_random_uuid());
insert into public.platform_staff (user_id, role) select v, 'operator' from w where k = 'op';
create function pg_temp.w(p text) returns uuid language sql as $$ select v from w where k = p $$;
create function pg_temp.monday(p_back int) returns date language sql as $$
  select date_trunc('week', now() at time zone 'Asia/Almaty')::date - 7 * p_back $$;
-- Событие в середине недели, что была p_back недель назад.
create function pg_temp.ev(p text, p_back int, p_kind text, p_name text) returns void
language sql as $$
  insert into nysana_private.pilot_event (install_id, kind, name, app_version, platform, at)
  values (pg_temp.w(p), p_kind, p_name, '1', 'android',
          (pg_temp.monday(p_back) + time '12:00') at time zone 'Asia/Almaty') $$;

-- Пять недель назад впервые открыли i1 и i2, давний телефон — девять назад.
select pg_temp.ev('i1', 5, 'screen', '/');
select pg_temp.ev('i2', 5, 'event', 'training_finished');
select pg_temp.ev('old', 9, 'screen', '/');
select pg_temp.ev('old', 5, 'screen', '/');
-- Через неделю вернулись оба, записал один (дважды); через две — никто;
-- через четыре — один, без тренировки.
select pg_temp.ev('i1', 4, 'event', 'training_finished');
select pg_temp.ev('i1', 4, 'event', 'training_finished');
select pg_temp.ev('i2', 4, 'screen', '/');
select pg_temp.ev('i1', 1, 'screen', '/');
-- Прошлая и эта неделя: возвращаться ещё рано.
select pg_temp.ev('i3', 1, 'screen', '/');
select pg_temp.ev('i3', 0, 'screen', '/');
select pg_temp.ev('i4', 0, 'screen', '/');

select tests.login(pg_temp.w('a'));
set local role authenticated;
select throws_ok($$ select public.operator_pilot_retention() $$, '42501', 'not_authorized',
  'an archer cannot read it');
reset role;
set local role anon;
select throws_ok($$ select public.operator_pilot_retention() $$, '42501', null,
  'a guest cannot call it');
reset role;

select tests.login(pg_temp.w('op'));
set local role authenticated;
create temp table r on commit drop as select public.operator_pilot_retention() as j;
select is((select jsonb_agg(c ->> 'week') from r, jsonb_array_elements(j) c),
  jsonb_build_array(pg_temp.monday(0), pg_temp.monday(1), pg_temp.monday(5)),
  'cohorts by first week, newest first; the old phone is not new');
select is((select j -> 2 ->> 'size' from r), '2', 'two phones five weeks ago');
select is((select j -> 2 -> 'back' from r),
  '[{"after": 1, "active": 2, "trained": 1},
    {"after": 2, "active": 0, "trained": 0},
    {"after": 4, "active": 1, "trained": 0}]'::jsonb,
  'who of the same phones came back after 1, 2 and 4 weeks');
select is((select j -> 1 -> 'back' from r), '[]'::jsonb,
  'a week that is not over yet is not reported');
select is((select j -> 0 -> 'back' from r), '[]'::jsonb, 'this week: too early');
select is(jsonb_array_length(public.operator_pilot_retention(1)), 1, 'one week asked');
reset role;

select * from finish();
rollback;
