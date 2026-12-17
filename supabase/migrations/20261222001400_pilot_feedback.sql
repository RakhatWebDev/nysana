-- nysana:migration expand
-- Обратная связь для пилота (часть 1 дизайна «Nysana: подготовка к пилоту»,
-- docs/superpowers/specs/2026-12-17-pilot-prep-design.md; одобрено Rakhat
-- 2026-12-17). Всё своё, в нашей базе, без сторонних сервисов:
--
-- * pilot_report — «Сообщить о проблеме» из профиля: текст, по желанию
--   снимок экрана (pilot_report_shot), версия, платформа, модель, экран.
--   Знает аккаунт (если вошёл) — оператору нужно понять, кому ответить.
-- * pilot_error — падения: тип ошибки, верх стека, экран, версия. Без
--   текста сообщения, имён и результатов.
-- * pilot_event — анонимный счётчик: открытый экран (шаблон маршрута,
--   без id) и несколько событий. Только случайный номер установки — без
--   аккаунта и без номера Nysana (решение Rakhat 2026-12-15).
--
-- Пишет приложение через три функции (гость тоже: падение бывает и до
-- входа), читает только оператор. Счётчик и падения живут 90 дней,
-- сообщения — пока их не удалят. Обезличивание (T18) удаляет сообщения
-- человека вместе со снимками; счётчик и падения ни с кем не связаны.

-- 1. Таблицы.
create table nysana_private.pilot_report (
  id uuid primary key,
  user_id uuid,
  install_id uuid not null,
  text text not null check (char_length(text) between 1 and 2000),
  screen text check (screen is null or char_length(screen) <= 100),
  app_version text not null check (char_length(app_version) between 1 and 40),
  platform text not null check (char_length(platform) between 1 and 20),
  device text check (device is null or char_length(device) <= 100),
  has_shot boolean not null default false,
  created_at timestamptz not null default now(),
  resolved_at timestamptz,
  resolved_by uuid
);
create index pilot_report_open on nysana_private.pilot_report (created_at desc)
  where resolved_at is null;
create index pilot_report_user on nysana_private.pilot_report (user_id);
create index pilot_report_install on nysana_private.pilot_report (install_id, created_at);

create table nysana_private.pilot_report_shot (
  report_id uuid primary key references nysana_private.pilot_report (id) on delete cascade,
  image bytea not null check (octet_length(image) <= 524288)
);

create table nysana_private.pilot_error (
  id bigint generated always as identity primary key,
  install_id uuid not null,
  fingerprint text not null,
  error_type text not null check (char_length(error_type) between 1 and 120),
  stack text not null check (char_length(stack) <= 4000),
  screen text check (screen is null or char_length(screen) <= 100),
  app_version text not null check (char_length(app_version) between 1 and 40),
  platform text not null check (char_length(platform) between 1 and 20),
  at timestamptz not null default now()
);
create index pilot_error_at on nysana_private.pilot_error (at);
create index pilot_error_install on nysana_private.pilot_error (install_id, at);

create table nysana_private.pilot_event (
  id bigint generated always as identity primary key,
  install_id uuid not null,
  kind text not null check (kind in ('screen', 'event')),
  name text not null,
  app_version text not null check (char_length(app_version) between 1 and 40),
  platform text not null check (char_length(platform) between 1 and 20),
  at timestamptz not null
);
create index pilot_event_at on nysana_private.pilot_event (at);
create index pilot_event_install on nysana_private.pilot_event (install_id, at);

revoke all on nysana_private.pilot_report, nysana_private.pilot_report_shot,
  nysana_private.pilot_error, nysana_private.pilot_event
  from public, anon, authenticated;

-- 2. Общие проверки.
-- Имя экрана — шаблон маршрута (/training/s/:id), имя события — snake_case.
create function nysana_private.pilot_name_ok(p_kind text, p_name text)
returns boolean language sql immutable set search_path = '' as $$
  select case p_kind
    when 'screen' then p_name ~ '^/[A-Za-z0-9_/:.-]{0,99}$'
    when 'event' then p_name ~ '^[a-z][a-z0-9_]{0,39}$'
    else false end
$$;
revoke execute on function nysana_private.pilot_name_ok(text, text) from public;

create function nysana_private.pilot_meta_ok(p_version text, p_platform text)
returns boolean language sql immutable set search_path = '' as $$
  select p_version ~ '^[A-Za-z0-9.+_-]{1,40}$'
     and p_platform ~ '^[a-z]{1,20}$'
$$;
revoke execute on function nysana_private.pilot_meta_ok(text, text) from public;

-- Срок хранения: счётчик и падения старше 90 дней.
create function nysana_private.pilot_purge() returns void
language sql security definer set search_path = '' as $$
  delete from nysana_private.pilot_event where at < now() - interval '90 days';
  delete from nysana_private.pilot_error where at < now() - interval '90 days';
