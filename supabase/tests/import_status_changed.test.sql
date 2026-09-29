begin;
\ir _support/helpers.psql
select plan(4);

-- Подпроект 5 (ответ 5c): роль импорта может записать entry.status_changed
-- (несостоявшийся финал — dns обоих финалистов на этапе сетки), но только в
-- своём турнире в режиме импорта; живой турнир отвечает отказом.
do $$
begin
  perform tests.world();
  perform tests.world('b');
  update public.tournament set import_owned = true,
    settings = settings || '{"import_mode": true}' where id = tests.wid('t', 'b');
  perform tests.force_start(tests.wid('s1', 'b'));
  perform tests.force_start(tests.wid('s1'));
  perform tests.login(tests.wid('u_hj', 'b'));
end $$;

set local role nysana_import;
select is(tests.sub(tests.ev('entry.status_changed', jsonb_build_object(
    'entry_id', tests.wid('e1', 'b'), 'status', 'dns', 'reason_code', 'legacy_final_not_played'),
    jsonb_build_object('stage_id', tests.wid('s1', 'b'), 'source', 'legacy_import',
      'client_recorded_at', '2026-09-11T10:00:00Z'), 'b')),
  'accepted', 'legacy import may record entry.status_changed in its import-mode tournament');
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
