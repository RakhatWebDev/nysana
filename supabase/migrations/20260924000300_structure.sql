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
-- Пустой считается и '{}' на месте значения измерения, и '{}' на месте
-- всей области (fix round 1, #4).
create function nysana_private.scope_is_empty(s jsonb) returns boolean
language sql immutable set search_path = '' as $$
  select not exists (
    select 1 from jsonb_each(coalesce(s, '{}')) e
    where e.value not in ('null'::jsonb, '[]'::jsonb, '""'::jsonb, '{}'::jsonb))
$$;
revoke execute on function nysana_private.scope_is_empty(jsonb) from public;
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
-- На UPDATE та же функция только защищает org_id (fix round 1, #2):
-- у турнира нет своего tournament_id, поэтому неизменяем только org_id.
create function nysana_private.tournament_bi() returns trigger
language plpgsql set search_path = '' as $$
begin
  if tg_op = 'INSERT' then
    new.import_owned := (current_user = 'nysana_import');
    if not exists (select 1 from pg_timezone_names where name = new.timezone) then
      raise exception 'unknown timezone %', new.timezone using errcode = '22023';
    end if;
  elsif new.org_id is distinct from old.org_id then
    raise exception 'tournament_id and org_id are immutable' using errcode = 'P0001';
  end if;
  return new;
end $$;
create trigger tournament_bi before insert or update on public.tournament
  for each row execute function nysana_private.tournament_bi();
revoke execute on function nysana_private.tournament_bi() from public;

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
  unique (id, tournament_id),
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
  claim_id uuid not null,
  person_id uuid not null references public.person (id),
  tournament_id uuid not null references public.tournament (id),
  org_id uuid not null references public.organization (id),
  score int not null,
  reasons jsonb not null default '{}',
  primary key (claim_id, person_id),
  foreign key (claim_id, tournament_id) references public.person_claim (id, tournament_id)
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
  claim_id uuid,
  status text not null default 'pending' check (status in ('pending', 'approved', 'rejected')),
  submitted_by uuid not null references public.app_user (id),
  decided_by uuid references public.app_user (id),
  check (person_id is not null or claim_id is not null),
  foreign key (delegation_id, tournament_id) references public.delegation (id, tournament_id),
  foreign key (competition_id, tournament_id) references public.competition (id, tournament_id),
  foreign key (claim_id, tournament_id) references public.person_claim (id, tournament_id)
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
  match_id uuid,
  seq int not null check (seq >= 0),
  authority_state public.authority_state not null default 'entered',
  unit_event_no int not null default 0,
  submitted_at timestamptz,
  protest_deadline timestamptz,
  check ((kind = 'end') = (entry_id is not null and match_id is null)),
  check (kind = 'end' or match_id is not null),
  unique (id, tournament_id),
  foreign key (stage_id, tournament_id) references public.stage (id, tournament_id),
  foreign key (entry_id, tournament_id) references public.entry (id, tournament_id),
  foreign key (match_id, tournament_id) references public.match (id, tournament_id)
);
create unique index result_unit_end_key on public.result_unit (stage_id, entry_id, seq)
  where kind = 'end';
create unique index result_unit_match_key on public.result_unit (match_id, kind, seq)
  where match_id is not null;

create table public.result_unit_side (
  unit_id uuid not null,
  side smallint not null check (side in (1, 2)),
  entry_id uuid not null,
  tournament_id uuid not null references public.tournament (id),
  org_id uuid not null references public.organization (id),
  authority_state public.authority_state not null default 'entered',
  submitted_at timestamptz,
  protest_deadline timestamptz,
  primary key (unit_id, side),
  foreign key (unit_id, tournament_id) references public.result_unit (id, tournament_id),
  foreign key (entry_id, tournament_id) references public.entry (id, tournament_id)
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
revoke execute on function nysana_private.set_org_from_tournament() from public;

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
revoke execute on function nysana_private.td_params_guard() from public;

-- Индивидуальная заявка — ровно один участник (§3.5), проверка при коммите.
-- entry_member.entry_id может смениться при UPDATE (переносе членства между
-- заявками), поэтому проверяются оба конца — старый и новый (fix round 1, #4).
create function nysana_private.individual_entry_check() returns trigger
language plpgsql security definer set search_path = '' as $$
declare v_entry uuid; v_ids uuid[];
begin
  if tg_table_name = 'entry' then
    v_ids := array[new.id];
  else
    v_ids := array_remove(array[
      case when tg_op <> 'INSERT' then old.entry_id end,
      case when tg_op <> 'DELETE' then new.entry_id end
    ], null);
  end if;
  foreach v_entry in array v_ids loop
    if exists (select 1 from public.entry e where e.id = v_entry and e.kind = 'individual')
       and (select count(*) from public.entry_member m where m.entry_id = v_entry) <> 1 then
      raise exception 'individual_entry_needs_one_member' using errcode = 'P0001';
    end if;
  end loop;
  return null;
end $$;
create constraint trigger individual_entry_check after insert or update of kind
  on public.entry
  deferrable initially deferred
  for each row execute function nysana_private.individual_entry_check();
create constraint trigger individual_entry_check
  after insert or update or delete on public.entry_member
  deferrable initially deferred
  for each row execute function nysana_private.individual_entry_check();
revoke execute on function nysana_private.individual_entry_check() from public;

-- Заморозка после stage.started (§3.5). Изменения из триггера приёма
-- (target.reassigned) идут с глубиной триггеров > 1.
-- На UPDATE проверяются и старый, и новый родитель (fix round 1, #1):
-- иначе перевод строки на непустой соревнование/этап обходил бы заморозку.
create function nysana_private.freeze_after_start() returns trigger
language plpgsql security definer set search_path = '' as $$
declare v_old_competition uuid; v_new_competition uuid;
begin
  if pg_trigger_depth() > 1 then
    return coalesce(new, old);
  end if;
  if tg_table_name = 'entry' then
    if tg_op <> 'INSERT' then v_old_competition := old.competition_id; end if;
    if tg_op <> 'DELETE' then v_new_competition := new.competition_id; end if;
  elsif tg_table_name = 'entry_member' then
    if tg_op <> 'INSERT' then
      select e.competition_id into v_old_competition
      from public.entry e where e.id = old.entry_id;
    end if;
    if tg_op <> 'DELETE' then
      select e.competition_id into v_new_competition
      from public.entry e where e.id = new.entry_id;
    end if;
  else
    if tg_op <> 'INSERT' then
      select s.competition_id into v_old_competition
      from public.stage s where s.id = old.stage_id;
    end if;
    if tg_op <> 'DELETE' then
      select s.competition_id into v_new_competition
      from public.stage s where s.id = new.stage_id;
    end if;
  end if;
  if exists (select 1 from public.stage s
             where s.competition_id in (v_old_competition, v_new_competition)
               and s.started_at is not null) then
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
revoke execute on function nysana_private.freeze_after_start() from public;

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
revoke execute on function nysana_private.staff_assignment_check() from public;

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