$$;
revoke execute on function nysana_private.pilot_purge() from public;

-- 3. Счётчик: пачка событий одной установки. Не больше 200 за вызов и
-- 5000 за сутки на установку (лишнее молча отбрасывается). Время события —
-- телефонное, но не раньше 7 дней назад и не позже «сейчас».
create function public.pilot_track(
  p_install uuid, p_version text, p_platform text, p_events jsonb)
returns int language plpgsql security definer set search_path = '' as $$
declare
  v_room int;
  v_n int;
begin
  if p_install is null or not nysana_private.pilot_meta_ok(p_version, p_platform)
     or jsonb_typeof(p_events) is distinct from 'array'
     or jsonb_array_length(p_events) > 200 then
    raise exception 'pilot_invalid' using errcode = '22023';
  end if;
  select 5000 - count(*) into v_room from nysana_private.pilot_event e
   where e.install_id = p_install and e.at > now() - interval '1 day';
  if v_room <= 0 then
    return 0;
  end if;
  insert into nysana_private.pilot_event (install_id, kind, name, app_version, platform, at)
  select p_install, x ->> 'kind', x ->> 'name', p_version, p_platform,
         least(greatest(coalesce(nysana_private.pilot_time(x ->> 'at'), now()),
                        now() - interval '7 days'), now())
    from jsonb_array_elements(p_events) x
   where jsonb_typeof(x) = 'object'
     and nysana_private.pilot_name_ok(x ->> 'kind', x ->> 'name')
   limit v_room;
  get diagnostics v_n = row_count;
  if random() < 0.01 then
    perform nysana_private.pilot_purge();
  end if;
  return v_n;
end $$;

-- 4. Падения: не больше 20 за вызов и 200 за сутки на установку.
-- Отпечаток (для группировки) — тип и первые строки стека без номеров
-- колонок, чтобы одна ошибка из разных сборок складывалась вместе.
create function public.pilot_crash(
  p_install uuid, p_version text, p_platform text, p_errors jsonb)
returns int language plpgsql security definer set search_path = '' as $$
declare
  v_room int;
  v_n int;
begin
  if p_install is null or not nysana_private.pilot_meta_ok(p_version, p_platform)
     or jsonb_typeof(p_errors) is distinct from 'array'
     or jsonb_array_length(p_errors) > 20 then
    raise exception 'pilot_invalid' using errcode = '22023';
  end if;
  select 200 - count(*) into v_room from nysana_private.pilot_error e
   where e.install_id = p_install and e.at > now() - interval '1 day';
  if v_room <= 0 then
    return 0;
  end if;
  insert into nysana_private.pilot_error
    (install_id, fingerprint, error_type, stack, screen, app_version, platform, at)
  select p_install,
         md5(x ->> 'type' || E'\n' || regexp_replace(
           array_to_string((string_to_array(coalesce(x ->> 'stack', ''), E'\n'))[1:5], E'\n'),
           ':[0-9]+(:[0-9]+)?\)', ')', 'g')),
         x ->> 'type', coalesce(x ->> 'stack', ''),
         case when nysana_private.pilot_name_ok('screen', x ->> 'screen') then x ->> 'screen' end,
         p_version, p_platform,
         least(greatest(coalesce(nysana_private.pilot_time(x ->> 'at'), now()),
                        now() - interval '7 days'), now())
    from jsonb_array_elements(p_errors) x
   where jsonb_typeof(x) = 'object'
     and char_length(coalesce(x ->> 'type', '')) between 1 and 120
     and char_length(coalesce(x ->> 'stack', '')) <= 4000
   limit v_room;
  get diagnostics v_n = row_count;
  perform nysana_private.pilot_purge();
  return v_n;
end $$;

-- 5. Сообщение о проблеме. p_id создаёт телефон: повтор той же отправки
-- (ответ потерялся без сети) ничего не дублирует. Снимок — base64 JPEG или
-- PNG до 512 КБ. Не больше 20 сообщений за сутки с установки.
create function public.pilot_report(
  p_id uuid, p_install uuid, p_text text, p_screen text, p_version text,
  p_platform text, p_device text, p_shot text default null)
returns void language plpgsql security definer set search_path = '' as $$
declare
  v_text text := btrim(coalesce(p_text, ''));
  v_shot bytea;
