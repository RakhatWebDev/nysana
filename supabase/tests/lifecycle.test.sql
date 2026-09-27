begin;
\ir _support/helpers.psql
select plan(57);

do $$
begin
  perform tests.world();
  perform tests.world('b');
  update public.tournament
    set settings = jsonb_set(settings, '{certification,required_signers}', '2')
    where id = tests.wid('t');
  perform tests.force_start(tests.wid('s1'));
  perform tests.put('decision', tests.raw_event('protest.legacy_decided', tests.wid('s1'),
    '{"level": "unit"}')::text);
  perform tests.put('qres', tests.raw_event('quarantine.resolved', tests.wid('s1'),
    '{"level": "tournament"}')::text);
  perform tests.put('decision_s2', tests.raw_event('protest.legacy_decided', tests.wid('s2'),
    '{"level": "unit"}')::text);
end $$;

create function pg_temp.endev(p_type text, p_entry text, p_end int) returns jsonb
language sql as $$
  select tests.ev(p_type,
    jsonb_build_object('subject', jsonb_build_object('subject', 'end', 'entry_id', tests.wid(p_entry), 'end', p_end))
    || case when p_type = 'score.entered' then '{"value": {"kind": "total", "total": 7}}'::jsonb else '{}'::jsonb end,
    jsonb_build_object('stage_id', tests.wid('s1')))
$$;
create function pg_temp.life(p_type text, p_extra jsonb default '{}', p_payload jsonb default '{}',
                             p_stage text default 's1', p_world text default 'a') returns jsonb
language sql as $$
  select tests.ev(p_type, p_payload,
    jsonb_build_object('stage_id', tests.wid(p_stage, p_world)) || p_extra, p_world)
$$;
create function pg_temp.lc() returns text language sql as $$
  select lifecycle::text from public.stage where id = tests.wid('s1')
$$;

do $$ begin perform tests.login(tests.wid('u_j1')); end $$;
set local role authenticated;
do $$
begin
  perform tests.submit(pg_temp.endev('score.entered', 'e1', 1));
  perform tests.submit(pg_temp.endev('score.submitted', 'e1', 1));
  perform tests.submit(pg_temp.endev('score.entered', 'e2', 1));
end $$;
reset role;

do $$ begin perform tests.login(tests.wid('u_hj')); end $$;
set local role authenticated;
select is(tests.sub(pg_temp.life('stage.validated')), 'rejected:scoring_not_closed',
  'validation needs closed scoring');
select is(tests.sub(pg_temp.life('stage.scoring_closed')), 'rejected:units_not_submitted',
  'closing waits for every existing side to be submitted');
reset role;
do $$ begin perform tests.login(tests.wid('u_j1')); end $$;
set local role authenticated;
do $$ begin perform tests.submit(pg_temp.endev('score.submitted', 'e2', 1)); end $$;
reset role;
do $$ begin perform tests.login(tests.wid('u_hj')); end $$;
set local role authenticated;
select is(tests.sub(pg_temp.life('stage.scoring_closed')), 'accepted', 'scoring closes');
select is(tests.sub(pg_temp.life('stage.scoring_closed')), 'rejected:scoring_closed', 'closing is once');
select is(tests.sub(pg_temp.life('stage.validated')), 'rejected:not_fresh',
  'validation needs a projection row');
reset role;

-- проекция воркера (фикстура): курсор на последнем событии этапа (все события теста — в этой транзакции), флаг равенства
insert into public.proj_stage_status (stage_id, tournament_id, cursor_tx, cursor_seq,
  computed_at_stage_event_no, flags, computed_at_seq, core_version)
select tests.wid('s1'), tests.wid('t'), pg_current_xact_id(), max(seq), 0, '{tie_unresolved:tb:0}', max(seq), 'test'
from public.event_log where stage_id = tests.wid('s1');
set local role authenticated;
select is(tests.sub(pg_temp.life('stage.validated')), 'rejected:not_fresh', 'a blocking flag blocks validation');
reset role;
update public.proj_stage_status set flags = '{}' where stage_id = tests.wid('s1');
set local role authenticated;
select is(tests.sub(pg_temp.life('stage.validated')), 'rejected:protest_window_open',
  'validation waits for protest windows to close');
