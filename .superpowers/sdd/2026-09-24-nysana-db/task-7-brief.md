### Task 7: Область назначения и `has_perm`

**Files:**
- Create: `supabase/migrations/20260924000700_access.sql`
- Create: `supabase/tests/access.test.sql`

**Interfaces:**
- Consumes: `staff_assignment`, `role`, `app_user`, `scope_is_empty`, мир из задачи 4.
- Produces (все в `nysana_private`, `stable`, `security definer`):
  - `scope_covers(s jsonb, area jsonb) returns boolean` (immutable). Ключи области: `disciplines` (uuid `tournament_discipline`), `categories` (uuid `category`), `targets` (номера мишеней), `delegation_id`. Ключи `area`: `tournament_discipline_id`, `category_id`, `target_no`, `delegation_id`. Непустое измерение области требует, чтобы в `area` было значение из списка;
  - `area_of(p_stage uuid, p_entry uuid) returns jsonb` — область события по этапу и заявке (заявка может быть `null`);
  - `has_perm_person(p_tournament uuid, p_person uuid, p_perm public.permission, p_area jsonb, p_at timestamptz) returns boolean`;
  - `has_perm(p_tournament uuid, p_perm public.permission, p_area jsonb default '{}', p_at timestamptz default now()) returns boolean` — для вызывающего (`auth.uid()`);
  - `role_keys(p_tournament uuid, p_person uuid, p_at timestamptz) returns text[]` — ключи ролей действующих назначений, по алфавиту;
  - `is_member(p_tournament uuid, p_person uuid, p_at timestamptz, p_since timestamptz) returns boolean` — есть назначение с `valid_from <= p_at` и (`valid_to` пусто или `valid_to > p_since`);
  - `is_staff(p_tournament uuid) returns boolean` — у вызывающего есть действующее назначение, дающее права;
  - `covers_area(p_tournament uuid, p_area jsonb) returns boolean` — у вызывающего есть действующее назначение, область которого покрывает `p_area`;
  - `is_org_admin(p_org uuid) returns boolean`, `is_platform_operator() returns boolean`.

- [ ] **Step 1: Write the failing test**

`supabase/tests/access.test.sql`:

```sql
begin;
\ir _support/helpers.psql
select plan(24);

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

select is(nysana_private.area_of(tests.wid('s1'), tests.wid('e1')),
  jsonb_build_object('tournament_discipline_id', tests.wid('td'),
    'category_id', tests.wid('cat'), 'target_no', 1, 'delegation_id', tests.wid('d1')),
  'area of an entry on a stage');
select is(nysana_private.area_of(tests.wid('s2'), tests.wid('e4')) -> 'target_no', '1'::jsonb,
  'elimination target comes from the elimination stage');
select is(nysana_private.area_of(tests.wid('s1'), null),
  jsonb_build_object('tournament_discipline_id', tests.wid('td'), 'category_id', tests.wid('cat')),
  'stage-level area');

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
```

- [ ] **Step 2: Run test to verify it fails**

Run: `npx supabase db reset && npx supabase test db supabase/tests/access.test.sql`
Expected: FAIL — `function nysana_private.scope_covers(unknown, unknown) does not exist`.

- [ ] **Step 3: Миграция**

`supabase/migrations/20260924000700_access.sql`:

```sql
-- nysana:migration expand
-- Область назначения и проверка прав (§2.2, дополнение §4).

create function nysana_private.scope_covers(s jsonb, area jsonb) returns boolean
language sql immutable set search_path = '' as $$
  select
    (coalesce(jsonb_array_length(nullif(s -> 'disciplines', 'null'::jsonb)), 0) = 0
      or (s -> 'disciplines') @> jsonb_build_array(area -> 'tournament_discipline_id'))
    and (coalesce(jsonb_array_length(nullif(s -> 'categories', 'null'::jsonb)), 0) = 0
      or (s -> 'categories') @> jsonb_build_array(area -> 'category_id'))
    and (coalesce(jsonb_array_length(nullif(s -> 'targets', 'null'::jsonb)), 0) = 0
      or (s -> 'targets') @> jsonb_build_array(area -> 'target_no'))
    and (coalesce(s ->> 'delegation_id', '') = ''
      or s ->> 'delegation_id' = area ->> 'delegation_id')
$$;

create function nysana_private.area_of(p_stage uuid, p_entry uuid) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_strip_nulls(jsonb_build_object(
    'tournament_discipline_id', c.tournament_discipline_id,
    'category_id', c.category_id,
    'target_no', ta.target_no,
    'delegation_id', en.delegation_id))
  from public.stage s
  join public.competition c on c.id = s.competition_id
  left join public.entry en on en.id = p_entry
  left join public.target_assignment ta on ta.entry_id = p_entry and ta.stage_id = s.id
  where s.id = p_stage
$$;

create function nysana_private.has_perm_person(
  p_tournament uuid, p_person uuid, p_perm public.permission,
  p_area jsonb, p_at timestamptz)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (
    select 1
    from public.staff_assignment a
    join public.role r on r.id = a.role_id
    where a.tournament_id = p_tournament
      and a.person_id = p_person
      and a.valid_from <= p_at
      and (a.valid_to is null or p_at < a.valid_to)
      and p_perm = any (r.permissions)
      and not (r.scope_required and nysana_private.scope_is_empty(a.scope))
      and nysana_private.scope_covers(a.scope, coalesce(p_area, '{}')))
$$;

create function nysana_private.has_perm(
  p_tournament uuid, p_perm public.permission,
  p_area jsonb default '{}', p_at timestamptz default now())
returns boolean language sql stable security definer set search_path = '' as $$
  select nysana_private.has_perm_person(
    p_tournament,
    (select u.person_id from public.app_user u where u.id = auth.uid()),
    p_perm, p_area, p_at)
$$;

create function nysana_private.role_keys(p_tournament uuid, p_person uuid, p_at timestamptz)
returns text[] language sql stable security definer set search_path = '' as $$
  select coalesce(array_agg(distinct r.key order by r.key), '{}')
  from public.staff_assignment a
  join public.role r on r.id = a.role_id
  where a.tournament_id = p_tournament
    and a.person_id = p_person
    and a.valid_from <= p_at
    and (a.valid_to is null or p_at < a.valid_to)
    and not (r.scope_required and nysana_private.scope_is_empty(a.scope))
$$;

create function nysana_private.is_member(
  p_tournament uuid, p_person uuid, p_at timestamptz, p_since timestamptz)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.staff_assignment a
    where a.tournament_id = p_tournament
      and a.person_id = p_person
      and a.valid_from <= p_at
      and (a.valid_to is null or a.valid_to > p_since))
$$;

create function nysana_private.is_staff(p_tournament uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select cardinality(nysana_private.role_keys(
    p_tournament,
    (select u.person_id from public.app_user u where u.id = auth.uid()),
    now())) > 0
$$;

create function nysana_private.covers_area(p_tournament uuid, p_area jsonb)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (
    select 1
    from public.staff_assignment a
    join public.role r on r.id = a.role_id
    where a.tournament_id = p_tournament
      and a.person_id = (select u.person_id from public.app_user u where u.id = auth.uid())
      and a.valid_from <= now()
      and (a.valid_to is null or now() < a.valid_to)
      and not (r.scope_required and nysana_private.scope_is_empty(a.scope))
      and nysana_private.scope_covers(a.scope, coalesce(p_area, '{}')))
$$;

create function nysana_private.is_org_admin(p_org uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.org_membership m
                 where m.org_id = p_org and m.user_id = auth.uid())
$$;

create function nysana_private.is_platform_operator()
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.platform_staff s
                 where s.user_id = auth.uid() and s.role = 'operator')
$$;

grant execute on function nysana_private.scope_covers(jsonb, jsonb) to anon, authenticated;
grant execute on function nysana_private.has_perm(uuid, public.permission, jsonb, timestamptz) to authenticated;
grant execute on function nysana_private.is_staff(uuid) to authenticated;
grant execute on function nysana_private.covers_area(uuid, jsonb) to authenticated;
grant execute on function nysana_private.area_of(uuid, uuid) to authenticated;
grant execute on function nysana_private.is_org_admin(uuid) to authenticated;
grant execute on function nysana_private.is_platform_operator() to authenticated;
```

- [ ] **Step 4: Run test to verify it passes**

Run: `npx supabase db reset && npx supabase test db`
Expected: `Result: PASS`.

- [ ] **Step 5: Commit**

```bash
git add supabase
git commit -m "feat(db): assignment scope matching and has_perm

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---