begin
  if p_id is null or p_install is null
     or not nysana_private.pilot_meta_ok(p_version, p_platform)
     or char_length(v_text) not between 1 and 2000
     or char_length(coalesce(p_device, '')) > 100
     or (p_screen is not null and not nysana_private.pilot_name_ok('screen', p_screen)) then
    raise exception 'pilot_invalid' using errcode = '22023';
  end if;
  if exists (select 1 from nysana_private.pilot_report r where r.id = p_id) then
    return;
  end if;
  if (select count(*) from nysana_private.pilot_report r
       where r.install_id = p_install and r.created_at > now() - interval '1 day') >= 20 then
    raise exception 'pilot_limit' using errcode = 'P0001';
  end if;
  if p_shot is not null then
    begin
      v_shot := decode(p_shot, 'base64');
    exception when others then
      raise exception 'pilot_invalid' using errcode = '22023';
    end;
    if octet_length(v_shot) > 524288
       or not (substring(v_shot from 1 for 3) = '\xffd8ff'::bytea
               or substring(v_shot from 1 for 8) = '\x89504e470d0a1a0a'::bytea) then
      raise exception 'pilot_invalid' using errcode = '22023';
    end if;
  end if;
  insert into nysana_private.pilot_report
    (id, user_id, install_id, text, screen, app_version, platform, device, has_shot)
  values (p_id, auth.uid(), p_install, v_text, p_screen, p_version, p_platform,
          nullif(btrim(coalesce(p_device, '')), ''), v_shot is not null);
  if v_shot is not null then
    insert into nysana_private.pilot_report_shot (report_id, image) values (p_id, v_shot);
  end if;
end $$;

-- Время с телефона: неразборчивое — null (тогда «сейчас»).
create function nysana_private.pilot_time(p text) returns timestamptz
language plpgsql stable set search_path = '' as $$
begin
  return p::timestamptz;
exception when others then
  return null;
end $$;
revoke execute on function nysana_private.pilot_time(text) from public;

revoke execute on function public.pilot_track(uuid, text, text, jsonb) from public;
revoke execute on function public.pilot_crash(uuid, text, text, jsonb) from public;
revoke execute on function public.pilot_report(uuid, uuid, text, text, text, text, text, text) from public;
grant execute on function public.pilot_track(uuid, text, text, jsonb) to anon, authenticated;
grant execute on function public.pilot_crash(uuid, text, text, jsonb) to anon, authenticated;
grant execute on function public.pilot_report(uuid, uuid, text, text, text, text, text, text)
  to anon, authenticated;

-- 6. Админка «Пилот»: только оператор.
-- Сообщения: открытые (новые сверху) или разобранные.
create function public.operator_pilot_reports(p_resolved boolean default false)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  if not nysana_private.is_platform_operator() then
    raise exception 'not_authorized' using errcode = '42501';
  end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', r.id, 'text', r.text, 'screen', r.screen,
      'app_version', r.app_version, 'platform', r.platform, 'device', r.device,
      'has_shot', r.has_shot, 'created_at', r.created_at, 'resolved_at', r.resolved_at,
      'email', au.email,
      'nysana_no', case when p.id is not null then public.nysana_no_text(p.nysana_no) end,
      'person_id', p.id)
      order by r.created_at desc)
    from (select * from nysana_private.pilot_report r
           where (r.resolved_at is not null) = coalesce(p_resolved, false)
           order by r.created_at desc limit 200) r
    left join auth.users au on au.id = r.user_id
    left join public.app_user u on u.id = r.user_id
    left join public.person p on p.id = u.person_id), '[]'::jsonb);
end $$;

-- Снимок одного сообщения (base64) — отдельно, чтобы список был лёгким.
create function public.operator_pilot_report_shot(p_report uuid)
returns text language plpgsql stable security definer set search_path = '' as $$
begin
  if not nysana_private.is_platform_operator() then
    raise exception 'not_authorized' using errcode = '42501';
  end if;
  return (select encode(s.image, 'base64') from nysana_private.pilot_report_shot s
           where s.report_id = p_report);
end $$;

-- Отметка «разобрано» (и снять её).
create function public.operator_pilot_resolve(p_report uuid, p_resolved boolean)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if not nysana_private.is_platform_operator() then
    raise exception 'not_authorized' using errcode = '42501';
  end if;
  update nysana_private.pilot_report r
     set resolved_at = case when p_resolved then coalesce(r.resolved_at, now()) end,
         resolved_by = case when p_resolved then coalesce(r.resolved_by, auth.uid()) end
   where r.id = p_report;
  if not found then
    raise exception 'unknown_report' using errcode = '22023';
  end if;
end $$;

