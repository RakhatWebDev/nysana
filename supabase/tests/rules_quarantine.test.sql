begin;
\ir _support/helpers.psql
select plan(47);

do $$
begin
  perform tests.world();
  perform tests.force_start(tests.wid('s1'));
  perform tests.put('d1', tests.device(tests.wid('u_j1'))::text);
  perform tests.put('stale', tests.lease(tests.wid('u_j1'), tests.val('d1')::uuid,
    '{"targets": [1]}', '30 seconds')::text);
  perform tests.put('auth', tests.raw_event('protest.legacy_decided', tests.wid('s1'),
    '{"level": "unit"}')::text);
end $$;

create function pg_temp.td(p_type text, p_payload jsonb, p_extra jsonb default '{}') returns jsonb
language sql as $$
  select tests.ev(p_type, jsonb_build_object('tournament_discipline_id', tests.wid('td')) || p_payload, p_extra)
$$;
create function pg_temp.endev(p_type text, p_entry text, p_end int, p_seq int default null) returns jsonb
language sql as $$
  select tests.ev(p_type,
    jsonb_build_object('subject', jsonb_build_object('subject', 'end', 'entry_id', tests.wid(p_entry), 'end', p_end))
    || case when p_type = 'score.entered' then '{"value": {"kind": "total", "total": 7}}'::jsonb else '{}'::jsonb end,
    jsonb_build_object('stage_id', tests.wid('s1'))
    || case when p_seq is null then '{}'::jsonb else jsonb_build_object(
         'device_id', tests.val('d1'), 'lease_id', tests.val('stale'), 'client_seq', p_seq) end)
$$;
create function pg_temp.resolve(p_outcome text, p_selector jsonb) returns jsonb
language sql as $$
  select tests.ev('quarantine.resolved', jsonb_build_object('outcome', p_outcome) || p_selector)
$$;
create function pg_temp.outcome(p_key text) returns text language sql as $$
  select outcome || coalesce(':' || reason, '') from public.quarantine_outcome where event_id = tests.val(p_key)::uuid
$$;

-- утверждение правил
do $$ begin perform tests.login(tests.wid('u_td')); end $$;
set local role authenticated;
select is(tests.sub(pg_temp.td('rules.approve', jsonb_build_object('rules_hash', repeat('a', 64)))),
  'rejected:params_not_validated', 'params must be validated by the worker first');
reset role;
-- срез v1: параметры с entry_mode double или match.sets воркер отклоняет
-- (params_errors) — утвердить их нельзя
update public.tournament_discipline
  set params_validated_hash = repeat('a', 64),
      params_errors = '[{"path": "$.stages[0].params.entry_mode", "code": "not_enabled_in_v1"}]'
  where id = tests.wid('td');
set local role authenticated;
select is(tests.sub(pg_temp.td('rules.approve', jsonb_build_object('rules_hash', repeat('a', 64)))),
  'rejected:params_not_validated', 'parameters with worker errors (e.g. double entry) are not approvable');
reset role;
update public.tournament_discipline set params_errors = null where id = tests.wid('td');
set local role authenticated;
select is(tests.sub(pg_temp.td('rules.approve', jsonb_build_object('rules_hash', repeat('b', 64)))),
  'rejected:params_not_validated', 'the approved hash must be the validated one');
select is(tests.sub(pg_temp.td('rules.approve', jsonb_build_object('rules_hash', repeat('a', 64)))),
  'accepted', 'technical delegate approves validated rules');
select is(tests.sub(pg_temp.td('rules.approve', jsonb_build_object('rules_hash', repeat('a', 64)))),
  'rejected:rules_already_approved', 'rules are approved once');
reset role;
select ok((select approved_event_id is not null and rules_hash = repeat('a', 64)
           from public.tournament_discipline where id = tests.wid('td')), 'approval is recorded');

