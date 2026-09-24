begin;
\ir _support/helpers.psql
select plan(29);

select has_table('public', t, 'table ' || t) from unnest(array[
  'event_log', 'quarantine_outcome', 'live_timer', 'protest_case',
  'ingest_rate', 'draw_ticket', 'event_payload_schema', 'event_type_rule',
  'proj_stage_status', 'proj_unit_score', 'proj_standing', 'proj_match',
  'proj_bracket_slot', 'proj_final_ranking', 'proj_team_standing',
  'proj_protest', 'worker_cursor', 'worker_lease', 'recompute_job',
  'broadcast_state'
]) t;

select has_column('public', 'event_log', c, 'event_log.' || c) from unnest(array[
  'tx_id', 'side', 'level', 'uploaded_by', 'effective_at']) c;
select has_column('public', 'proj_standing', 'seed', 'proj_standing.seed');

select is((select epoch from public.worker_lease), 0::bigint, 'worker lease starts at epoch 0');

do $$ begin perform tests.world(); end $$;
insert into public.event_log (event_id, tournament_id, org_id, author_user_id,
  author_person_id, source, type, payload, payload_hash, effective_at, ingest_status)
values (gen_random_uuid(), tests.wid('t'), tests.wid('org'), tests.wid('u_hj'),
  tests.person_of(tests.wid('u_hj')), 'device', 'timer.stopped', '{}', '\x00',
  now(), 'accepted');
select throws_ok('update public.event_log set payload = ''{"x": 1}''',
  'P0001', null, 'event_log rows cannot be updated');
select throws_ok('delete from public.event_log', 'P0001', null,
  'event_log rows cannot be deleted');

select * from finish();
rollback;
