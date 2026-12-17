-- nysana:migration expand
-- События и объявления клуба (T39): разовые события (сборы, турнир, встреча,
-- другое) с «Иду / Не иду» и списком «что взять», объявления клуба (одно
-- закреплённое). Спецификация: docs/superpowers/specs/2026-12-17-gear-club-events-coach-design.md, часть B.
--
-- События ведут глава и ведущие, объявления пишут глава, ведущие и
-- тренеры; читают все активные члены клуба. Напоминания ставит сам
-- телефон (накануне в 19:00 и за час), рассылки с сервера нет.
-- Таблицы только через функции.

-- 1. События.
create table public.club_event (
  id uuid primary key default nysana_private.uuid_v7(),
  club_id uuid not null references public.club (id) on delete cascade,
  kind text not null check (kind in ('camp', 'tournament', 'meeting', 'other')),
  title text not null check (char_length(btrim(title)) between 1 and 120),
  starts_at timestamptz not null,
  ends_at timestamptz,
  place text check (char_length(place) <= 200),
  note text check (char_length(note) <= 2000),
  -- «Что взять»: строки списка; галочки ставит каждый у себя в телефоне.
  packing text[] not null default '{}' check (
    cardinality(packing) <= 30
    and array_to_string(packing, '') !~ '[\r\n]'
    and coalesce(array_ndims(packing), 1) = 1),
  created_by uuid references public.app_user (id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  cancelled_at timestamptz,
  deleted_at timestamptz,
  check (ends_at is null or ends_at >= starts_at)
);
create index club_event_club on public.club_event (club_id, starts_at);
alter table public.club_event enable row level security;

create table public.club_event_rsvp (
  event_id uuid not null references public.club_event (id) on delete cascade,
  user_id uuid not null references public.app_user (id) on delete cascade,
  going boolean not null,
  updated_at timestamptz not null default now(),
  primary key (event_id, user_id)
);
alter table public.club_event_rsvp enable row level security;

-- 2. Объявления.
create table public.club_post (
  id uuid primary key default nysana_private.uuid_v7(),
  club_id uuid not null references public.club (id) on delete cascade,
  -- Обезличивание снимает автора: объявление остаётся без имени.
  author_id uuid references public.app_user (id) on delete set null,
  body text not null check (char_length(btrim(body)) between 1 and 2000),
  pinned boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz
);
create index club_post_club on public.club_post (club_id, created_at desc);
create unique index club_post_one_pinned on public.club_post (club_id)
  where pinned and deleted_at is null;
alter table public.club_post enable row level security;

-- 3. Проверки.
create function nysana_private.club_can_lead(p_club uuid, p_user uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select nysana_private.club_has(p_club, p_user, 'head')
      or nysana_private.club_has(p_club, p_user, 'leader')
$$;
revoke execute on function nysana_private.club_can_lead(uuid, uuid) from public;

create function nysana_private.club_can_post(p_club uuid, p_user uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select nysana_private.club_can_lead(p_club, p_user)
      or nysana_private.club_has(p_club, p_user, 'coach')
$$;
revoke execute on function nysana_private.club_can_post(uuid, uuid) from public;

create function nysana_private.club_event_json(e public.club_event, p_me uuid)
returns jsonb language sql stable security definer set search_path = '' as $$
  select (to_jsonb(e) - 'created_by' - 'deleted_at')
    || jsonb_build_object(
         'club_name', (select c.name from public.club c where c.id = e.club_id),
         'my_going', (select r.going from public.club_event_rsvp r
                       where r.event_id = e.id and r.user_id = p_me),
         'going', (select count(*) from public.club_event_rsvp r
                    join public.club_member m on m.club_id = e.club_id and m.user_id = r.user_id
                   where r.event_id = e.id and r.going and m.status = 'active'),
         'not_going', (select count(*) from public.club_event_rsvp r
                        join public.club_member m on m.club_id = e.club_id and m.user_id = r.user_id
                       where r.event_id = e.id and not r.going and m.status = 'active'),
         'can_edit', nysana_private.club_can_lead(e.club_id, p_me))
$$;
revoke execute on function nysana_private.club_event_json(public.club_event, uuid) from public;

-- 4. События: сохранить, отменить, удалить, читать, «Иду / Не иду».
create function public.club_event_save(p_event jsonb)
returns uuid language plpgsql security definer set search_path = '' as $$
declare
  v_me uuid := nysana_private.club_me();
  v_id uuid;
  v_club uuid;
begin
  begin
    v_id := nullif(p_event ->> 'id', '')::uuid;
    v_club := (p_event ->> 'club_id')::uuid;
  exception when invalid_text_representation then
    raise exception 'club_invalid' using errcode = 'P0001';
  end;
  if v_club is null or not nysana_private.club_can_lead(v_club, v_me) then
    raise exception 'club_not_lead' using errcode = 'P0001';
  end if;
  if v_id is not null and not exists (
       select 1 from public.club_event e
        where e.id = v_id and e.club_id = v_club and e.deleted_at is null) then
    raise exception 'club_event_not_found' using errcode = 'P0001';
  end if;
  begin
    if v_id is null then
      insert into public.club_event (club_id, kind, title, starts_at, ends_at, place, note,
                                     packing, created_by)
      values (v_club, p_event ->> 'kind', btrim(p_event ->> 'title'),
              (p_event ->> 'starts_at')::timestamptz, (p_event ->> 'ends_at')::timestamptz,
              nullif(btrim(p_event ->> 'place'), ''), nullif(btrim(p_event ->> 'note'), ''),
              coalesce((select array_agg(btrim(x)) from jsonb_array_elements_text(
                          coalesce(p_event -> 'packing', '[]')) x
                         where btrim(x) <> '' and char_length(btrim(x)) <= 80), '{}'),
              v_me)
      returning id into v_id;
    else
      update public.club_event e
         set kind = p_event ->> 'kind', title = btrim(p_event ->> 'title'),
             starts_at = (p_event ->> 'starts_at')::timestamptz,
             ends_at = (p_event ->> 'ends_at')::timestamptz,
             place = nullif(btrim(p_event ->> 'place'), ''),
             note = nullif(btrim(p_event ->> 'note'), ''),
             packing = coalesce((select array_agg(btrim(x)) from jsonb_array_elements_text(
                                   coalesce(p_event -> 'packing', '[]')) x
                                  where btrim(x) <> '' and char_length(btrim(x)) <= 80), '{}'),
             updated_at = now()
       where e.id = v_id;
    end if;
  exception when check_violation or not_null_violation or invalid_datetime_format
                 or datetime_field_overflow or invalid_text_representation then
    raise exception 'club_invalid' using errcode = 'P0001';
  end;
  return v_id;
end $$;

-- Отменить (остаётся в календаре с пометкой) или вернуть.
create function public.club_event_cancel(p_id uuid, p_cancel boolean)
returns void language plpgsql security definer set search_path = '' as $$
declare
  v_me uuid := nysana_private.club_me();
begin
  update public.club_event e
     set cancelled_at = case when coalesce(p_cancel, true) then coalesce(e.cancelled_at, now()) end,
         updated_at = now()
   where e.id = p_id and e.deleted_at is null
     and nysana_private.club_can_lead(e.club_id, v_me);
  if not found then
    raise exception 'club_event_not_found' using errcode = 'P0001';
  end if;
end $$;

create function public.club_event_delete(p_id uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare
  v_me uuid := nysana_private.club_me();
begin
  update public.club_event e set deleted_at = now(), updated_at = now()
   where e.id = p_id and e.deleted_at is null
     and nysana_private.club_can_lead(e.club_id, v_me);
  if not found then
    raise exception 'club_event_not_found' using errcode = 'P0001';
  end if;
end $$;

-- События клуба: начиная с 30 дней назад, по времени.
create function public.club_events(p_club uuid)
returns setof jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  v_me uuid := nysana_private.club_me();
begin
  if not nysana_private.club_has(p_club, v_me) then
    raise exception 'club_not_found' using errcode = 'P0001';
  end if;
  return query
    select nysana_private.club_event_json(e, v_me)
      from public.club_event e
     where e.club_id = p_club and e.deleted_at is null
       and coalesce(e.ends_at, e.starts_at) >= now() - interval '30 days'
     order by e.starts_at;
end $$;

-- События всех клубов человека, ещё не прошедшие (с начала вчерашнего дня).
create function public.my_club_events()
returns setof jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  v_me uuid := nysana_private.club_me();
begin
  return query
    select nysana_private.club_event_json(e, v_me)
      from public.club_event e
     where e.deleted_at is null
       and nysana_private.club_has(e.club_id, v_me)
       and coalesce(e.ends_at, e.starts_at) >= now() - interval '1 day'
     order by e.starts_at;
end $$;

create function public.club_event_rsvp(p_event uuid, p_going boolean)
returns void language plpgsql security definer set search_path = '' as $$
declare
  v_me uuid := nysana_private.club_me();
  v_club uuid;
begin
  select e.club_id into v_club from public.club_event e
   where e.id = p_event and e.deleted_at is null;
  if v_club is null or not nysana_private.club_has(v_club, v_me) then
    raise exception 'club_event_not_found' using errcode = 'P0001';
  end if;
  if p_going is null then
    delete from public.club_event_rsvp r where r.event_id = p_event and r.user_id = v_me;
  else
    insert into public.club_event_rsvp (event_id, user_id, going)
    values (p_event, v_me, p_going)
    on conflict (event_id, user_id) do update set going = excluded.going, updated_at = now();
  end if;
end $$;

-- Кто идёт и кто не идёт (члены клуба).
create function public.club_event_people(p_event uuid)
returns table (user_id uuid, nysana_no text, display_name text, going boolean)
language plpgsql stable security definer set search_path = '' as $$
declare
  v_me uuid := nysana_private.club_me();
  v_club uuid;
  v_locale text;
begin
  select e.club_id into v_club from public.club_event e
   where e.id = p_event and e.deleted_at is null;
  if v_club is null or not nysana_private.club_has(v_club, v_me) then
    raise exception 'club_event_not_found' using errcode = 'P0001';
  end if;
  select u.locale into v_locale from public.app_user u where u.id = v_me;
  return query
    select r.user_id,
           public.nysana_no_text(p.nysana_no),
           case when nysana_private.name_hidden(p.id) then null
                else public.person_display_name(p.id, v_locale) end,
           r.going
      from public.club_event_rsvp r
      join public.club_member m on m.club_id = v_club and m.user_id = r.user_id
      join public.app_user u on u.id = r.user_id
      join public.person p on p.id = u.person_id
     where r.event_id = p_event and m.status = 'active'
     order by r.going desc, public.person_display_name(p.id, v_locale);
end $$;

-- 5. Объявления.
create function public.club_post_save(p_club uuid, p_id uuid, p_body text, p_pinned boolean)
returns uuid language plpgsql security definer set search_path = '' as $$
declare
  v_me uuid := nysana_private.club_me();
  v_id uuid := p_id;
begin
  if not nysana_private.club_can_post(p_club, v_me) then
    raise exception 'club_not_lead' using errcode = 'P0001';
  end if;
  if v_id is not null and not exists (
       select 1 from public.club_post t
        where t.id = v_id and t.club_id = p_club and t.deleted_at is null) then
    raise exception 'club_post_not_found' using errcode = 'P0001';
  end if;
  -- Закреплённое одно: новое закрепление снимает прежнее.
  if coalesce(p_pinned, false) then
    update public.club_post t set pinned = false, updated_at = now()
     where t.club_id = p_club and t.pinned and t.deleted_at is null
       and t.id is distinct from v_id;
  end if;
  begin
    if v_id is null then
      insert into public.club_post (club_id, author_id, body, pinned)
      values (p_club, v_me, btrim(p_body), coalesce(p_pinned, false))
      returning id into v_id;
    else
      update public.club_post t
         set body = btrim(p_body), pinned = coalesce(p_pinned, false), updated_at = now()
       where t.id = v_id;
    end if;
  exception when check_violation or not_null_violation then
    raise exception 'club_invalid' using errcode = 'P0001';
  end;
  return v_id;
end $$;

create function public.club_post_delete(p_id uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare
  v_me uuid := nysana_private.club_me();
begin
  update public.club_post t set deleted_at = now(), pinned = false, updated_at = now()
   where t.id = p_id and t.deleted_at is null
     and nysana_private.club_can_post(t.club_id, v_me);
  if not found then
    raise exception 'club_post_not_found' using errcode = 'P0001';
  end if;
end $$;

-- Объявления клуба: закреплённое первым, потом новые, не больше 50.
create function public.club_posts(p_club uuid)
returns table (id uuid, body text, pinned boolean, created_at timestamptz,
               updated_at timestamptz, author_name text, can_edit boolean)
language plpgsql stable security definer set search_path = '' as $$
declare
  v_me uuid := nysana_private.club_me();
  v_locale text;
  v_can boolean;
begin
  if not nysana_private.club_has(p_club, v_me) then
    raise exception 'club_not_found' using errcode = 'P0001';
  end if;
  v_can := nysana_private.club_can_post(p_club, v_me);
  select u.locale into v_locale from public.app_user u where u.id = v_me;
  return query
    select t.id, t.body, t.pinned, t.created_at, t.updated_at,
           (select case when nysana_private.name_hidden(p.id) then null
                        else public.person_display_name(p.id, v_locale) end
              from public.app_user u join public.person p on p.id = u.person_id
             where u.id = t.author_id),
           v_can
      from public.club_post t
     where t.club_id = p_club and t.deleted_at is null
     order by t.pinned desc, t.created_at desc
     limit 50;
end $$;

-- Что нового в клубах человека: точка на «Мой клуб».
create function public.my_club_news()
returns table (club_id uuid, last_post_at timestamptz, last_event_at timestamptz)
language plpgsql stable security definer set search_path = '' as $$
declare
  v_me uuid := nysana_private.club_me();
begin
  return query
    select m.club_id,
           (select max(t.created_at) from public.club_post t
             where t.club_id = m.club_id and t.deleted_at is null),
           (select max(e.created_at) from public.club_event e
             where e.club_id = m.club_id and e.deleted_at is null)
      from public.club_member m
     where m.user_id = v_me and m.status = 'active';
end $$;

-- 6. Обезличивание: «Иду / Не иду» человека удаляются, его объявления
-- остаются без автора.
create function nysana_private.club_events_purge() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  delete from public.club_event_rsvp r where r.user_id = new.id;
  update public.club_post t set author_id = null where t.author_id = new.id;
  update public.club_event e set created_by = null where e.created_by = new.id;
  return null;
end $$;
revoke execute on function nysana_private.club_events_purge() from public;
create trigger club_events_purge after update of deleted_at on auth.users
  for each row when (old.deleted_at is null and new.deleted_at is not null)
  execute function nysana_private.club_events_purge();

do $$
declare
  f text;
begin
  foreach f in array array[
    'club_event_save(jsonb)', 'club_event_cancel(uuid, boolean)', 'club_event_delete(uuid)',
    'club_events(uuid)', 'my_club_events()', 'club_event_rsvp(uuid, boolean)',
    'club_event_people(uuid)', 'club_post_save(uuid, uuid, text, boolean)',
    'club_post_delete(uuid)', 'club_posts(uuid)', 'my_club_news()']
  loop
    execute format('revoke execute on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
end $$;

-- 7. Версия схемы: аддитивное изменение.
insert into public.platform_setting (key, value) values ('schema_version', '"4.34"')
  on conflict (key) do update set value = excluded.value;
