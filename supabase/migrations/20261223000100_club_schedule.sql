-- nysana:migration expand
-- Расписание клуба (подготовка к пилоту, часть «Расписание клуба и
-- напоминания»; дизайн «Nysana: подготовка к пилоту», одобрен 2026-12-17):
-- руководитель или ведущий клуба задаёт постоянные тренировки (дни недели,
-- время, место, подпись) и может отменить один день. Члены клуба читают
-- расписание; напоминания за час ставит сам телефон (локальные
-- уведомления, без сервера рассылки), поэтому серверу хватает таблиц и
-- функций чтения.
--
-- Время — «настенное» время клуба (time без пояса): телефон понимает его в
-- своём поясе. Казахстан с 2024 года в одном поясе, перехода на летнее время
-- нет.
--
-- Аддитивно: новые таблицы и функции, старые клиенты их не знают.

-- 1. Таблицы. Читаются и меняются только через функции ниже.
create table public.club_schedule (
  id uuid primary key default nysana_private.uuid_v7(),
  club_id uuid not null references public.club (id) on delete cascade,
  -- Дни недели по ISO: 1 = понедельник … 7 = воскресенье.
  weekdays smallint[] not null check (
    array_ndims(weekdays) = 1
    and cardinality(weekdays) between 1 and 7
    and weekdays operator(pg_catalog.<@) '{1,2,3,4,5,6,7}'::smallint[]),
  start_time time not null,
  place text not null default '' check (char_length(place) <= 80),
  note text not null default '' check (char_length(note) <= 120),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index club_schedule_club on public.club_schedule (club_id);

-- Отменённый день одной строки расписания.
create table public.club_schedule_skip (
  schedule_id uuid not null references public.club_schedule (id) on delete cascade,
  day date not null,
  primary key (schedule_id, day)
);

alter table public.club_schedule enable row level security;
alter table public.club_schedule_skip enable row level security;
revoke all on public.club_schedule, public.club_schedule_skip from anon, authenticated;

-- 2. Кто правит расписание: активный руководитель или ведущий клуба.
create function nysana_private.club_require_lead(p_club uuid) returns uuid
language plpgsql stable security definer set search_path = '' as $$
declare
  v_me uuid := nysana_private.club_me();
begin
  if not (nysana_private.club_has(p_club, v_me, 'head')
          or nysana_private.club_has(p_club, v_me, 'leader')) then
    raise exception 'club_not_lead' using errcode = 'P0001';
  end if;
  return v_me;
end $$;
revoke execute on function nysana_private.club_require_lead(uuid) from public;

-- Строка расписания в JSON для клиента; отмены — только с вчерашнего дня
-- (старые клиенту не нужны).
create function nysana_private.club_schedule_json(s public.club_schedule)
returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'id', s.id,
    'club_id', s.club_id,
    'weekdays', to_jsonb(s.weekdays),
    'start_time', to_char(s.start_time, 'HH24:MI'),
    'place', s.place,
    'note', s.note,
    'skips', coalesce((
      select jsonb_agg(to_char(k.day, 'YYYY-MM-DD') order by k.day)
        from public.club_schedule_skip k
       where k.schedule_id = s.id and k.day >= current_date - 1), '[]'::jsonb))
$$;
revoke execute on function nysana_private.club_schedule_json(public.club_schedule) from public;

-- Нормализует дни недели: без повторов, по порядку; пустой список — ошибка.
create function nysana_private.club_weekdays(p_days int[]) returns smallint[]
language plpgsql immutable set search_path = '' as $$
declare
  v smallint[];
begin
  select array_agg(distinct d::smallint order by d::smallint) into v
    from unnest(coalesce(p_days, '{}')) d;
  if v is null or not (v operator(pg_catalog.<@) '{1,2,3,4,5,6,7}'::smallint[]) then
    raise exception 'club_invalid' using errcode = 'P0001';
  end if;
  return v;
end $$;
revoke execute on function nysana_private.club_weekdays(int[]) from public;

-- 3. Правка: добавить (p_id null) или изменить строку.
create function public.club_schedule_save(
  p_club uuid, p_id uuid, p_weekdays int[], p_start_time text,
  p_place text, p_note text)
