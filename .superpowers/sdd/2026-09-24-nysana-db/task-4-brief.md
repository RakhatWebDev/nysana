### Task 4: Реестр, правила, структура турнира, заявки, назначения, аренда

**Files:**
- Create: `supabase/migrations/20260924000300_structure.sql`
- Create: `supabase/tests/structure.test.sql`
- Modify: `supabase/tests/_support/helpers.psql` (дописать)

**Interfaces:**
- Consumes: таблицы задачи 3, `nysana_private.audit`, `nysana_private.deny_mutation`.
- Produces:
  - типы `tournament_status`, `visibility`, `competition_kind`, `stage_kind`, `stage_lifecycle`, `unit_kind` (`end|round|shootoff|match`), `authority_state` (`entered|submitted|confirmed|disputed`), `entry_status`, `claim_status`;
  - таблицы `person_claim`, `event_note`, `claim_candidates`, `judge_accreditation`, `discipline`, `tournament_discipline`, `tournament` (+ `import_owned`), `category`, `competition`, `stage` (+ `scoring_closed_at`, `bracket_size`), `match` (+ `kind main|third`), `delegation`, `entry_request`, `entry`, `entry_member`, `target_assignment`, `stage_field`, `result_unit`, `result_unit_side`, `staff_assignment`, `scoring_lease`. У каждой родительской таблицы турнира — `unique (id, tournament_id)`, у дочерних — составные FK `(x_id, tournament_id)`;
  - `nysana_private.scope_is_empty(s jsonb) returns boolean`;
  - триггеры:
    - `aa_set_org` — `org_id` из турнира; `tournament_id` и `org_id` неизменяемы;
    - `freeze_after_start` — `entry`, `entry_member`, `target_assignment` закрыты после `stage.started` программы; изменения из триггера приёма (`pg_trigger_depth() > 1`) разрешены;
    - `staff_assignment_check` — `scope_required`, `team_manager` требует `delegation_id`, роль своей или системной организации, у назначения меняется только `valid_to`, удалять нельзя;
    - `td_params_guard` — смена `params` обнуляет `params_validated_hash` и `params_errors`; после `rules.approve` `params` менять нельзя;
    - `individual_entry_check` — отложенная проверка: у индивидуальной заявки ровно один участник;
  - помощники:
    - `tests.world(p_name text default 'a', p_org uuid default null) returns jsonb`, `tests.wid(p_key text, p_name text default 'a') returns uuid`;
    - `tests.assign(p_t uuid, p_user uuid, p_role text, p_scope jsonb default '{}') returns uuid`;
    - `tests.force_start(p_stage uuid)`, `tests.match_id(p_stage uuid, p_kind text, p_round int, p_position int) returns uuid`.
  - Ключи мира `tests.world`:
    - структура: `org`, `t`, `cat`, `td`, `comp`, `s1` (квалификация), `s2` (сетка), `d1`, `d2`;
    - заявки `e1`…`e4` и их люди `p1`…`p4`;
    - пользователи: `u_director`, `u_td`, `u_hj`, `u_j1` (судья, мишень 1), `u_j2` (мишень 2), `u_sec`, `u_csec`, `u_cred`, `u_tm1` (руководитель делегации `d1`), `u_time` (хронометрист, область — дисциплина `td`), `u_jury`, `u_none` (без назначения).
  - Мишени квалификации: e1 → 1A, e2 → 1B, e3 → 2A, e4 → 2B. Мишени сетки: e1 → 1A, e4 → 1B, e2 → 2A, e3 → 2B. Делегации: e1, e2 → d1; e3, e4 → d2.

- [ ] **Step 1: Помощники тестов**

Дописать в `supabase/tests/_support/helpers.psql`:

```sql
create function tests.assign(p_t uuid, p_user uuid, p_role text,
                             p_scope jsonb default '{}')
returns uuid language sql as $$
  insert into public.staff_assignment (tournament_id, person_id, role_id, scope)
  values (p_t, tests.person_of(p_user),
          (select id from public.role where org_id is null and key = p_role),
          p_scope)
  returning id
$$;

-- Мир — один турнир с программой (квалификация + сетка на 4), двумя
-- делегациями, четырьмя заявками и персоналом. Сохраняется в GUC
-- tests.world_<name>, чтобы tests.wid читался от любой роли.
create function tests.world(p_name text default 'a', p_org uuid default null)
returns jsonb language plpgsql as $$
declare
  w jsonb;
  v_org uuid := coalesce(p_org, tests.new_org());
  v_t uuid; v_cat uuid; v_disc uuid; v_td uuid; v_comp uuid;
  v_s1 uuid; v_s2 uuid; v_d1 uuid; v_d2 uuid; v_e uuid; v_p uuid; v_u uuid;
  i int;
  r record;
begin
  insert into public.tournament
    (org_id, slug, name, starts_on, ends_on, venue, timezone, visibility,
     status, settings)
  values (v_org, 't-' || left(gen_random_uuid()::text, 8), '{"en": "T"}',
          current_date, current_date + 2, 'Venue', 'Asia/Almaty', 'public',
          'running',
          '{"certification": {"required_signers": 1,
                              "signer_roles": ["technical_delegate", "head_judge"]},
            "protest_board": {"roles": ["credentials_chair", "head_judge", "chief_secretary"],
                              "quorum": "all"},
            "appeals": {"enabled": false},
            "reapproval": {"signer_roles": ["technical_delegate", "head_judge"]},
            "lease_day_end_local": "22:00",
            "lease_grace": "2 hours",
            "min_core_version": "0.1.0"}')
  returning id into v_t;
  insert into public.category (tournament_id, key, name, sex)
  values (v_t, 'men', '{"en": "Men"}', 'm') returning id into v_cat;
  insert into public.discipline (org_id, key, name, format_key, format_version, params)
  values (v_org, 'puta-' || left(gen_random_uuid()::text, 8), '{"en": "Puta"}',
          'altyn_orda.puta', 1, '{}')
  returning id into v_disc;
  insert into public.tournament_discipline (tournament_id, discipline_id, params, format_version)
  values (v_t, v_disc, '{}', 1) returning id into v_td;
  insert into public.competition (tournament_id, tournament_discipline_id, category_id, kind)
  values (v_t, v_td, v_cat, 'individual') returning id into v_comp;
  insert into public.stage (competition_id, tournament_id, kind, seq, protest_window)
  values (v_comp, v_t, 'qualification', 1, '{"duration_s": 1800, "anchor": "unit_submitted"}')
  returning id into v_s1;
  insert into public.stage (competition_id, tournament_id, kind, seq, protest_window)
  values (v_comp, v_t, 'elimination', 2, '{"duration_s": 1800, "anchor": "match_completed"}')
  returning id into v_s2;
  insert into public.delegation (tournament_id, name, country)
  values (v_t, '{"en": "D1"}', 'KZ') returning id into v_d1;
  insert into public.delegation (tournament_id, name, country)
  values (v_t, '{"en": "D2"}', 'KG') returning id into v_d2;
  w := jsonb_build_object('org', v_org, 't', v_t, 'cat', v_cat, 'td', v_td,
    'comp', v_comp, 's1', v_s1, 's2', v_s2, 'd1', v_d1, 'd2', v_d2);

  for i in 1..4 loop
    insert into public.person (family_name, given_name)
    values ('A-' || i, 'x') returning id into v_p;
    insert into public.entry (tournament_id, competition_id, delegation_id, kind, bib)
    values (v_t, v_comp, case when i <= 2 then v_d1 else v_d2 end,
            'individual', i::text)
    returning id into v_e;
    insert into public.entry_member (entry_id, tournament_id, person_id)
    values (v_e, v_t, v_p);
    insert into public.target_assignment (entry_id, stage_id, tournament_id, target_no, position)
    values (v_e, v_s1, v_t, (i + 1) / 2, case when i % 2 = 1 then 'A' else 'B' end);
    w := w || jsonb_build_object('e' || i, v_e, 'p' || i, v_p);
  end loop;
  insert into public.target_assignment (entry_id, stage_id, tournament_id, target_no, position)
  values ((w ->> 'e1')::uuid, v_s2, v_t, 1, 'A'),
         ((w ->> 'e4')::uuid, v_s2, v_t, 1, 'B'),
         ((w ->> 'e2')::uuid, v_s2, v_t, 2, 'A'),
         ((w ->> 'e3')::uuid, v_s2, v_t, 2, 'B');

  for r in
    select * from (values
      ('u_director', 'director', '{}'::jsonb),
      ('u_td', 'technical_delegate', '{}'),
      ('u_hj', 'head_judge', '{}'),
      ('u_j1', 'judge', '{"targets": [1]}'),
      ('u_j2', 'judge', '{"targets": [2]}'),
      ('u_sec', 'secretary', '{}'),
      ('u_csec', 'chief_secretary', '{}'),
      ('u_cred', 'credentials_chair', '{}'),
      ('u_tm1', 'team_manager', jsonb_build_object('delegation_id', v_d1)),
      ('u_time', 'timekeeper', jsonb_build_object('disciplines', jsonb_build_array(v_td))),
      ('u_jury', 'jury', '{}')
    ) v (k, role_key, scope)
  loop
    v_u := tests.new_user(r.k);
    perform tests.assign(v_t, v_u, r.role_key, r.scope);
    w := w || jsonb_build_object(r.k, v_u);
  end loop;
  w := w || jsonb_build_object('u_none', tests.new_user('u_none'));

  perform set_config('tests.world_' || p_name, w::text, false);
  return w;
end $$;

create function tests.wid(p_key text, p_name text default 'a') returns uuid
language sql stable as $$
  select (current_setting('tests.world_' || p_name)::jsonb ->> p_key)::uuid
$$;

-- Старт этапа в обход журнала: для задач до 14, где stage.started ещё не
-- реализован. Поле = назначенные мишени; сетка — 2 матча 1/2, финал и 3-е место.
create function tests.force_start(p_stage uuid) returns void
language plpgsql as $$
declare s public.stage;
begin
  select * into s from public.stage where id = p_stage;
  insert into public.stage_field (stage_id, entry_id, tournament_id)
  select p_stage, ta.entry_id, s.tournament_id
  from public.target_assignment ta where ta.stage_id = p_stage;
  if s.kind = 'elimination' then
    insert into public.match (stage_id, tournament_id, kind, round, position) values
      (p_stage, s.tournament_id, 'main', 1, 1),
      (p_stage, s.tournament_id, 'main', 1, 2),
      (p_stage, s.tournament_id, 'main', 2, 1),
      (p_stage, s.tournament_id, 'third', 2, 1);
    update public.stage set bracket_size = 4 where id = p_stage;
  end if;
  update public.stage set started_at = now() where id = p_stage;
end $$;

create function tests.match_id(p_stage uuid, p_kind text, p_round int, p_position int)
returns uuid language sql stable as $$
  select id from public.match
  where stage_id = p_stage and kind = p_kind and round = p_round and position = p_position
$$;
```