-- переутверждение: две подписи разных людей, откат validated
update public.stage set lifecycle = 'validated' where id = tests.wid('s1');
set local role authenticated;
select is(tests.sub(pg_temp.td('rules.reapproval_signed', '{"from_version": 2, "to_version": 3, "reason_code": "bug"}')),
  'rejected:reapproval_from_mismatch', 'reapproval starts from the current version');
select is(tests.sub(pg_temp.td('rules.reapproval_signed', '{"from_version": 1, "to_version": 2, "reason_code": "bug"}')),
  'accepted', 'first reapproval signature');
select is(tests.sub(pg_temp.td('rules.reapproval_signed', '{"from_version": 1, "to_version": 2, "reason_code": "bug"}')),
  'rejected:duplicate_signature', 'one person signs once');
reset role;
select is((select format_version from public.tournament_discipline where id = tests.wid('td')), 1,
  'one signature does not change the version');
do $$ begin perform tests.login(tests.wid('u_hj')); end $$;
set local role authenticated;
select is(tests.sub(pg_temp.td('rules.reapproval_signed', '{"from_version": 1, "to_version": 2, "reason_code": "bug"}')),
  'accepted', 'second signature');
reset role;
select is((select format_version || ':' || (select lifecycle::text from public.stage where id = tests.wid('s1'))
           from public.tournament_discipline where id = tests.wid('td')),
  '2:open', 'the second signature switches the version and rolls validated stages back');
-- опубликованный этап: без решения окончательной инстанции — отказ;
-- с ним — откат в open, повторная публикация только после новой
-- сертификации, задание пересчёта для rules_change_report (§4.6)
update public.stage set lifecycle = 'published' where id = tests.wid('s1');
do $$ begin perform tests.login(tests.wid('u_td')); end $$;
set local role authenticated;
select is(tests.sub(pg_temp.td('rules.reapproval_signed', '{"from_version": 2, "to_version": 3, "reason_code": "bug"}')),
  'rejected:authority_required', 'a published stage needs the final-instance decision');
reset role;
-- решение по этапу другой дисциплины переутверждение не разрешает (ревью 1)
do $$
declare v_disc uuid; v_td uuid; v_comp uuid; v_s uuid;
begin
  insert into public.discipline (org_id, key, name, format_key, format_version, params)
  values (tests.wid('org'), 'other-' || left(gen_random_uuid()::text, 8), '{"en": "Other"}',
          'altyn_orda.puta', 1, '{}')
  returning id into v_disc;
  insert into public.tournament_discipline (tournament_id, discipline_id, params, format_version)
  values (tests.wid('t'), v_disc, '{}', 1) returning id into v_td;
  insert into public.competition (tournament_id, tournament_discipline_id, category_id, kind)
  values (tests.wid('t'), v_td, tests.wid('cat'), 'individual') returning id into v_comp;
  insert into public.stage (competition_id, tournament_id, kind, seq)
  values (v_comp, tests.wid('t'), 'qualification', 1) returning id into v_s;
  perform tests.put('auth_other', tests.raw_event('protest.legacy_decided', v_s, '{"level": "unit"}')::text);
end $$;
set local role authenticated;
select is(tests.sub(pg_temp.td('rules.reapproval_signed', '{"from_version": 2, "to_version": 3, "reason_code": "bug"}',
    jsonb_build_object('authority_ref', tests.val('auth_other')))),
  'rejected:authority_required', 'a decision on a stage of another discipline does not authorize');
select is(tests.sub(pg_temp.td('rules.reapproval_signed', '{"from_version": 2, "to_version": 3, "reason_code": "bug"}',
    jsonb_build_object('authority_ref', tests.val('auth')))),
  'accepted', 'with the final-instance decision the first signature is accepted');
reset role;
do $$ begin perform tests.login(tests.wid('u_hj')); end $$;
set local role authenticated;
select is(tests.sub(pg_temp.td('rules.reapproval_signed', '{"from_version": 2, "to_version": 3, "reason_code": "bug"}',
    jsonb_build_object('authority_ref', tests.val('auth')))),
  'accepted', 'second signature with the decision');
