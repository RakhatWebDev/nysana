-- nysana:migration expand
-- Клуб (третья волна тренировок, часть 1, задача 1; спецификация
-- docs/superpowers/specs/2026-12-14-training-wave3-club-design.md):
-- клуб с руководителем, вступление по коду с одобрением, роли
-- head/leader/coach. Клуб и состав видят только активные члены; меняется
-- всё только через функции ниже. Вступать может только человек с Nysana ID.
--
-- Аддитивно: новые таблицы и функции, старые клиенты их не знают.

-- 1. Таблицы.
create table public.club (
  id uuid primary key default nysana_private.uuid_v7(),
  name text not null check (char_length(btrim(name)) between 1 and 80),
  city text not null check (char_length(btrim(city)) between 1 and 60),
  logo_url text check (logo_url ~ '^https://' and char_length(logo_url) <= 500),
  join_code text not null unique check (join_code ~ '^[A-Z2-9]{6}$'),
  created_by uuid not null references public.app_user (id),
  created_at timestamptz not null default now()
);

create table public.club_member (
  club_id uuid not null references public.club (id) on delete cascade,
  user_id uuid not null references public.app_user (id) on delete cascade,
  roles text[] not null default '{}' check (
    array_ndims(roles) is null
    or (array_ndims(roles) = 1
        and roles operator(pg_catalog.<@) '{head,leader,coach}'::text[])),
  status text not null check (status in ('pending', 'active', 'left', 'removed')),
  requested_at timestamptz not null default now(),
  decided_at timestamptz,
  primary key (club_id, user_id),
  -- Роли — только у активного члена.
  check (status = 'active' or roles = '{}')
);
-- Руководитель один на клуб.
create unique index club_member_one_head on public.club_member (club_id)
  where 'head' = any (roles);
create index club_member_user on public.club_member (user_id);

alter table public.club enable row level security;
alter table public.club_member enable row level security;
revoke all on public.club, public.club_member from anon, authenticated;

-- 2. Помощники.
create function nysana_private.club_me() returns uuid
language plpgsql stable security definer set search_path = '' as $$
declare
  v_uid uuid := auth.uid();
begin
  if v_uid is null then
    raise exception 'not_authenticated' using errcode = 'P0001';
  end if;
  if not exists (select 1 from public.app_user u where u.id = v_uid) then
    raise exception 'no_app_user' using errcode = 'P0001';
  end if;
  return v_uid;
end $$;
revoke execute on function nysana_private.club_me() from public;

-- Активный член клуба с такой ролью (p_role null — любой активный член).
create function nysana_private.club_has(p_club uuid, p_user uuid, p_role text default null)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.club_member m
    where m.club_id = p_club and m.user_id = p_user and m.status = 'active'
      and (p_role is null or p_role = any (m.roles)))
$$;
revoke execute on function nysana_private.club_has(uuid, uuid, text) from public;
grant execute on function nysana_private.club_has(uuid, uuid, text) to authenticated;

create function nysana_private.club_new_code() returns text
language plpgsql volatile security definer set search_path = '' as $$
declare
  v_abc constant text := 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  v_code text;
begin
  loop
    select string_agg(substr(v_abc, 1 + floor(random() * length(v_abc))::int, 1), '')
      into v_code from generate_series(1, 6);
    exit when not exists (select 1 from public.club c where c.join_code = v_code);
  end loop;
  return v_code;
end $$;
revoke execute on function nysana_private.club_new_code() from public;

create function nysana_private.club_require_head(p_club uuid) returns uuid
language plpgsql stable security definer set search_path = '' as $$
declare
  v_me uuid := nysana_private.club_me();
begin
  if not nysana_private.club_has(p_club, v_me, 'head') then
    raise exception 'club_not_head' using errcode = 'P0001';
  end if;
  return v_me;
end $$;
revoke execute on function nysana_private.club_require_head(uuid) from public;

-- Чтение клуба напрямую — только активным членам.
create policy club_member_read on public.club for select to authenticated
  using (nysana_private.club_has(id, auth.uid()));
grant select on public.club to authenticated;

-- 3. Создание.
create function public.club_create(p_name text, p_city text) returns uuid
language plpgsql volatile security definer set search_path = '' as $$
declare
  v_me uuid := nysana_private.club_me();
  v_id uuid;
