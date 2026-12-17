-- nysana:migration expand
-- «Уроки»: видео-уроки на казахском и русском, которые снимает Rakhat
-- (идея 7 документа «Nysana Live: чему учиться у Lancaster»; спецификация
-- docs/superpowers/specs/2026-12-17-lessons-design.md).
--
-- Видео живут на YouTube / Instagram / TikTok, у нас только ссылка и
-- подпись. Читают все (гость тоже), пишет только оператор платформы.
-- Сколько раз урок открывали — анонимный счётчик пилота (событие
-- lesson_open_<id>), без аккаунта.

-- 1. Таблица.
create table nysana_private.lesson (
  id bigint generated always as identity primary key,
  topic text not null check (topic in ('beginner', 'technique', 'gear', 'rules', 'other')),
  position int not null default 0,
  title_kk text check (title_kk is null or char_length(title_kk) between 1 and 120),
  title_ru text check (title_ru is null or char_length(title_ru) between 1 and 120),
  description_kk text check (description_kk is null or char_length(description_kk) between 1 and 600),
  description_ru text check (description_ru is null or char_length(description_ru) between 1 and 600),
  url_kk text,
  url_ru text,
  minutes smallint check (minutes is null or minutes between 1 and 600),
  published boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  updated_by uuid,
  check (title_kk is not null or title_ru is not null),
  check (url_kk is not null or url_ru is not null)
);
create index lesson_order on nysana_private.lesson (topic, position, id);
revoke all on nysana_private.lesson from public, anon, authenticated;

-- 2. Ссылка: только https на YouTube, Instagram или TikTok, без пробелов,
-- обратной косой черты и userinfo (хост сразу после https://).
create function nysana_private.lesson_url_ok(p_url text)
returns boolean language sql immutable set search_path = '' as $$
  select p_url is not null
     and char_length(p_url) <= 500
     and p_url ~ '^https://((www|m|vm|vt)\.)?(youtube\.com|youtu\.be|instagram\.com|tiktok\.com)/[^\s\\]*$'
$$;
revoke execute on function nysana_private.lesson_url_ok(text) from public;

alter table nysana_private.lesson
  add constraint lesson_url_kk_ok check (url_kk is null or nysana_private.lesson_url_ok(url_kk)),
  add constraint lesson_url_ru_ok check (url_ru is null or nysana_private.lesson_url_ok(url_ru));

-- Порядок тем в приложении.
create function nysana_private.lesson_topic_rank(p_topic text)
returns int language sql immutable set search_path = '' as $$
  select array_position(array['beginner', 'technique', 'gear', 'rules', 'other'], p_topic)
$$;
revoke execute on function nysana_private.lesson_topic_rank(text) from public;

create function nysana_private.lesson_json(l nysana_private.lesson)
returns jsonb language sql stable set search_path = '' as $$
  select jsonb_strip_nulls(jsonb_build_object(
    'id', l.id, 'topic', l.topic, 'position', l.position,
    'title_kk', l.title_kk, 'title_ru', l.title_ru,
    'description_kk', l.description_kk, 'description_ru', l.description_ru,
    'url_kk', l.url_kk, 'url_ru', l.url_ru, 'minutes', l.minutes))
$$;
revoke execute on function nysana_private.lesson_json(nysana_private.lesson) from public;

-- 3. Для всех: опубликованные уроки по темам и порядку.
create function public.lessons()
returns jsonb language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(nysana_private.lesson_json(l)
           order by nysana_private.lesson_topic_rank(l.topic), l.position, l.id), '[]'::jsonb)
  from nysana_private.lesson l
  where l.published
$$;
revoke execute on function public.lessons() from public;
grant execute on function public.lessons() to anon, authenticated;

-- 4. Оператор: все уроки (и скрытые) + сколько раз открывали за 30 дней.
create function public.operator_lessons()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  if not nysana_private.is_platform_operator() then
    raise exception 'not_authorized' using errcode = '42501';
  end if;
  return coalesce((
    select jsonb_agg(nysana_private.lesson_json(l) || jsonb_build_object(
             'published', l.published,
             'opens_30d', (select count(*) from nysana_private.pilot_event e
                            where e.kind = 'event' and e.name = 'lesson_open_' || l.id
                              and e.at > now() - interval '30 days'))
             order by nysana_private.lesson_topic_rank(l.topic), l.position, l.id)
    from nysana_private.lesson l), '[]'::jsonb);
end $$;

-- Добавить (p_id null) или поправить урок; возвращает id. Пустые строки —
-- «нет». Новый урок встаёт в конец своей темы; смена темы — тоже в конец.
create function public.operator_lesson_save(
  p_id bigint, p_topic text,
  p_title_kk text, p_title_ru text,
  p_description_kk text, p_description_ru text,
  p_url_kk text, p_url_ru text,
  p_minutes int, p_published boolean)
returns bigint language plpgsql security definer set search_path = '' as $$
declare
  v_title_kk text := nullif(btrim(p_title_kk), '');
  v_title_ru text := nullif(btrim(p_title_ru), '');
  v_desc_kk text := nullif(btrim(p_description_kk), '');
  v_desc_ru text := nullif(btrim(p_description_ru), '');
  v_url_kk text := nullif(btrim(p_url_kk), '');
  v_url_ru text := nullif(btrim(p_url_ru), '');
  v_old nysana_private.lesson;
  v_pos int;
  v_id bigint;
