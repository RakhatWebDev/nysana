begin;
\ir _support/helpers.psql
select plan(33);

do $$
declare v_rate uuid;
begin
  perform tests.world();
  perform tests.world('b');
  perform tests.put('ev', tests.ev('timer.stopped', '{}',
    jsonb_build_object('stage_id', tests.wid('s1')))::text);
  perform tests.put('d1', tests.device(tests.wid('u_time'))::text);
  perform tests.put('d2', tests.device(tests.wid('u_j2'))::text);
  v_rate := tests.new_user('u_rate');
  perform tests.assign(tests.wid('t'), v_rate, 'timekeeper',
    jsonb_build_object('disciplines', jsonb_build_array(tests.wid('td'))));
  perform tests.put('u_rate', v_rate::text);
end $$;

do $$ begin perform tests.login(tests.wid('u_time')); end $$;
set local role authenticated;

select is(tests.sub(tests.val('ev')::jsonb), 'accepted', 'well-identified event is accepted');
select is(tests.sub(tests.val('ev')::jsonb), 'duplicate', 'exact resend is a duplicate');
select is(tests.sub(tests.val('ev')::jsonb || '{"payload": {"x": 1}}'), 'duplicate_mismatch',
  'same event_id with another payload is a mismatch');

-- Review Focus 2: повтор пачки, первая часть которой уже записана
select is(
  (select jsonb_agg(r ->> 'status') from jsonb_array_elements(public.submit_events(jsonb_build_array(
     tests.val('ev')::jsonb,
     tests.ev('timer.stopped', '{}', jsonb_build_object('stage_id', tests.wid('s1'))),
     tests.ev('timer.stopped', '{}', jsonb_build_object('stage_id', tests.wid('s1')))))) r),
  '["duplicate", "accepted", "accepted"]'::jsonb,
  'a resent batch keeps stored events and accepts the rest');

-- личность раньше содержимого; причины не раскрывают чужой турнир
select is(tests.sub(tests.ev('timer.stopped', '{}',
    jsonb_build_object('author_user_id', tests.wid('u_j1')))),
  'rejected:not_authorized', 'cannot write as another user');
select is(tests.sub(tests.ev('timer.stopped') || jsonb_build_object('tournament_id', gen_random_uuid())),
  'rejected:not_authorized', 'unknown tournament');
select is(
  tests.submit(tests.ev('no.such_type', '{"junk": true}',
    '{"event_id": "00000000-0000-7000-8000-000000000001"}', 'b')),
  tests.submit(tests.ev('timer.stopped') || '{"event_id": "00000000-0000-7000-8000-000000000001",
                                              "tournament_id": "00000000-0000-7000-8000-00000000abcd"}'),
  'foreign and non-existent tournaments get the same answer, even for a garbage payload');
select is(tests.sub(tests.ev('timer.stopped', '{}', '{"source": "legacy_import"}')),
  'rejected:legacy_source_mismatch', 'legacy source from a normal user');
select is(tests.sub(tests.ev('timer.stopped', '{}', '{"event_id": "nope"}')),
  'rejected:malformed_envelope', 'malformed envelope');
select is(tests.sub(tests.ev('timer.stopped', jsonb_build_object('x', repeat('a', 17000)))),
  'rejected:payload_too_large', 'payload over 16 KB');
reset role;

do $$ begin perform tests.login(tests.wid('u_hj')); end $$;
set local role authenticated;
select is(tests.sub(tests.ev('timer.stopped', '{}', jsonb_build_object('device_id', tests.val('d1')))),
  'rejected:not_authorized', 'device of another user');
reset role;

do $$ begin perform tests.login(tests.wid('u_none')); end $$;
set local role authenticated;
select is(tests.sub(tests.ev('no.such_type')), 'rejected:not_authorized',
  'a user without an assignment gets not_authorized before any content check');
reset role;

do $$
declare v uuid := gen_random_uuid();
begin
  insert into auth.users (id, email, aud, role)
  values (v, 'np-' || v || '@test.local', 'authenticated', 'authenticated');
  insert into public.app_user (id) values (v);
  perform tests.login(v);
end $$;
set local role authenticated;
select is(tests.sub(tests.ev('timer.stopped')), 'rejected:no_person', 'user without a person');
reset role;