reset role;
select is((select format_version || ':' || (select lifecycle::text from public.stage where id = tests.wid('s1'))
           from public.tournament_discipline where id = tests.wid('td')),
  '3:open', 'the published stage is rolled back to open');
select ok((select scope -> 'stages' @> jsonb_build_array(jsonb_build_object(
              'stage_id', tests.wid('s1'), 'lifecycle_before', 'published'))
           from public.recompute_job
           where reason = 'rules_reapproved' and scope ->> 'to_version' = '3'),
  'the reapproval queues a recompute that lists the previously published stage (rules_change_report)');
do $$ begin perform tests.login(tests.wid('u_director')); end $$;
set local role authenticated;
select is(tests.sub(tests.ev('stage.published', '{}', jsonb_build_object('stage_id', tests.wid('s1')))),
  'rejected:stage_not_certified', 'a rolled-back stage is published again only after recertification');
reset role;
update public.stage set lifecycle = 'open' where id = tests.wid('s1');

-- карантин: истёкшая аренда судьи
do $$ begin perform tests.login(tests.wid('u_j1')); end $$;
set local role authenticated;
do $$
begin
  perform tests.put('qa', tests.submit(pg_temp.endev('score.entered', 'e1', 1, 1)) ->> 'event_id');
  perform tests.submit(pg_temp.endev('score.entered', 'e2', 1));
  perform tests.put('qb', tests.submit(pg_temp.endev('score.submitted', 'e2', 1, 2)) ->> 'event_id');
  perform tests.submit(pg_temp.endev('score.submitted', 'e2', 1));
  perform tests.put('qc', tests.submit(pg_temp.endev('score.entered', 'e1', 2, 3)) ->> 'event_id');
end $$;
reset role;

do $$ begin perform tests.login(tests.wid('u_hj')); end $$;
set local role authenticated;
select is(tests.sub(pg_temp.resolve('accept', jsonb_build_object('filter',
    jsonb_build_object('device_id', gen_random_uuid())))), 'rejected:nothing_to_resolve',
  'a selector that matches nothing');
select is(tests.sub(pg_temp.resolve('accept', jsonb_build_object('event_ids', jsonb_build_array(tests.val('qa'))))),
  'accepted', 'head judge accepts one event');
do $$
begin
  perform tests.submit(pg_temp.resolve('accept', jsonb_build_object('event_ids', jsonb_build_array(tests.val('qb')))));
  perform tests.submit(pg_temp.resolve('reject', jsonb_build_object('filter',
    jsonb_build_object('device_id', tests.val('d1'), 'reason_code', 'lease_expired'))));
end $$;
reset role;
select is(pg_temp.outcome('qa'), 'accept', 'accepted event gets outcome accept');
select is(pg_temp.outcome('qb'), 'reject:side_submitted',
  'an accepted event that no longer fits is rejected with the reason');
select is(pg_temp.outcome('qc'), 'reject', 'the filter rejects the rest of the device queue');
set local role authenticated;
select is(tests.sub(pg_temp.resolve('accept', jsonb_build_object('filter',
    jsonb_build_object('device_id', tests.val('d1'))))), 'rejected:nothing_to_resolve',
  'resolved events are not resolved twice');
reset role;

-- переутверждение: не утверждено; роль вне signer_roles
do $$
begin
  perform tests.world('b');
  perform tests.login(tests.wid('u_hj', 'b'));
end $$;
set local role authenticated;
select is(tests.sub(tests.ev('rules.reapproval_signed', jsonb_build_object(
    'tournament_discipline_id', tests.wid('td', 'b'), 'from_version', 1, 'to_version', 2,
    'reason_code', 'bug'), '{}', 'b')),
  'rejected:rules_not_approved', 'reapproval needs approved rules');
reset role;
update public.tournament set settings = jsonb_set(settings, '{reapproval,signer_roles}', '["technical_delegate"]')
  where id = tests.wid('t');