begin
  if not exists (select 1 from public.app_user u where u.id = v_me and u.person_id is not null) then
    raise exception 'no_person' using errcode = 'P0001';
  end if;
  begin
    insert into public.club (name, city, join_code, created_by)
    values (btrim(p_name), btrim(p_city), nysana_private.club_new_code(), v_me)
    returning id into v_id;
  exception when check_violation or not_null_violation then
    raise exception 'club_invalid' using errcode = 'P0001';
  end;
  insert into public.club_member (club_id, user_id, roles, status, decided_at)
  values (v_id, v_me, '{head,leader}', 'active', now());
  return v_id;
end $$;

-- 4. Вступление: по коду видно только имя и город.
create function public.club_preview(p_code text)
returns table (club_id uuid, name text, city text)
language plpgsql stable security definer set search_path = '' as $$
begin
  perform nysana_private.club_me();
  return query select c.id, c.name, c.city from public.club c
    where c.join_code = upper(btrim(p_code));
end $$;

create function public.club_join(p_code text) returns uuid
language plpgsql volatile security definer set search_path = '' as $$
declare
  v_me uuid := nysana_private.club_me();
  v_club uuid;
  v_status text;
begin
  if not exists (select 1 from public.app_user u where u.id = v_me and u.person_id is not null) then
    raise exception 'no_person' using errcode = 'P0001';
  end if;
  select c.id into v_club from public.club c where c.join_code = upper(btrim(p_code));
  if v_club is null then
    raise exception 'club_not_found' using errcode = 'P0001';
  end if;
  select m.status into v_status from public.club_member m
    where m.club_id = v_club and m.user_id = v_me for update;
  if v_status = 'removed' then
    raise exception 'club_removed' using errcode = 'P0001';
  elsif v_status in ('pending', 'active') then
    return v_club; -- повтор безопасен
  elsif v_status = 'left' then
    update public.club_member set status = 'pending', requested_at = now(), decided_at = null
      where club_id = v_club and user_id = v_me;
  else
    insert into public.club_member (club_id, user_id, status) values (v_club, v_me, 'pending');
  end if;
  return v_club;
end $$;

-- 5. Руководитель: заявки, роли, исключение, данные клуба, код.
create function public.club_decide(p_club uuid, p_user uuid, p_accept boolean)
returns void language plpgsql volatile security definer set search_path = '' as $$
begin
  perform nysana_private.club_require_head(p_club);
  update public.club_member
     set status = case when p_accept then 'active' else 'removed' end,
         decided_at = now()
   where club_id = p_club and user_id = p_user and status = 'pending';
  if not found then
    raise exception 'club_not_found' using errcode = 'P0001';
  end if;
end $$;

create function public.club_set_roles(p_club uuid, p_user uuid, p_roles text[])
returns void language plpgsql volatile security definer set search_path = '' as $$
declare
  v_me uuid := nysana_private.club_require_head(p_club);
  v_roles text[] := coalesce(p_roles, '{}');
begin
  if not (v_roles operator(pg_catalog.<@) '{head,leader,coach}'::text[]) then
    raise exception 'club_invalid' using errcode = 'P0001';
  end if;
  if not nysana_private.club_has(p_club, p_user) then
    raise exception 'club_not_found' using errcode = 'P0001';
  end if;
  if p_user = v_me and not ('head' = any (v_roles)) then
    raise exception 'club_head_must_transfer' using errcode = 'P0001';
  end if;
  -- Передача руководства снимает его с прежнего руководителя.
  if 'head' = any (v_roles) and p_user <> v_me then
    update public.club_member set roles = array_remove(roles, 'head')
      where club_id = p_club and user_id = v_me;
  end if;
  update public.club_member
     set roles = (select coalesce(array_agg(distinct r order by r), '{}') from unnest(v_roles) r)
   where club_id = p_club and user_id = p_user;
end $$;

create function public.club_remove(p_club uuid, p_user uuid)
returns void language plpgsql volatile security definer set search_path = '' as $$
declare
  v_me uuid := nysana_private.club_require_head(p_club);