begin
  if not nysana_private.is_platform_operator() then
    raise exception 'not_authorized' using errcode = '42501';
  end if;
  if p_topic is null or nysana_private.lesson_topic_rank(p_topic) is null
     or (v_title_kk is null and v_title_ru is null)
     or char_length(coalesce(v_title_kk, '')) > 120 or char_length(coalesce(v_title_ru, '')) > 120
     or char_length(coalesce(v_desc_kk, '')) > 600 or char_length(coalesce(v_desc_ru, '')) > 600
     or (p_minutes is not null and (p_minutes < 1 or p_minutes > 600)) then
    raise exception 'lesson_invalid' using errcode = '22023';
  end if;
  if (v_url_kk is null and v_url_ru is null)
     or (v_url_kk is not null and not nysana_private.lesson_url_ok(v_url_kk))
     or (v_url_ru is not null and not nysana_private.lesson_url_ok(v_url_ru)) then
    raise exception 'lesson_url' using errcode = '22023';
  end if;

  if p_id is not null then
    select * into v_old from nysana_private.lesson l where l.id = p_id for update;
    if v_old.id is null then
      raise exception 'unknown_lesson' using errcode = '22023';
    end if;
  end if;
  if v_old.id is null or v_old.topic <> p_topic then
    select coalesce(max(l.position), 0) + 1 into v_pos
      from nysana_private.lesson l where l.topic = p_topic;
  else
    v_pos := v_old.position;
  end if;

  if v_old.id is null then
    insert into nysana_private.lesson (topic, position, title_kk, title_ru,
      description_kk, description_ru, url_kk, url_ru, minutes, published, updated_by)
    values (p_topic, v_pos, v_title_kk, v_title_ru, v_desc_kk, v_desc_ru,
      v_url_kk, v_url_ru, p_minutes, coalesce(p_published, false), auth.uid())
    returning id into v_id;
  else
    update nysana_private.lesson l
       set topic = p_topic, position = v_pos,
           title_kk = v_title_kk, title_ru = v_title_ru,
           description_kk = v_desc_kk, description_ru = v_desc_ru,
           url_kk = v_url_kk, url_ru = v_url_ru, minutes = p_minutes,
           published = coalesce(p_published, l.published),
           updated_at = now(), updated_by = auth.uid()
     where l.id = p_id
    returning l.id into v_id;
  end if;
  return v_id;
end $$;

-- Поднять (p_up) или опустить урок внутри темы: меняется местами с соседом.
create function public.operator_lesson_move(p_id bigint, p_up boolean)
returns void language plpgsql security definer set search_path = '' as $$
declare
  v_me nysana_private.lesson;
  v_other nysana_private.lesson;
begin
  if not nysana_private.is_platform_operator() then
    raise exception 'not_authorized' using errcode = '42501';
  end if;
  select * into v_me from nysana_private.lesson l where l.id = p_id for update;
  if v_me.id is null then
    raise exception 'unknown_lesson' using errcode = '22023';
  end if;
  -- Сначала позиции темы подряд 1..N (после удалений бывают дыры).
  update nysana_private.lesson l set position = r.n
    from (select x.id, row_number() over (order by x.position, x.id)::int as n
            from nysana_private.lesson x where x.topic = v_me.topic) r
   where l.id = r.id;
  select * into v_me from nysana_private.lesson l where l.id = p_id;
  select * into v_other from nysana_private.lesson l
   where l.topic = v_me.topic
     and l.position = v_me.position + case when coalesce(p_up, true) then -1 else 1 end;
  if v_other.id is null then
    return;
  end if;
  update nysana_private.lesson l set position = v_other.position where l.id = v_me.id;
  update nysana_private.lesson l set position = v_me.position where l.id = v_other.id;
end $$;

create function public.operator_lesson_delete(p_id bigint)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if not nysana_private.is_platform_operator() then
    raise exception 'not_authorized' using errcode = '42501';
  end if;
  delete from nysana_private.lesson l where l.id = p_id;
  if not found then
    raise exception 'unknown_lesson' using errcode = '22023';
  end if;
end $$;

revoke execute on function public.operator_lessons() from public, anon;
revoke execute on function public.operator_lesson_save(bigint, text, text, text, text, text,
  text, text, int, boolean) from public, anon;
revoke execute on function public.operator_lesson_move(bigint, boolean) from public, anon;
revoke execute on function public.operator_lesson_delete(bigint) from public, anon;
grant execute on function public.operator_lessons() to authenticated;
grant execute on function public.operator_lesson_save(bigint, text, text, text, text, text,
  text, text, int, boolean) to authenticated;
grant execute on function public.operator_lesson_move(bigint, boolean) to authenticated;
grant execute on function public.operator_lesson_delete(bigint) to authenticated;

-- 5. Версия схемы: аддитивное изменение.
insert into public.platform_setting (key, value) values ('schema_version', '"4.41"')
  on conflict (key) do update set value = excluded.value;
