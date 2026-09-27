begin;
\ir _support/helpers.psql
select plan(43);

do $$
begin
  perform tests.world();
  perform tests.world('b');
  update public.tournament
    set settings = jsonb_set(settings, '{protest_board,roles}', '["credentials_chair", "head_judge"]')
    where id = tests.wid('t');
  perform tests.force_start(tests.wid('s1'));
  perform tests.force_start(tests.wid('s2'));
  perform tests.put('m11', tests.match_id(tests.wid('s2'), 'main', 1, 1)::text);
  perform tests.put('p1', gen_random_uuid()::text);
  perform tests.put('p2', gen_random_uuid()::text);
end $$;

create function pg_temp.endev(p_type text, p_entry text, p_end int, p_world text default 'a',
                              p_extra jsonb default '{}') returns jsonb
language sql as $$
  select tests.ev(p_type,
    jsonb_build_object('subject', jsonb_build_object('subject', 'end',
      'entry_id', tests.wid(p_entry, p_world), 'end', p_end))
    || case when p_type = 'score.entered' then '{"value": {"kind": "total", "total": 7}}'::jsonb
            else '{}'::jsonb end,
    jsonb_build_object('stage_id', tests.wid('s1', p_world)) || p_extra, p_world)
$$;
create function pg_temp.protest(p_id text, p_entry text, p_end int, p_world text default 'a',
                                p_extra jsonb default '{}') returns jsonb
language sql as $$
  select tests.ev('protest.filed', jsonb_build_object('protest_id', tests.val(p_id),
      'subject', jsonb_build_object('subject', 'end', 'entry_id', tests.wid(p_entry, p_world), 'end', p_end)),
    jsonb_build_object('stage_id', tests.wid('s1', p_world)) || p_extra, p_world)
$$;
create function pg_temp.sign(p_id text, p_outcome text) returns jsonb
language sql as $$
  select tests.ev('protest.decision_signed',
    jsonb_build_object('protest_id', tests.val(p_id), 'outcome', p_outcome),
    jsonb_build_object('stage_id', tests.wid('s1')))
$$;
create function pg_temp.side(p_entry text, p_end int) returns public.result_unit_side
language sql as $$
  select s from public.result_unit_side s join public.result_unit u on u.id = s.unit_id
  where u.kind = 'end' and u.entry_id = tests.wid(p_entry) and u.seq = p_end
$$;
create function pg_temp.as_user(p_user text) returns void
language sql as $$ select tests.login(tests.wid(p_user)) $$;
create function pg_temp.resolve(p_outcome text, p_selector jsonb) returns jsonb
language sql as $$
  select tests.ev('quarantine.resolved', jsonb_build_object('outcome', p_outcome) || p_selector)
$$;

-- судья отправляет подходы
do $$
begin
  perform pg_temp.as_user('u_j1');
end $$;
set local role authenticated;
do $$
begin
  perform tests.submit(pg_temp.endev('score.entered', 'e1', 1));
  perform tests.submit(pg_temp.endev('score.submitted', 'e1', 1));
  perform tests.submit(pg_temp.endev('score.entered', 'e2', 1));
  perform tests.submit(pg_temp.endev('score.submitted', 'e2', 1));
  perform tests.submit(pg_temp.endev('score.entered', 'e2', 2));
  perform tests.submit(pg_temp.endev('score.submitted', 'e2', 2));
  perform tests.submit(pg_temp.endev('score.entered', 'e1', 3));
end $$;
reset role;
select is((pg_temp.side('e1', 1)).protest_deadline - (pg_temp.side('e1', 1)).submitted_at,
  interval '30 minutes', 'unit_submitted anchor: deadline = submit + window');