do $$ begin perform tests.login(tests.wid('u_hj')); end $$;
set local role authenticated;
select is(tests.sub(pg_temp.td('rules.reapproval_signed', '{"from_version": 3, "to_version": 4, "reason_code": "bug"}')),
  'rejected:not_signer', 'a role outside reapproval signer_roles does not sign');
reset role;

-- чужой турнир: id карантина другого турнира — как несуществующий
do $$
begin
  perform tests.put('foreign', tests.raw_event('score.entered', tests.wid('s1', 'b'),
    '{"ingest_status": "quarantined", "ingest_reason": "manual_import", "level": "unit"}')::text);
end $$;
set local role authenticated;
select is(tests.sub(pg_temp.resolve('accept', jsonb_build_object('event_ids', jsonb_build_array(tests.val('foreign'))))),
  'rejected:nothing_to_resolve', 'event ids of another tournament are not revealed');
reset role;

-- событие этапа, который уже не open: разбор его не принимает и этап не открывает
do $$ begin perform tests.login(tests.wid('u_j1')); end $$;
set local role authenticated;
do $$ begin
  perform tests.put('qd', tests.submit(pg_temp.endev('score.entered', 'e2', 3, 4)) ->> 'event_id');
end $$;
reset role;
update public.stage set lifecycle = 'validated' where id = tests.wid('s1');
do $$ begin perform tests.login(tests.wid('u_hj')); end $$;
set local role authenticated;
do $$ begin
  perform tests.submit(pg_temp.resolve('accept', jsonb_build_object('event_ids', jsonb_build_array(tests.val('qd')))));
end $$;
reset role;
select is(pg_temp.outcome('qd') || ':' || (select lifecycle::text from public.stage where id = tests.wid('s1')),
  'reject:stage_not_open:validated', 'an event of a closed stage is rejected, the stage stays closed');

-- отзыв сертификации без решения окончательной инстанции из карантина не проходит
update public.stage set lifecycle = 'certified' where id = tests.wid('s1');
set local role authenticated;
do $$ begin
  perform tests.put('qr', tests.submit(tests.ev('certification.revoked', '{"reason_code": "error"}',
    jsonb_build_object('stage_id', tests.wid('s1')))) ->> 'event_id');
  perform tests.submit(pg_temp.resolve('accept', jsonb_build_object('event_ids', jsonb_build_array(tests.val('qr')))));
end $$;
reset role;
select is(pg_temp.outcome('qr') || ':' || (select lifecycle::text from public.stage where id = tests.wid('s1')),
  'reject:authority_required:certified', 'releasing a revoke does not replace the final-instance decision');
update public.stage set lifecycle = 'open' where id = tests.wid('s1');

-- выпущенное disputed-подтверждение подаёт протест, как живое
update public.tournament
  set settings = jsonb_set(settings, '{protest_board,roles}', '["credentials_chair", "head_judge"]')
  where id = tests.wid('t');
do $$ begin perform tests.login(tests.wid('u_j1')); end $$;
set local role authenticated;
do $$ begin
  perform tests.submit(pg_temp.endev('score.entered', 'e1', 3));
  perform tests.submit(pg_temp.endev('score.submitted', 'e1', 3));
  perform tests.put('qe', tests.submit(tests.ev('confirmation.recorded', jsonb_build_object(
    'subject', jsonb_build_object('subject', 'end', 'entry_id', tests.wid('e1'), 'end', 3),
    'outcome', 'disputed'), jsonb_build_object('stage_id', tests.wid('s1'),
    'device_id', tests.val('d1'), 'lease_id', tests.val('stale'), 'client_seq', 5))) ->> 'event_id');
end $$;
reset role;
do $$ begin perform tests.login(tests.wid('u_hj')); end $$;
set local role authenticated;
do $$ begin
  perform tests.submit(pg_temp.resolve('accept', jsonb_build_object('event_ids', jsonb_build_array(tests.val('qe')))));
