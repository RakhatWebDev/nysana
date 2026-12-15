begin;
\ir _support/helpers.psql
select plan(9);

-- Очередь спорного пульта (T22 часть 5, 20261222001000).
do $$
declare v_unit uuid;
begin
  perform tests.world('a');
  perform tests.world('b');
  perform tests.force_start(tests.wid('s1'));
  -- карантин: подход вне назначения
  perform tests.put('q', tests.raw_event('score.entered', tests.wid('s1'), jsonb_build_object(
    'ingest_status', 'quarantined', 'ingest_reason', 'outside_assignment', 'level', 'unit',
    'payload', jsonb_build_object(
      'subject', jsonb_build_object('subject', 'end', 'entry_id', tests.wid('e1'), 'end', 1),
      'value', '{"kind": "total", "total": 7}'::jsonb)))::text);
  -- уже разобранный карантин в очередь не попадает
  perform tests.put('q2', tests.raw_event('score.entered', tests.wid('s1'),
    '{"ingest_status": "quarantined", "ingest_reason": "outside_assignment", "level": "unit"}')::text);
  insert into public.quarantine_outcome (event_id, resolution_event_id, tournament_id, org_id, outcome, reason)
  values (tests.val('q2')::uuid, tests.raw_event('quarantine.resolved', tests.wid('s1'),
            '{"level": "tournament"}'),
          tests.wid('t'), tests.wid('org'), 'reject', null);
  -- конфликт: двое ввели разное в подход 2 лучника e2
  insert into public.result_unit (stage_id, tournament_id, org_id, kind, entry_id, seq)
  values (tests.wid('s1'), tests.wid('t'), tests.wid('org'), 'end', tests.wid('e2'), 2)
  returning id into v_unit;
  perform tests.put('unit', v_unit::text);
  perform tests.put('c1', tests.raw_event('score.entered', tests.wid('s1'), jsonb_build_object(
    'level', 'unit', 'unit_id', v_unit, 'side', 1,
    'payload', jsonb_build_object(
      'subject', jsonb_build_object('subject', 'end', 'entry_id', tests.wid('e2'), 'end', 2),
      'value', '{"kind": "total", "total": 5}'::jsonb)))::text);
  perform tests.put('c2', tests.raw_event('score.entered', tests.wid('s1'), jsonb_build_object(
    'level', 'unit', 'unit_id', v_unit, 'side', 1,
    'author_user_id', tests.wid('u_j1'), 'author_person_id', tests.person_of(tests.wid('u_j1')),
    'payload', jsonb_build_object(
      'subject', jsonb_build_object('subject', 'end', 'entry_id', tests.wid('e2'), 'end', 2),
      'value', '{"kind": "total", "total": 6}'::jsonb)))::text);
  insert into public.proj_unit_score (unit_id, side, tournament_id, org_id, flags, computed_at_seq, core_version)
  values (v_unit, 1, tests.wid('t'), tests.wid('org'),
          jsonb_build_array(jsonb_build_object('code', 'score_conflict', 'ref', 'end')), 1, 'test');
end $$;

do $$ begin perform tests.login(tests.wid('u_hj')); end $$;
set local role authenticated;
select is(jsonb_array_length(public.console_queue(tests.wid('comp')) -> 'quarantined'), 1,
  'one open quarantined event, the resolved one is gone');
select is(public.console_queue(tests.wid('comp')) #>> '{quarantined,0,event_id}', tests.val('q'),
  'the open one');
select is(public.console_queue(tests.wid('comp')) #>> '{quarantined,0,reason}', 'outside_assignment',
  'with its reason');
select isnt(public.console_queue(tests.wid('comp')) #>> '{quarantined,0,entry_name}', null,
  'with the archer''s name');
select is(jsonb_array_length(public.console_queue(tests.wid('comp')) -> 'conflicts'), 1,
  'one conflict');
select is(public.console_queue(tests.wid('comp')) #>> '{conflicts,0,unit_id}', tests.val('unit'),
  'on the unit');
select is(jsonb_array_length(public.console_queue(tests.wid('comp')) #> '{conflicts,0,candidates}'), 2,
  'two candidates, one per author');
select throws_ok(format('select public.console_queue(%L)', tests.wid('comp', 'b')),
  '42501', 'not_authorized', 'not another tournament');
reset role;

do $$ begin perform tests.login(tests.wid('u_none')); end $$;
set local role authenticated;
select throws_ok(format('select public.console_queue(%L)', tests.wid('comp')),
  '42501', 'not_authorized', 'no role: no queue');
reset role;

select * from finish();
