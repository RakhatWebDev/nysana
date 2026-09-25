begin;
\ir _support/helpers.psql
select plan(39);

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
-- ревью раунда 1, #4: null или неразбираемая версия — тоже core_version_too_old
select throws_ok(format($f$select public.start_work(%L, %L, '{"targets": [1]}', %L)$f$,
    tests.wid('t'), tests.val('dev'), null), 'P0001', 'core_version_too_old',
  'a missing core version is treated as too old');
select throws_ok(format($f$select public.start_work(%L, %L, '{"targets": [1]}', '1.x.0')$f$,
    tests.wid('t'), tests.val('dev')), 'P0001', 'core_version_too_old',
  'an unparsable core version is treated as too old, not a raw error');
reset role;
update public.tournament set starts_on = current_date - 5, ends_on = current_date - 3
  where id = tests.wid('t');
set local role authenticated;
select throws_ok(format($f$select public.start_work(%L, %L, '{"targets": [1]}', '0.1.0')$f$,
    tests.wid('t'), tests.val('dev')), 'P0001', 'tournament_ended',
  'a tournament past its lease window refuses new leases');
reset role;
update public.tournament set starts_on = current_date, ends_on = current_date + 2
  where id = tests.wid('t');
do $$ begin perform tests.login(tests.wid('u_j2')); end $$;
set local role authenticated;
select throws_ok(format($f$select public.start_work(%L, %L, '{"targets": [2]}', '0.1.0')$f$,
    tests.wid('t'), tests.val('dev')), '42501', null, 'a device of another user');
reset role;

-- ревью раунда 1, #2: устаревшая (истёкшая) аренда не даёт персоналу турнира
-- прав над устройством — только владелец или оператор платформы
do $$
begin
  perform tests.put('d5', tests.device(tests.wid('u_j1'))::text);
  perform tests.put('lease5', tests.lease(tests.wid('u_j1'), tests.val('d5')::uuid,
    '{"targets": [1]}', '1 second')::text);
end $$;
do $$ begin perform tests.login(tests.wid('u_director')); end $$;
set local role authenticated;
select throws_ok(format($f$select public.revoke_device(%L)$f$, tests.val('d5')),
  '42501', null, 'device revoke authority ignores an already-expired lease');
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

-- ревью раунда 1, #2/#3: отзыв аренды — по её собственному турниру, не по
-- любой аренде того же устройства
do $$ begin perform tests.world('b'); end $$;
do $$ begin perform tests.login(tests.wid('u_j1')); end $$;
set local role authenticated;
do $$
begin
  perform tests.put('dev2', public.register_device('tablet-2', 'android')::text);
  perform tests.put('lease2', public.start_work(tests.wid('t'), tests.val('dev2')::uuid,
    '{"targets": [1]}', '0.1.0')::text);
end $$;
reset role;
do $$ begin perform tests.login(tests.wid('u_j2')); end $$;
set local role authenticated;
select throws_ok(format($f$select public.revoke_device(%L)$f$, tests.val('dev2')),
  '42501', null, 'a plain judge cannot revoke another user''s device');
select throws_ok(format($f$select public.revoke_lease(%L)$f$,
    tests.val('lease2')::jsonb ->> 'lease_id'), '42501', null,
  'a plain judge cannot revoke another user''s lease');
reset role;
do $$ begin perform tests.login(tests.wid('u_director', 'b')); end $$;
set local role authenticated;
select throws_ok(format($f$select public.revoke_device(%L)$f$, tests.val('dev2')),
  '42501', null, 'staff of another tournament cannot revoke this device');
select throws_ok(format($f$select public.revoke_lease(%L)$f$,
    tests.val('lease2')::jsonb ->> 'lease_id'), '42501', null,
  'staff of another tournament cannot revoke this lease');
reset role;
do $$ begin perform tests.login(tests.wid('u_j1')); end $$;
set local role authenticated;
do $$ begin perform public.revoke_lease((tests.val('lease2')::jsonb ->> 'lease_id')::uuid); end $$;
reset role;
select ok((select revoked_at is not null from public.scoring_lease
           where id = (tests.val('lease2')::jsonb ->> 'lease_id')::uuid),
  'the lease owner can revoke their own lease');

do $$ begin perform tests.login(tests.wid('u_j1')); end $$;
set local role authenticated;
do $$
begin
  perform tests.put('dev4', public.register_device('tablet-4', 'android')::text);
  perform tests.put('lease4', public.start_work(tests.wid('t'), tests.val('dev4')::uuid,
    '{"targets": [1]}', '0.1.0')::text);
end $$;
reset role;
do $$ begin perform tests.login(tests.wid('u_hj')); end $$;
set local role authenticated;
do $$ begin perform public.revoke_lease((tests.val('lease4')::jsonb ->> 'lease_id')::uuid); end $$;
reset role;
select ok((select revoked_at is not null from public.scoring_lease
           where id = (tests.val('lease4')::jsonb ->> 'lease_id')::uuid),
  'staff of the lease''s own tournament can revoke it (quarantine.resolve)');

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