reset role;
update public.result_unit_side s set protest_deadline = now() - interval '1 minute'
  from public.result_unit u where u.id = s.unit_id and u.stage_id = tests.wid('s1');
do $$ begin perform tests.put('q', tests.raw_event('score.entered', tests.wid('s1'),
  '{"ingest_status": "quarantined", "level": "unit"}')::text); end $$;
-- воркер уже учёл событие карантина: курсор за ним
update public.proj_stage_status set cursor_seq = (select max(seq) from public.event_log)
  where stage_id = tests.wid('s1');
set local role authenticated;
select is(tests.sub(pg_temp.life('stage.validated')), 'rejected:not_fresh',
  'an unresolved quarantine blocks validation');
reset role;
insert into public.quarantine_outcome (event_id, resolution_event_id, tournament_id, org_id, outcome)
values (tests.val('q')::uuid, tests.val('decision')::uuid, tests.wid('t'), tests.wid('org'), 'reject');
set local role authenticated;
select is(tests.sub(pg_temp.life('stage.validated')), 'accepted', 'fresh stage is validated');
reset role;
select is(pg_temp.lc(), 'validated', 'stage is validated');

-- после validated исправления закрыты (id цели — от postgres)
do $$ begin perform tests.put('first_entry', (select event_id from public.event_log
  where type = 'score.entered' and ingest_status = 'accepted' and stage_id = tests.wid('s1')
  order by seq limit 1)::text); end $$;
set local role authenticated;
select is(tests.sub(tests.ev('score.voided', '{"reason_code": "typo"}', jsonb_build_object(
    'stage_id', tests.wid('s1'), 'supersedes_event_id', tests.val('first_entry')))),
  'rejected:stage_not_open', 'no corrections after validation');
reset role;

-- подписи: technical_delegate + head_judge, две разные person
update public.proj_stage_status set flags = '{tie_unresolved}' where stage_id = tests.wid('s1');
do $$ begin perform tests.login(tests.wid('u_td')); end $$;
set local role authenticated;
select is(tests.sub(pg_temp.life('stage.certified')), 'rejected:not_fresh', 'a stale stage is not signed');
reset role;
update public.proj_stage_status set flags = '{}' where stage_id = tests.wid('s1');
-- право result.certify есть, роли нет среди signer_roles
update public.tournament set settings = jsonb_set(settings, '{certification,signer_roles}', '["technical_delegate"]')
  where id = tests.wid('t');
do $$ begin perform tests.login(tests.wid('u_hj')); end $$;
set local role authenticated;
select is(tests.sub(pg_temp.life('stage.certified')), 'rejected:not_signer',
  'a role outside signer_roles does not sign');
reset role;
update public.tournament
  set settings = jsonb_set(settings, '{certification,signer_roles}', '["technical_delegate", "head_judge"]')
  where id = tests.wid('t');
do $$ begin perform tests.login(tests.wid('u_td')); end $$;
set local role authenticated;
select is(tests.sub(pg_temp.life('stage.certified')), 'accepted', 'first signature');
select is(tests.sub(pg_temp.life('stage.certified')), 'rejected:duplicate_signature', 'one person signs once');
reset role;
select is(pg_temp.lc(), 'validated', 'one of two signatures does not certify');
do $$ begin perform tests.login(tests.wid('u_hj')); end $$;
set local role authenticated;
select is(tests.sub(pg_temp.life('stage.certified')), 'accepted', 'second signature');
reset role;
select is(pg_temp.lc(), 'certified', 'two signatures of different people certify');

do $$ begin perform tests.login(tests.wid('u_director')); end $$;
set local role authenticated;
select is(tests.sub(pg_temp.life('stage.published')), 'accepted', 'director publishes');
reset role;

-- отзыв сертификации
do $$ begin perform tests.login(tests.wid('u_td')); end $$;
set local role authenticated;
select is(tests.sub(pg_temp.life('certification.revoked', '{}', '{"reason_code": "protest"}')),
  'quarantined:authority_required', 'revoking a published stage needs the final-instance decision');
