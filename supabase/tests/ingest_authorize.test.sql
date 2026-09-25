begin;
\ir _support/helpers.psql
select plan(39 + 2 * (select count(*)::int from public.event_type_rule
  where permission is not null and type not in ('score.corrected', 'score.voided'))
  + (select count(*)::int from public.event_type_rule where alt_permission is not null));

do $$
declare v_unit uuid; v_m uuid;
begin
  perform tests.world();
  perform tests.force_start(tests.wid('s1'));
  perform tests.force_start(tests.wid('s2'));
  -- подход e1 (мишень 1) со стороной в entered; матч e1–e4 (мишень 1) с одной стороной
  insert into public.result_unit (stage_id, tournament_id, kind, entry_id, seq)
  values (tests.wid('s1'), tests.wid('t'), 'end', tests.wid('e1'), 1) returning id into v_unit;
  insert into public.result_unit_side (unit_id, side, entry_id, tournament_id)
  values (v_unit, 1, tests.wid('e1'), tests.wid('t'));
  v_m := tests.match_id(tests.wid('s2'), 'main', 1, 1);
  perform tests.put('m11', v_m::text);
  perform tests.put('j1_score', tests.raw_event('score.entered', tests.wid('s1'), jsonb_build_object(
    'level', 'unit', 'unit_id', v_unit, 'side', 1,
    'author_user_id', tests.wid('u_j1'), 'author_person_id', tests.person_of(tests.wid('u_j1'))))::text);
  perform tests.put('tie', tests.raw_event('tie.resolved', tests.wid('s1'))::text);
  perform tests.put('d1', tests.device(tests.wid('u_j1'))::text);
  perform tests.put('lease1', tests.lease(tests.wid('u_j1'), tests.val('d1')::uuid, '{"targets": [1]}')::text);
  insert into public.proj_match (match_id, tournament_id, entry1, entry2, computed_at_seq, core_version)
  values (v_m, tests.wid('t'), tests.wid('e1'), tests.wid('e4'), 0, 'test');
end $$;

-- результат шагов 12 и 14–15 для события от имени p_user
create function pg_temp.az(p_user text, p_env jsonb, p_lease text default null) returns text
language plpgsql as $$
declare
  r public.event_log := tests.row(jsonb_build_object(
    'author_user_id', tests.wid(p_user),
    'author_person_id', tests.person_of(tests.wid(p_user)),
    'server_received_at', now(),
    'lease_id', case when p_lease is null then null else tests.val(p_lease) end) || p_env);
  v_ctx jsonb := nysana_private.ingest_resolve(r);
  v nysana_private.verdict;
begin
  if v_ctx ? 'reject' then return 'resolve:' || (v_ctx ->> 'reject'); end if;
  v := nysana_private.ingest_authorize(r, v_ctx,
    (select l from public.scoring_lease l where l.id = r.lease_id));
  return coalesce('reject:' || v.reject, 'quarantine:' || v.quarantine, 'ok');
end $$;

create function pg_temp.score(p_entry text, p_extra jsonb default '{}') returns jsonb
language sql as $$
  select jsonb_build_object('type', 'score.entered', 'stage_id', tests.wid('s1'),
    'payload', jsonb_build_object('subject', jsonb_build_object('subject', 'end',
      'entry_id', tests.wid(p_entry), 'end', 1),
      'value', '{"kind": "total", "total": 5}'::jsonb)) || p_extra
$$;

select is(pg_temp.az('u_j1', pg_temp.score('e1')), 'ok', 'judge scores own target');
select is(pg_temp.az('u_j1', pg_temp.score('e3')), 'reject:no_permission', 'judge cannot score another target');
select is(pg_temp.az('u_j1', pg_temp.score('e3'), 'lease1'), 'reject:outside_lease',
  'offline event outside the lease is rejected');
select is(pg_temp.az('u_hj', pg_temp.score('e1')), 'reject:no_permission', 'head judge has no score.write');
select is(pg_temp.az('u_hj', pg_temp.score('e1', jsonb_build_object('source', 'paper',
    'on_behalf_of_person_id', tests.person_of(tests.wid('u_j1'))))), 'ok',
  'head judge enters a paper card on behalf');
