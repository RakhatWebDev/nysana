begin;
\ir _support/helpers.psql
select plan(5);

do $$ begin perform tests.world(); perform tests.login(tests.wid('u_hj')); end $$;
set local role authenticated;
select is(tests.sub(tests.ev('stage.validated', '{"x": 1}',
    jsonb_build_object('stage_id', tests.wid('s1')))),
  'rejected:payload_schema', 'extra field is refused by pg_jsonschema');
select is(tests.sub(tests.ev('appeal.filed',
    '{"appeal_id": "00000000-0000-7000-8000-000000000001",
      "protest_id": "00000000-0000-7000-8000-000000000002"}')),
  'rejected:not_enabled_in_v1', 'appeals are off in v1');
do $$
begin
  perform tests.put('bad', tests.ev('no.such_type')::text);
  perform tests.submit(tests.val('bad')::jsonb);
end $$;
reset role;
select is(
  (select ingest_status::text || ':' || ingest_reason from public.event_log
    where event_id = (tests.val('bad')::jsonb ->> 'event_id')::uuid),
  'rejected:unknown_type', 'content rejections are stored with their reason');

update public.tournament set import_owned = true,
  settings = settings || '{"import_mode": true}' where id = tests.wid('t');
set local role nysana_import;
select is(tests.sub(tests.ev('stage.legacy_certified', '{}',
    jsonb_build_object('stage_id', tests.wid('s1'), 'source', 'legacy_import'))),
  'rejected:client_recorded_at_required', 'legacy events need the old system time');
select is(tests.sub(tests.ev('timer.stopped', '{}',
    jsonb_build_object('stage_id', tests.wid('s1'), 'source', 'legacy_import',
                       'client_recorded_at', '2026-09-11T10:00:00Z'))),
  'rejected:not_allowed_for_legacy_import', 'import writes only its allowed types');
reset role;

select * from finish();
rollback;