select is((select count(*)::int from public.event_log
           where tournament_id in (tests.wid('t'), tests.wid('t', 'b'))),
  3, 'identity, size and malformed rejections leave no rows');

-- устройство и аренда
do $$
declare v_scope jsonb := jsonb_build_object('disciplines', jsonb_build_array(tests.wid('td')));
begin
  perform tests.put('lease_ok', tests.lease(tests.wid('u_time'), tests.val('d1')::uuid, v_scope)::text);
  perform tests.put('lease_other', tests.lease(tests.wid('u_j2'), tests.val('d2')::uuid,
    '{"targets": [2]}')::text);
  perform tests.put('lease_expired', tests.lease(tests.wid('u_time'), tests.val('d1')::uuid,
    v_scope, '30 seconds')::text);
  perform tests.login(tests.wid('u_time'));
end $$;
set local role authenticated;
select is(tests.sub(tests.ev('timer.stopped', '{}', jsonb_build_object('stage_id', tests.wid('s1'),
    'device_id', tests.val('d1'), 'lease_id', tests.val('lease_other')))),
  'rejected:not_authorized', 'lease of another person');
select is(tests.sub(tests.ev('timer.stopped', '{}', jsonb_build_object('stage_id', tests.wid('s1'),
    'device_id', tests.val('d1'), 'lease_id', tests.val('lease_expired'), 'client_seq', 1))),
  'quarantined:lease_expired', 'expired lease goes to quarantine');
select is(tests.sub(tests.ev('timer.stopped', '{}', jsonb_build_object('stage_id', tests.wid('s1'),
    'device_id', tests.val('d1'), 'lease_id', tests.val('lease_ok'), 'client_seq', 2,
    'client_recorded_at', now() - interval '1 day'))),
  'quarantined:client_time_out_of_lease', 'device clock before the lease was issued');
select is(tests.sub(tests.ev('timer.stopped', '{}', jsonb_build_object('stage_id', tests.wid('s1'),
    'device_id', tests.val('d1'), 'lease_id', tests.val('lease_ok'), 'client_seq', 2))),
  'duplicate_mismatch', 'the same (device_id, client_seq) with another event_id');
reset role;
update public.device set revoked_at = now() - interval '1 second' where id = tests.val('d1')::uuid;
set local role authenticated;
select is(tests.sub(tests.ev('timer.stopped', '{}', jsonb_build_object('stage_id', tests.wid('s1'),
    'device_id', tests.val('d1'), 'lease_id', tests.val('lease_ok'), 'client_seq', 3))),
  'quarantined:device_revoked', 'revoked device goes to quarantine');
reset role;

-- ручная выгрузка очереди (§6.8)
do $$ begin perform tests.login(tests.wid('u_hj')); end $$;
set local role authenticated;
select is(tests.sub(tests.ev('timer.stopped', '{}', jsonb_build_object('stage_id', tests.wid('s1'),
    'source', 'manual_import', 'author_user_id', tests.wid('u_time'),
    'device_id', tests.val('d1'), 'client_seq', 10))),
  'quarantined:manual_import', 'head judge uploads a judge queue into quarantine');
select is(tests.sub(tests.ev('timer.stopped', '{}', jsonb_build_object('stage_id', tests.wid('s1'),
    'source', 'manual_import', 'author_user_id', tests.wid('u_none'), 'client_seq', 12))),
  'rejected:not_authorized', 'manual upload names an author who is not a tournament member');
reset role;
do $$ begin perform tests.login(tests.wid('u_j2')); end $$;
set local role authenticated;
select is(tests.sub(tests.ev('timer.stopped', '{}', jsonb_build_object('stage_id', tests.wid('s1'),
    'source', 'manual_import', 'author_user_id', tests.wid('u_time'), 'client_seq', 11))),
  'rejected:not_authorized', 'manual upload needs quarantine.resolve');
reset role;

-- хеш повтора не зависит от TimeZone сессии
do $$
begin
  perform tests.login(tests.wid('u_time'));
  perform tests.put('ev_tz', tests.ev('timer.stopped', '{}', jsonb_build_object(
    'stage_id', tests.wid('s1'), 'client_recorded_at', '2026-09-11T10:00:00.123456Z'))::text);
  perform tests.put('forged', gen_random_uuid()::text);
