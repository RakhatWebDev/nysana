### Task 3: Платформа — организации, люди, пользователи, устройства, роли, аудит конфигурации

**Files:**
- Create: `supabase/migrations/20260924000200_platform.sql`
- Create: `supabase/tests/platform.test.sql`
- Modify: `supabase/tests/_support/helpers.psql` (дописать в конец)

**Interfaces:**
- Consumes: `nysana_private.uuid_v7()`.
- Produces:
  - типы `public.org_kind`, `public.permission` (28 значений = `Permission.wire` ядра, в том же порядке), `public.device_platform`, `public.consent_status`, `public.consent_source`, `public.identifier_kind`;
  - таблицы `organization`, `person`, `person_identifier`, `app_user`, `platform_staff`, `org_membership`, `device`, `role`, `config_audit`;
  - `nysana_private.audit()` — триггер аудита; аргументы: `tg_argv[0]` — `'values'` (пишет строки целиком) или `'columns'` (только имена изменённых колонок, для ПДн); `tg_argv[1]` — массив игнорируемых колонок в виде текста `'{a,b}'`;
  - `nysana_private.resolve_person(p uuid) returns uuid`, представление `public.person_resolved`;
  - помощники `tests.new_user(p_label text default 'u') returns uuid` (строки `auth.users`, `person`, `app_user`), `tests.person_of(p_user uuid) returns uuid`, `tests.new_org(p_kind public.org_kind default 'organizer') returns uuid`.
  - Системные роли (`org_id is null`): `director`, `technical_delegate`, `head_judge`, `judge`, `jury`, `chief_secretary`, `secretary`, `credentials_chair`, `timekeeper`, `broadcast`, `team_manager`. У `judge`, `timekeeper` и `team_manager` — `scope_required = true`.

- [ ] **Step 1: Помощники тестов**

Дописать в конец `supabase/tests/_support/helpers.psql`:

```sql
-- Пользователь = строка auth.users + person + app_user. Имён людей в
-- тестах нет: фамилия — код из uuid.
create function tests.new_user(p_label text default 'u') returns uuid
language plpgsql as $$
declare
  v_user uuid := gen_random_uuid();
  v_person uuid;
begin
  insert into auth.users (id, email, aud, role)
  values (v_user, p_label || '-' || v_user || '@test.local',
          'authenticated', 'authenticated');
  insert into public.person (family_name, given_name)
  values ('P-' || left(v_user::text, 8), p_label)
  returning id into v_person;
  insert into public.app_user (id, person_id) values (v_user, v_person);
  return v_user;
end $$;

create function tests.person_of(p_user uuid) returns uuid
language sql as $$ select person_id from public.app_user where id = p_user $$;

create function tests.new_org(p_kind public.org_kind default 'organizer')
returns uuid language sql as $$
  insert into public.organization (kind, name, country)
  values (p_kind, '{"en": "Org"}', 'KZ') returning id
$$;
```

- [ ] **Step 2: Write the failing test**

`supabase/tests/platform.test.sql`:

```sql
begin;
\ir _support/helpers.psql
select plan(18);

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

select * from finish();
rollback;
```

(9 `has_table` + 9 проверок = 18.)

- [ ] **Step 3: Run test to verify it fails**

Run: `npx supabase db reset && npx supabase test db supabase/tests/platform.test.sql`
Expected: FAIL — `type "public.org_kind" does not exist` (из помощников).

- [ ] **Step 4: Миграция**

`supabase/migrations/20260924000200_platform.sql`:

```sql
-- nysana:migration expand
-- Платформа и доступ (§3.1), реестр людей (§3.2, часть), аудит конфигурации.

create type public.org_kind as enum ('federation', 'organizer');
create type public.permission as enum (
  'tournament.configure', 'rules.approve', 'rules.reapprove', 'staff.manage',
  'entry.submit', 'entry.approve', 'entry.status_change', 'draw.manage',
  'score.write', 'score.correct', 'score.enter_on_behalf',
  'confirmation.record', 'tie.resolve', 'stage.start', 'stage.protest_window',
  'stage.validate', 'result.certify', 'certification.revoke', 'result.publish',
  'bracket.override', 'protest.file', 'protest.sign', 'appeal.decide',
  'timer.control', 'broadcast.control', 'quarantine.resolve',
  'delegation.read', 'protocol.export');
create type public.device_platform as enum ('android', 'ios', 'web');
create type public.consent_status as enum ('granted', 'withdrawn', 'unknown');
create type public.consent_source as enum
  ('paper_form', 'delegation', 'federation', 'app', 'legacy');
create type public.identifier_kind as enum ('federation_id', 'wa_id', 'doc_hash');

create table public.config_audit (
  id bigserial primary key,
  table_name text not null,
  row_id text not null,
  op text not null check (op in ('INSERT', 'UPDATE', 'DELETE')),
  old_row jsonb,
  new_row jsonb,
  changed_columns text[] not null,
  actor_user_id uuid,
  at timestamptz not null default now()
);
alter table public.config_audit enable row level security;
create trigger config_audit_append_only
  before update or delete on public.config_audit
  for each row execute function nysana_private.deny_mutation();

-- Общий аудит конфигурации (§3). 'columns' — для таблиц с ПДн:
-- значения не пишутся, только имена изменённых колонок.
create function nysana_private.audit() returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  v_old jsonb := case when tg_op <> 'INSERT' then to_jsonb(old) end;
  v_new jsonb := case when tg_op <> 'DELETE' then to_jsonb(new) end;
  v_row jsonb := coalesce(v_new, v_old);
  v_mode text := coalesce(tg_argv[0], 'values');
  v_ignore text[] := coalesce(tg_argv[1], '{}')::text[];
  v_changed text[];
  v_row_id text;
begin
  select coalesce(array_agg(k order by k), '{}') into v_changed
  from jsonb_object_keys(v_row) k
  where k <> all (v_ignore)
    and (v_old -> k) is distinct from (v_new -> k);
  if tg_op = 'UPDATE' and cardinality(v_changed) = 0 then
    return null;
  end if;
  v_row_id := coalesce(
    v_row ->> 'id',
    (select string_agg(value #>> '{}', ':' order by key)
       from jsonb_each(v_row) where key like '%\_id'));
  insert into public.config_audit
    (table_name, row_id, op, old_row, new_row, changed_columns, actor_user_id)
  values (
    tg_table_name, v_row_id, tg_op,
    case when v_mode = 'values' then v_old end,
    case when v_mode = 'values' then v_new end,
    v_changed, auth.uid());
  return null;
end $$;

create table public.organization (
  id uuid primary key default nysana_private.uuid_v7(),
  kind public.org_kind not null,
  name jsonb not null,
  country text not null,
  default_locale text not null default 'kk',
  created_at timestamptz not null default now()
);

create table public.person (
  id uuid primary key default nysana_private.uuid_v7(),
  family_name text not null,
  given_name text not null,
  patronymic text,
  latin_name text,
  name_order text not null default 'family_given'
    check (name_order in ('family_given', 'given_family')),
  birth_date date,
  sex text check (sex in ('m', 'f')),
  country text,
  merged_into uuid references public.person (id),
  verified_by_org uuid references public.organization (id),
  consent_status public.consent_status not null default 'unknown',
  consent_scope text[] not null default '{}'
    check (consent_scope <@ array['results_publication', 'photo', 'broadcast']),
  consent_source public.consent_source,
  consent_recorded_by uuid,
  consent_at timestamptz,
  anonymized_at timestamptz,
  created_at timestamptz not null default now(),
  check (merged_into is distinct from id)
);

create table public.person_identifier (
  person_id uuid not null references public.person (id),
  kind public.identifier_kind not null,
  value text not null,
  key_version int,
  primary key (person_id, kind),
  unique (kind, value)
);

create table public.app_user (
  id uuid primary key references auth.users (id) on delete cascade,
  person_id uuid unique references public.person (id),
  locale text not null default 'kk'
);
alter table public.person add constraint person_consent_recorded_by_fkey
  foreign key (consent_recorded_by) references public.app_user (id);

create table public.platform_staff (
  user_id uuid primary key references public.app_user (id),
  role text not null check (role = 'operator')
);

create table public.org_membership (
  org_id uuid not null references public.organization (id),
  user_id uuid not null references public.app_user (id),
  role text not null check (role in ('owner', 'admin')),
  primary key (org_id, user_id)
);

create table public.device (
  id uuid primary key default nysana_private.uuid_v7(),
  user_id uuid not null references public.app_user (id),
  label text not null,
  platform public.device_platform not null,
  session_id uuid,
  registered_at timestamptz not null default now(),
  revoked_at timestamptz,
  revoked_by uuid references public.app_user (id)
);

create table public.role (
  id uuid primary key default nysana_private.uuid_v7(),
  org_id uuid references public.organization (id),
  key text not null check (key ~ '^[a-z][a-z0-9_]{0,63}$'),
  name jsonb not null,
  permissions public.permission[] not null,
  scope_required boolean not null default false,
  unique nulls not distinct (org_id, key)
);

alter table public.organization enable row level security;
alter table public.person enable row level security;
alter table public.person_identifier enable row level security;
alter table public.app_user enable row level security;
alter table public.platform_staff enable row level security;
alter table public.org_membership enable row level security;
alter table public.device enable row level security;
alter table public.role enable row level security;

-- Слияние без цепочек (§3.2).
create function nysana_private.person_merge_guard() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if new.merged_into is not null
     and new.merged_into is distinct from old.merged_into then
    if exists (select 1 from public.person p
               where p.id = new.merged_into and p.merged_into is not null) then
      raise exception 'merge_into_merged' using errcode = 'P0001';
    end if;
  end if;
  return new;
end $$;
create trigger person_merge_guard before update of merged_into on public.person
  for each row execute function nysana_private.person_merge_guard();

create function nysana_private.person_merge_collapse() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if new.merged_into is not null then
    update public.person set merged_into = new.merged_into
    where merged_into = new.id;
  end if;
  return null;
end $$;
create trigger person_merge_collapse after update of merged_into on public.person
  for each row execute function nysana_private.person_merge_collapse();

create function nysana_private.resolve_person(p uuid) returns uuid
language sql stable security definer set search_path = '' as $$
  select coalesce(merged_into, id) from public.person where id = p
$$;
grant execute on function nysana_private.resolve_person(uuid) to authenticated;

create view public.person_resolved with (security_invoker = true) as
  select p.id, coalesce(p.merged_into, p.id) as resolved_id
  from public.person p;

create trigger audit after insert or update or delete on public.organization
  for each row execute function nysana_private.audit('values');
create trigger audit after insert or update or delete on public.person
  for each row execute function nysana_private.audit('columns');
create trigger audit after insert or update or delete on public.person_identifier
  for each row execute function nysana_private.audit('columns');
create trigger audit after insert or update or delete on public.app_user
  for each row execute function nysana_private.audit('values');
create trigger audit after insert or update or delete on public.platform_staff
  for each row execute function nysana_private.audit('values');
create trigger audit after insert or update or delete on public.org_membership
  for each row execute function nysana_private.audit('values');
create trigger audit after insert or update or delete on public.device
  for each row execute function nysana_private.audit('values');
create trigger audit after insert or update or delete on public.role
  for each row execute function nysana_private.audit('values');

-- Системные пресеты ролей (§2.2).
insert into public.role (org_id, key, name, permissions, scope_required) values
  (null, 'director', '{"en": "Director"}',
   '{tournament.configure,staff.manage,entry.approve,draw.manage,stage.start,result.publish,protocol.export}', false),
  (null, 'technical_delegate', '{"en": "Technical delegate"}',
   '{rules.approve,rules.reapprove,stage.validate,result.certify,certification.revoke,quarantine.resolve}', false),
  (null, 'head_judge', '{"en": "Head judge"}',
   '{score.correct,score.enter_on_behalf,tie.resolve,entry.status_change,bracket.override,stage.start,stage.protest_window,stage.validate,result.certify,certification.revoke,rules.reapprove,protest.sign,quarantine.resolve}', false),
  (null, 'judge', '{"en": "Judge"}', '{score.write,confirmation.record}', true),
  (null, 'jury', '{"en": "Jury"}', '{appeal.decide}', false),
  (null, 'chief_secretary', '{"en": "Chief secretary"}',
   '{protest.sign,entry.approve,draw.manage,protocol.export,result.publish}', false),
  (null, 'secretary', '{"en": "Secretary"}',
   '{entry.approve,draw.manage,protocol.export}', false),
  (null, 'credentials_chair', '{"en": "Credentials chair"}', '{protest.sign}', false),
  (null, 'timekeeper', '{"en": "Timekeeper"}', '{timer.control}', true),
  (null, 'broadcast', '{"en": "Broadcast"}', '{broadcast.control}', false),
  (null, 'team_manager', '{"en": "Team manager"}',
   '{entry.submit,protest.file,delegation.read}', true);
```

- [ ] **Step 5: Run test to verify it passes**

Run: `npx supabase db reset && npx supabase test db`
Expected: `Result: PASS` (util 5 + platform 18).

- [ ] **Step 6: Commit**

```bash
git add supabase
git commit -m "feat(db): platform, people, devices, roles and config audit

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---