-- подача протеста
do $$ begin perform pg_temp.as_user('u_tm1'); end $$;
set local role authenticated;
select is(tests.sub(pg_temp.protest('p1', 'e1', 1)), 'accepted', 'team manager files within the window');
select is(tests.sub(pg_temp.protest('p1', 'e2', 1)), 'rejected:protest_exists', 'protest ids are unique');
reset role;
-- Review Focus 4: секунда до и после дедлайна (now() в транзакции неизменен)
update public.result_unit_side s set protest_deadline = now() + interval '1 second'
  from public.result_unit u
  where u.id = s.unit_id and u.entry_id = tests.wid('e2') and u.seq = 1;
update public.result_unit_side s set protest_deadline = now() - interval '1 second'
  from public.result_unit u
  where u.id = s.unit_id and u.entry_id = tests.wid('e2') and u.seq = 2;
set local role authenticated;
select is(tests.sub(pg_temp.protest('p2', 'e2', 1)), 'accepted', 'a second before the deadline');
do $$ begin perform tests.put('p3', gen_random_uuid()::text); end $$;
select is(tests.sub(pg_temp.protest('p3', 'e2', 2)), 'rejected:protest_window_not_open',
  'a second after the deadline');
do $$ begin perform tests.put('p4', gen_random_uuid()::text); end $$;
select is(tests.sub(pg_temp.protest('p4', 'e1', 3)), 'rejected:protest_window_not_open',
  'no protest against an unsubmitted end');
reset role;
-- ровно в момент дедлайна окно уже закрыто (server_received_at = now())
update public.result_unit_side s set protest_deadline = now()
  from public.result_unit u
  where u.id = s.unit_id and u.entry_id = tests.wid('e2') and u.seq = 2;
set local role authenticated;
select is(tests.sub(pg_temp.protest('p3', 'e2', 2)), 'rejected:protest_window_not_open',
  'exactly at the deadline');
reset role;

-- коллегия: роли credentials_chair + head_judge, кворум all
do $$ begin perform pg_temp.as_user('u_cred'); end $$;
set local role authenticated;
select is(tests.sub(pg_temp.sign('p1', 'upheld')), 'accepted', 'first board signature');
reset role;
select is((select status from public.protest_case where id = tests.val('p1')::uuid), 'open',
  'one of two signatures does not decide');
set local role authenticated;
select is(tests.sub(pg_temp.sign('p1', 'upheld')), 'rejected:duplicate_signature', 'one person signs once');
reset role;
do $$ begin perform pg_temp.as_user('u_csec'); end $$;
set local role authenticated;
select is(tests.sub(pg_temp.sign('p1', 'upheld')), 'rejected:not_board_member',
  'protest.sign outside the board roles');
reset role;
do $$ begin perform pg_temp.as_user('u_hj'); end $$;
set local role authenticated;
select is(tests.sub(pg_temp.sign('p1', 'upheld')), 'accepted', 'second board signature');
reset role;
select is((select status || ':' || outcome from public.protest_case where id = tests.val('p1')::uuid),
  'decided:upheld', 'quorum with one outcome decides the protest');
select is((pg_temp.side('e1', 1)).authority_state::text, 'confirmed', 'the decided side is confirmed');
do $$ begin perform pg_temp.as_user('u_cred'); end $$;
set local role authenticated;
select is(tests.sub(pg_temp.sign('p1', 'rejected')), 'rejected:protest_not_open', 'no signatures after the decision');
select is(tests.sub(pg_temp.sign('p2', 'upheld')), 'accepted', 'board signs the second protest');
reset role;
do $$ begin perform pg_temp.as_user('u_hj'); end $$;
set local role authenticated;
do $$ begin perform tests.submit(pg_temp.sign('p2', 'rejected')); end $$;
reset role;
select is((select status from public.protest_case where id = tests.val('p2')::uuid), 'disagreement',
  'different outcomes are a board disagreement');
-- решение владельца Q2: disagreement не окончательно, считается последняя подпись
do $$ begin perform pg_temp.as_user('u_hj'); end $$;
set local role authenticated;
select is(tests.sub(pg_temp.sign('p2', 'rejected')), 'rejected:duplicate_signature',
  're-signing the same outcome is a duplicate');