select is(pg_temp.az('u_j1', pg_temp.score('e1', jsonb_build_object('source', 'paper',
    'on_behalf_of_person_id', tests.person_of(tests.wid('u_j2'))))), 'reject:no_permission',
  'a judge cannot enter on behalf');

-- стороны раунда: права по мишени стороны
select is(pg_temp.az('u_j2', jsonb_build_object('type', 'score.entered', 'stage_id', tests.wid('s2'),
    'payload', jsonb_build_object('subject', jsonb_build_object('subject', 'round',
      'match_id', tests.val('m11'), 'round', 1, 'side', 2, 'entry_id', tests.wid('e4')),
      'value', '{"kind": "total", "total": 5}'::jsonb))),
  'reject:no_permission', 'judge of target 2 cannot score a side on target 1');
select is(pg_temp.az('u_j1', jsonb_build_object('type', 'match.completed', 'stage_id', tests.wid('s2'),
    'payload', jsonb_build_object('match_id', tests.val('m11')))), 'ok',
  'judge of the match target completes the match');
select is(pg_temp.az('u_j2', jsonb_build_object('type', 'match.completed', 'stage_id', tests.wid('s2'),
    'payload', jsonb_build_object('match_id', tests.val('m11')))), 'reject:no_permission',
  'judge of another target cannot complete the match');
select is(pg_temp.az('u_hj', jsonb_build_object('type', 'match.completed', 'stage_id', tests.wid('s2'),
    'payload', jsonb_build_object('match_id', tests.val('m11')))), 'ok',
  'head judge completes a match with score.correct');

-- сторона матча: заявка стороны известна серверу, заявленная не подменяет её
create function pg_temp.round(p_side int, p_entry text) returns jsonb
language sql as $$
  select jsonb_build_object('type', 'score.entered', 'stage_id', tests.wid('s2'),
    'payload', jsonb_build_object('subject', jsonb_build_object('subject', 'round',
      'match_id', tests.val('m11'), 'round', 1, 'side', p_side, 'entry_id', tests.wid(p_entry)),
      'value', '{"kind": "total", "total": 5}'::jsonb))
$$;
create function pg_temp.measured(p_side int, p_entry text) returns jsonb
language sql as $$
  select jsonb_build_object('type', 'shootoff.measured', 'stage_id', tests.wid('s2'),
    'payload', jsonb_build_object('match_id', tests.val('m11'), 'side', p_side,
      'entry_id', tests.wid(p_entry), 'distance_mm', 10))
$$;
-- (а) известна проекция матча
select is(pg_temp.az('u_j2', pg_temp.round(2, 'e2')), 'reject:no_permission',
  'a side claimed with an entry of own target is checked against the projected side entry');
select is(pg_temp.az('u_j2', pg_temp.measured(2, 'e2')), 'reject:no_permission',
  'a shoot-off measure for an entry outside the match is rejected');
select is(pg_temp.az('u_j1', pg_temp.round(2, 'e4')), 'ok', 'judge of the match target scores a side');
select is(pg_temp.az('u_j1', pg_temp.measured(1, 'e1')), 'ok',
  'judge of the match target measures a shoot-off');
-- проекция важнее строк других единиц: подложенная строка стороны 2 раунда 3 = e2
do $$
declare v_unit uuid;
begin
  insert into public.result_unit (stage_id, tournament_id, kind, match_id, seq)
  values (tests.wid('s2'), tests.wid('t'), 'round', tests.val('m11')::uuid, 3) returning id into v_unit;
  insert into public.result_unit_side (unit_id, side, entry_id, tournament_id)
  values (v_unit, 2, tests.wid('e2'), tests.wid('t'));
  perform tests.put('planted', v_unit::text);
end $$;
create function pg_temp.round2(p_entry text) returns jsonb
language sql as $$
  select jsonb_set(pg_temp.round(2, p_entry), '{payload,subject,round}', '2')
$$;
select is(pg_temp.az('u_j2', pg_temp.round2('e2')), 'reject:no_permission',
  'the projected side entry wins over another unit''s side row');