end $$;
reset role;
select is((select string_agg(c.status || ':' || sd.authority_state::text, ',')
           from public.protest_case c
           join public.result_unit u on u.id = c.unit_id
           join public.result_unit_side sd on sd.unit_id = c.unit_id and sd.side = c.side
           where u.kind = 'end' and u.entry_id = tests.wid('e1') and u.seq = 3),
  'open:disputed', 'the released dispute files the automatic protest');
select ok(exists (select 1 from public.event_log where type = 'protest.filed' and ingest_status = 'accepted'
                  and authority_ref = tests.val('qe')::uuid),
  'the automatic protest refers to the released confirmation');

-- выпущенная подпись коллегии считается наравне с принятой
do $$
begin
  perform tests.put('pq', (select c.id from public.protest_case c join public.result_unit u on u.id = c.unit_id
    where u.kind = 'end' and u.entry_id = tests.wid('e1') and u.seq = 3)::text);
  perform tests.put('dc', tests.device(tests.wid('u_cred'))::text);
  update public.device set revoked_at = now() - interval '1 second' where id = tests.val('dc')::uuid;
  perform tests.login(tests.wid('u_cred'));
end $$;
set local role authenticated;
do $$ begin
  perform tests.put('qf', tests.submit(tests.ev('protest.decision_signed',
    jsonb_build_object('protest_id', tests.val('pq'), 'outcome', 'upheld'),
    jsonb_build_object('stage_id', tests.wid('s1'), 'device_id', tests.val('dc')))) ->> 'event_id');
end $$;
reset role;
do $$ begin perform tests.login(tests.wid('u_hj')); end $$;
set local role authenticated;
do $$ begin
  perform tests.submit(pg_temp.resolve('accept', jsonb_build_object('event_ids', jsonb_build_array(tests.val('qf')))));
end $$;
reset role;
select is((select status from public.protest_case where id = tests.val('pq')::uuid) || ':' || pg_temp.outcome('qf'),
  'open:accept', 'a released signature alone does not reach the quorum');
-- проекция этапа ещё не видела разрешение: этап не актуален
insert into public.proj_stage_status (stage_id, tournament_id, cursor_tx, cursor_seq,
  computed_at_stage_event_no, flags, computed_at_seq, core_version)
select tests.wid('s1'), tests.wid('t'), pg_current_xact_id(), max(seq), 0, '{}', max(seq), 'test'
from public.event_log where stage_id = tests.wid('s1');
select ok(not nysana_private.stage_fresh(tests.wid('s1')),
  'a release above the projection cursor makes the stage stale');
update public.proj_stage_status set cursor_seq = (select max(seq) from public.event_log)
  where stage_id = tests.wid('s1');
select ok(nysana_private.stage_fresh(tests.wid('s1')), 'once the cursor passes the release the stage is fresh');

do $$ begin perform tests.login(tests.wid('u_cred')); end $$;
set local role authenticated;
select is(tests.sub(tests.ev('protest.decision_signed',
    jsonb_build_object('protest_id', tests.val('pq'), 'outcome', 'upheld'),
    jsonb_build_object('stage_id', tests.wid('s1')))),
  'rejected:duplicate_signature', 'the released signature counts for duplicate_signature');
reset role;
do $$ begin perform tests.login(tests.wid('u_hj')); end $$;
set local role authenticated;
do $$ begin
  perform tests.submit(tests.ev('protest.decision_signed',
    jsonb_build_object('protest_id', tests.val('pq'), 'outcome', 'upheld'),
    jsonb_build_object('stage_id', tests.wid('s1'))));
end $$;
reset role;
select is((select status || ':' || outcome from public.protest_case where id = tests.val('pq')::uuid),
  'decided:upheld', 'the tally of a later signature counts the released one');

