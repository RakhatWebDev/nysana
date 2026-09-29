begin;
\ir _support/helpers.psql
select plan(37);

do $$
begin
  perform tests.world();
  -- сторона 2 первого матча — на мишени 2 (судья u_j2), сторона 1 — на мишени 1 (u_j1)
  update public.target_assignment set target_no = 2, position = 'C'
    where entry_id = tests.wid('e4') and stage_id = tests.wid('s2');
  perform tests.force_start(tests.wid('s1'));
  perform tests.force_start(tests.wid('s2'));
  perform tests.put('m11', tests.match_id(tests.wid('s2'), 'main', 1, 1)::text);
  perform tests.put('auth', tests.raw_event('quarantine.resolved', tests.wid('s1'),
    '{"level": "tournament"}')::text);
  perform tests.put('tie', tests.raw_event('tie.resolved', tests.wid('s1'))::text);
end $$;

create function pg_temp.endev(p_type text, p_entry text, p_end int, p_extra jsonb default '{}') returns jsonb
language sql as $$
  select tests.ev(p_type,
    jsonb_build_object('subject', jsonb_build_object('subject', 'end', 'entry_id', tests.wid(p_entry), 'end', p_end))
    || case when p_type = 'score.entered' then '{"value": {"kind": "total", "total": 7}}'::jsonb
            when p_type = 'confirmation.recorded' then '{"outcome": "accepted"}'::jsonb
            else '{}'::jsonb end,
    jsonb_build_object('stage_id', tests.wid('s1')) || p_extra)
$$;
create function pg_temp.roundev(p_type text, p_side int, p_entry text, p_extra jsonb default '{}') returns jsonb
language sql as $$
  select tests.ev(p_type,
    jsonb_build_object('subject', jsonb_build_object('subject', 'round', 'match_id', tests.val('m11'),
      'round', 1, 'side', p_side, 'entry_id', tests.wid(p_entry)))
    || case when p_type = 'score.entered' then '{"value": {"kind": "total", "total": 9}}'::jsonb
            else '{}'::jsonb end || p_extra,
    jsonb_build_object('stage_id', tests.wid('s2')))
$$;
create function pg_temp.side_state(p_unit_kind text, p_entry text, p_seq int, p_side int) returns text
language sql as $$
  select s.authority_state::text from public.result_unit_side s join public.result_unit u on u.id = s.unit_id
  where u.kind = p_unit_kind::public.unit_kind and s.entry_id = tests.wid(p_entry) and u.seq = p_seq and s.side = p_side
$$;

-- подход: ввод, отправка, подтверждение
do $$ begin perform tests.login(tests.wid('u_j1')); end $$;
set local role authenticated;
select is(tests.sub(pg_temp.endev('score.entered', 'e1', 1)), 'accepted', 'judge enters an end');
select is(tests.sub(pg_temp.endev('score.entered', 'e1', 1)), 'accepted', 'second entry to the same end');
reset role;
select is((select array_agg(unit_event_no order by seq) from public.event_log
           where type = 'score.entered' and tournament_id = tests.wid('t')),
  array[1, 2], 'unit_event_no counts events of the unit');
select is(pg_temp.side_state('end', 'e1', 1, 1), 'entered', 'the side row exists in entered');
set local role authenticated;
select is(tests.sub(pg_temp.endev('score.submitted', 'e1', 1)), 'accepted', 'judge submits the end');
reset role;
select is((select authority_state::text || ':' || (submitted_at is not null)::text
           from public.result_unit where kind = 'end' and entry_id = tests.wid('e1') and seq = 1),
  'submitted:true', 'a one-side unit is submitted with its side');
set local role authenticated;
select is(tests.sub(pg_temp.endev('score.entered', 'e1', 1)), 'rejected:side_submitted',
  'no new entries after submit');
select is(tests.sub(pg_temp.endev('confirmation.recorded', 'e1', 1)), 'accepted', 'judge records confirmation');
reset role;
select is(pg_temp.side_state('end', 'e1', 1, 1), 'confirmed', 'side confirmed');
select is((select count(*)::int from public.event_log where ingest_status = 'rejected' and unit_event_no is not null),
  0, 'rejected events get no counters');

-- отказ после блокировки (единица уже создана) не создаёт строку стороны:
-- права (задача 11) доверяют строкам сторон
set local role authenticated;
select is(tests.sub(pg_temp.endev('confirmation.recorded', 'e1', 3)), 'rejected:side_not_submitted',
  'confirmation of an unsubmitted end is rejected');
