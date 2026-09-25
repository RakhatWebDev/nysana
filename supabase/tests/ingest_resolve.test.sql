begin;
\ir _support/helpers.psql
select plan(34);

do $$
begin
  perform tests.world();
  perform tests.world('b');
  perform tests.force_start(tests.wid('s1'));
  perform tests.force_start(tests.wid('s2'));
end $$;

create function pg_temp.res(p_env jsonb, p_world text default 'a') returns jsonb
language sql as $$ select nysana_private.ingest_resolve(tests.row(p_env, p_world)) $$;
create function pg_temp.st(p_env jsonb) returns text
language sql as $$
  select nysana_private.ingest_structure(tests.row(p_env), '{}'::jsonb)
$$;
create function pg_temp.endsub(p_entry uuid, p_end int default 1) returns jsonb
language sql as $$ select jsonb_build_object('subject', 'end', 'entry_id', p_entry, 'end', p_end) $$;

-- этап и турнир
select is(pg_temp.res(jsonb_build_object('type', 'stage.validated', 'stage_id', tests.wid('s1', 'b'))) ->> 'reject',
  'unknown_entity', 'a stage of another tournament is unknown');
select is(pg_temp.res(jsonb_build_object('type', 'stage.validated', 'stage_id', gen_random_uuid())) ->> 'reject',
  'unknown_entity', 'a non-existent stage is unknown, the same way');
select is(pg_temp.res(jsonb_build_object('type', 'quarantine.resolved', 'stage_id', tests.wid('s1'))) ->> 'reject',
  'unknown_entity', 'tournament-level events carry no stage');
select is(pg_temp.res(jsonb_build_object('type', 'rules.approve',
    'payload', jsonb_build_object('tournament_discipline_id', tests.wid('td', 'b')))) ->> 'reject',
  'unknown_entity', 'a discipline of another tournament is unknown');
select is(pg_temp.res(jsonb_build_object('type', 'rules.approve',
    'payload', jsonb_build_object('tournament_discipline_id', tests.wid('td')))),
  '{"level": "tournament"}'::jsonb, 'own discipline resolves at tournament level');

-- единицы
select is(pg_temp.res(jsonb_build_object('type', 'score.entered', 'stage_id', tests.wid('s1'),
    'payload', jsonb_build_object('subject', pg_temp.endsub(tests.wid('e1'), 3)))) - 'stage_id',
  jsonb_build_object('stage_kind', 'qualification', 'level', 'unit', 'unit_kind', 'end',
    'unit_seq', 3, 'unit_entry_id', tests.wid('e1'), 'side', 1, 'entry_id', tests.wid('e1'),
    'unit_id', null),
  'end subject resolves to an end unit (side 1)');
select is(pg_temp.res(jsonb_build_object('type', 'score.entered', 'stage_id', tests.wid('s1'),
    'payload', jsonb_build_object('subject', pg_temp.endsub(tests.wid('e1', 'b'))))) ->> 'reject',
  'not_in_stage_field', 'an entry outside the stage field');
select is(pg_temp.res(jsonb_build_object('type', 'score.entered', 'stage_id', tests.wid('s2'),
    'payload', jsonb_build_object('subject', pg_temp.endsub(tests.wid('e1'))))) ->> 'reject',
  'unknown_entity', 'an end subject on an elimination stage');
select is(pg_temp.res(jsonb_build_object('type', 'score.entered', 'stage_id', tests.wid('s2'),
    'payload', jsonb_build_object('subject', jsonb_build_object('subject', 'round',
      'match_id', tests.match_id(tests.wid('s2'), 'main', 1, 1), 'round', 2,
      'side', 2, 'entry_id', tests.wid('e4'))))) - 'stage_id' - 'stage_kind',
  jsonb_build_object('level', 'unit', 'unit_kind', 'round', 'unit_seq', 2,
    'match_id', tests.match_id(tests.wid('s2'), 'main', 1, 1), 'side', 2,
    'entry_id', tests.wid('e4'), 'unit_id', null),
  'round subject resolves to the round unit and its side');
select is(pg_temp.res(jsonb_build_object('type', 'score.entered', 'stage_id', tests.wid('s2'),
    'payload', jsonb_build_object('subject', jsonb_build_object('subject', 'round',
      'match_id', gen_random_uuid(), 'round', 1, 'side', 1, 'entry_id', tests.wid('e1'))))) ->> 'reject',
  'unknown_entity', 'unknown match');
