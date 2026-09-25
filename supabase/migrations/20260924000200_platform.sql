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
       from jsonb_each(v_row) where key like '%\_id') ||
      case when v_row ? 'kind' then ':' || (v_row ->> 'kind') else '' end);
  insert into public.config_audit
    (table_name, row_id, op, old_row, new_row, changed_columns, actor_user_id)
  values (
    tg_table_name, v_row_id, tg_op,
    case when v_mode = 'values' then v_old end,
    case when v_mode = 'values' then v_new end,
    v_changed, auth.uid());
  return null;
end $$;
revoke execute on function nysana_private.audit() from public;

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
declare
  v_old_merged_into uuid;
  v_target uuid;
begin
  if tg_op = 'UPDATE' then
    v_old_merged_into := old.merged_into;
  end if;
  if new.merged_into is not null
     and new.merged_into is distinct from v_old_merged_into then
    select p.merged_into into v_target from public.person p
      where p.id = new.merged_into for share;
    if v_target is not null then
      raise exception 'merge_into_merged' using errcode = 'P0001';
    end if;
  end if;
  return new;
end $$;
create trigger person_merge_guard before insert or update of merged_into
  on public.person
  for each row execute function nysana_private.person_merge_guard();
revoke execute on function nysana_private.person_merge_guard() from public;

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
revoke execute on function nysana_private.person_merge_collapse() from public;

create function nysana_private.resolve_person(p uuid) returns uuid
language sql stable security definer set search_path = '' as $$
  select coalesce(merged_into, id) from public.person where id = p
$$;
revoke execute on function nysana_private.resolve_person(uuid) from public;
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