-- Падения за p_days дней, сгруппированные по отпечатку, частые сверху.
create function public.operator_pilot_errors(p_days int default 7)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  v_days int := least(greatest(coalesce(p_days, 7), 1), 90);
begin
  if not nysana_private.is_platform_operator() then
    raise exception 'not_authorized' using errcode = '42501';
  end if;
  return coalesce((
    select jsonb_agg(g order by (g ->> 'count')::int desc, g ->> 'last_at' desc)
    from (
      select jsonb_build_object(
        'fingerprint', e.fingerprint,
        'error_type', (array_agg(e.error_type order by e.at desc))[1],
        'stack', (array_agg(e.stack order by e.at desc))[1],
        'screens', (select coalesce(jsonb_agg(distinct s), '[]'::jsonb)
                    from unnest(array_agg(e.screen)) s where s is not null),
        'versions', (select coalesce(jsonb_agg(distinct v), '[]'::jsonb)
                     from unnest(array_agg(e.app_version)) v),
        'platforms', (select coalesce(jsonb_agg(distinct v), '[]'::jsonb)
                      from unnest(array_agg(e.platform)) v),
        'count', count(*),
        'installs', count(distinct e.install_id),
        'first_at', min(e.at),
        'last_at', max(e.at)) g
      from nysana_private.pilot_error e
      where e.at > now() - make_interval(days => v_days)
      group by e.fingerprint
      limit 200) x), '[]'::jsonb);
end $$;

-- Сводка по неделям (понедельник — воскресенье, время Казахстана):
-- сколько установок открывали приложение, сколько записали тренировку,
-- события и самые частые экраны.
create function public.operator_pilot_weekly(p_weeks int default 8)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  v_weeks int := least(greatest(coalesce(p_weeks, 8), 1), 13);
begin
  if not nysana_private.is_platform_operator() then
    raise exception 'not_authorized' using errcode = '42501';
  end if;
  return coalesce((
    with e as (
      select ev.*, date_trunc('week', ev.at at time zone 'Asia/Almaty')::date as week
        from nysana_private.pilot_event ev
       where ev.at >= (date_trunc('week', now() at time zone 'Asia/Almaty')
                       - make_interval(weeks => v_weeks - 1)) at time zone 'Asia/Almaty'),
    weeks as (select distinct week from e)
    select jsonb_agg(jsonb_build_object(
      'week', w.week,
      'active', (select count(distinct install_id) from e where e.week = w.week),
      'trained', (select count(distinct install_id) from e
                   where e.week = w.week and e.kind = 'event' and e.name = 'training_finished'),
      'events', (select coalesce(jsonb_object_agg(name, n), '{}'::jsonb) from (
                   select e.name, count(*) as n from e
                    where e.week = w.week and e.kind = 'event' group by e.name) x),
      'screens', (select coalesce(jsonb_agg(jsonb_build_object(
                     'name', name, 'views', views, 'installs', installs)
                     order by installs desc, views desc, name), '[]'::jsonb) from (
                   select e.name, count(*) as views, count(distinct install_id) as installs
                     from e where e.week = w.week and e.kind = 'screen'
                    group by e.name order by installs desc, views desc, e.name limit 10) x))
      order by w.week desc)
    from weeks w), '[]'::jsonb);
end $$;

-- Сколько сообщений ждут (значок в меню админки).
create function public.operator_pilot_open_count()
returns int language plpgsql stable security definer set search_path = '' as $$
begin
  if not nysana_private.is_platform_operator() then
    raise exception 'not_authorized' using errcode = '42501';
  end if;
  return (select count(*) from nysana_private.pilot_report r where r.resolved_at is null);
end $$;

revoke execute on function public.operator_pilot_reports(boolean) from public, anon;
revoke execute on function public.operator_pilot_report_shot(uuid) from public, anon;
revoke execute on function public.operator_pilot_resolve(uuid, boolean) from public, anon;
revoke execute on function public.operator_pilot_errors(int) from public, anon;
revoke execute on function public.operator_pilot_weekly(int) from public, anon;
revoke execute on function public.operator_pilot_open_count() from public, anon;
grant execute on function public.operator_pilot_reports(boolean) to authenticated;
grant execute on function public.operator_pilot_report_shot(uuid) to authenticated;
grant execute on function public.operator_pilot_resolve(uuid, boolean) to authenticated;
grant execute on function public.operator_pilot_errors(int) to authenticated;
grant execute on function public.operator_pilot_weekly(int) to authenticated;
grant execute on function public.operator_pilot_open_count() to authenticated;

-- 7. Обезличивание (T18): запись журнала появляется до того, как аккаунты
-- отвяжут от человека, — по ней удаляются сообщения всех его аккаунтов
-- (снимки уходят каскадом).
create function nysana_private.pilot_forget_person() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  delete from nysana_private.pilot_report r
   where r.user_id in (
     select u.id from public.app_user u
       join public.person p on p.id = u.person_id
      where nysana_private.person_root(p.id) = new.person_id);
  return null;
end $$;
revoke execute on function nysana_private.pilot_forget_person() from public;
create trigger anonymization_log_pilot_forget after insert
  on nysana_private.anonymization_log
  for each row execute function nysana_private.pilot_forget_person();

-- 8. Версия схемы: аддитивное изменение.
insert into public.platform_setting (key, value) values ('schema_version', '"4.29"')
  on conflict (key) do update set value = excluded.value;