select is(tests.sub(pg_temp.sign('p2', 'upheld')), 'accepted', 'a board member re-signs during a disagreement');
reset role;
select is((select status || ':' || outcome from public.protest_case where id = tests.val('p2')::uuid),
  'decided:upheld', 'the latest signatures agree: decided');

-- задача 14 доп. подпроекта 3 (нашла реализация воркера): предыдущая версия
-- nysana_private.protest_tally считала прежние подписи по `ingest_status =
-- 'accepted'`, а не по nysana_private.admitted(l) — подпись, выпущенная из
-- карантина resolution'ом, никогда не набирала бы кворум `all`. Текущая
-- версия (эта же миграция, ревизия после 20260924001300) уже использует
-- admitted(l) (см. переопределение выше в 20260924001600) — этот блок
-- закрепляет её пгТАПом как регрессию, а не переопределяет функцию заново.
do $$ begin perform pg_temp.as_user('u_j1'); end $$;
set local role authenticated;
do $$
begin
  perform tests.submit(pg_temp.endev('score.entered', 'e3', 1));
  perform tests.submit(pg_temp.endev('score.submitted', 'e3', 1));
end $$;
reset role;
do $$ begin perform pg_temp.as_user('u_tm1'); end $$;
set local role authenticated;
do $$
begin
  perform tests.put('p10', gen_random_uuid()::text);
  perform tests.submit(pg_temp.protest('p10', 'e3', 1));
end $$;
reset role;
-- живая подпись: только одна из двух ролей коллегии (кворум all — не решает)
do $$ begin perform pg_temp.as_user('u_hj'); end $$;
set local role authenticated;
select is(tests.sub(pg_temp.sign('p10', 'upheld')), 'accepted', 'quarantine regression: first live signature');
reset role;
select is((select status from public.protest_case where id = tests.val('p10')::uuid), 'open',
  'quarantine regression: one live signature does not cover both board roles yet');
-- вторая подпись (credentials_chair) вставлена напрямую как уже карантинная
-- (причина карантина здесь не важна — тот же ingest_status='quarantined',
-- что дал бы, например, отозванное устройство); нормальный ingest её не
-- проверяет и не считает — protest_tally её пока не видит.
do $$
declare v_unit uuid; v_side smallint;
begin
  select unit_id, side into v_unit, v_side from public.protest_case where id = tests.val('p10')::uuid;
  perform tests.put('p10sig', tests.raw_event('protest.decision_signed', tests.wid('s1'),
    jsonb_build_object(
      'payload', jsonb_build_object('protest_id', tests.val('p10'), 'outcome', 'upheld'),
      'author_user_id', tests.wid('u_cred'), 'author_person_id', tests.person_of(tests.wid('u_cred')),
      'unit_id', v_unit, 'side', v_side, 'level', 'unit',
      'ingest_status', 'quarantined', 'ingest_reason', 'manual_import'))::text);
end $$;
select is((select status from public.protest_case where id = tests.val('p10')::uuid), 'open',
  'quarantine regression: a quarantined signature does not count until released');
-- выпуск из карантина применяет её той же дорогой, что и живое событие
-- (nysana_private.ingest_apply → protest_tally, задача 4.6/2.8): если бы
-- protest_tally всё ещё смотрела на ingest_status = 'accepted', эта подпись
-- никогда не покрыла бы роль credentials_chair, и протест навечно остался
-- бы open.
do $$ begin perform pg_temp.as_user('u_hj'); end $$;
set local role authenticated;
do $$
begin
  perform tests.submit(pg_temp.resolve('accept', jsonb_build_object('event_ids',
    jsonb_build_array(tests.val('p10sig')))));
