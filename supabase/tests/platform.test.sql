begin;
\ir _support/helpers.psql
select plan(20);

select has_table('public', t, 'table ' || t) from unnest(array[
  'organization', 'person', 'person_identifier', 'app_user',
  'platform_staff', 'org_membership', 'device', 'role', 'config_audit'
]) t;

select is(enum_range(null::public.permission)::text[], array[
  'tournament.configure', 'rules.approve', 'rules.reapprove', 'staff.manage',
  'entry.submit', 'entry.approve', 'entry.status_change', 'draw.manage',
  'score.write', 'score.correct', 'score.enter_on_behalf',
  'confirmation.record', 'tie.resolve', 'stage.start', 'stage.protest_window',
  'stage.validate', 'result.certify', 'certification.revoke', 'result.publish',
  'bracket.override', 'protest.file', 'protest.sign', 'appeal.decide',
  'timer.control', 'broadcast.control', 'quarantine.resolve',
  'delegation.read', 'protocol.export'], 'permission enum = core Permission');

select is(
  (select array_agg(key order by key) from public.role
    where org_id is null and scope_required),
  array['judge', 'team_manager', 'timekeeper'],
  'scope-required system roles');

select is(
  (select permissions from public.role where org_id is null and key = 'judge'),
  array['score.write', 'confirmation.record']::public.permission[],
  'judge preset permissions');

select throws_ok(
  $$ insert into public.role (org_id, key, name, permissions)
     values (null, 'judge', '{}', '{}') $$,
  '23505', null, 'system role keys are unique');

-- аудит: строки целиком для обычной конфигурации
do $$ begin perform tests.new_org(); end $$;
select is(
  (select op from public.config_audit where table_name = 'organization'
    order by id desc limit 1),
  'INSERT', 'organization insert is audited');

-- аудит ПДн: только имена колонок, без значений
create temp table t_u as select tests.new_user('audit') as u;
update public.person set given_name = 'x2'
  where id = tests.person_of((select u from t_u));
select is(
  (select jsonb_build_array(old_row, new_row, changed_columns)
     from public.config_audit where table_name = 'person' and op = 'UPDATE'
     order by id desc limit 1),
  jsonb_build_array(null, null, array['given_name']),
  'person update audit stores column names only');

update public.person set given_name = 'x2'
  where id = tests.person_of((select u from t_u));
select is(
  (select count(*)::int from public.config_audit
    where table_name = 'person' and op = 'UPDATE'),
  1, 'no-op update is not audited');

-- merged_into без цепочек
create temp table t_p as
  select tests.person_of(tests.new_user('a')) a,
         tests.person_of(tests.new_user('b')) b,
         tests.person_of(tests.new_user('c')) c,
         tests.person_of(tests.new_user('d')) d;
update public.person set merged_into = (select b from t_p)
  where id = (select a from t_p);
update public.person set merged_into = (select c from t_p)
  where id = (select b from t_p);
select is(
  (select merged_into from public.person where id = (select a from t_p)),
  (select c from t_p), 'merging B into C rewrites A→B to A→C');
select throws_ok(
  format('update public.person set merged_into = %L where id = %L',
    (select b from t_p), (select d from t_p)),
  'P0001', 'merge_into_merged', 'cannot merge into a merged person');

-- вставка со ссылкой на уже слитого человека отклоняется
select throws_ok(
  format($f$ insert into public.person (family_name, given_name, merged_into)
             values ('P-ins', 'ins', %L) $f$, (select b from t_p)),
  'P0001', 'merge_into_merged',
  'insert with merged_into pointing at an already-merged person is refused');

-- цикл: слияние B в A, когда A уже слит в B, отклоняется
create temp table t_cycle as
  select tests.person_of(tests.new_user('e')) e,
         tests.person_of(tests.new_user('f')) f;
update public.person set merged_into = (select f from t_cycle)
  where id = (select e from t_cycle);
select throws_ok(
  format('update public.person set merged_into = %L where id = %L',
    (select e from t_cycle), (select f from t_cycle)),
  'P0001', 'merge_into_merged',
  'merging B into A when A is already merged into B (cycle) is refused');

select * from finish();
rollback;