-- Весь тест — одна открытая транзакция pgTAP: настоящий events_since (его
-- горизонт — pg_snapshot_xmin текущего снимка) не увидит ничего из неё же.
-- Для проверки самой видимости events_visible вызывается напрямую с
-- горизонтом искусственно за текущей транзакцией (как и раньше).
create function pg_temp.hz() returns xid8 language sql as $$
  select (pg_current_xact_id()::text::bigint + 1)::text::xid8
$$;
create function pg_temp.visible(p_user text) returns int language plpgsql as $$
declare n int;
begin
  perform tests.login(tests.wid(p_user));
  select count(*) into n from nysana_private.events_visible(tests.wid('t'), null, null,
    pg_temp.hz(), 1000) v
  where v.type = 'score.entered';
  return n;
end $$;
select is(pg_temp.visible('u_j1'), 1, 'judge 1 sees only target 1 scores');
select is(pg_temp.visible('u_hj'), 2, 'head judge sees all scores');
do $$ begin perform tests.login(tests.wid('u_j1')); end $$;
select is((select count(*)::int from public.events_since(tests.wid('t'))), 0,
  'events of an open transaction are above the horizon');
select is((select count(*)::int from public.events_since(tests.wid('t', 'b'))), 0,
  'a foreign tournament id answers empty, like a non-existent one');
set local role authenticated;
select throws_ok(format($f$select count(*) from public.events_since(%L, null, null, -1)$f$,
    tests.wid('t')), '22023', null, 'a negative limit is refused');
reset role;

-- ревью раунда 1, #1: событие, принятое из карантина, получает курсор по
-- решающему quarantine.resolved, а не по своей исходной (уже пройденной
-- клиентом) позиции
do $$
begin
  perform tests.put('d6', tests.device(tests.wid('u_j1'))::text);
  perform tests.put('stale6', tests.lease(tests.wid('u_j1'), tests.val('d6')::uuid,
    '{"targets": [1]}', '30 seconds')::text);
end $$;
do $$ begin perform tests.login(tests.wid('u_j1')); end $$;
set local role authenticated;
do $$ begin perform tests.put('qz', tests.submit(tests.ev('score.entered', jsonb_build_object('subject',
    jsonb_build_object('subject', 'end', 'entry_id', tests.wid('e2'), 'end', 2),
    'value', '{"kind": "total", "total": 6}'::jsonb),
  jsonb_build_object('stage_id', tests.wid('s1'), 'device_id', tests.val('d6'),
    'lease_id', tests.val('stale6')))) ->> 'event_id'); end $$;
reset role;
select is((select ingest_status::text from public.event_log where event_id = tests.val('qz')::uuid),
  'quarantined', 'a score under an already-expired lease is quarantined, not accepted');
do $$ begin perform tests.login(tests.wid('u_j1')); end $$;
select is((select count(*)::int from nysana_private.events_visible(tests.wid('t'), null, null,
    pg_temp.hz(), 1000) v where v.event_id = tests.val('qz')::uuid),
  0, 'the quarantined event is not returned while pending');

-- курсор "уже прочитано" — на следующем видимом событии после карантинного
do $$ begin perform tests.login(tests.wid('u_j1')); end $$;
set local role authenticated;
do $$ begin perform tests.put('after1', tests.submit(tests.ev('score.entered', jsonb_build_object('subject',
    jsonb_build_object('subject', 'end', 'entry_id', tests.wid('e1'), 'end', 5),
    'value', '{"kind": "total", "total": 5}'::jsonb),
  jsonb_build_object('stage_id', tests.wid('s1')))) ->> 'event_id'); end $$;
reset role;
create function pg_temp.mark(p_key text, p_event text) returns void language plpgsql as $$
declare v record;
begin
  select tx_id, seq into v from nysana_private.events_visible(tests.wid('t'), null, null,
    pg_temp.hz(), 1000000) where event_id = p_event::uuid;
  perform tests.put(p_key || '_tx', v.tx_id);
  perform tests.put(p_key || '_seq', v.seq::text);
end $$;
do $$ begin perform tests.login(tests.wid('u_hj')); end $$;
select pg_temp.mark('after1', tests.val('after1'));

-- глава судейства принимает карантинное событие
do $$ begin perform tests.login(tests.wid('u_hj')); end $$;
set local role authenticated;
do $$ begin perform tests.submit(tests.ev('quarantine.resolved',
  jsonb_build_object('outcome', 'accept', 'event_ids', jsonb_build_array(tests.val('qz'))))); end $$;
reset role;
do $$ begin perform tests.login(tests.wid('u_j1')); end $$;
select is((select count(*)::int from nysana_private.events_visible(tests.wid('t'),
    tests.val('after1_tx')::xid8, tests.val('after1_seq')::bigint, pg_temp.hz(), 1000) v
  where v.event_id = tests.val('qz')::uuid),
  1, 'accepting it out of quarantine makes it arrive when paging from the old cursor');
do $$ begin perform tests.login(tests.wid('u_hj')); end $$;
select pg_temp.mark('qz', tests.val('qz'));

