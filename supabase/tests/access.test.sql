begin;
\ir _support/helpers.psql
select plan(31);

-- scope_covers
select ok(nysana_private.scope_covers('{}', '{"target_no": 3}'), 'empty scope covers anything');
select ok(nysana_private.scope_covers('{"targets": [1, 2]}', '{"target_no": 2}'), 'target in list');
select ok(not nysana_private.scope_covers('{"targets": [1]}', '{"target_no": 2}'), 'target not in list');
select ok(not nysana_private.scope_covers('{"targets": [1]}', '{}'),
  'target-limited scope does not cover a stage-level area');
select ok(nysana_private.scope_covers('{"targets": []}', '{}'), 'empty dimension is no restriction');
select ok(not nysana_private.scope_covers(
  '{"delegation_id": "00000000-0000-0000-0000-000000000001"}',
  '{"delegation_id": "00000000-0000-0000-0000-000000000002"}'), 'other delegation');

do $$ begin perform tests.world(); end $$;

-- staff_assignment_scope_valid / scoring_lease_scope_valid
select throws_ok(
  $$insert into public.staff_assignment (tournament_id, person_id, role_id, scope)
    values (tests.wid('t'), tests.person_of(tests.wid('u_j2')),
      (select id from public.role where org_id is null and key = 'judge'),
      '{"target": [1]}')$$,
  '23514', null, 'unknown scope key fails the shape check');
select throws_ok(
  $$insert into public.staff_assignment (tournament_id, person_id, role_id, scope)
    values (tests.wid('t'), tests.person_of(tests.wid('u_j2')),
      (select id from public.role where org_id is null and key = 'judge'),
      '{"targets": 3}')$$,
  '23514', null, 'non-array targets value fails the shape check');

select is(nysana_private.area_of(tests.wid('s1'), tests.wid('e1')),
  jsonb_build_object('tournament_discipline_id', tests.wid('td'),
    'category_id', tests.wid('cat'), 'target_no', 1, 'delegation_id', tests.wid('d1')),
  'area of an entry on a stage');
select is(nysana_private.area_of(tests.wid('s2'), tests.wid('e4')) -> 'target_no', '1'::jsonb,
  'elimination target comes from the elimination stage');
select is(nysana_private.area_of(tests.wid('s1'), null),
  jsonb_build_object('tournament_discipline_id', tests.wid('td'), 'category_id', tests.wid('cat')),
  'stage-level area');

select ok(nysana_private.scope_covers(
    jsonb_build_object('disciplines', jsonb_build_array(tests.wid('td'))),
    nysana_private.area_of(tests.wid('s1'), tests.wid('e1'))),
  'disciplines scope covers a matching tournament_discipline_id');
select ok(not nysana_private.scope_covers(
    jsonb_build_object('disciplines', jsonb_build_array(tests.wid('td'))),
    nysana_private.area_of(tests.wid('s1'), tests.wid('e1'))
      || jsonb_build_object('tournament_discipline_id', gen_random_uuid())),
  'disciplines scope does not cover another tournament_discipline_id');

select ok(nysana_private.scope_covers(
    jsonb_build_object('categories', jsonb_build_array(tests.wid('cat'))),
    nysana_private.area_of(tests.wid('s1'), tests.wid('e1'))),
  'categories scope covers a matching category_id');
select ok(not nysana_private.scope_covers(
    jsonb_build_object('categories', jsonb_build_array(tests.wid('cat'))),
    nysana_private.area_of(tests.wid('s1'), tests.wid('e1'))
      || jsonb_build_object('category_id', gen_random_uuid())),
  'categories scope does not cover another category_id');

select is(nysana_private.scope_covers(
    jsonb_build_object('delegation_id', tests.wid('d1')),
    nysana_private.area_of(tests.wid('s1'), null)),
  false, 'a delegation-limited scope does not cover a stage-level area (fails closed, not null)');

create function pg_temp.hp(p_user text, p_perm public.permission, p_area jsonb,
                           p_at timestamptz default now())
returns boolean language sql as $$
  select nysana_private.has_perm_person(tests.wid('t'),
    tests.person_of(tests.wid(p_user)), p_perm, p_area, p_at)
$$;

select ok(pg_temp.hp('u_j1', 'score.write', nysana_private.area_of(tests.wid('s1'), tests.wid('e1'))),
  'judge 1 scores target 1');
select ok(not pg_temp.hp('u_j1', 'score.write', nysana_private.area_of(tests.wid('s1'), tests.wid('e3'))),
  'judge 1 does not score target 2');
select ok(not pg_temp.hp('u_j1', 'score.write', nysana_private.area_of(tests.wid('s1'), null)),
  'judge 1 has no stage-level scoring');
select ok(pg_temp.hp('u_hj', 'score.correct', nysana_private.area_of(tests.wid('s1'), tests.wid('e3'))),
  'head judge with empty scope covers the tournament');
select ok(not pg_temp.hp('u_hj', 'score.write', '{}'), 'head judge has no score.write');
select ok(pg_temp.hp('u_tm1', 'protest.file', nysana_private.area_of(tests.wid('s1'), tests.wid('e1'))),
  'team manager files for own delegation');
select ok(not pg_temp.hp('u_tm1', 'protest.file', nysana_private.area_of(tests.wid('s1'), tests.wid('e3'))),
  'team manager cannot file for another delegation');
select ok(not pg_temp.hp('u_j1', 'score.write',
    nysana_private.area_of(tests.wid('s1'), tests.wid('e1')), now() - interval '1 day'),
  'no rights before valid_from');

update public.staff_assignment set valid_to = now() + interval '1 second'
  where person_id = tests.person_of(tests.wid('u_j1'));
select ok(not pg_temp.hp('u_j1', 'score.write',
    nysana_private.area_of(tests.wid('s1'), tests.wid('e1')), now() + interval '1 minute'),
  'no rights after valid_to');

-- назначение судьи без области, вставленное в обход триггера, прав не даёт
alter table public.staff_assignment disable trigger staff_assignment_check;
insert into public.staff_assignment (tournament_id, person_id, role_id, scope)
values (tests.wid('t'), tests.person_of(tests.wid('u_none')),
  (select id from public.role where org_id is null and key = 'judge'), '{}');
alter table public.staff_assignment enable trigger staff_assignment_check;
select ok(not pg_temp.hp('u_none', 'score.write', nysana_private.area_of(tests.wid('s1'), tests.wid('e1'))),
  'scope-required role with empty scope gives no rights');

select is(nysana_private.role_keys(tests.wid('t'), tests.person_of(tests.wid('u_hj')), now()),
  array['head_judge'], 'role keys');

do $$ begin perform tests.login(tests.wid('u_j1')); end $$;
select ok(nysana_private.is_staff(tests.wid('t')), 'judge is staff');
select ok(nysana_private.has_perm(tests.wid('t'), 'confirmation.record',
    nysana_private.area_of(tests.wid('s1'), tests.wid('e2'))), 'has_perm uses auth.uid()');
do $$ begin perform tests.login(tests.wid('u_none')); end $$;
select ok(not nysana_private.is_staff(tests.wid('t')),
  'an empty-scope judge row does not make a person staff');
select ok(not nysana_private.is_platform_operator(), 'not an operator');

select * from finish();
rollback;
