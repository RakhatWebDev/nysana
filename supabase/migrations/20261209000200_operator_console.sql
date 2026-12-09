-- nysana:migration expand
-- Админка оператора платформы (план этапа 1, задача 8): очередь заявок на
-- профиль, поиск людей, карточка человека, проверки слияния. Все функции —
-- только оператору (nysana_private.is_platform_operator), чтение под
-- security definer: оператору нужна почта заявителя и управляющих из
-- auth.users, которой у клиента нет. Таблицы и их RLS не меняются.

-- 1. Отображаемое имя на языке оператора. Язык — kk | ru | en, иначе ru.
create function nysana_private.operator_locale(p_locale text) returns text
language sql immutable set search_path = '' as $$
  select case when p_locale in ('kk', 'ru', 'en') then p_locale else 'ru' end
$$;
revoke execute on function nysana_private.operator_locale(text) from public;

-- Краткая карточка человека: номер, имя, год рождения, слит ли, занят ли.
create function nysana_private.operator_person_brief(p_person uuid, p_locale text)
returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'id', p.id,
    'nysana_no', public.nysana_no_text(p.nysana_no),
    'display_name', public.person_display_name(p.id, p_locale),
    'latin_name', p.latin_name,
    'birth_year', extract(year from p.birth_date)::int,
    'country', p.country,
    'is_minor', nysana_private.is_minor(p.is_minor_profile, p.birth_date),
    'merged_into', p.merged_into,
    'anonymized', p.anonymized_at is not null,
    'owned', nysana_private.person_owned(p.id))
  from public.person p
  where p.id = p_person
$$;
revoke execute on function nysana_private.operator_person_brief(uuid, text) from public;

-- Управляющие человека (активные и бывшие): почта, отношение, даты.
create function nysana_private.operator_managers(p_person uuid) returns jsonb
language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object(
           'user_id', m.user_id,
           'email', au.email,
           'relation', m.relation,
           'created_at', m.created_at,
           'ended_at', m.ended_at)
         order by m.created_at, m.user_id), '[]'::jsonb)
  from public.person_manager m
  left join auth.users au on au.id = m.user_id
  where m.person_id = p_person
$$;
revoke execute on function nysana_private.operator_managers(uuid) from public;

create function nysana_private.operator_request_json(r public.profile_request, p_locale text)
returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'id', r.id,
    'kind', r.kind,
    'status', r.status,
    'note', r.note,
    'created_at', r.created_at,
    'resolved_at', r.resolved_at,
    'resolution_note', r.resolution_note,
    'requested_by', jsonb_build_object(
      'user_id', r.requested_by,
      'email', (select au.email from auth.users au where au.id = r.requested_by),
      'has_profile', exists (select 1 from public.app_user u
                             where u.id = r.requested_by and u.person_id is not null)),
    'resolved_by_email', (select au.email from auth.users au where au.id = r.resolved_by),
    'person', nysana_private.operator_person_brief(r.person_id, p_locale),
    'other_person', case when r.other_person_id is not null
      then nysana_private.operator_person_brief(r.other_person_id, p_locale) end,
    'managers', nysana_private.operator_managers(r.person_id))
$$;
revoke execute on function nysana_private.operator_request_json(public.profile_request, text)
  from public;

-- 2. Очередь заявок. pending — старые первыми (кто дольше ждёт), разобранные
-- (approved | rejected) — свежие первыми.
create function public.operator_profile_requests(
  p_status text default 'pending', p_locale text default 'ru', p_limit int default 100)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  v_locale text := nysana_private.operator_locale(p_locale);
  v_limit int := least(greatest(coalesce(p_limit, 100), 1), 500);