select is(pg_temp.res(jsonb_build_object('type', 'score.entered', 'stage_id', tests.wid('s1', 'b'),
    'payload', jsonb_build_object('subject', pg_temp.endsub(tests.wid('e1', 'b'))) ), 'b') ->> 'reject',
  'stage_not_started', 'scores on a stage that has not started');
select is(pg_temp.res(jsonb_build_object('type', 'match.completed', 'stage_id', tests.wid('s2'),
    'payload', jsonb_build_object('match_id', tests.match_id(tests.wid('s2'), 'main', 1, 1)))) ->> 'unit_kind',
  'match', 'match-level events get the match-level unit');
select is(pg_temp.res(jsonb_build_object('type', 'match.completed', 'stage_id', tests.wid('s2'),
    'payload', jsonb_build_object('match_id', tests.match_id(tests.wid('s2'), 'main', 1, 1)))) ->> 'unit_seq',
  '0', 'match-level unit has seq 0');
select is(pg_temp.res(jsonb_build_object('type', 'entry.status_changed', 'stage_id', tests.wid('s1'),
    'payload', jsonb_build_object('entry_id', tests.wid('e1', 'b'), 'status', 'dns', 'reason_code', 'x'))) ->> 'reject',
  'not_in_stage_field', 'status change for an entry outside the field');
select is(pg_temp.res(jsonb_build_object('type', 'tie.resolved', 'stage_id', tests.wid('s1'),
    'payload', jsonb_build_object('groups', jsonb_build_array(jsonb_build_object(
      'group_key', 'tb:0,1', 'members', jsonb_build_array(tests.wid('e1'), tests.wid('e1', 'b')),
      'order', jsonb_build_array(tests.wid('e1', 'b'), tests.wid('e1')),
      'method', 'protocol', 'reason_code', 'x'))))) ->> 'reject',
  'not_in_stage_field', 'tie group members must be in the field');
select is(pg_temp.res(jsonb_build_object('type', 'score.entered', 'stage_id', tests.wid('s1'),
    'source', 'paper', 'on_behalf_of_person_id', gen_random_uuid(),
    'payload', jsonb_build_object('subject', pg_temp.endsub(tests.wid('e1'))))) ->> 'reject',
  'unknown_entity', 'unknown on-behalf person');
select is(pg_temp.res(jsonb_build_object('type', 'protest.decision_signed', 'stage_id', tests.wid('s1'),
    'payload', jsonb_build_object('protest_id', gen_random_uuid(), 'outcome', 'upheld'))) ->> 'reject',
  'unknown_entity', 'decision on an unknown protest');

-- цели исправлений
do $$
declare v_unit uuid;
begin
  insert into public.result_unit (stage_id, tournament_id, kind, entry_id, seq)
  values (tests.wid('s1'), tests.wid('t'), 'end', tests.wid('e1'), 1) returning id into v_unit;
  perform tests.put('score', tests.raw_event('score.entered', tests.wid('s1'),
    jsonb_build_object('level', 'unit', 'unit_id', v_unit, 'side', 1))::text);
  perform tests.put('score_s2', tests.raw_event('score.entered', tests.wid('s2'),
    jsonb_build_object('level', 'unit'))::text);
  perform tests.put('rejected', tests.raw_event('score.entered', tests.wid('s1'),
    '{"ingest_status": "rejected", "level": "unit"}')::text);
  perform tests.put('tie', tests.raw_event('tie.resolved', tests.wid('s1'))::text);
  perform tests.put('annul', tests.raw_event('score.voided', tests.wid('s1'),
    jsonb_build_object('supersedes_event_id', tests.val('tie')))::text);
  perform tests.put('completed', tests.raw_event('match.completed', tests.wid('s2'),
    '{"level": "match"}')::text);
  perform tests.put('unit', v_unit::text);
end $$;

create function pg_temp.fix(p_type text, p_target text, p_stage text default 's1') returns jsonb
language sql as $$
  select pg_temp.res(jsonb_build_object('type', p_type, 'stage_id', tests.wid(p_stage),
    'supersedes_event_id', coalesce(tests.val(p_target), gen_random_uuid()::text)))
$$;
do $$ begin perform tests.put('none', gen_random_uuid()::text); end $$;