select is(tests.sub(pg_temp.life('certification.revoked',
    jsonb_build_object('authority_ref', tests.val('qres')), '{"reason_code": "protest"}')),
  'quarantined:authority_required', 'a quarantine resolution is not a final-instance decision');
select is(tests.sub(pg_temp.life('certification.revoked',
    jsonb_build_object('authority_ref', tests.val('decision_s2')), '{"reason_code": "protest"}')),
  'quarantined:authority_required', 'a decision on another stage does not reopen this one');
select is(tests.sub(pg_temp.life('certification.revoked',
    jsonb_build_object('authority_ref', tests.val('decision')), '{"reason_code": "protest"}')),
  'accepted', 'revocation with authority');
reset role;
select is(pg_temp.lc(), 'open', 'revocation reopens the stage');
do $$ begin perform tests.login(tests.wid('u_director')); end $$;
set local role authenticated;
select is(tests.sub(pg_temp.life('stage.published')), 'rejected:stage_not_certified', 'only a certified stage is published');
reset role;

-- импорт: legacy-сертификация
update public.tournament set import_owned = true,
  settings = settings || '{"import_mode": true}' where id = tests.wid('t', 'b');
do $$
begin
  perform tests.force_start(tests.wid('s1', 'b'));
  perform tests.login(tests.wid('u_hj', 'b'));
end $$;
set local role nysana_import;
do $$
begin
  perform tests.submit(pg_temp.life('stage.legacy_certified',
    '{"source": "legacy_import", "client_recorded_at": "2026-09-11T12:00:00Z"}', '{}', 's1', 'b'));
end $$;
reset role;
select is((select lifecycle::text from public.stage where id = tests.wid('s1', 'b')), 'certified',
  'legacy certification certifies the imported stage');

-- мир c: окно протеста от завершения этапа (stage_completed), пустая
-- единица (событие, её создавшее, позже отклонено), протесты в disagreement
do $$
begin
  perform tests.world('c');
  update public.stage set protest_window = '{"duration_s": 1800, "anchor": "stage_completed"}'
    where id = tests.wid('s1', 'c');
  update public.tournament
    set settings = jsonb_set(settings, '{certification,required_signers}', '2')
    where id = tests.wid('t', 'c');
  perform tests.force_start(tests.wid('s1', 'c'));
  insert into public.result_unit (stage_id, tournament_id, org_id, kind, entry_id, seq)
  values (tests.wid('s1', 'c'), tests.wid('t', 'c'), tests.wid('org', 'c'), 'end', tests.wid('e3', 'c'), 9);
  perform tests.login(tests.wid('u_j1', 'c'));
end $$;

create function pg_temp.endc(p_type text) returns jsonb
language sql as $$
  select tests.ev(p_type,
    jsonb_build_object('subject', jsonb_build_object('subject', 'end', 'entry_id', tests.wid('e1', 'c'), 'end', 1))
    || case when p_type = 'score.entered' then '{"value": {"kind": "total", "total": 7}}'::jsonb else '{}'::jsonb end,
    jsonb_build_object('stage_id', tests.wid('s1', 'c')), 'c')
$$;
create function pg_temp.lcc() returns text language sql as $$
  select lifecycle::text from public.stage where id = tests.wid('s1', 'c')
$$;
create function pg_temp.side_deadline() returns timestamptz language sql as $$
  select sd.protest_deadline from public.result_unit_side sd
  join public.result_unit u on u.id = sd.unit_id
  where u.stage_id = tests.wid('s1', 'c') and sd.entry_id = tests.wid('e1', 'c')
$$;

set local role authenticated;
do $$
begin
  perform tests.submit(pg_temp.endc('score.entered'));
  perform tests.submit(pg_temp.endc('score.submitted'));
end $$;
reset role;
select is(pg_temp.side_deadline(), null, 'stage_completed anchor: no deadline while scoring is open');

do $$ begin perform tests.login(tests.wid('u_hj', 'c')); end $$;
set local role authenticated;
select is(tests.sub(pg_temp.life('stage.validated', '{}', '{}', 's2', 'c')), 'rejected:stage_not_started',
  'lifecycle events need a started stage');