reset role;
select is((select count(*)::int from public.result_unit_side s join public.result_unit u on u.id = s.unit_id
           where u.kind = 'end' and u.entry_id = tests.wid('e1') and u.seq = 3),
  0, 'a rejected event leaves no side row');

-- исправление подтверждённого (id цели берётся от postgres: до задачи 20 у
-- authenticated нет политик чтения журнала)
do $$
begin
  perform tests.put('first_entry', (select event_id from public.event_log
    where type = 'score.entered' and tournament_id = tests.wid('t') order by seq limit 1)::text);
  perform tests.login(tests.wid('u_hj'));
end $$;
set local role authenticated;
select is(tests.sub(tests.ev('score.corrected', '{"value": {"kind": "total", "total": 6}, "reason_code": "protest"}',
    jsonb_build_object('stage_id', tests.wid('s1'), 'supersedes_event_id',
      tests.val('first_entry')))),
  'quarantined:authority_required', 'correcting a confirmed end without authority goes to quarantine');
select is(tests.sub(tests.ev('score.corrected', '{"value": {"kind": "total", "total": 6}, "reason_code": "protest"}',
    jsonb_build_object('stage_id', tests.wid('s1'), 'authority_ref', tests.val('auth'), 'supersedes_event_id',
      tests.val('first_entry')))),
  'accepted', 'with authority it is accepted');
select is(tests.sub(tests.ev('score.voided', '{"reason_code": "error"}',
    jsonb_build_object('stage_id', tests.wid('s1'), 'supersedes_event_id', tests.val('tie')))),
  'quarantined:authority_required', 'annulling a stage decision needs authority');
select is(tests.sub(tests.ev('score.voided', '{"reason_code": "error"}',
    jsonb_build_object('stage_id', tests.wid('s1'), 'supersedes_event_id', tests.val('tie'),
      'authority_ref', tests.val('auth')))),
  'accepted', 'annulment with authority is accepted');
reset role;
select is((select level || ':' || stage_event_no from public.event_log
           where type = 'score.voided' and ingest_status = 'accepted'),
  'stage:2', 'annulment is stage-level and takes the stage counter (quarantined one took 1)');

-- отмена отправки
do $$ begin perform tests.login(tests.wid('u_j1')); end $$;
set local role authenticated;
do $$
begin
  perform tests.submit(pg_temp.endev('score.entered', 'e2', 2));
  perform tests.put('sub2', (tests.submit(pg_temp.endev('score.submitted', 'e2', 2)) ->> 'event_id'));
end $$;
select is(tests.sub(tests.ev('score.voided', '{"reason_code": "typo"}',
    jsonb_build_object('stage_id', tests.wid('s1'), 'supersedes_event_id', tests.val('sub2')))),
  'accepted', 'judge voids own submit');
reset role;
select is(pg_temp.side_state('end', 'e2', 2, 1), 'entered', 'voided submit reopens the side');

-- раунд: стороны вводят разные судьи; submitted — только когда отправлены обе
set local role authenticated;
select is(tests.sub(pg_temp.roundev('score.entered', 1, 'e1')), 'accepted', 'judge 1 enters side 1');
select is(tests.sub(pg_temp.roundev('score.submitted', 1, 'e1')), 'accepted', 'judge 1 submits side 1');
select is(tests.sub(pg_temp.roundev('score.entered', 2, 'e4')), 'rejected:no_permission',
  'judge 1 cannot enter side 2 on another target');
reset role;
select is(pg_temp.side_state('round', 'e4', 1, 2), null, 'the rejected side-2 entry left no side row');
-- протест с чужой заявкой на стороне без строки не заводит сторону
do $$ begin perform tests.login(tests.wid('u_tm1')); end $$;
set local role authenticated;
do $$
begin
  perform tests.put('probe', tests.sub(pg_temp.roundev('protest.filed', 2, 'e1',
    jsonb_build_object('protest_id', gen_random_uuid()))));
end $$;
reset role;
select is((select count(*)::int from public.result_unit_side s join public.result_unit u on u.id = s.unit_id
           where u.kind = 'round' and u.match_id = tests.val('m11')::uuid and s.side = 2),
  0, 'a protest (' || tests.val('probe') || ') creates no side row');