select is(pg_temp.fix('score.voided', 'none') ->> 'reject', 'supersedes_target_unknown', 'unknown target');
select is(pg_temp.fix('score.voided', 'score_s2') ->> 'reject', 'supersedes_target_other_stage',
  'target on another stage');
select is(pg_temp.fix('score.voided', 'rejected') ->> 'reject', 'supersedes_target_rejected',
  'a rejected event cannot be corrected');
select is(pg_temp.fix('score.corrected', 'score') -> 'unit_id', to_jsonb(tests.val('unit')),
  'score correction takes the unit of its target');
select is(pg_temp.fix('score.corrected', 'score') ->> 'level', 'unit', 'score correction is unit-level');
select is(pg_temp.fix('score.corrected', 'tie') ->> 'reject', 'supersedes_target_invalid',
  'a stage decision cannot be corrected, only annulled');
select is(pg_temp.fix('score.voided', 'tie') ->> 'level', 'stage', 'voiding a stage decision annuls it');
select is(pg_temp.fix('score.corrected', 'annul') ->> 'reject', 'correct_of_stage_annulment',
  'an annulment is undone only by a new decision');
select ok(not (pg_temp.fix('score.voided', 'annul') ? 'reject'), 'void of an annulment is a stage-level no-op');
select is(pg_temp.fix('score.corrected', 'completed', 's2') ->> 'reject', 'supersedes_target_invalid',
  'match.completed cannot be corrected');
select is(pg_temp.fix('score.voided', 'completed', 's2') ->> 'level', 'match', 'voiding match.completed is match-level');

-- структура
select is(pg_temp.st(jsonb_build_object('type', 'tie.resolved', 'payload', jsonb_build_object('groups',
    jsonb_build_array(jsonb_build_object('group_key', 'tb:0', 'method', 'protocol', 'reason_code', 'x',
      'members', jsonb_build_array(tests.wid('e1'), tests.wid('e2')),
      'order', jsonb_build_array(tests.wid('e1'), tests.wid('e3'))))))),
  'tie_order_not_permutation', 'order must be a permutation of members');
select is(pg_temp.st(jsonb_build_object('type', 'tie.resolved', 'payload', jsonb_build_object('groups',
    jsonb_build_array(jsonb_build_object('group_key', 'tb:0', 'method', 'protocol', 'reason_code', 'x',
      'members', jsonb_build_array(tests.wid('e1'), tests.wid('e2')),
      'order', jsonb_build_array(tests.wid('e2'), tests.wid('e1')),
      'shootoff_scores', jsonb_build_array(
        jsonb_build_object('entry_id', tests.wid('e1'), 'total', 1),
        jsonb_build_object('entry_id', tests.wid('e2'), 'total', 0))))))),
  'tie_shootoff_scores_invalid', 'shootoff scores only with method shootoff');
select is(pg_temp.st(jsonb_build_object('type', 'tie.resolved', 'payload', jsonb_build_object('groups',
    jsonb_build_array(jsonb_build_object('group_key', 'tb:0', 'method', 'draw', 'reason_code', 'x',
      'draw_entropy', 'ab',
      'members', jsonb_build_array(tests.wid('e1'), tests.wid('e2')),
      'order', jsonb_build_array(tests.wid('e2'), tests.wid('e1'))))))),
  'draw_outside_draw_lots', 'a draw must come from draw_lots');
select is(pg_temp.st(jsonb_build_object('type', 'seed.swapped', 'stage_id', tests.wid('s2'),
    'payload', '{"seed_a": 1, "seed_b": 5, "reason_code": "x"}'::jsonb)),
  'seed_out_of_range', 'seed beyond the bracket size');
select is(pg_temp.st(jsonb_build_object('type', 'quarantine.resolved',
    'payload', '{"outcome": "accept", "filter": {"client_seq_from": 5, "client_seq_to": 2}}'::jsonb)),
  'quarantine_selector_invalid', 'client_seq_from must not exceed client_seq_to');
select is(pg_temp.st(jsonb_build_object('type', 'rules.reapproval_signed',
    'payload', jsonb_build_object('tournament_discipline_id', tests.wid('td'),
      'from_version', 2, 'to_version', 1, 'reason_code', 'x'))),
  'reapproval_version_order', 'reapproval must move the version forward');

select * from finish();
rollback;