select is(tests.sub(pg_temp.life('stage.certified', '{}', '{}', 's1', 'c')), 'rejected:stage_not_validated',
  'an open stage is not signed');
select is(tests.sub(pg_temp.life('certification.revoked', '{}', '{"reason_code": "protest"}', 's1', 'c')),
  'rejected:stage_not_validated', 'an open stage has nothing to revoke');
select is(tests.sub(pg_temp.life('stage.scoring_closed', '{}', '{}', 's1', 'c')), 'accepted',
  'an empty leftover unit does not block closing');
reset role;
select is(pg_temp.side_deadline(),
  (select scoring_closed_at + interval '1800 seconds' from public.stage where id = tests.wid('s1', 'c')),
  'closing sets the stage_completed deadlines');

update public.result_unit_side s set protest_deadline = now() - interval '1 minute'
  from public.result_unit u where u.id = s.unit_id and u.stage_id = tests.wid('s1', 'c');
insert into public.protest_case (id, tournament_id, stage_id, unit_id, side, filed_event_id, status)
select gen_random_uuid(), tests.wid('t', 'c'), tests.wid('s1', 'c'), sd.unit_id, sd.side,
       tests.raw_event('protest.filed', tests.wid('s1', 'c'), '{"level": "unit"}'), 'disagreement'
from public.result_unit_side sd join public.result_unit u on u.id = sd.unit_id
where u.stage_id = tests.wid('s1', 'c');
create function pg_temp.cursor_c() returns void language sql as $$
  insert into public.proj_stage_status (stage_id, tournament_id, cursor_tx, cursor_seq,
    computed_at_stage_event_no, flags, computed_at_seq, core_version)
  select tests.wid('s1', 'c'), tests.wid('t', 'c'), pg_current_xact_id(), max(seq), 0, '{}', max(seq), 'test'
  from public.event_log
  on conflict (stage_id) do update set cursor_tx = excluded.cursor_tx, cursor_seq = excluded.cursor_seq
$$;
select pg_temp.cursor_c();
set local role authenticated;
select is(tests.sub(pg_temp.life('stage.validated', '{}', '{}', 's1', 'c')), 'rejected:open_protests',
  'a board disagreement blocks validation');
reset role;
update public.protest_case set status = 'open' where stage_id = tests.wid('s1', 'c');
set local role authenticated;
select is(tests.sub(pg_temp.life('stage.validated', '{}', '{}', 's1', 'c')), 'rejected:open_protests',
  'an open protest blocks validation');
reset role;
update public.protest_case set status = 'decided', outcome = 'rejected' where stage_id = tests.wid('s1', 'c');

-- исправление и утверждение одной транзакцией: исправление проекцией не учтено
do $$ begin perform tests.put('c_entry', (select event_id from public.event_log
  where stage_id = tests.wid('s1', 'c') and type = 'score.entered' and ingest_status = 'accepted')::text); end $$;
set local role authenticated;
select is(public.submit_events(jsonb_build_array(
    tests.ev('score.corrected', '{"value": {"kind": "total", "total": 8}, "reason_code": "typo"}',
      jsonb_build_object('stage_id', tests.wid('s1', 'c'), 'supersedes_event_id', tests.val('c_entry')), 'c'),
    pg_temp.life('stage.validated', '{}', '{}', 's1', 'c'))) -> 1 ->> 'reason',
  'not_fresh', 'a correction in the same transaction makes the stage stale');
reset role;
select pg_temp.cursor_c();

-- сторона без дедлайна при заданном окне: окно ещё открыто
update public.result_unit_side s set protest_deadline = null
  from public.result_unit u where u.id = s.unit_id and u.stage_id = tests.wid('s1', 'c');
set local role authenticated;
select is(tests.sub(pg_temp.life('stage.validated', '{}', '{}', 's1', 'c')), 'rejected:protest_window_open',
  'a side without a deadline keeps the window open');