-- ревью раунда 1, #6: пагинация, включая страницы, где ни один кандидат не
-- виден вызывающему (маркер продвигает курсор, чтобы не пересканировать их)
do $$ begin perform tests.login(tests.wid('u_j1')); end $$;
set local role authenticated;
do $$ begin perform tests.put('v1', tests.submit(tests.ev('score.entered', jsonb_build_object('subject',
    jsonb_build_object('subject', 'end', 'entry_id', tests.wid('e1'), 'end', 6),
    'value', '{"kind": "total", "total": 5}'::jsonb),
  jsonb_build_object('stage_id', tests.wid('s1')))) ->> 'event_id'); end $$;
reset role;
do $$ begin perform tests.login(tests.wid('u_j2')); end $$;
set local role authenticated;
do $$
begin
  perform tests.put('n1', tests.submit(tests.ev('score.entered', jsonb_build_object('subject',
      jsonb_build_object('subject', 'end', 'entry_id', tests.wid('e3'), 'end', 3),
      'value', '{"kind": "total", "total": 5}'::jsonb),
    jsonb_build_object('stage_id', tests.wid('s1')))) ->> 'event_id');
  perform tests.put('n2', tests.submit(tests.ev('score.entered', jsonb_build_object('subject',
      jsonb_build_object('subject', 'end', 'entry_id', tests.wid('e4'), 'end', 2),
      'value', '{"kind": "total", "total": 5}'::jsonb),
    jsonb_build_object('stage_id', tests.wid('s1')))) ->> 'event_id');
end $$;
reset role;
do $$ begin perform tests.login(tests.wid('u_j1')); end $$;
set local role authenticated;
do $$ begin perform tests.put('v2', tests.submit(tests.ev('score.entered', jsonb_build_object('subject',
    jsonb_build_object('subject', 'end', 'entry_id', tests.wid('e2'), 'end', 3),
    'value', '{"kind": "total", "total": 5}'::jsonb),
  jsonb_build_object('stage_id', tests.wid('s1')))) ->> 'event_id'); end $$;
reset role;

-- страница 1 (limit 1) с курсора qz: следующее видимое событие судье 1 — v1
do $$
declare v record;
begin
  perform tests.login(tests.wid('u_j1'));
  select event_id, tx_id, seq into v from nysana_private.events_visible(tests.wid('t'),
    tests.val('qz_tx')::xid8, tests.val('qz_seq')::bigint, pg_temp.hz(), 1);
  perform tests.put('p1_event', coalesce(v.event_id::text, ''));
  perform tests.put('p1_tx', v.tx_id);
  perform tests.put('p1_seq', v.seq::text);
end $$;
select is(tests.val('p1_event'), tests.val('v1'), 'paging one at a time returns the next visible event first');

-- страница 2: следующий кандидат (n1) невидим судье 1 — приходит только маркер
do $$
declare v record;
begin
  perform tests.login(tests.wid('u_j1'));
  select event_id, tx_id, seq into v from nysana_private.events_visible(tests.wid('t'),
    tests.val('p1_tx')::xid8, tests.val('p1_seq')::bigint, pg_temp.hz(), 1);
  perform tests.put('p2_event', coalesce(v.event_id::text, ''));
  perform tests.put('p2_tx', v.tx_id);
  perform tests.put('p2_seq', v.seq::text);
end $$;
select is(tests.val('p2_event'), '',
  'a page with nothing visible still returns an advanced cursor, not a real event');
select cmp_ok(tests.val('p2_seq')::bigint, '>', tests.val('p1_seq')::bigint,
  'the marker cursor is strictly past the previous page');

-- страница 3: следующий кандидат (n2) тоже невидим — курсор снова продвигается
do $$
declare v record;
begin
  perform tests.login(tests.wid('u_j1'));
  select event_id, tx_id, seq into v from nysana_private.events_visible(tests.wid('t'),
    tests.val('p2_tx')::xid8, tests.val('p2_seq')::bigint, pg_temp.hz(), 1);
  perform tests.put('p3_event', coalesce(v.event_id::text, ''));
  perform tests.put('p3_tx', v.tx_id);
  perform tests.put('p3_seq', v.seq::text);
end $$;
select is(tests.val('p3_event'), '',
  'the cursor keeps advancing past further invisible events, never rescanning them');
select cmp_ok(tests.val('p3_seq')::bigint, '>', tests.val('p2_seq')::bigint,
  'each poll moves strictly past the last one, even without visible rows');

-- страница 4: наконец видимое событие (v2)
do $$
declare v record;
begin
  perform tests.login(tests.wid('u_j1'));
  select event_id, tx_id, seq into v from nysana_private.events_visible(tests.wid('t'),
    tests.val('p3_tx')::xid8, tests.val('p3_seq')::bigint, pg_temp.hz(), 1000);
  perform tests.put('p4_event', coalesce(v.event_id::text, ''));
end $$;
select is(tests.val('p4_event'), tests.val('v2'),
  'the next page (from the advanced cursor) returns the following visible event');

select * from finish();
rollback;