select is(pg_temp.az('u_j1', pg_temp.round2('e4')), 'ok',
  'the real side judge scores a new round despite a stray side row');
delete from public.result_unit_side where unit_id = tests.val('planted')::uuid;
delete from public.result_unit where id = tests.val('planted')::uuid;
-- (б) проекции нет, есть только строка стороны от принятой оценки u_j1
delete from public.proj_match where match_id = tests.val('m11')::uuid;
do $$
declare v_unit uuid;
begin
  insert into public.result_unit (stage_id, tournament_id, kind, match_id, seq)
  values (tests.wid('s2'), tests.wid('t'), 'round', tests.val('m11')::uuid, 1) returning id into v_unit;
  insert into public.result_unit_side (unit_id, side, entry_id, tournament_id)
  values (v_unit, 2, tests.wid('e4'), tests.wid('t'));
end $$;
select is(pg_temp.az('u_j2', pg_temp.round(2, 'e2')), 'reject:no_permission',
  'a side claimed with an entry of own target is checked against the stored side entry');
select is(pg_temp.az('u_j2', jsonb_build_object('type', 'match.completed', 'stage_id', tests.wid('s2'),
    'payload', jsonb_build_object('match_id', tests.val('m11')))), 'reject:no_permission',
  'match completion uses only server-known sides');
select is(pg_temp.az('u_j2', pg_temp.measured(2, 'e2')), 'reject:no_permission',
  'a shoot-off measure must name a server-known match entry');
select is(pg_temp.az('u_j1', pg_temp.round(2, 'e4')), 'ok', 'judge of the side target still scores it');
-- (в) у матча e2–e3 (мишень 2) серверу известна только сторона 1
insert into public.proj_match (match_id, tournament_id, entry1, entry2, computed_at_seq, core_version)
values (tests.match_id(tests.wid('s2'), 'main', 1, 2), tests.wid('t'), tests.wid('e2'), null, 0, 'test');
select is(pg_temp.az('u_j2', jsonb_build_object('type', 'shootoff.measured', 'stage_id', tests.wid('s2'),
    'payload', jsonb_build_object('match_id', tests.match_id(tests.wid('s2'), 'main', 1, 2),
      'side', 2, 'entry_id', tests.wid('e3'), 'distance_mm', 10))), 'ok',
  'a shoot-off measure for the unknown side uses the claimed entry');
select is(pg_temp.az('u_j2', jsonb_build_object('type', 'shootoff.measured', 'stage_id', tests.wid('s2'),
    'payload', jsonb_build_object('match_id', tests.match_id(tests.wid('s2'), 'main', 1, 2),
      'side', 1, 'entry_id', tests.wid('e3'), 'distance_mm', 10))), 'reject:no_permission',
  'a shoot-off measure must name the known entry of its side');

-- протесты: только своя делегация
select is(pg_temp.az('u_tm1', jsonb_build_object('type', 'protest.filed', 'stage_id', tests.wid('s1'),
    'payload', jsonb_build_object('protest_id', gen_random_uuid(), 'subject',
      jsonb_build_object('subject', 'end', 'entry_id', tests.wid('e1'), 'end', 1)))), 'ok',
  'team manager files for own delegation');
select is(pg_temp.az('u_tm1', jsonb_build_object('type', 'protest.filed', 'stage_id', tests.wid('s1'),
    'payload', jsonb_build_object('protest_id', gen_random_uuid(), 'subject',
      jsonb_build_object('subject', 'end', 'entry_id', tests.wid('e3'), 'end', 1)))), 'reject:no_permission',
  'team manager cannot file for another delegation');

-- исправления
select is(pg_temp.az('u_j1', jsonb_build_object('type', 'score.voided', 'stage_id', tests.wid('s1'),
    'supersedes_event_id', tests.val('j1_score'), 'payload', '{"reason_code": "typo"}'::jsonb)), 'ok',
  'a judge voids own unconfirmed score');
select is(pg_temp.az('u_j2', jsonb_build_object('type', 'score.voided', 'stage_id', tests.wid('s1'),
    'supersedes_event_id', tests.val('j1_score'), 'payload', '{"reason_code": "typo"}'::jsonb)), 'reject:no_permission',
  'another judge cannot void it');