reset role;
update public.result_unit_side s set protest_deadline = now() - interval '1 minute'
  from public.result_unit u where u.id = s.unit_id and u.stage_id = tests.wid('s1', 'c');
set local role authenticated;
select is(tests.sub(pg_temp.life('stage.validated', '{}', '{}', 's1', 'c')), 'accepted',
  'decided protests and an empty leftover unit do not block validation');
reset role;

-- сброс подписей: после отзыва и повторного утверждения старые подписи не считаются
do $$ begin perform tests.login(tests.wid('u_td', 'c')); end $$;
set local role authenticated;
select is(tests.sub(pg_temp.life('stage.certified', '{}', '{}', 's1', 'c')), 'accepted', 'c: first signature');
reset role;
do $$ begin perform tests.login(tests.wid('u_hj', 'c')); end $$;
set local role authenticated;
select is(tests.sub(pg_temp.life('certification.revoked', '{}', '{"reason_code": "protest"}', 's1', 'c')),
  'accepted', 'a validated (not yet certified) stage is reopened without a final-instance decision');
reset role;
select is(pg_temp.lcc(), 'open', 'revoking validation reopens the stage');
select pg_temp.cursor_c();
set local role authenticated;
select is(tests.sub(pg_temp.life('stage.validated', '{}', '{}', 's1', 'c')), 'accepted', 'the stage is validated again');
reset role;
do $$ begin perform tests.login(tests.wid('u_td', 'c')); end $$;
set local role authenticated;
select is(tests.sub(pg_temp.life('stage.certified', '{}', '{}', 's1', 'c')), 'accepted',
  'a signature of the previous cycle does not count as a duplicate');
reset role;
select is(pg_temp.lcc(), 'validated', 'the previous cycle signature does not count towards certification');
do $$ begin perform tests.login(tests.wid('u_hj', 'c')); end $$;
set local role authenticated;
select is(tests.sub(pg_temp.life('stage.certified', '{}', '{}', 's1', 'c')), 'accepted', 'c: second signature');
reset role;
select is(pg_temp.lcc(), 'certified', 'two signatures of the new cycle certify');

-- отзыв: из решений коллегии считается только решающая подпись дела этого этапа
do $$
declare v_case uuid := (select id from public.protest_case where stage_id = tests.wid('s1', 'c'));
begin
  perform tests.put('signed', tests.raw_event('protest.decision_signed', tests.wid('s1', 'c'),
    jsonb_build_object('level', 'unit', 'payload', jsonb_build_object('protest_id', v_case, 'outcome', 'rejected')))::text);
  perform tests.put('deciding', tests.raw_event('protest.decision_signed', tests.wid('s1', 'c'),
    jsonb_build_object('level', 'unit', 'payload', jsonb_build_object('protest_id', v_case, 'outcome', 'rejected')))::text);
  update public.protest_case set decided_event_id = tests.val('deciding')::uuid where id = v_case;
  perform tests.login(tests.wid('u_td', 'c'));
end $$;
set local role authenticated;
select is(tests.sub(pg_temp.life('certification.revoked',
    jsonb_build_object('authority_ref', tests.val('signed')), '{"reason_code": "protest"}', 's1', 'c')),
  'quarantined:authority_required', 'a non-deciding board signature does not reopen a certified stage');
select is(tests.sub(pg_temp.life('certification.revoked',
    jsonb_build_object('authority_ref', tests.val('deciding')), '{"reason_code": "protest"}', 's1', 'c')),
  'accepted', 'the deciding board signature reopens a certified stage');
reset role;
select is(pg_temp.lcc(), 'open', 'c: revocation reopens the stage');

-- final_instance_ok сам по себе не зависит от этапа и решающей подписи (задача 16)
select ok(nysana_private.final_instance_ok(tests.row(jsonb_build_object('stage_id', tests.wid('s1', 'c'),
    'authority_ref', tests.val('signed')), 'c')),
  'a board signature of a decided protest is final');
update public.protest_case set status = 'disagreement', outcome = null where stage_id = tests.wid('s1', 'c');
select ok(not nysana_private.final_instance_ok(tests.row(jsonb_build_object('stage_id', tests.wid('s1', 'c'),
    'authority_ref', tests.val('signed')), 'c')),
  'a board signature of an undecided protest is not final');