returns uuid language plpgsql volatile security definer set search_path = '' as $$
declare
  v_days smallint[];
  v_time time;
  v_id uuid;
begin
  perform nysana_private.club_require_lead(p_club);
  v_days := nysana_private.club_weekdays(p_weekdays);
  begin
    v_time := p_start_time::time;
  exception when others then
    raise exception 'club_invalid' using errcode = 'P0001';
  end;
  begin
    if p_id is null then
      insert into public.club_schedule (club_id, weekdays, start_time, place, note)
      values (p_club, v_days, v_time, coalesce(btrim(p_place), ''), coalesce(btrim(p_note), ''))
      returning id into v_id;
    else
      update public.club_schedule
         set weekdays = v_days, start_time = v_time,
             place = coalesce(btrim(p_place), ''), note = coalesce(btrim(p_note), ''),
             updated_at = now()
       where id = p_id and club_id = p_club
      returning id into v_id;
      if v_id is null then
        raise exception 'club_not_found' using errcode = 'P0001';
      end if;
    end if;
  exception when check_violation then
    raise exception 'club_invalid' using errcode = 'P0001';
  end;
  return v_id;
end $$;

create function public.club_schedule_delete(p_club uuid, p_id uuid)
returns void language plpgsql volatile security definer set search_path = '' as $$
begin
  perform nysana_private.club_require_lead(p_club);
  delete from public.club_schedule where id = p_id and club_id = p_club;
  if not found then
    raise exception 'club_not_found' using errcode = 'P0001';
  end if;
end $$;

-- Отменить (p_skip true) или вернуть один день. День должен быть днём этой
-- строки расписания и не в прошлом.
create function public.club_schedule_skip(p_club uuid, p_id uuid, p_day date, p_skip boolean)
returns void language plpgsql volatile security definer set search_path = '' as $$
declare
  v_days smallint[];
begin
  perform nysana_private.club_require_lead(p_club);
  select s.weekdays into v_days from public.club_schedule s
   where s.id = p_id and s.club_id = p_club;
  if v_days is null then
    raise exception 'club_not_found' using errcode = 'P0001';
  end if;
  if p_day is null or p_day < current_date - 1
     or not (extract(isodow from p_day)::smallint = any (v_days)) then
    raise exception 'club_invalid' using errcode = 'P0001';
  end if;
  if p_skip then
    insert into public.club_schedule_skip (schedule_id, day) values (p_id, p_day)
      on conflict do nothing;
  else
    delete from public.club_schedule_skip where schedule_id = p_id and day = p_day;
  end if;
end $$;

-- 4. Чтение. Расписание одного клуба — его активным членам.
create function public.club_schedule(p_club uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  v_me uuid := nysana_private.club_me();
begin
  if not nysana_private.club_has(p_club, v_me) then
    raise exception 'club_not_found' using errcode = 'P0001';
  end if;
  return coalesce((
    select jsonb_agg(nysana_private.club_schedule_json(s) order by s.start_time, s.id)
      from public.club_schedule s where s.club_id = p_club), '[]'::jsonb);
end $$;

-- Расписания всех моих клубов (активное членство) — телефон ставит по ним
-- напоминания при каждом открытии приложения.
create function public.my_club_schedules() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  v_me uuid := nysana_private.club_me();
begin
  return coalesce((
    select jsonb_agg(nysana_private.club_schedule_json(s)
                     || jsonb_build_object('club_name', c.name)
                     order by c.name, s.start_time, s.id)
      from public.club_schedule s
      join public.club c on c.id = s.club_id
      join public.club_member m on m.club_id = s.club_id
     where m.user_id = v_me and m.status = 'active'), '[]'::jsonb);
end $$;

do $$
declare
  f text;
begin
  foreach f in array array[
    'club_schedule_save(uuid, uuid, int[], text, text, text)',
    'club_schedule_delete(uuid, uuid)',
    'club_schedule_skip(uuid, uuid, date, boolean)',
    'club_schedule(uuid)', 'my_club_schedules()']
  loop
    execute format('revoke execute on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
end $$;

-- 5. Версия схемы: аддитивное изменение.
insert into public.platform_setting (key, value) values ('schema_version', '"4.29"')
  on conflict (key) do update set value = excluded.value;