select is(pg_temp.az('u_hj', jsonb_build_object('type', 'score.voided', 'stage_id', tests.wid('s1'),
    'supersedes_event_id', tests.val('j1_score'), 'payload', '{"reason_code": "typo"}'::jsonb)), 'ok',
  'head judge voids any score');
update public.result_unit_side set authority_state = 'confirmed';
select is(pg_temp.az('u_j1', jsonb_build_object('type', 'score.corrected', 'stage_id', tests.wid('s1'),
    'supersedes_event_id', tests.val('j1_score'),
    'payload', '{"value": {"kind": "total", "total": 4}, "reason_code": "typo"}'::jsonb)), 'reject:no_permission',
  'after confirmation only the head judge corrects');
select is(pg_temp.az('u_hj', jsonb_build_object('type', 'score.voided', 'stage_id', tests.wid('s1'),
    'supersedes_event_id', tests.val('tie'), 'payload', '{"reason_code": "error"}'::jsonb)), 'ok',
  'head judge annuls a stage decision');
select is(pg_temp.az('u_j1', jsonb_build_object('type', 'score.voided', 'stage_id', tests.wid('s1'),
    'supersedes_event_id', tests.val('tie'), 'payload', '{"reason_code": "error"}'::jsonb)), 'reject:no_permission',
  'a judge cannot annul a stage decision');

-- прочие типы
select is(pg_temp.az('u_time', jsonb_build_object('type', 'timer.started', 'stage_id', tests.wid('s1'),
    'payload', '{"phase": "end_1", "duration_s": 180}'::jsonb)), 'ok', 'timekeeper controls the timer');
select is(pg_temp.az('u_td', jsonb_build_object('type', 'rules.approve',
    'payload', jsonb_build_object('tournament_discipline_id', tests.wid('td'), 'rules_hash', repeat('a', 64)))),
  'ok', 'technical delegate approves rules');
select is(pg_temp.az('u_hj', jsonb_build_object('type', 'rules.approve',
    'payload', jsonb_build_object('tournament_discipline_id', tests.wid('td'), 'rules_hash', repeat('a', 64)))),
  'reject:no_permission', 'head judge does not approve rules');
select is(pg_temp.az('u_j1', jsonb_build_object('type', 'quarantine.resolved',
    'payload', '{"outcome": "accept", "event_ids": ["00000000-0000-7000-8000-000000000001"]}'::jsonb)),
  'reject:no_permission', 'a judge cannot resolve quarantine');

-- аренда: в области аренды и с правом — принимается
select is(pg_temp.az('u_j1', pg_temp.score('e1'), 'lease1'), 'ok', 'leased event in scope with the right');
-- аренда у того, у кого права не было, — отказ, а не карантин
select tests.put('d_time', tests.device(tests.wid('u_time'))::text);
select tests.put('lease_time', tests.lease(tests.wid('u_time'), tests.val('d_time')::uuid)::text);
select is(pg_temp.az('u_time', pg_temp.score('e1'), 'lease_time'), 'reject:no_permission',
  'a lease holder who never had score.write is rejected');

-- Review Focus 3: назначение отозвано, живая аренда — карантин, а не отказ.
-- Внутри одной транзакции now() неизменен, поэтому интервал назначения
-- сдвигается в прошлое целиком (в рабочей системе отзыв меняет только valid_to).
alter table public.staff_assignment disable trigger staff_assignment_check;
update public.staff_assignment
  set valid_from = now() - interval '2 hours', valid_to = now() - interval '1 hour'
  where person_id = tests.person_of(tests.wid('u_j1'));
alter table public.staff_assignment enable trigger staff_assignment_check;
-- аренда выдана, пока назначение действовало
update public.scoring_lease set issued_at = now() - interval '90 minutes'
  where id = tests.val('lease1')::uuid;
select is(pg_temp.az('u_j1', pg_temp.score('e1'), 'lease1'), 'quarantine:outside_assignment',
  'revoked assignment with a live lease goes to quarantine');