-- окончательная инстанция при включённых апелляциях — только appeal.decided
update public.tournament set settings = jsonb_set(settings, '{appeals,enabled}', 'true')
  where id = tests.wid('t', 'c');
do $$
begin
  perform tests.put('appeal', tests.raw_event('appeal.decided', tests.wid('s1', 'c'), '{"level": "unit"}')::text);
  perform tests.put('legacy_c', tests.raw_event('protest.legacy_decided', tests.wid('s1', 'c'), '{"level": "unit"}')::text);
end $$;
select ok(nysana_private.final_instance_ok(tests.row(jsonb_build_object('stage_id', tests.wid('s1', 'c'),
    'authority_ref', tests.val('appeal')), 'c')),
  'with appeals enabled the jury decision is final');
select ok(not nysana_private.final_instance_ok(tests.row(jsonb_build_object('stage_id', tests.wid('s1', 'c'),
    'authority_ref', tests.val('legacy_c')), 'c')),
  'with appeals enabled a protest decision is not final');

-- актуальность и чужие транзакции: строки журнала с tx_id другой транзакции
create function pg_temp.raw_tx(p_stage uuid, p_tx xid8) returns bigint
language plpgsql as $$
declare r public.event_log;
begin
  r := jsonb_populate_record(null::public.event_log, jsonb_build_object(
    'event_id', gen_random_uuid(),
    'tournament_id', (select tournament_id from public.stage where id = p_stage),
    'org_id', (select org_id from public.stage where id = p_stage),
    'stage_id', p_stage, 'author_user_id', tests.wid('u_hj', 'c'),
    'author_person_id', tests.person_of(tests.wid('u_hj', 'c')),
    'source', 'device', 'type', 'score.corrected', 'payload', '{}'::jsonb,
    'payload_hash', '\x00', 'effective_at', now(), 'server_received_at', now(),
    'ingest_status', 'accepted', 'level', 'stage'));
  r.seq := nextval('public.event_log_seq_seq');
  r.tx_id := p_tx;
  alter table public.event_log disable trigger event_log_ingest;
  insert into public.event_log select r.*;
  alter table public.event_log enable trigger event_log_ingest;
  return r.seq;
end $$;
do $$ begin perform tests.put('foreign_tx', ((pg_current_xact_id()::text::bigint + 1000)::text)); end $$;
insert into public.proj_stage_status (stage_id, tournament_id, cursor_tx, cursor_seq,
  computed_at_stage_event_no, flags, computed_at_seq, core_version)
select tests.wid('s2', 'c'), tests.wid('t', 'c'), pg_current_xact_id(), max(seq), 0, '{}', max(seq), 'test'
from public.event_log;
select ok(nysana_private.stage_fresh(tests.wid('s2', 'c')), 'baseline: the projection is fresh');
do $$ begin perform pg_temp.raw_tx(tests.wid('s1', 'c'), tests.val('foreign_tx')::xid8); end $$;
select ok(nysana_private.stage_fresh(tests.wid('s2', 'c')),
  'an unprojected event of another stage does not matter');
do $$ begin perform tests.put('foreign_seq', pg_temp.raw_tx(tests.wid('s2', 'c'), tests.val('foreign_tx')::xid8)::text); end $$;
select ok(not nysana_private.stage_fresh(tests.wid('s2', 'c')),
  'an event of another transaction above the cursor makes the stage stale');
update public.proj_stage_status
  set cursor_tx = tests.val('foreign_tx')::xid8, cursor_seq = tests.val('foreign_seq')::bigint
  where stage_id = tests.wid('s2', 'c');
select ok(nysana_private.stage_fresh(tests.wid('s2', 'c')), 'the advanced cursor makes the stage fresh again');
update public.proj_stage_status set error = 'core failed' where stage_id = tests.wid('s2', 'c');
select ok(not nysana_private.stage_fresh(tests.wid('s2', 'c')), 'a projection error makes the stage stale');

select * from finish();
rollback;