end $$;
set local role authenticated;
select is(tests.sub(tests.val('ev_tz')::jsonb), 'accepted', 'event with a device clock is accepted');
set local timezone = 'Asia/Almaty';
select is(tests.sub(tests.val('ev_tz')::jsonb), 'duplicate',
  'the same envelope under another session TimeZone is a duplicate');
reset timezone;

-- серверные столбцы задаёт приём, а не клиент
insert into public.event_log (seq, event_id, tournament_id, org_id, stage_id, level,
  uploaded_by, author_user_id, source, type, payload, payload_hash, effective_at, ingest_status)
values (1, tests.val('forged')::uuid, tests.wid('t'), tests.wid('org'), tests.wid('s1'), 'unit',
  tests.wid('u_hj'), tests.wid('u_time'), 'device', 'timer.stopped', '{}', decode('', 'hex'), now(), 'accepted');
reset role;
select is(
  (select jsonb_build_object('seq_forged', seq = 1, 'uploaded_by', uploaded_by, 'level', level,
            'status', ingest_status)
   from public.event_log where event_id = tests.val('forged')::uuid),
  jsonb_build_object('seq_forged', false, 'uploaded_by', null, 'level', 'stage', 'status', 'accepted'),
  'forged seq, level and uploaded_by are replaced by the ingest');

-- Review Focus 1: лимит частоты, затем следующее окно (свежий пользователь u_rate).
update public.platform_setting set value = '2' where key = 'ingest_rate_per_user';
do $$ begin perform tests.login(tests.val('u_rate')::uuid); end $$;
set local role authenticated;
do $$
begin
  perform tests.put('rate', public.submit_events(jsonb_build_array(
    tests.ev('timer.stopped', '{}', jsonb_build_object('stage_id', tests.wid('s1'))),
    tests.ev('timer.stopped', '{}', jsonb_build_object('stage_id', tests.wid('s1'))),
    tests.ev('timer.stopped', '{}', jsonb_build_object('stage_id', tests.wid('s1')))))::text);
end $$;
select is(
  (select jsonb_agg(x ->> 'status') from jsonb_array_elements(tests.val('rate')::jsonb) x),
  '["accepted", "accepted", "retry"]'::jsonb,
  'over the user limit the event gets retry');
select ok((tests.val('rate')::jsonb -> 2 ->> 'retry_after_ms')::int between 1 and 60000,
  'retry carries retry_after_ms');
reset role;
select is((select count(*)::int from public.event_log
           where event_id = (tests.val('rate')::jsonb -> 2 ->> 'event_id')::uuid),
  0, 'rate-limited event is not stored');
update public.ingest_rate set window_start = window_start - interval '1 minute';
set local role authenticated;
select is(tests.sub(tests.ev('timer.stopped', '{}', jsonb_build_object('stage_id', tests.wid('s1')))),
  'accepted', 'next window accepts again');
reset role;

-- импорт: stage.legacy_certified на начатом этапе импортного турнира
update public.tournament set import_owned = true,
  settings = settings || '{"import_mode": true}' where id = tests.wid('t', 'b');
do $$
begin
  perform tests.force_start(tests.wid('s1', 'b'));
  perform tests.login(tests.wid('u_hj', 'b'));
end $$;
set local role nysana_import;
select is(tests.sub(tests.ev('stage.legacy_certified', '{}', jsonb_build_object(
    'stage_id', tests.wid('s1', 'b'), 'source', 'legacy_import',
    'client_recorded_at', '2026-09-11T10:00:00Z'), 'b')),
  'accepted', 'import role writes legacy events into its import-mode tournament');
select is(tests.sub(tests.ev('stage.legacy_certified', '{}', jsonb_build_object(
    'stage_id', tests.wid('s1'), 'source', 'legacy_import',
    'client_recorded_at', '2026-09-11T10:00:00Z'))),
  'rejected:legacy_source_mismatch', 'import role outside import mode');
reset role;
select is((select effective_at from public.event_log
           where tournament_id = tests.wid('t', 'b') and source = 'legacy_import'),
  '2026-09-11T10:00:00Z'::timestamptz, 'legacy effective_at is client_recorded_at');

select throws_ok('select public.submit_events((select jsonb_agg(x) from generate_series(1, 101) x))',
  '22023', null, 'batch over 100 events is refused');

select * from finish();
rollback;
