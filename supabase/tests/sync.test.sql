begin;
\ir _support/helpers.psql
select plan(16);

-- Подпроект 4 (движок синхронизации), миграция 20260927000200_sync.sql.
do $$
declare v_admin uuid;
begin
  perform tests.world();
  perform tests.force_start(tests.wid('s1'));
  perform tests.put('ev', tests.ev('timer.stopped', '{}',
    jsonb_build_object('stage_id', tests.wid('s1')))::text);
  perform tests.put('d_time', tests.device(tests.wid('u_time'))::text);
  perform tests.put('lease', tests.lease(tests.wid('u_time'), tests.val('d_time')::uuid,
    jsonb_build_object('disciplines', jsonb_build_array(tests.wid('td'))))::text);
  v_admin := tests.new_user('u_org_admin');
  insert into public.org_membership (org_id, user_id, role) values (tests.wid('org'), v_admin, 'admin');
  perform tests.put('u_org_admin', v_admin::text);
end $$;

create function pg_temp.submit(p jsonb) returns jsonb
language sql as $$ select public.submit_events(jsonb_build_array(p)) -> 0 $$;
create function pg_temp.messages(p_event text) returns int
language sql as $$
  select count(*)::int from realtime.messages
  where topic = 't:' || tests.wid('t') || ':staff' and event = p_event
$$;

-- 2. Повтор несёт исходный статус; 3. каждый ответ несёт время сервера
do $$ begin perform tests.login(tests.wid('u_time')); end $$;
set local role authenticated;
select is(pg_temp.submit(tests.val('ev')::jsonb) ->> 'status', 'accepted', 'first send is accepted');
select is(pg_temp.submit(tests.val('ev')::jsonb) - 'server_now' - 'event_id',
  '{"status": "duplicate", "original_status": "accepted"}'::jsonb,
  'a resend by the same author carries the original status');
select ok((pg_temp.submit(tests.val('ev')::jsonb) ->> 'server_now')::timestamptz
            between now() - interval '1 minute' and clock_timestamp() + interval '1 second',
  'every result carries the server time');
-- событие, ушедшее в карантин (ручная выгрузка от главного судьи)
reset role;
do $$ begin perform tests.login(tests.wid('u_hj')); end $$;
set local role authenticated;
do $$
begin
  perform tests.put('q', tests.ev('timer.stopped', '{}', jsonb_build_object('stage_id', tests.wid('s1'),
    'source', 'manual_import', 'author_user_id', tests.wid('u_time'),
    'device_id', tests.val('d_time'), 'client_seq', 7))::text);
end $$;
select is(pg_temp.submit(tests.val('q')::jsonb) ->> 'status', 'quarantined',
  'a manual import goes to quarantine');
reset role;
-- тот же конверт досылает само устройство — повтор с исходным статусом карантина
do $$ begin perform tests.login(tests.wid('u_time')); end $$;
set local role authenticated;
select is(pg_temp.submit((tests.val('q')::jsonb - 'author_user_id')
            || jsonb_build_object('source', 'device', 'lease_id', tests.val('lease')))
            - 'server_now' - 'event_id',
  '{"status": "duplicate", "original_status": "quarantined", "original_reason": "manual_import"}'::jsonb,
  'the device resending an event already imported by the head judge is a duplicate with its status');
reset role;
-- посторонний не узнаёт ничего
do $$ begin perform tests.login(tests.wid('u_j1')); end $$;
set local role authenticated;
select is(pg_temp.submit(tests.val('ev')::jsonb || jsonb_build_object('author_user_id', tests.wid('u_j1')))
            - 'server_now' - 'event_id',
  '{"status": "duplicate_mismatch"}'::jsonb,
  'another author gets duplicate_mismatch with no original status');
select is(nysana_private.own_event_status((tests.val('ev')::jsonb ->> 'event_id')::uuid), null,
  'own_event_status reveals nothing for an event of another author');
reset role;

-- 1. Сигналы служебного канала
select is(pg_temp.messages('lease'), 0, 'no lease signal before a revocation');
update public.scoring_lease set revoked_at = now() where id = tests.val('lease')::uuid;
select is(pg_temp.messages('lease'), 1, 'revoking a lease signals the staff channel');
select is((select payload - 'id' - 'lease_id' - 'device_id' - 'person_id' from realtime.messages
           where topic = 't:' || tests.wid('t') || ':staff' and event = 'lease'),
  '{"kind": "lease", "revoked": true}'::jsonb, 'the lease signal carries ids only');
update public.scoring_lease set expires_at = expires_at + interval '1 hour' where id = tests.val('lease')::uuid;
select is(pg_temp.messages('lease'), 1, 'other lease updates send no signal');
do $$
begin
  perform tests.put('assign_before', pg_temp.messages('assignment')::text);
  perform tests.assign(tests.wid('t'), tests.wid('u_none'), 'secretary');
end $$;
select is(pg_temp.messages('assignment') - tests.val('assign_before')::int, 1,
  'a new assignment signals the staff channel');
select is((select payload - 'id' from realtime.messages
           where topic = 't:' || tests.wid('t') || ':staff' and event = 'assignment'
             and payload ->> 'person_id' = tests.person_of(tests.wid('u_none'))::text),
  jsonb_build_object('kind', 'assignment', 'person_id', tests.person_of(tests.wid('u_none'))),
  'the assignment signal carries the person only');

-- 4. Ключ выгрузки у организации
do $$ begin perform tests.login(tests.val('u_org_admin')::uuid); end $$;
set local role authenticated;
update public.organization set export_public_key = 'MTIzNDU2Nzg5MDEyMzQ1Njc4OTAxMjM0NTY3ODkwMTI='
  where id = tests.wid('org');
reset role;
select is((select export_public_key from public.organization where id = tests.wid('org')),
  'MTIzNDU2Nzg5MDEyMzQ1Njc4OTAxMjM0NTY3ODkwMTI=', 'the organisation admin sets the export key');
select ok(exists (select 1 from public.config_audit where table_name = 'organization'
                  and 'export_public_key' = any (changed_columns)),
  'the key change is audited');
do $$ begin perform tests.login(tests.wid('u_hj')); end $$;
set local role authenticated;
update public.organization set export_public_key = null where id = tests.wid('org');
reset role;
select isnt((select export_public_key from public.organization where id = tests.wid('org')), null,
  'a head judge cannot change the export key');

select * from finish();
rollback;