end $$;
reset role;
select is((select status || ':' || outcome from public.protest_case where id = tests.val('p10')::uuid),
  'decided:upheld', 'quarantine regression: a decision signature released from quarantine is counted '
  '(nysana_private.admitted, not only ingest_status = accepted)');

-- окно протеста сетки: от действующего match.completed
do $$ begin perform pg_temp.as_user('u_j1'); end $$;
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
  perform tests.put('done', (tests.submit(tests.ev('match.completed',
    jsonb_build_object('match_id', tests.val('m11')),
    jsonb_build_object('stage_id', tests.wid('s2')))) ->> 'event_id'));
end $$;
reset role;
select is((select array_agg(distinct s.protest_deadline) from public.result_unit_side s
           join public.result_unit u on u.id = s.unit_id where u.match_id = tests.val('m11')::uuid),
  array[now() + interval '30 minutes'], 'match_completed anchor: every side of the match gets the deadline');
set local role authenticated;
do $$
begin
  perform tests.submit(tests.ev('score.voided', '{"reason_code": "error"}',
    jsonb_build_object('stage_id', tests.wid('s2'), 'supersedes_event_id', tests.val('done'))));
end $$;
reset role;
select is((select count(*)::int from public.result_unit_side s join public.result_unit u on u.id = s.unit_id
           where u.match_id = tests.val('m11')::uuid and s.protest_deadline is not null),
  0, 'voiding the only match.completed closes the window again');

-- действующее — последнее по unit_event_no, даже если у раннего effective_at позже
create function pg_temp.match_deadlines() returns timestamptz[]
language sql as $$
  select array_agg(distinct s.protest_deadline) from public.result_unit_side s
  join public.result_unit u on u.id = s.unit_id where u.match_id = tests.val('m11')::uuid
$$;
set local role authenticated;
do $$
begin
  perform tests.put('c1', (tests.submit(tests.ev('match.completed',
    jsonb_build_object('match_id', tests.val('m11')),
    jsonb_build_object('stage_id', tests.wid('s2')))) ->> 'event_id'));
end $$;
reset role;
alter table public.event_log disable trigger event_log_append_only;
update public.event_log set effective_at = now() + interval '1 hour'
  where event_id = tests.val('c1')::uuid;
alter table public.event_log enable trigger event_log_append_only;
set local role authenticated;
do $$
begin
  perform tests.put('c2', (tests.submit(tests.ev('match.completed',
    jsonb_build_object('match_id', tests.val('m11')),
    jsonb_build_object('stage_id', tests.wid('s2')))) ->> 'event_id'));
end $$;
reset role;
select is(pg_temp.match_deadlines(), array[now() + interval '30 minutes'],
  'the completion in force is the last by unit_event_no, not by effective_at');
set local role authenticated;
do $$
begin
  perform tests.put('v2', (tests.submit(tests.ev('score.voided', '{"reason_code": "error"}',
    jsonb_build_object('stage_id', tests.wid('s2'), 'supersedes_event_id', tests.val('c2'))))
    ->> 'event_id'));
end $$;
reset role;
select is(pg_temp.match_deadlines(), array[now() + interval '90 minutes'],
  'voiding the latest match.completed falls back to the previous one');
set local role authenticated;
do $$
begin
  perform tests.put('vv', tests.sub(tests.ev('score.voided', '{"reason_code": "error"}',
    jsonb_build_object('stage_id', tests.wid('s2'), 'supersedes_event_id', tests.val('v2')))));
end $$;
reset role;
select is(array[nysana_private.match_completed_at(tests.val('m11')::uuid)] || pg_temp.match_deadlines(),
  array[now() + interval '1 hour', now() + interval '90 minutes'],
  'a void of a void changes nothing');

-- смена окна после старта пересчитывает дедлайны
do $$ begin perform pg_temp.as_user('u_hj'); end $$;
set local role authenticated;
do $$
begin
  perform tests.submit(tests.ev('stage.protest_window_changed',
    '{"duration_s": 600, "anchor": "unit_submitted"}', jsonb_build_object('stage_id', tests.wid('s1'))));
