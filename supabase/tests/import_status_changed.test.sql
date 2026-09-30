begin;
\ir _support/helpers.psql
select plan(6);

-- Подпроект 5 (ответ 5c): роль импорта может записать entry.status_changed
-- (несостоявшийся финал — dns обоих финалистов на этапе сетки), но только в
-- своём турнире в режиме импорта, только dns и только на этапе сетки;
-- живой турнир отвечает отказом.
do $$
begin
  perform tests.world();
  perform tests.world('b');
  update public.tournament set import_owned = true,
    settings = settings || '{"import_mode": true}' where id = tests.wid('t', 'b');
  perform tests.force_start(tests.wid('s1', 'b'));
  perform tests.force_start(tests.wid('s2', 'b'));
  perform tests.force_start(tests.wid('s1'));
  perform tests.login(tests.wid('u_hj', 'b'));
end $$;

create function pg_temp.legacy_status(p_stage text, p_status text) returns text
language sql as $$
  select tests.sub(tests.ev('entry.status_changed', jsonb_build_object(
    'entry_id', tests.wid('e1', 'b'), 'status', p_status,
    'reason_code', 'legacy_final_not_played'),
    jsonb_build_object('stage_id', tests.wid(p_stage, 'b'), 'source', 'legacy_import',
      'client_recorded_at', '2026-09-11T10:00:00Z'), 'b'))
$$;

set local role nysana_import;
select is(pg_temp.legacy_status('s2', 'dns'), 'accepted',
  'legacy import may record dns on a bracket stage of its import-mode tournament');
select is(pg_temp.legacy_status('s2', 'withdrawn'), 'rejected:legacy_status_not_dns',
  'any other status from legacy import is refused');
select is(pg_temp.legacy_status('s1', 'dns'), 'rejected:legacy_status_not_elimination',
  'dns on a qualification stage from legacy import is refused');
select is(tests.sub(tests.ev('entry.status_changed', jsonb_build_object(
    'entry_id', tests.wid('e1'), 'status', 'dns', 'reason_code', 'legacy_final_not_played'),
    jsonb_build_object('stage_id', tests.wid('s1'), 'source', 'legacy_import',
      'client_recorded_at', '2026-09-11T10:00:00Z'))),
  'rejected:legacy_source_mismatch', 'a live tournament refuses it from the import role');
reset role;

do $$ begin perform tests.login(tests.wid('u_hj')); end $$;
set local role authenticated;
select is(tests.sub(tests.ev('entry.status_changed', jsonb_build_object(
    'entry_id', tests.wid('e1'), 'status', 'dns', 'reason_code', 'legacy_final_not_played'),
    jsonb_build_object('stage_id', tests.wid('s1'), 'source', 'legacy_import',
      'client_recorded_at', '2026-09-11T10:00:00Z'))),
  'rejected:legacy_source_mismatch', 'a live tournament refuses a legacy source from staff too');
reset role;

select is((select legacy_import_allowed from public.event_payload_schema
           where type = 'entry.status_changed'),
  true, 'catalog v3: entry.status_changed is allowed for legacy import');

select * from finish();
rollback;