-- выпущенное match.completed открывает окно протеста матча
do $$
begin
  perform tests.force_start(tests.wid('s2'));
  perform tests.put('m11', tests.match_id(tests.wid('s2'), 'main', 1, 1)::text);
  perform tests.login(tests.wid('u_j1'));
end $$;
set local role authenticated;
do $$
declare v_side int; v_entry text;
begin
  foreach v_side in array array[1, 2] loop
    v_entry := case v_side when 1 then 'e1' else 'e4' end;
    perform tests.submit(tests.ev('score.entered', jsonb_build_object('subject', jsonb_build_object(
      'subject', 'round', 'match_id', tests.val('m11'), 'round', 1, 'side', v_side,
      'entry_id', tests.wid(v_entry)), 'value', '{"kind": "total", "total": 5}'::jsonb),
      jsonb_build_object('stage_id', tests.wid('s2'))));
    perform tests.submit(tests.ev('score.submitted', jsonb_build_object('subject', jsonb_build_object(
      'subject', 'round', 'match_id', tests.val('m11'), 'round', 1, 'side', v_side,
      'entry_id', tests.wid(v_entry))), jsonb_build_object('stage_id', tests.wid('s2'))));
  end loop;
  perform tests.put('qg', tests.submit(tests.ev('match.completed',
    jsonb_build_object('match_id', tests.val('m11')),
    jsonb_build_object('stage_id', tests.wid('s2'), 'device_id', tests.val('d1'),
      'lease_id', tests.val('stale'), 'client_seq', 6))) ->> 'event_id');
end $$;
reset role;
select is((select ingest_status::text || ':' || (select count(*) from public.result_unit_side s
             join public.result_unit u on u.id = s.unit_id
             where u.match_id = tests.val('m11')::uuid and s.protest_deadline is not null)
           from public.event_log where event_id = tests.val('qg')::uuid),
  'quarantined:0', 'a quarantined completion opens no window');
do $$ begin perform tests.login(tests.wid('u_hj')); end $$;
set local role authenticated;
do $$ begin
  perform tests.submit(pg_temp.resolve('accept', jsonb_build_object('event_ids', jsonb_build_array(tests.val('qg')))));
end $$;
reset role;
select is((select array_agg(distinct s.protest_deadline) from public.result_unit_side s
           join public.result_unit u on u.id = s.unit_id where u.match_id = tests.val('m11')::uuid),
  array[(select effective_at from public.event_log where event_id = tests.val('qg')::uuid) + interval '30 minutes'],
  'the released completion recomputes the match deadlines');

-- ревью 1: цель с исходом reject — как отклонённая
do $$ begin perform tests.login(tests.wid('u_j1')); end $$;
set local role authenticated;
select is(tests.sub(tests.ev('score.voided', '{"reason_code": "error"}',
    jsonb_build_object('stage_id', tests.wid('s1'), 'supersedes_event_id', tests.val('qc')))),
  'rejected:supersedes_target_rejected', 'a target rejected from quarantine cannot be corrected');

-- фильтры client_seq (включительно), lease_id; смешанный список id
do $$ begin
  perform tests.put('q10', tests.submit(pg_temp.endev('score.entered', 'e1', 4, 10)) ->> 'event_id');
  perform tests.put('q11', tests.submit(pg_temp.endev('score.entered', 'e1', 5, 11)) ->> 'event_id');
  perform tests.put('q12', tests.submit(pg_temp.endev('score.entered', 'e1', 6, 12)) ->> 'event_id');
  perform tests.put('q13', tests.submit(pg_temp.endev('score.entered', 'e1', 7, 13)) ->> 'event_id');
end $$;
reset role;
do $$ begin perform tests.login(tests.wid('u_hj')); end $$;
set local role authenticated;
do $$ begin
  perform tests.submit(pg_temp.resolve('reject', jsonb_build_object('filter', jsonb_build_object(
    'device_id', tests.val('d1'), 'client_seq_from', 10, 'client_seq_to', 11))));