begin
  if not nysana_private.is_platform_operator() then
    raise exception 'not_authorized' using errcode = '42501';
  end if;
  if p_status is null or p_status not in ('pending', 'approved', 'rejected') then
    raise exception 'status_invalid' using errcode = '22023';
  end if;
  return (
    select coalesce(jsonb_agg(nysana_private.operator_request_json(q.req, v_locale)
                              order by q.ord), '[]'::jsonb)
    from (select r as req, row_number() over (
                   order by case when p_status = 'pending' then r.created_at end asc,
                            r.created_at desc, r.id) as ord
          from public.profile_request r
          where r.status = p_status
          order by case when p_status = 'pending' then r.created_at end asc,
                   r.created_at desc, r.id
          limit v_limit) q);
end $$;

-- Число заявок в ожидании (значок раздела «Заявки»).
create function public.operator_pending_count() returns int
language plpgsql stable security definer set search_path = '' as $$
begin
  if not nysana_private.is_platform_operator() then
    raise exception 'not_authorized' using errcode = '42501';
  end if;
  return (select count(*)::int from public.profile_request where status = 'pending');
end $$;

-- 3. Поиск людей. Номер (KZ-10001, 10001) — точное совпадение; иначе каждое
-- слово запроса должно встретиться (без учёта регистра) в одной из форм имени:
-- базовой, kk, ru, латинице. Слитые и обезличенные тоже находятся — оператор
-- видит пометку. До 50 записей, по номеру.
create function public.operator_find_people(
  p_query text, p_locale text default 'ru', p_limit int default 30)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  v_locale text := nysana_private.operator_locale(p_locale);
  v_limit int := least(greatest(coalesce(p_limit, 30), 1), 50);
  v_query text := lower(btrim(coalesce(p_query, '')));
  v_words text[];
  v_no bigint;