- [ ] **Step 2: Write the failing test**

`supabase/tests/structure.test.sql`:

```sql
begin;
\ir _support/helpers.psql
select plan(40);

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

-- составные FK: категория другого турнира
do $$ begin perform tests.world('b'); end $$;
select throws_ok(
  format($f$insert into public.competition
    (tournament_id, tournament_discipline_id, category_id, kind)
    values (%L, %L, %L, 'individual')$f$,
    tests.wid('t'), tests.wid('td'), tests.wid('cat', 'b')),
  '23503', null, 'a competition cannot use a category of another tournament');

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
select is((select count(*)::int from public.stage_field where stage_id = tests.wid('s1')),
  4, 'force_start fills the stage field');

-- аудит этапа: служебные колонки не аудируются
create temp table t_n as select count(*) n from public.config_audit where table_name = 'stage';
update public.stage set stage_event_no = stage_event_no + 1 where id = tests.wid('s1');
select is((select count(*) from public.config_audit where table_name = 'stage'),
  (select n from t_n), 'stage counter bump is not audited');

select * from finish();
rollback;
```

(21 `has_table` + 19 проверок = 40.)

- [ ] **Step 3: Run test to verify it fails**

Run: `npx supabase db reset && npx supabase test db supabase/tests/structure.test.sql`
Expected: FAIL — `type "public.tournament_status" does not exist` / `relation "public.tournament" does not exist`.