end $$;
reset role;
select is(array[pg_temp.outcome('q10'), pg_temp.outcome('q11'), coalesce(pg_temp.outcome('q12'), '-')],
  array['reject', 'reject', '-'], 'client_seq_from/to select an inclusive range');
set local role authenticated;
do $$ begin
  perform tests.submit(pg_temp.resolve('reject', jsonb_build_object('event_ids',
    jsonb_build_array(tests.val('q13'), tests.val('foreign')))));
end $$;
reset role;
select is(pg_temp.outcome('q13') || ':' || coalesce(
    (select outcome from public.quarantine_outcome where event_id = tests.val('foreign')::uuid), '-'),
  'reject:-', 'foreign ids in a mixed list are ignored like non-existent ones');
set local role authenticated;
do $$ begin
  perform tests.submit(pg_temp.resolve('accept', jsonb_build_object('filter', jsonb_build_object(
    'lease_id', tests.val('stale')))));
end $$;
reset role;
select is(pg_temp.outcome('q12'), 'accept', 'the lease filter selects the rest of the lease queue');

-- ревью 1: разбор в карантине не выпускается; внешний разбор не зацикливается
do $$
begin
  perform tests.put('dh', tests.device(tests.wid('u_hj'))::text);
  update public.device set revoked_at = now() - interval '1 second' where id = tests.val('dh')::uuid;
  perform tests.login(tests.wid('u_j1'));
end $$;
set local role authenticated;
do $$ begin
  perform tests.put('e0', tests.submit(pg_temp.endev('score.entered', 'e1', 8, 20)) ->> 'event_id');
end $$;
reset role;
do $$ begin perform tests.login(tests.wid('u_hj')); end $$;
set local role authenticated;
select is(tests.sub(pg_temp.resolve('reject', jsonb_build_object('filter',
    jsonb_build_object('device_id', tests.val('d1')))) || jsonb_build_object('device_id', tests.val('dh'))),
  'quarantined:device_revoked', 'a resolution from a revoked device is quarantined');
reset role;
do $$ begin
  perform tests.put('q1', (select event_id::text from public.event_log
    where type = 'quarantine.resolved' and device_id = tests.val('dh')::uuid));
end $$;
do $$ begin perform tests.login(tests.wid('u_j1')); end $$;
set local role authenticated;
do $$ begin
  perform tests.put('ee', tests.submit(pg_temp.endev('score.entered', 'e1', 9, 21)) ->> 'event_id');
end $$;
reset role;
do $$ begin perform tests.login(tests.wid('u_hj')); end $$;
set local role authenticated;
select is(tests.sub(pg_temp.resolve('accept', jsonb_build_object('event_ids',
    jsonb_build_array(tests.val('q1'), tests.val('ee'))))),
  'accepted', 'releasing a quarantined resolution together with a device event terminates');
reset role;
select is(array[pg_temp.outcome('q1'), pg_temp.outcome('ee'), coalesce(pg_temp.outcome('e0'), '-')],
  array['reject:resolution_not_releasable', 'accept', '-'],
  'the nested resolution is not released; the listed event is');

-- ревью 1: stage.protest_window_changed из карантина — по живому правилу
update public.stage set lifecycle = 'validated' where id = tests.wid('s1');
set local role authenticated;
do $$ begin
  perform tests.put('qw', tests.submit(tests.ev('stage.protest_window_changed',
    '{"duration_s": 600, "anchor": "unit_submitted"}',
    jsonb_build_object('stage_id', tests.wid('s1'), 'device_id', tests.val('dh')))) ->> 'event_id');
  perform tests.submit(pg_temp.resolve('accept', jsonb_build_object('event_ids', jsonb_build_array(tests.val('qw')))));
end $$;
reset role;
select is(pg_temp.outcome('qw') || ':' || (select (protest_window ->> 'duration_s') || ':' || lifecycle::text
                                           from public.stage where id = tests.wid('s1')),
  'accept:600:validated', 'a released protest window change applies to a validated stage');

select * from finish();
rollback;
