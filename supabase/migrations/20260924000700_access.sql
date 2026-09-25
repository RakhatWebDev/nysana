-- nysana:migration expand
-- Область назначения и проверка прав (§2.2, дополнение §4).

-- Форма области назначения: объект с известными ключами, uuid-строки в
-- disciplines/categories/delegation_id, целые >= 1 в targets (§2.2).
create function nysana_private.scope_valid(s jsonb) returns boolean
language sql immutable set search_path = '' as $$
  select
    jsonb_typeof(s) = 'object'
    and not exists (
      select 1 from jsonb_object_keys(s) k
      where k not in ('disciplines', 'categories', 'targets', 'delegation_id'))
    and (
      nullif(s -> 'disciplines', 'null'::jsonb) is null
      or (
        jsonb_typeof(s -> 'disciplines') = 'array'
        and not exists (
          select 1 from jsonb_array_elements(s -> 'disciplines') e
          where jsonb_typeof(e) <> 'string'
            or (e #>> '{}') !~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$')))
    and (
      nullif(s -> 'categories', 'null'::jsonb) is null
      or (
        jsonb_typeof(s -> 'categories') = 'array'
        and not exists (
          select 1 from jsonb_array_elements(s -> 'categories') e
          where jsonb_typeof(e) <> 'string'
            or (e #>> '{}') !~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$')))
    and (
      nullif(s -> 'targets', 'null'::jsonb) is null
      or (
        jsonb_typeof(s -> 'targets') = 'array'
        and not exists (
          select 1 from jsonb_array_elements(s -> 'targets') e
          where jsonb_typeof(e) <> 'number'
            or (e #>> '{}')::numeric <> trunc((e #>> '{}')::numeric)
            or (e #>> '{}')::numeric < 1)))
    and (
      nullif(s -> 'delegation_id', 'null'::jsonb) is null
      or (
        jsonb_typeof(s -> 'delegation_id') = 'string'
        and (
          s ->> 'delegation_id' = ''
          or (s ->> 'delegation_id') ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$')))
$$;
revoke execute on function nysana_private.scope_valid(jsonb) from public;

alter table public.staff_assignment
  add constraint staff_assignment_scope_valid check (nysana_private.scope_valid(scope));
alter table public.scoring_lease
  add constraint scoring_lease_scope_valid check (nysana_private.scope_valid(scope));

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
      or coalesce(s ->> 'delegation_id' = area ->> 'delegation_id', false))
$$;
revoke execute on function nysana_private.scope_covers(jsonb, jsonb) from public;
grant execute on function nysana_private.scope_covers(jsonb, jsonb) to anon, authenticated;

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
revoke execute on function nysana_private.area_of(uuid, uuid) from public;
grant execute on function nysana_private.area_of(uuid, uuid) to authenticated;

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
revoke execute on function
  nysana_private.has_perm_person(uuid, uuid, public.permission, jsonb, timestamptz) from public;

create function nysana_private.has_perm(
  p_tournament uuid, p_perm public.permission,
  p_area jsonb default '{}', p_at timestamptz default now())
returns boolean language sql stable security definer set search_path = '' as $$
  select nysana_private.has_perm_person(
    p_tournament,
    (select u.person_id from public.app_user u where u.id = auth.uid()),
    p_perm, p_area, p_at)
$$;
revoke execute on function
  nysana_private.has_perm(uuid, public.permission, jsonb, timestamptz) from public;
grant execute on function
  nysana_private.has_perm(uuid, public.permission, jsonb, timestamptz) to authenticated;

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
    and cardinality(r.permissions) > 0
$$;
revoke execute on function nysana_private.role_keys(uuid, uuid, timestamptz) from public;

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
revoke execute on function
  nysana_private.is_member(uuid, uuid, timestamptz, timestamptz) from public;

create function nysana_private.is_staff(p_tournament uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select cardinality(nysana_private.role_keys(
    p_tournament,
    (select u.person_id from public.app_user u where u.id = auth.uid()),
    now())) > 0
$$;
revoke execute on function nysana_private.is_staff(uuid) from public;
grant execute on function nysana_private.is_staff(uuid) to authenticated;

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
revoke execute on function nysana_private.covers_area(uuid, jsonb) from public;
grant execute on function nysana_private.covers_area(uuid, jsonb) to authenticated;

create function nysana_private.is_org_admin(p_org uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.org_membership m
                 where m.org_id = p_org and m.user_id = auth.uid())
$$;
revoke execute on function nysana_private.is_org_admin(uuid) from public;
grant execute on function nysana_private.is_org_admin(uuid) to authenticated;

create function nysana_private.is_platform_operator()
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.platform_staff s
                 where s.user_id = auth.uid() and s.role = 'operator')
$$;
revoke execute on function nysana_private.is_platform_operator() from public;
grant execute on function nysana_private.is_platform_operator() to authenticated;