select is(pg_temp.az('u_j1', pg_temp.score('e1')), 'reject:no_permission',
  'the same judge online, without a lease, is rejected');
select tests.put('lease_late', tests.lease(tests.wid('u_j1'), tests.val('d1')::uuid,
  '{"targets": [1]}')::text);
select is(pg_temp.az('u_j1', pg_temp.score('e1'), 'lease_late'), 'reject:no_permission',
  'a lease issued after the assignment ended does not quarantine');

-- §10.1 дополнения: каждая строка «событие → право». Для каждого типа —
-- человек с ролью только из этого права проходит, человек со всеми правами,
-- кроме основного и альтернативного, получает no_permission.
-- (Исправления score.corrected/voided проверены выше: их право зависит от цели.)
create function pg_temp.perm_matrix() returns setof text language plpgsql as $$
declare
  r public.event_type_rule;
  v_x uuid;
  v_y uuid;
  v_role_x uuid;
  v_role_y uuid;
  e public.event_log;
  v_ctx jsonb;
begin
  for r in select * from public.event_type_rule
           where permission is not null and type not in ('score.corrected', 'score.voided')
           order by type loop
    insert into public.role (org_id, key, name, permissions)
    values (tests.wid('org'), 'x_' || replace(r.type, '.', '_'), '{}', array[r.permission])
    returning id into v_role_x;
    insert into public.role (org_id, key, name, permissions)
    values (tests.wid('org'), 'y_' || replace(r.type, '.', '_'), '{}',
            array(select p from unnest(enum_range(null::public.permission)) p
                  where p <> r.permission and p is distinct from r.alt_permission))
    returning id into v_role_y;
    v_x := tests.new_user('x');
    v_y := tests.new_user('y');
    insert into public.staff_assignment (tournament_id, person_id, role_id)
    values (tests.wid('t'), tests.person_of(v_x), v_role_x),
           (tests.wid('t'), tests.person_of(v_y), v_role_y);
    v_ctx := jsonb_build_object('level',
      case when r.level = 'tournament' then 'tournament' else 'stage' end);
    e := tests.row(jsonb_build_object('type', r.type,
      'stage_id', case when r.level = 'tournament' then null else tests.wid('s1') end,
      'author_user_id', v_x, 'author_person_id', tests.person_of(v_x),
      'server_received_at', now()));
    return next ok((nysana_private.ingest_authorize(e, v_ctx, null)).reject is null,
      r.type || ': the rule permission allows it');
    e.author_user_id := v_y;
    e.author_person_id := tests.person_of(v_y);
    return next is((nysana_private.ingest_authorize(e, v_ctx, null)).reject, 'no_permission',
      r.type || ': without the permission it is rejected');
  end loop;
end $$;
select * from pg_temp.perm_matrix();

-- Альтернативное право правила тоже допускает событие.
create function pg_temp.alt_matrix() returns setof text language plpgsql as $$
declare
  r public.event_type_rule;
  v_x uuid;
  v_role uuid;
  e public.event_log;
begin
  for r in select * from public.event_type_rule where alt_permission is not null order by type loop
    insert into public.role (org_id, key, name, permissions)
    values (tests.wid('org'), 'alt_' || replace(r.type, '.', '_'), '{}', array[r.alt_permission])
    returning id into v_role;
    v_x := tests.new_user('alt');
    insert into public.staff_assignment (tournament_id, person_id, role_id)
    values (tests.wid('t'), tests.person_of(v_x), v_role);
    e := tests.row(jsonb_build_object('type', r.type, 'stage_id', tests.wid('s1'),
      'author_user_id', v_x, 'author_person_id', tests.person_of(v_x),
      'on_behalf_of_person_id', case when r.alt_permission = 'score.enter_on_behalf'
        then tests.person_of(tests.wid('u_j1')) end,
      'server_received_at', now()));
    return next ok((nysana_private.ingest_authorize(e, '{"level": "stage"}', null)).reject is null,
      r.type || ': the alternative permission allows it');
  end loop;
end $$;
select * from pg_temp.alt_matrix();

select * from finish();
rollback;