begin
  if p_user = v_me then
    raise exception 'club_head_must_transfer' using errcode = 'P0001';
  end if;
  update public.club_member set status = 'removed', roles = '{}', decided_at = now()
   where club_id = p_club and user_id = p_user and status in ('pending', 'active');
  if not found then
    raise exception 'club_not_found' using errcode = 'P0001';
  end if;
end $$;

create function public.club_leave(p_club uuid)
returns void language plpgsql volatile security definer set search_path = '' as $$
declare
  v_me uuid := nysana_private.club_me();
begin
  if nysana_private.club_has(p_club, v_me, 'head') then
    raise exception 'club_head_must_transfer' using errcode = 'P0001';
  end if;
  update public.club_member set status = 'left', roles = '{}', decided_at = now()
   where club_id = p_club and user_id = v_me and status in ('pending', 'active');
  if not found then
    raise exception 'club_not_found' using errcode = 'P0001';
  end if;
end $$;

create function public.club_update(p_club uuid, p_name text, p_city text, p_logo_url text)
returns void language plpgsql volatile security definer set search_path = '' as $$
begin
  perform nysana_private.club_require_head(p_club);
  begin
    update public.club set name = btrim(p_name), city = btrim(p_city),
                           logo_url = nullif(btrim(p_logo_url), '')
     where id = p_club;
  exception when check_violation or not_null_violation then
    raise exception 'club_invalid' using errcode = 'P0001';
  end;
end $$;

create function public.club_rotate_code(p_club uuid) returns text
language plpgsql volatile security definer set search_path = '' as $$
declare
  v_code text;
begin
  perform nysana_private.club_require_head(p_club);
  v_code := nysana_private.club_new_code();
  update public.club set join_code = v_code where id = p_club;
  return v_code;
end $$;

-- 6. Чтение: мои клубы и состав. Заявки видит только руководитель. Имя,
-- скрытое оператором (name_hide), не отдаётся: name_hidden = true.
create function public.my_clubs()
returns table (club_id uuid, name text, city text, logo_url text, join_code text,
               roles text[], status text)
language plpgsql stable security definer set search_path = '' as $$
declare
  v_me uuid := nysana_private.club_me();
begin
  return query
    select c.id, c.name, c.city, c.logo_url,
           case when 'head' = any (m.roles) or 'leader' = any (m.roles)
                then c.join_code end,
           m.roles, m.status
      from public.club_member m join public.club c on c.id = m.club_id
     where m.user_id = v_me and m.status in ('pending', 'active')
     order by c.name;
end $$;

create function public.club_roster(p_club uuid)
returns table (user_id uuid, nysana_no text, display_name text, name_hidden boolean,
               roles text[], status text)
language plpgsql stable security definer set search_path = '' as $$
declare
  v_me uuid := nysana_private.club_me();
  v_head boolean;
  v_locale text;
begin
  if not nysana_private.club_has(p_club, v_me) then
    raise exception 'club_not_found' using errcode = 'P0001';
  end if;
  v_head := nysana_private.club_has(p_club, v_me, 'head');
  select u.locale into v_locale from public.app_user u where u.id = v_me;
  return query
    select m.user_id,
           public.nysana_no_text(p.nysana_no),
           case when nysana_private.name_hidden(p.id) then null
                else public.person_display_name(p.id, v_locale) end,
           nysana_private.name_hidden(p.id),
           m.roles, m.status
      from public.club_member m
      join public.app_user u on u.id = m.user_id
      join public.person p on p.id = u.person_id
     where m.club_id = p_club
       and (m.status = 'active' or (v_head and m.status = 'pending'))
     order by m.status, public.person_display_name(p.id, v_locale);
end $$;

do $$
declare
  f text;
begin
  foreach f in array array[
    'club_create(text, text)', 'club_preview(text)', 'club_join(text)',
    'club_decide(uuid, uuid, boolean)', 'club_set_roles(uuid, uuid, text[])',
    'club_remove(uuid, uuid)', 'club_leave(uuid)',
    'club_update(uuid, text, text, text)', 'club_rotate_code(uuid)',
    'my_clubs()', 'club_roster(uuid)']
  loop
    execute format('revoke execute on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
end $$;

-- 7. Версия схемы: аддитивное изменение.
insert into public.platform_setting (key, value) values ('schema_version', '"4.14"')
  on conflict (key) do update set value = excluded.value;