end $$;
reset role;
select is((pg_temp.side('e2', 2)).protest_deadline - (pg_temp.side('e2', 2)).submitted_at,
  interval '10 minutes', 'changed window recomputes existing deadlines');

-- кворум majority из трёх ролей: решает вторая подпись разных людей
update public.tournament
  set settings = settings || '{"protest_board": {"roles": ["credentials_chair", "head_judge",
                                 "chief_secretary"], "quorum": "majority"}}'
  where id = tests.wid('t');
do $$
begin
  perform tests.put('p5', gen_random_uuid()::text);
  perform pg_temp.as_user('u_tm1');
end $$;
set local role authenticated;
select is(tests.sub(pg_temp.protest('p5', 'e2', 2)), 'accepted', 'protest within the changed window');
reset role;
do $$ begin perform pg_temp.as_user('u_cred'); end $$;
set local role authenticated;
do $$ begin perform tests.submit(pg_temp.sign('p5', 'rejected')); end $$;
reset role;
select is((select status from public.protest_case where id = tests.val('p5')::uuid), 'open',
  'majority of three: one signature does not decide');
do $$ begin perform pg_temp.as_user('u_csec'); end $$;
set local role authenticated;
do $$ begin perform tests.submit(pg_temp.sign('p5', 'rejected')); end $$;
reset role;
select is((select status || ':' || outcome from public.protest_case where id = tests.val('p5')::uuid),
  'decided:rejected', 'majority of three: the second distinct signer decides');

-- решение владельца Q1: кворум all — каждая роль коллегии покрыта подписавшим
update public.tournament
  set settings = settings || '{"protest_board": {"roles": ["credentials_chair", "head_judge"],
                                 "quorum": "all"}}'
  where id = tests.wid('t');
do $$
begin
  perform tests.put('hj2', tests.new_user('hj2')::text);
  perform tests.assign(tests.wid('t'), tests.val('hj2')::uuid, 'head_judge');
  perform tests.put('p6', gen_random_uuid()::text);
  perform tests.put('p8', gen_random_uuid()::text);
  perform tests.put('p9', gen_random_uuid()::text);
  perform pg_temp.as_user('u_j1');
end $$;
set local role authenticated;
do $$
begin
  perform tests.submit(pg_temp.endev('score.entered', 'e1', 2));
  perform tests.submit(pg_temp.endev('score.submitted', 'e1', 2));
end $$;
reset role;
do $$ begin perform pg_temp.as_user('u_tm1'); end $$;
set local role authenticated;
do $$
begin
  perform tests.submit(pg_temp.protest('p6', 'e1', 2));
  perform tests.submit(pg_temp.protest('p8', 'e1', 2));
  perform tests.submit(pg_temp.protest('p9', 'e1', 2));
end $$;
reset role;
do $$ begin perform pg_temp.as_user('u_hj'); end $$;
set local role authenticated;
do $$ begin perform tests.submit(pg_temp.sign('p8', 'upheld')); end $$;
reset role;
do $$ begin perform tests.login(tests.val('hj2')::uuid); end $$;
set local role authenticated;
do $$ begin perform tests.submit(pg_temp.sign('p8', 'upheld')); end $$;
reset role;
select is((select status from public.protest_case where id = tests.val('p8')::uuid), 'open',
  'two head judges do not cover the credentials chair role');
do $$ begin perform pg_temp.as_user('u_cred'); end $$;
set local role authenticated;
do $$ begin perform tests.submit(pg_temp.sign('p8', 'upheld')); end $$;
reset role;
select is((select status || ':' || outcome from public.protest_case where id = tests.val('p8')::uuid),
  'decided:upheld', 'every board role covered: decided');