select is((select authority_state::text from public.result_unit where kind = 'round' and match_id = tests.val('m11')::uuid),
  'entered', 'one submitted side does not submit the round');
do $$ begin perform tests.login(tests.wid('u_j2')); end $$;
set local role authenticated;
do $$
begin
  perform tests.submit(pg_temp.roundev('score.entered', 2, 'e4'));
  perform tests.submit(pg_temp.roundev('score.submitted', 2, 'e4'));
end $$;
reset role;
select is((select authority_state::text from public.result_unit where kind = 'round' and match_id = tests.val('m11')::uuid),
  'submitted', 'both sides submitted — the round is submitted');

-- заявка стороны уже известна: другая заявка на ту же сторону — отказ
-- (судья обеих мишеней: права покрывают и заявленную, и известную заявку)
do $$
begin
  perform tests.put('u_j12', tests.new_user('u_j12')::text);
  perform tests.assign(tests.wid('t'), tests.val('u_j12')::uuid, 'judge', '{"targets": [1, 2]}');
  perform tests.login(tests.val('u_j12')::uuid);
end $$;
set local role authenticated;
select is(tests.sub(pg_temp.roundev('score.entered', 1, 'e2')), 'rejected:side_entry_mismatch',
  'another entry on a known side is rejected');
reset role;
select is(pg_temp.side_state('round', 'e1', 1, 1), 'submitted', 'the known side keeps its entry and state');
do $$ begin perform tests.login(tests.wid('u_j2')); end $$;

-- подтверждение по стороне; спор одной стороны блокирует раунд и создаёт протест
set local role authenticated;
select is(tests.sub(pg_temp.roundev('confirmation.recorded', 2, 'e4', '{"outcome": "disputed"}')),
  'accepted', 'side 2 disputes (and the answer is the confirmation''s, not the auto protest''s)');
reset role;
select is((select authority_state::text from public.result_unit where kind = 'round' and match_id = tests.val('m11')::uuid),
  'disputed', 'a dispute of one side blocks the round');
select is((select count(*)::int from public.event_log where type = 'protest.filed'
            and author_person_id = tests.person_of(tests.wid('u_j2')) and ingest_status = 'accepted'),
  1, 'the dispute files a protest automatically');

-- этап закрыт для ввода
update public.stage set scoring_closed_at = now() where id = tests.wid('s1');
do $$ begin perform tests.login(tests.wid('u_j1')); end $$;
set local role authenticated;
select is(tests.sub(pg_temp.endev('score.entered', 'e1', 5)), 'rejected:scoring_closed', 'no scoring after closing');
reset role;
select is((select count(*)::int from public.result_unit_side s join public.result_unit u on u.id = s.unit_id
           where u.kind = 'end' and u.entry_id = tests.wid('e1') and u.seq = 5),
  0, 'a closed-stage rejection leaves no side row');


-- единичный класс без единицы — ошибка сервера, а не продолжение с null
select throws_ok(
  format('select nysana_private.ingest_lock(tests.row(%L), %L)',
    jsonb_build_object('type', 'protest.decision_signed', 'stage_id', tests.wid('s2')),
    '{"level": "unit"}'),
  'P0001', 'unit_required', 'a unit-class event without a unit raises');
select throws_ok(
  format('select nysana_private.ingest_lock(tests.row(%L), %L)',
    jsonb_build_object('type', 'shootoff.judged', 'stage_id', tests.wid('s2')),
    '{"level": "match"}'),
  'P0001', 'unit_required', 'a match-units event without a unit raises');

-- взаимная блокировка (40P01) при вставке — повтор, не ошибка вызова
create function tests.raise_deadlock() returns trigger language plpgsql as $$
begin raise exception 'simulated deadlock' using errcode = '40P01'; end $$;
create trigger zz_deadlock before insert on public.event_log
  for each row execute function tests.raise_deadlock();
update public.stage set scoring_closed_at = null where id = tests.wid('s1');
set local role authenticated;
select is(tests.submit(pg_temp.endev('score.entered', 'e1', 7)) - 'event_id' - 'server_now',
  '{"status": "retry", "reason": "deadlock", "retry_after_ms": 500}'::jsonb,
  'a deadlock answers retry: deadlock');
reset role;
drop trigger zz_deadlock on public.event_log;
select is((select count(*)::int from public.result_unit where kind = 'end' and entry_id = tests.wid('e1') and seq = 7),
  0, 'the deadlocked insert left nothing behind');

select * from finish();
rollback;
