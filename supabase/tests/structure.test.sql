begin;
\ir _support/helpers.psql
select plan(43);

select has_table('public', t, 'table ' || t) from unnest(array[
  'person_claim', 'event_note', 'claim_candidates', 'judge_accreditation',
  'discipline', 'tournament_discipline', 'tournament', 'category',
  'competition', 'stage', 'match', 'delegation', 'entry_request', 'entry',
  'entry_member', 'target_assignment', 'stage_field', 'result_unit',
  'result_unit_side', 'staff_assignment', 'scoring_lease'
]) t;

select ok(
  (select bool_and(c.relrowsecurity) from pg_class c
     join pg_namespace n on n.oid = c.relnamespace
    where n.nspname = 'public' and c.relkind = 'r'),
  'every public table has RLS enabled');

do $$ begin perform tests.world(); end $$;

select is((select org_id from public.entry where id = tests.wid('e1')),
  tests.wid('org'), 'org_id is filled from the tournament');
select is((select import_owned from public.tournament where id = tests.wid('t')),
  false, 'tournament created by postgres is not import-owned');
select throws_ok(
  format('update public.entry set org_id = %L where id = %L',
    tests.new_org(), tests.wid('e1')),
  'P0001', 'tournament_id and org_id are immutable', 'org_id is immutable');
select throws_ok(
  format('update public.tournament set org_id = %L where id = %L',
    tests.new_org(), tests.wid('t')),
  'P0001', 'tournament_id and org_id are immutable', 'tournament org_id is immutable');

-- составные FK: категория другого турнира
do $$ begin perform tests.world('b'); end $$;
select throws_ok(
  format($f$insert into public.competition
    (tournament_id, tournament_discipline_id, category_id, kind)
    values (%L, %L, %L, 'individual')$f$,
    tests.wid('t'), tests.wid('td'), tests.wid('cat', 'b')),
  '23503', null, 'a competition cannot use a category of another tournament');

-- составные FK: result_unit_side не может ссылаться на entry чужого турнира
create temp table t_ru as
  with ins as (
    insert into public.result_unit (stage_id, tournament_id, kind, entry_id, seq)
    values (tests.wid('s1'), tests.wid('t'), 'end', tests.wid('e1'), 100)
    returning id
  )
  select id from ins;
select throws_ok(
  format($f$insert into public.result_unit_side (unit_id, side, entry_id, tournament_id)
    values (%L, 1, %L, %L)$f$,
    (select id from t_ru), tests.wid('e1', 'b'), tests.wid('t')),
  '23503', null,
  'result_unit_side cannot reference an entry of another tournament');

-- параметры дисциплины
update public.tournament_discipline
  set params_validated_hash = repeat('a', 64) where id = tests.wid('td');
update public.tournament_discipline
  set params = '{"x": 1}' where id = tests.wid('td');
select is(
  (select params_validated_hash from public.tournament_discipline where id = tests.wid('td')),
  null, 'changing params clears params_validated_hash');
update public.tournament_discipline
  set approved_event_id = gen_random_uuid() where id = tests.wid('td');
select throws_ok(
  format($f$update public.tournament_discipline set params = '{"y": 1}' where id = %L$f$,
    tests.wid('td')),
  'P0001', 'rules_approved_params_frozen', 'approved params are frozen');

-- индивидуальная заявка: ровно один участник (отложенная проверка)
insert into public.entry (tournament_id, competition_id, delegation_id, kind, bib)
values (tests.wid('t'), tests.wid('comp'), tests.wid('d1'), 'individual', '99');
select throws_ok('set constraints all immediate', 'P0001',
  'individual_entry_needs_one_member', 'individual entry needs exactly one member');

-- назначения
select throws_ok(
  format($f$insert into public.staff_assignment (tournament_id, person_id, role_id, scope)
    values (%L, %L, (select id from public.role where org_id is null and key = 'judge'), '{}')$f$,
    tests.wid('t'), tests.person_of(tests.wid('u_none'))),
  'P0001', 'scope_required', 'judge without scope is refused');
select throws_ok(
  format($f$insert into public.staff_assignment (tournament_id, person_id, role_id, scope)
    values (%L, %L, (select id from public.role where org_id is null and key = 'judge'),
            '{"targets": []}')$f$,
    tests.wid('t'), tests.person_of(tests.wid('u_none'))),
  'P0001', 'scope_required', 'judge with only empty dimensions is refused');
select throws_ok(
  format($f$insert into public.staff_assignment (tournament_id, person_id, role_id, scope)
    values (%L, %L, (select id from public.role where org_id is null and key = 'team_manager'),
            '{"targets": [1]}')$f$,
    tests.wid('t'), tests.person_of(tests.wid('u_none'))),
  'P0001', 'scope_required', 'team_manager needs delegation_id');
select lives_ok(
  format($f$insert into public.staff_assignment (tournament_id, person_id, role_id, scope)
    values (%L, %L, (select id from public.role where org_id is null and key = 'head_judge'), '{}')$f$,
    tests.wid('t'), tests.person_of(tests.wid('u_none'))),
  'tournament-level role with empty scope is allowed');
select throws_ok(
  format('delete from public.staff_assignment where tournament_id = %L', tests.wid('t')),
  'P0001', null, 'assignments are never deleted');
select throws_ok(
  format($f$update public.staff_assignment set scope = '{"targets": [3]}'
    where person_id = %L$f$, tests.person_of(tests.wid('u_j1'))),
  'P0001', 'assignment_immutable', 'only valid_to may change');
select lives_ok(
  format('update public.staff_assignment set valid_to = now() + interval ''1 hour'' where person_id = %L',
    tests.person_of(tests.wid('u_j1'))),
  'revocation sets valid_to');

-- заморозка после старта
do $$ begin perform tests.force_start(tests.wid('s1')); end $$;
select throws_ok(
  format('update public.target_assignment set target_no = 5 where entry_id = %L and stage_id = %L',
    tests.wid('e1'), tests.wid('s1')),
  'P0001', 'frozen_after_stage_started', 'targets are frozen after stage start');
select throws_ok(
  format($f$insert into public.entry (tournament_id, competition_id, delegation_id, kind, bib)
    values (%L, %L, %L, 'team', '77')$f$,
    tests.wid('t'), tests.wid('comp'), tests.wid('d1')),
  'P0001', 'frozen_after_stage_started', 'no new entries after stage start');
select throws_ok(
  format($f$with new_comp as (
      insert into public.competition
        (tournament_id, tournament_discipline_id, category_id, kind)
      values (%L, %L, %L, 'individual') returning id)
    update public.entry set competition_id = (select id from new_comp)
    where id = %L$f$,
    tests.wid('t'), tests.wid('td'), tests.wid('cat'), tests.wid('e1')),
  'P0001', 'frozen_after_stage_started',
  're-pointing an entry away from a started competition is refused');
select is((select count(*)::int from public.stage_field where stage_id = tests.wid('s1')),
  4, 'force_start fills the stage field');

-- аудит этапа: служебные колонки не аудируются
create temp table t_n as select count(*) n from public.config_audit where table_name = 'stage';
update public.stage set stage_event_no = stage_event_no + 1 where id = tests.wid('s1');
select is((select count(*) from public.config_audit where table_name = 'stage'),
  (select n from t_n), 'stage counter bump is not audited');

select * from finish();
rollback;