- [ ] **Step 4: Миграция**

`supabase/migrations/20260924000300_structure.sql`:

```sql
-- nysana:migration expand
-- Реестр (остаток §3.2), правила (§3.3), структура (§3.4), заявки (§3.5),
-- назначения и аренда (§3.1).

create type public.tournament_status as enum
  ('draft', 'entries_open', 'running', 'closed', 'archived');
create type public.visibility as enum ('public', 'unlisted', 'private');
create type public.competition_kind as enum ('individual', 'team');
create type public.stage_kind as enum ('qualification', 'elimination', 'aggregate');
create type public.stage_lifecycle as enum ('open', 'validated', 'certified', 'published');
create type public.unit_kind as enum ('end', 'round', 'shootoff', 'match');
create type public.authority_state as enum ('entered', 'submitted', 'confirmed', 'disputed');
create type public.entry_status as enum ('active', 'withdrawn', 'dns', 'dsq');
create type public.claim_status as enum ('pending', 'linked', 'created', 'rejected');

-- Пустая область: нет ни одного непустого измерения (дополнение §4.1).
create function nysana_private.scope_is_empty(s jsonb) returns boolean
language sql immutable set search_path = '' as $$
  select not exists (
    select 1 from jsonb_each(coalesce(s, '{}')) e
    where e.value not in ('null'::jsonb, '[]'::jsonb, '""'::jsonb))
$$;
grant execute on function nysana_private.scope_is_empty(jsonb) to anon, authenticated;

create table public.tournament (
  id uuid primary key default nysana_private.uuid_v7(),
  org_id uuid not null references public.organization (id),
  slug text not null unique check (slug ~ '^[a-z0-9-]{1,64}$'),
  name jsonb not null,
  starts_on date not null,
  ends_on date not null,
  venue text,
  timezone text not null,
  visibility public.visibility not null default 'private',
  status public.tournament_status not null default 'draft',
  settings jsonb not null default '{}',
  import_owned boolean not null default false,
  check (ends_on >= starts_on),
  unique (id, org_id)
);

-- invoker: current_user — роль вызывающего (nysana_import у импорта).
create function nysana_private.tournament_bi() returns trigger
language plpgsql set search_path = '' as $$
begin
  new.import_owned := (current_user = 'nysana_import');
  if not exists (select 1 from pg_timezone_names where name = new.timezone) then
    raise exception 'unknown timezone %', new.timezone using errcode = '22023';
  end if;
  return new;
end $$;
create trigger tournament_bi before insert on public.tournament
  for each row execute function nysana_private.tournament_bi();

create function nysana_private.set_org_from_tournament() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if tg_op = 'INSERT' then
    select t.org_id into new.org_id from public.tournament t where t.id = new.tournament_id;
    if new.org_id is null then
      raise exception 'unknown tournament %', new.tournament_id using errcode = '23503';
    end if;
  elsif new.tournament_id is distinct from old.tournament_id
     or new.org_id is distinct from old.org_id then
    raise exception 'tournament_id and org_id are immutable' using errcode = 'P0001';
  end if;
  return new;
end $$;

create table public.category (
  id uuid primary key default nysana_private.uuid_v7(),
  tournament_id uuid not null references public.tournament (id),
  org_id uuid not null references public.organization (id),
  key text not null,
  name jsonb not null,
  sex text check (sex in ('m', 'f', 'x')),
  age_class text,
  unique (tournament_id, key),
  unique (id, tournament_id)
);

create table public.discipline (
  id uuid primary key default nysana_private.uuid_v7(),
  org_id uuid references public.organization (id),
  key text not null,
  name jsonb not null,
  format_key text not null,
  format_version int not null check (format_version >= 1),
  params jsonb not null default '{}',
  based_on uuid references public.discipline (id),
  unique nulls not distinct (org_id, key)
);

create table public.tournament_discipline (
  id uuid primary key default nysana_private.uuid_v7(),
  tournament_id uuid not null references public.tournament (id),
  org_id uuid not null references public.organization (id),
  discipline_id uuid not null references public.discipline (id),
  params jsonb not null default '{}',
  format_version int not null check (format_version >= 1),
  rules_hash text check (rules_hash ~ '^[0-9a-f]{64}$'),
  params_validated_hash text check (params_validated_hash ~ '^[0-9a-f]{64}$'),
  params_errors jsonb,
  approved_event_id uuid,
  unique (id, tournament_id)
);

create table public.competition (
  id uuid primary key default nysana_private.uuid_v7(),
  tournament_id uuid not null references public.tournament (id),
  org_id uuid not null references public.organization (id),
  tournament_discipline_id uuid not null,
  category_id uuid not null,
  kind public.competition_kind not null,
  unique (id, tournament_id),
  foreign key (tournament_discipline_id, tournament_id)
    references public.tournament_discipline (id, tournament_id),
  foreign key (category_id, tournament_id) references public.category (id, tournament_id)
);

create table public.stage (
  id uuid primary key default nysana_private.uuid_v7(),
  competition_id uuid not null,
  tournament_id uuid not null references public.tournament (id),
  org_id uuid not null references public.organization (id),
  kind public.stage_kind not null,
  seq int not null check (seq >= 1),
  params jsonb not null default '{}',
  protest_window jsonb check (protest_window is null or (
    jsonb_typeof(protest_window -> 'duration_s') = 'number'
    and protest_window ->> 'anchor' in ('unit_submitted', 'match_completed', 'stage_completed'))),
  started_at timestamptz,
  lifecycle public.stage_lifecycle not null default 'open',
  stage_event_no int not null default 0,
  scoring_closed_at timestamptz,
  bracket_size int check (bracket_size >= 2),
  unique (competition_id, seq),
  unique (id, tournament_id),
  foreign key (competition_id, tournament_id) references public.competition (id, tournament_id)
);

create table public.match (
  id uuid primary key default nysana_private.uuid_v7(),
  stage_id uuid not null,
  tournament_id uuid not null references public.tournament (id),
  org_id uuid not null references public.organization (id),
  kind text not null default 'main' check (kind in ('main', 'third')),
  round int not null check (round >= 1),
  position int not null check (position >= 1),
  unique (stage_id, kind, round, position),
  unique (id, tournament_id),
  foreign key (stage_id, tournament_id) references public.stage (id, tournament_id)
);

create table public.delegation (
  id uuid primary key default nysana_private.uuid_v7(),
  tournament_id uuid not null references public.tournament (id),
  org_id uuid not null references public.organization (id),
  name jsonb not null,
  country text not null,
  home_org_id uuid references public.organization (id),
  unique (id, tournament_id)
);

create table public.person_claim (
  id uuid primary key default nysana_private.uuid_v7(),
  tournament_id uuid not null references public.tournament (id),
  org_id uuid not null references public.organization (id),
  delegation_id uuid not null,
  submitted_by uuid not null references public.app_user (id),
  family_name text,
  given_name text,
  patronymic text,
  latin_name text,
  birth_date date,
  sex text check (sex in ('m', 'f')),
  country text,
  doc_hash text check (doc_hash ~ '^[0-9a-f]{64}$'),
  key_version int,
  status public.claim_status not null default 'pending',
  resolved_person_id uuid references public.person (id),
  resolved_by uuid references public.app_user (id),
  purged_at timestamptz,
  check (purged_at is not null or (family_name is not null and given_name is not null)),
  foreign key (delegation_id, tournament_id) references public.delegation (id, tournament_id)
);

create table public.event_note (
  event_id uuid primary key,
  tournament_id uuid not null references public.tournament (id),
  org_id uuid not null references public.organization (id),
  text text,
  anonymized_at timestamptz
);

create table public.claim_candidates (
  claim_id uuid not null references public.person_claim (id),
  person_id uuid not null references public.person (id),
  tournament_id uuid not null references public.tournament (id),
  org_id uuid not null references public.organization (id),
  score int not null,
  reasons jsonb not null default '{}',
  primary key (claim_id, person_id)
);

create table public.judge_accreditation (
  id uuid primary key default nysana_private.uuid_v7(),
  person_id uuid not null references public.person (id),
  issuer_org_id uuid references public.organization (id),
  country text,
  level text not null,
  valid_from date not null,
  valid_until date,
  check (valid_until is null or valid_until >= valid_from)
);

create table public.entry_request (
  id uuid primary key default nysana_private.uuid_v7(),
  tournament_id uuid not null references public.tournament (id),
  org_id uuid not null references public.organization (id),
  delegation_id uuid not null,
  competition_id uuid not null,
  person_id uuid references public.person (id),
  claim_id uuid references public.person_claim (id),
  status text not null default 'pending' check (status in ('pending', 'approved', 'rejected')),
  submitted_by uuid not null references public.app_user (id),
  decided_by uuid references public.app_user (id),
  check (person_id is not null or claim_id is not null),
  foreign key (delegation_id, tournament_id) references public.delegation (id, tournament_id),
  foreign key (competition_id, tournament_id) references public.competition (id, tournament_id)
);

create table public.entry (
  id uuid primary key default nysana_private.uuid_v7(),
  tournament_id uuid not null references public.tournament (id),
  org_id uuid not null references public.organization (id),
  competition_id uuid not null,
  delegation_id uuid not null,
  kind public.competition_kind not null,
  name jsonb,
  bib text,
  status public.entry_status not null default 'active',
  unique (id, tournament_id),
  foreign key (competition_id, tournament_id) references public.competition (id, tournament_id),
  foreign key (delegation_id, tournament_id) references public.delegation (id, tournament_id)
);

create table public.entry_member (
  entry_id uuid not null,
  tournament_id uuid not null references public.tournament (id),
  org_id uuid not null references public.organization (id),
  person_id uuid not null references public.person (id),
  role text not null default 'athlete' check (role in ('athlete', 'reserve')),
  seq int not null default 1,
  primary key (entry_id, person_id),
  foreign key (entry_id, tournament_id) references public.entry (id, tournament_id)
);

create table public.target_assignment (
  entry_id uuid not null,
  stage_id uuid not null,
  tournament_id uuid not null references public.tournament (id),
  org_id uuid not null references public.organization (id),
  target_no int not null check (target_no >= 1),
  position text not null check (position ~ '^[A-H]$'),
  primary key (entry_id, stage_id),
  constraint target_assignment_place_key unique (stage_id, target_no, position)
    deferrable initially deferred,
  foreign key (entry_id, tournament_id) references public.entry (id, tournament_id),
  foreign key (stage_id, tournament_id) references public.stage (id, tournament_id)
);

-- Поле этапа — снимок stage.started (пишет только триггер приёма).
create table public.stage_field (
  stage_id uuid not null,
  entry_id uuid not null,
  tournament_id uuid not null references public.tournament (id),
  org_id uuid not null references public.organization (id),
  primary key (stage_id, entry_id),
  foreign key (stage_id, tournament_id) references public.stage (id, tournament_id),
  foreign key (entry_id, tournament_id) references public.entry (id, tournament_id)
);

create table public.result_unit (
  id uuid primary key default nysana_private.uuid_v7(),
  stage_id uuid not null,
  tournament_id uuid not null references public.tournament (id),
  org_id uuid not null references public.organization (id),
  kind public.unit_kind not null,
  entry_id uuid,
  match_id uuid references public.match (id),
  seq int not null check (seq >= 0),
  authority_state public.authority_state not null default 'entered',
  unit_event_no int not null default 0,
  submitted_at timestamptz,
  protest_deadline timestamptz,
  check ((kind = 'end') = (entry_id is not null and match_id is null)),
  check (kind = 'end' or match_id is not null),
  foreign key (stage_id, tournament_id) references public.stage (id, tournament_id)
);
create unique index result_unit_end_key on public.result_unit (stage_id, entry_id, seq)
  where kind = 'end';
create unique index result_unit_match_key on public.result_unit (match_id, kind, seq)
  where match_id is not null;

create table public.result_unit_side (
  unit_id uuid not null references public.result_unit (id),
  side smallint not null check (side in (1, 2)),
  entry_id uuid not null,
  tournament_id uuid not null references public.tournament (id),
  org_id uuid not null references public.organization (id),
  authority_state public.authority_state not null default 'entered',
  submitted_at timestamptz,
  protest_deadline timestamptz,
  primary key (unit_id, side)
);

create table public.staff_assignment (
  id uuid primary key default nysana_private.uuid_v7(),
  tournament_id uuid not null references public.tournament (id),
  org_id uuid not null references public.organization (id),
  person_id uuid not null references public.person (id),
  role_id uuid not null references public.role (id),
  scope jsonb not null default '{}',
  valid_from timestamptz not null default now(),
  valid_to timestamptz,
  granted_by uuid references public.app_user (id),
  check (valid_to is null or valid_to > valid_from)
);
create index staff_assignment_lookup on public.staff_assignment (tournament_id, person_id);

create table public.scoring_lease (
  id uuid primary key default nysana_private.uuid_v7(),
  tournament_id uuid not null references public.tournament (id),
  org_id uuid not null references public.organization (id),
  person_id uuid not null references public.person (id),
  device_id uuid not null references public.device (id),
  scope jsonb not null,
  issued_at timestamptz not null default now(),
  expires_at timestamptz not null,
  revoked_at timestamptz,
  revoked_by uuid references public.app_user (id),
  check (expires_at > issued_at)
);

do $$
declare t text;
begin
  foreach t in array array[
    'tournament', 'category', 'discipline', 'tournament_discipline', 'competition',
    'stage', 'match', 'delegation', 'person_claim', 'event_note', 'claim_candidates',
    'judge_accreditation', 'entry_request', 'entry', 'entry_member',
    'target_assignment', 'stage_field', 'result_unit', 'result_unit_side',
    'staff_assignment', 'scoring_lease'
  ] loop
    execute format('alter table public.%I enable row level security', t);
  end loop;
  foreach t in array array[
    'category', 'tournament_discipline', 'competition', 'stage', 'match',
    'delegation', 'person_claim', 'event_note', 'claim_candidates',
    'entry_request', 'entry', 'entry_member', 'target_assignment',
    'stage_field', 'result_unit', 'result_unit_side', 'staff_assignment',
    'scoring_lease'
  ] loop
    execute format(
      'create trigger aa_set_org before insert or update on public.%I
         for each row execute function nysana_private.set_org_from_tournament()', t);
  end loop;
end $$;

-- Параметры дисциплины: смена сбрасывает проверку воркера; после
-- rules.approve — только через переутверждение (§3.3, §4.6).
create function nysana_private.td_params_guard() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if new.params is distinct from old.params then
    if old.approved_event_id is not null then
      raise exception 'rules_approved_params_frozen' using errcode = 'P0001';
    end if;
    new.params_validated_hash := null;
    new.params_errors := null;
  end if;
  return new;
end $$;
create trigger td_params_guard before update on public.tournament_discipline
  for each row execute function nysana_private.td_params_guard();

-- Индивидуальная заявка — ровно один участник (§3.5), проверка при коммите.
create function nysana_private.individual_entry_check() returns trigger
language plpgsql security definer set search_path = '' as $$
declare v_entry uuid;
begin
  if tg_table_name = 'entry' then
    v_entry := new.id;
  else
    v_entry := coalesce(new.entry_id, old.entry_id);
  end if;
  if exists (select 1 from public.entry e where e.id = v_entry and e.kind = 'individual')
     and (select count(*) from public.entry_member m where m.entry_id = v_entry) <> 1 then
    raise exception 'individual_entry_needs_one_member' using errcode = 'P0001';
  end if;
  return null;
end $$;
create constraint trigger individual_entry_check after insert on public.entry
  deferrable initially deferred
  for each row execute function nysana_private.individual_entry_check();
create constraint trigger individual_entry_check
  after insert or update or delete on public.entry_member
  deferrable initially deferred
  for each row execute function nysana_private.individual_entry_check();

-- Заморозка после stage.started (§3.5). Изменения из триггера приёма
-- (target.reassigned) идут с глубиной триггеров > 1.
create function nysana_private.freeze_after_start() returns trigger
language plpgsql security definer set search_path = '' as $$
declare v_competition uuid;
begin
  if pg_trigger_depth() > 1 then
    return coalesce(new, old);
  end if;
  if tg_table_name = 'entry' then
    v_competition := coalesce(new.competition_id, old.competition_id);
  elsif tg_table_name = 'entry_member' then
    select e.competition_id into v_competition
    from public.entry e where e.id = coalesce(new.entry_id, old.entry_id);
  else
    select s.competition_id into v_competition
    from public.stage s where s.id = coalesce(new.stage_id, old.stage_id);
  end if;
  if exists (select 1 from public.stage s
             where s.competition_id = v_competition and s.started_at is not null) then
    raise exception 'frozen_after_stage_started' using errcode = 'P0001';
  end if;
  return coalesce(new, old);
end $$;
create trigger freeze_after_start before insert or update or delete on public.entry
  for each row execute function nysana_private.freeze_after_start();
create trigger freeze_after_start before insert or update or delete on public.entry_member
  for each row execute function nysana_private.freeze_after_start();
create trigger freeze_after_start before insert or update or delete on public.target_assignment
  for each row execute function nysana_private.freeze_after_start();

-- Назначения (§2.2, дополнение §4.1).
create function nysana_private.staff_assignment_check() returns trigger
language plpgsql security definer set search_path = '' as $$
declare r public.role;
begin
  if tg_op = 'UPDATE' then
    if (to_jsonb(new) - 'valid_to') is distinct from (to_jsonb(old) - 'valid_to') then
      raise exception 'assignment_immutable' using errcode = 'P0001';
    end if;
    return new;
  end if;
  select * into r from public.role where id = new.role_id;
  if r.org_id is not null and r.org_id <> new.org_id then
    raise exception 'role_of_other_org' using errcode = 'P0001';
  end if;
  if r.scope_required and nysana_private.scope_is_empty(new.scope) then
    raise exception 'scope_required' using errcode = 'P0001';
  end if;
  if r.org_id is null and r.key = 'team_manager'
     and coalesce(new.scope ->> 'delegation_id', '') = '' then
    raise exception 'scope_required' using errcode = 'P0001';
  end if;
  return new;
end $$;
create trigger staff_assignment_check before insert or update on public.staff_assignment
  for each row execute function nysana_private.staff_assignment_check();
create trigger staff_assignment_no_delete before delete on public.staff_assignment
  for each row execute function nysana_private.deny_mutation();

-- Аудит конфигурации (§3). Служебные колонки этапа, которые ведёт
-- триггер приёма, не аудируются.
create trigger audit after insert or update or delete on public.stage
  for each row execute function nysana_private.audit(
    'values', '{lifecycle,stage_event_no,started_at,scoring_closed_at,bracket_size}');
create trigger audit after insert or update or delete on public.person_claim
  for each row execute function nysana_private.audit('columns');
do $$
declare t text;
begin
  foreach t in array array[
    'tournament', 'category', 'discipline', 'tournament_discipline', 'competition',
    'match', 'delegation', 'judge_accreditation', 'entry_request', 'entry',
    'entry_member', 'target_assignment', 'staff_assignment', 'scoring_lease'
  ] loop
    execute format(
      'create trigger audit after insert or update or delete on public.%I
         for each row execute function nysana_private.audit(''values'')', t);
  end loop;
end $$;
```

Порядок `BEFORE`-триггеров в Postgres — по имени. Поэтому `aa_set_org` срабатывает раньше `freeze_after_start` и `staff_assignment_check`, и `new.org_id` к их вызову уже заполнен.

- [ ] **Step 5: Run test to verify it passes**

Run: `npx supabase db reset && npx supabase test db`
Expected: `Result: PASS`.

- [ ] **Step 6: Commit**

```bash
git add supabase
git commit -m "feat(db): tournament structure, entries, field, units, assignments and leases

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---
