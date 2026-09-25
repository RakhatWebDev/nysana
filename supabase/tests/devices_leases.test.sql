begin;
\ir _support/helpers.psql
select plan(18);

do $$ begin perform tests.world(); perform tests.force_start(tests.wid('s1')); end $$;

create function pg_temp.local(p_day int, p_time text, p_tz text default 'Asia/Almaty') returns timestamptz
language sql as $$ select ((current_date + p_day) + p_time::time)::timestamp at time zone p_tz $$;

-- срок аренды по дням турнира (22:00 + 2 ч, Asia/Almaty, три дня)
select is(nysana_private.lease_expiry(tests.wid('t'), pg_temp.local(0, '10:00')),
  pg_temp.local(0, '22:00') + interval '2 hours', 'daytime lease ends at day end plus grace');
select is(nysana_private.lease_expiry(tests.wid('t'), pg_temp.local(0, '23:00')),
  pg_temp.local(0, '22:00') + interval '2 hours', 'after day end, within grace — same deadline');
select is(nysana_private.lease_expiry(tests.wid('t'), pg_temp.local(1, '00:30')),
  pg_temp.local(1, '22:00') + interval '2 hours', 'after grace — the next competition day');
select is(nysana_private.lease_expiry(tests.wid('t'), pg_temp.local(3, '00:30')),
  null, 'no lease after the last day');
-- переход на летнее время: Europe/Berlin, 2027-03-28
update public.tournament set timezone = 'Europe/Berlin', starts_on = '2027-03-27', ends_on = '2027-03-29'
  where id = tests.wid('t');
select is(nysana_private.lease_expiry(tests.wid('t'), '2027-03-27T09:00:00Z'),
  '2027-03-27T23:00:00Z'::timestamptz, 'winter time: 22:00+01 + 2 h');
select is(nysana_private.lease_expiry(tests.wid('t'), '2027-03-28T09:00:00Z'),
  '2027-03-28T22:00:00Z'::timestamptz, 'summer time: 22:00+02 + 2 h');
update public.tournament set timezone = 'Asia/Almaty', starts_on = current_date, ends_on = current_date + 2
  where id = tests.wid('t');

-- устройство и начало работы
do $$ begin perform tests.login(tests.wid('u_j1'), '11111111-1111-4111-8111-111111111111'); end $$;
set local role authenticated;
do $$
begin
  perform tests.put('dev', public.register_device('tablet-1', 'android')::text);
  perform tests.put('web', public.register_device('laptop', 'web')::text);
end $$;
reset role;
select is((select session_id::text || ':' || platform from public.device where id = tests.val('dev')::uuid),
  '11111111-1111-4111-8111-111111111111:android', 'device keeps the auth session');
set local role authenticated;
do $$ begin perform tests.put('lease', public.start_work(tests.wid('t'), tests.val('dev')::uuid,
  '{"targets": [1]}', '0.1.0')::text); end $$;
reset role;
select is((tests.val('lease')::jsonb ->> 'expires_at')::timestamptz,
  nysana_private.lease_expiry(tests.wid('t'), now()), 'lease expiry is computed per lease');
select is((select scope from public.scoring_lease where id = (tests.val('lease')::jsonb ->> 'lease_id')::uuid),
  '{"targets": [1]}'::jsonb, 'lease scope is the requested scope');
set local role authenticated;
select throws_ok(format($f$select public.start_work(%L, %L, '{"targets": [2]}', '0.1.0')$f$,
    tests.wid('t'), tests.val('dev')), 'P0001', 'scope_not_assigned', 'a lease only inside the assignment');
select throws_ok(format($f$select public.start_work(%L, %L, '{}', '0.1.0')$f$,
    tests.wid('t'), tests.val('dev')), 'P0001', 'scope_not_assigned', 'a target judge cannot lease the whole tournament');
select throws_ok(format($f$select public.start_work(%L, %L, '{"targets": [1]}', '0.1.0')$f$,
    tests.wid('t'), tests.val('web')), 'P0001', 'not_enabled_in_v1', 'no web leases in v1');
select throws_ok(format($f$select public.start_work(%L, %L, '{"targets": [1]}', '0.0.9')$f$,
    tests.wid('t'), tests.val('dev')), 'P0001', 'core_version_too_old', 'old clients get no lease');
reset role;
do $$ begin perform tests.login(tests.wid('u_j2')); end $$;
set local role authenticated;
select throws_ok(format($f$select public.start_work(%L, %L, '{"targets": [2]}', '0.1.0')$f$,
    tests.wid('t'), tests.val('dev')), '42501', null, 'a device of another user');
reset role;

-- отзыв устройства директором: аренды и сессия
insert into auth.sessions (id, user_id) values ('11111111-1111-4111-8111-111111111111', tests.wid('u_j1'));
do $$ begin perform tests.login(tests.wid('u_director')); end $$;
set local role authenticated;
do $$ begin perform public.revoke_device(tests.val('dev')::uuid); end $$;
reset role;
select ok((select revoked_at is not null from public.device where id = tests.val('dev')::uuid)
      and (select bool_and(revoked_at is not null) from public.scoring_lease where device_id = tests.val('dev')::uuid)
      and not exists (select 1 from auth.sessions where id = '11111111-1111-4111-8111-111111111111'),
  'revoking a device revokes its leases and ends its session');

-- events_since: видимость по области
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

create function pg_temp.visible(p_user text) returns int language plpgsql as $$
declare n int;
begin
  perform tests.login(tests.wid(p_user));
  select count(*) into n from nysana_private.events_visible(tests.wid('t'), null, null,
    (pg_current_xact_id()::text::bigint + 1)::text::xid8, 1000) v
  where v.type = 'score.entered';
  return n;
end $$;
select is(pg_temp.visible('u_j1'), 1, 'judge 1 sees only target 1 scores');
select is(pg_temp.visible('u_hj'), 2, 'head judge sees all scores');
do $$ begin perform tests.login(tests.wid('u_j1')); end $$;
select is((select count(*)::int from public.events_since(tests.wid('t'))), 0,
  'events of an open transaction are above the horizon');

select * from finish();
rollback;