begin
  if not nysana_private.is_platform_operator() then
    raise exception 'not_authorized' using errcode = '42501';
  end if;
  if char_length(v_query) < 2 then
    return '[]'::jsonb;
  end if;
  if v_query ~ '^(kz-?)?[0-9]{1,12}$' then
    v_no := regexp_replace(v_query, '[^0-9]', '', 'g')::bigint;
    return (select coalesce(jsonb_agg(
                    nysana_private.operator_person_brief(p.id, v_locale)), '[]'::jsonb)
            from public.person p where p.nysana_no = v_no);
  end if;
  -- like-шаблоны: экранируем \ % _ в словах запроса
  select array_agg('%' || replace(replace(replace(w, '\', '\\'), '%', '\%'), '_', '\_') || '%')
  into v_words
  from unnest(regexp_split_to_array(v_query, '\s+')) w
  where w <> '';
  return (
    select coalesce(jsonb_agg(nysana_private.operator_person_brief(f.id, v_locale)
                              order by f.nysana_no), '[]'::jsonb)
    from (select p.id, p.nysana_no
          from public.person p
          cross join lateral (
            select lower(concat_ws(' ', p.family_name, p.given_name, p.patronymic,
                                   p.latin_name,
                                   (select string_agg(concat_ws(' ', n.family_name,
                                                                n.given_name, n.patronymic), ' ')
                                    from public.person_name n where n.person_id = p.id)))
                   as hay) h
          where h.hay like all (v_words)
          order by p.nysana_no
          limit v_limit) f);
end $$;

-- 4. Карточка человека для оператора: все поля, формы имени, владелец,
-- управляющие, слияния в обе стороны, заявки по человеку.
create function public.operator_person(p_person uuid, p_locale text default 'ru')
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  v_locale text := nysana_private.operator_locale(p_locale);
  p public.person;
begin
  if not nysana_private.is_platform_operator() then
    raise exception 'not_authorized' using errcode = '42501';
  end if;
  select * into p from public.person where id = p_person;
  if p.id is null then
    raise exception 'unknown_person' using errcode = '22023';
  end if;
  return nysana_private.operator_person_brief(p.id, v_locale) || jsonb_build_object(
    'family_name', p.family_name,
    'given_name', p.given_name,
    'patronymic', p.patronymic,
    'birth_date', p.birth_date,
    'sex', p.sex,
    'consent_status', p.consent_status,
    'created_at', p.created_at,
    'names', (select coalesce(jsonb_object_agg(n.locale, jsonb_build_object(
                'family_name', n.family_name, 'given_name', n.given_name,
                'patronymic', n.patronymic)), '{}'::jsonb)
              from public.person_name n where n.person_id = p.id),
    'owner', (select jsonb_build_object('user_id', u.id, 'email', au.email)
              from public.app_user u left join auth.users au on au.id = u.id
              where u.person_id = p.id),
    'managers', nysana_private.operator_managers(p.id),
    'merged_into_person', case when p.merged_into is not null
      then nysana_private.operator_person_brief(p.merged_into, v_locale) end,
    'merged_from', (select coalesce(jsonb_agg(
                      nysana_private.operator_person_brief(c.id, v_locale)
                      order by c.nysana_no), '[]'::jsonb)
                    from public.person c where c.merged_into = p.id),
    'requests', (select coalesce(jsonb_agg(
                   nysana_private.operator_request_json(r, v_locale)
                   order by r.created_at desc, r.id), '[]'::jsonb)
                 from public.profile_request r
                 where r.person_id = p.id or r.other_person_id = p.id));
end $$;

-- 5. Слияние с проверками. Раньше merge_person ставил merged_into без
-- проверок: себя в себя отсекал только check, слияние в уже слитую запись
-- строило цепочку, а повторное — молча переписывало цель. Теперь: обе записи
-- есть и не обезличены, источник ещё не слит, цель не слита (иначе
-- цепочка), источник ≠ цель. Цикл невозможен: цель — корень. Номер цели
-- сохраняется (её строка не меняется).
create or replace function public.merge_person(p_from uuid, p_into uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_from public.person;
  v_into public.person;
begin
  if not nysana_private.is_platform_operator() then
    raise exception 'not_authorized' using errcode = '42501';
  end if;
  if p_from is null or p_into is null or p_from = p_into then
    raise exception 'merge_invalid' using errcode = '22023';
  end if;
  -- одна очередь блокировок для обеих записей: по id
  perform 1 from public.person where id in (p_from, p_into) order by id for update;
  select * into v_from from public.person where id = p_from;
  select * into v_into from public.person where id = p_into;
  if v_from.id is null or v_into.id is null then
    raise exception 'unknown_person' using errcode = '22023';
  end if;
  if v_from.merged_into is not null then
    raise exception 'merge_source_merged' using errcode = 'P0001';
  end if;
  if v_into.merged_into is not null then
    raise exception 'merge_target_merged' using errcode = 'P0001';
  end if;
  if v_from.anonymized_at is not null or v_into.anonymized_at is not null then
    raise exception 'merge_anonymized' using errcode = 'P0001';
  end if;
  update public.person set merged_into = p_into where id = p_from;
end $$;

create or replace function public.unmerge_person(p_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if not nysana_private.is_platform_operator() then
    raise exception 'not_authorized' using errcode = '42501';
  end if;
  update public.person set merged_into = null
  where id = p_id and merged_into is not null;
  if not found then
    raise exception 'not_merged' using errcode = 'P0001';
  end if;
end $$;

revoke execute on function public.operator_profile_requests(text, text, int) from public, anon;
revoke execute on function public.operator_pending_count() from public, anon;
revoke execute on function public.operator_find_people(text, text, int) from public, anon;
revoke execute on function public.operator_person(uuid, text) from public, anon;
grant execute on function public.operator_profile_requests(text, text, int) to authenticated;
grant execute on function public.operator_pending_count() to authenticated;
grant execute on function public.operator_find_people(text, text, int) to authenticated;
grant execute on function public.operator_person(uuid, text) to authenticated;

-- 6. Версия схемы.
insert into public.platform_setting (key, value) values ('schema_version', '"4.3"')
  on conflict (key) do update set value = excluded.value;