-- человек с двумя ролями коллегии покрывает обе, но это одна подпись
do $$ begin perform tests.assign(tests.wid('t'), tests.wid('u_cred'), 'head_judge'); end $$;
set local role authenticated;
do $$ begin perform tests.submit(pg_temp.sign('p6', 'upheld')); end $$;
reset role;
select is((select status || ':' || outcome from public.protest_case where id = tests.val('p6')::uuid),
  'decided:upheld', 'quorum all: one person holding both board roles covers both');
update public.tournament
  set settings = settings || '{"protest_board": {"roles": ["credentials_chair", "head_judge",
                                 "chief_secretary"], "quorum": "majority"}}'
  where id = tests.wid('t');
set local role authenticated;
select is(tests.sub(pg_temp.sign('p9', 'upheld')), 'accepted', 'the two-role person signs under majority');
reset role;
select is((select status from public.protest_case where id = tests.val('p9')::uuid), 'open',
  'quorum majority: a person with two board roles is one signer');

-- одновременный protest.filed с тем же protest_id: protest_case_pkey — повтор
create function pg_temp.pkey_race() returns trigger language plpgsql as $$
begin
  raise unique_violation using constraint = 'protest_case_pkey', message = 'simulated race';
end $$;
create trigger pkey_race before insert on public.protest_case
  for each row execute function pg_temp.pkey_race();
do $$
begin
  perform tests.put('p7', gen_random_uuid()::text);
  perform pg_temp.as_user('u_tm1');
end $$;
set local role authenticated;
select is(tests.submit(pg_temp.protest('p7', 'e1', 2)) - 'event_id',
  '{"status": "retry", "reason": "concurrent_duplicate", "retry_after_ms": 100}'::jsonb,
  'a protest_case_pkey race is a retry');
reset role;
drop trigger pkey_race on public.protest_case;
select is((select count(*)::int from public.event_log where type = 'protest.filed'
             and payload ->> 'protest_id' = tests.val('p7')), 0, 'the retried protest leaves no row');

-- Review Focus 4, импорт: дедлайн от времени старой системы — давно в прошлом;
-- исторический протест переносится мимо окна и решается legacy-решением
update public.tournament set import_owned = true,
  settings = settings || '{"import_mode": true}' where id = tests.wid('t', 'b');
do $$
begin
  perform tests.force_start(tests.wid('s1', 'b'));
  perform tests.put('pl', gen_random_uuid()::text);
  perform tests.login(tests.wid('u_hj', 'b'));
end $$;
set local role nysana_import;
do $$
declare v jsonb := '{"source": "legacy_import", "client_recorded_at": "2026-09-11T10:00:00Z"}';
begin
  perform tests.submit(pg_temp.endev('score.entered', 'e1', 1, 'b', v));
  perform tests.submit(pg_temp.endev('score.submitted', 'e1', 1, 'b', v));
  perform tests.submit(pg_temp.protest('pl', 'e1', 1, 'b', v));
  perform tests.submit(tests.ev('protest.legacy_decided',
    jsonb_build_object('protest_id', tests.val('pl'), 'outcome', 'rejected'),
    jsonb_build_object('stage_id', tests.wid('s1', 'b')) || v, 'b'));
end $$;
reset role;
select is((select s.protest_deadline from public.result_unit_side s join public.result_unit u on u.id = s.unit_id
           where u.entry_id = tests.wid('e1', 'b') and u.seq = 1),
  '2026-09-11T10:30:00Z'::timestamptz, 'imported deadline is counted from the old system time');
select is((select status || ':' || outcome from public.protest_case where id = tests.val('pl')::uuid),
  'decided:rejected', 'imported protest keeps its legacy decision');

-- protest_id уникален глобально: чужой id — protest_exists, а не вечный retry
do $$ begin perform pg_temp.as_user('u_tm1'); end $$;
set local role authenticated;
select is(tests.sub(pg_temp.protest('pl', 'e1', 2)), 'rejected:protest_exists',
  'a protest id used in another tournament is protest_exists');
reset role;

select * from finish();
rollback;
