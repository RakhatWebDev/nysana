-- nysana:migration expand
-- Nysana ID (спецификация платформы 2026-11-17, §3): номер реестра выдаёт
-- только сервер, формы имени kk/ru, управляемые профили с согласием
-- представителя для детей, заявки на профиль, которые разбирает оператор
-- платформы, публичное представление человека. Журнал событий, триггер
-- приёма и проекции не затрагиваются.

-- 1. Номер (§3.3, решение владельца A). Лиге остаются номера до KZ-9999 —
-- они резервируются под будущий перенос её истории; новый реестр начинает с
-- 10001. Последовательность — в закрытой схеме: по умолчанию Supabase даёт
-- anon/authenticated nextval на последовательности public, а сжигать номера
-- клиенту незачем.
create sequence nysana_private.nysana_no_seq start with 10001;
revoke all on sequence nysana_private.nysana_no_seq from public;

alter table public.person add column nysana_no bigint;
do $$
declare r record;
begin
  for r in select p.id from public.person p order by p.created_at, p.id loop
    update public.person set nysana_no = nextval('nysana_private.nysana_no_seq') where id = r.id;
  end loop;
end $$;
alter table public.person alter column nysana_no set not null;
alter table public.person add constraint person_nysana_no_key unique (nysana_no);

-- Номер ставит сервер при любой вставке (в том числе от nysana_import),
-- переданное значение игнорируется; изменить номер нельзя никому.
create function nysana_private.person_nysana_no() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if tg_op = 'INSERT' then
    new.nysana_no := nextval('nysana_private.nysana_no_seq');
  elsif new.nysana_no is distinct from old.nysana_no then
    raise exception 'nysana_no_immutable' using errcode = 'P0001';
  end if;
  return new;
end $$;
revoke execute on function nysana_private.person_nysana_no() from public;
create trigger person_nysana_no before insert or update on public.person
  for each row execute function nysana_private.person_nysana_no();

-- Текст номера: KZ- и не меньше четырёх цифр (как KZ-ID лиги). lpad(..., 4)
-- обрезал бы 10001 до 1000, поэтому ширина — max(4, длина числа).
--
-- Чистые построчные помощники этой миграции (nysana_no_text, is_minor_age,
-- is_minor, name_published, join_name, display_name) намеренно без
-- set search_path и без strict: SQL-функцию с SET-клаузой (и strict-функцию
-- с нестрогим телом) планировщик не встраивает, и каждая строка person_read
-- и person_public платила бы за вызов с сохранением GUC (~50x на скане).
-- Это не security definer — правило «definer → set search_path = ''» к ним не
-- относится. Но без SET тело разбирается с search_path вызывающего, и
-- «pg_catalog просматривается первым» не защищает всё: для типа проекта
-- (public.consent_status) в pg_catalog есть лишь полиморфный
-- anyenum = anyenum, и точное совпадение «=» из любой схемы пути его
-- обойдёт; явный путь вида «evil, pg_catalog» обходит и встроенные
-- операторы. Поэтому сравнения, от которых зависят видимость и
-- публикация (согласие в name_published, возраст в is_minor_age), записаны
-- через operator(pg_catalog.…) и от пути не зависят. Помощники отображения
-- (nysana_no_text, join_name, display_name) только собирают текст из уже
-- отобранных строк на встроенных текстовых функциях; фильтры от них не
-- зависят. Тест nysana_id.test.sql закрепляет встраиваемость: volatility,
-- proconfig is null, не definer, не strict. null на входе — null.
create function public.nysana_no_text(p_no bigint) returns text
language sql immutable as $$
  select 'KZ-' || lpad(p_no::text, greatest(4, length(p_no::text)), '0')
$$;
revoke execute on function public.nysana_no_text(bigint) from public;
grant execute on function public.nysana_no_text(bigint) to anon, authenticated;

-- 2. Дети и согласие представителя (§3.2).
alter table public.person
  add column is_minor_profile boolean not null default false,
  add column guardian_consent_at timestamptz,
  add column guardian_consent_by uuid references public.app_user (id),
  add constraint person_minor_consent
    check (not is_minor_profile or guardian_consent_at is not null);

-- Младше 18 лет на сегодня; дата не задана — не по возрасту. Без
-- set search_path — встраивается (см. nysana_no_text).
create function nysana_private.is_minor_age(p_birth_date date) returns boolean
language sql stable as $$
  select coalesce(p_birth_date operator(pg_catalog.>)
                    (current_date operator(pg_catalog.-) interval '18 years'), false)
$$;
revoke execute on function nysana_private.is_minor_age(date) from public;

-- Фактически детский профиль: известная дата рождения решает (младше 18 лет
-- на сегодня — ребёнок, и отмеченный ребёнок в 18 становится взрослым сам);
-- отметка is_minor_profile решает, только если дата неизвестна.
-- Единственное правило всех проверок видимости (person_read, person_public,
-- find_person_candidates): ребёнок защищён, каким бы путём ни появилась
-- запись (импорт, заявка, правка даты). Обе функции чистые, встраиваются и
-- вызываются в политике и в представлении с правами читающего — поэтому
-- открыты anon и authenticated.
create function nysana_private.is_minor(p_is_minor_profile boolean, p_birth_date date)
returns boolean language sql stable as $$
  select case when p_birth_date is not null then nysana_private.is_minor_age(p_birth_date)
              else coalesce(p_is_minor_profile, false) end
$$;
revoke execute on function nysana_private.is_minor(boolean, date) from public;
grant execute on function nysana_private.is_minor_age(date) to anon, authenticated;
grant execute on function nysana_private.is_minor(boolean, date) to anon, authenticated;

-- Номер и признак детского профиля публичны (см. person_public) — колонки
-- открываем тем же, кто читает строку; дата рождения по-прежнему закрыта.
grant select (nysana_no, is_minor_profile) on public.person to authenticated;

-- 3. Вход по телефону — позже (§3.1); колонка есть с первого дня. Клиент её
-- не пишет: гранты insert/update на app_user по колонкам (20260924002000_rls.sql).
alter table public.app_user add column phone text unique;

-- 4. Формы имени kk/ru (§3.4); латиница остаётся в person.latin_name.
create table public.person_name (
  person_id uuid not null references public.person (id),
  locale text not null check (locale in ('kk', 'ru')),
  family_name text not null,
  given_name text not null,
  patronymic text,
  primary key (person_id, locale)
);

-- 5. Кто управляет чужим профилем (§3.2).
create table public.person_manager (
  id uuid primary key default nysana_private.uuid_v7(),
  person_id uuid not null references public.person (id),
  user_id uuid not null references public.app_user (id),
  relation text not null check (relation in ('creator', 'parent', 'coach', 'organizer')),
  created_at timestamptz not null default now(),
  ended_at timestamptz
);
create unique index person_manager_active_key on public.person_manager (person_id, user_id)
  where ended_at is null;
create index person_manager_user_idx on public.person_manager (user_id) where ended_at is null;

-- 6. Очередь заявок оператора (§3.2): передача профиля, слияние, спорный номер.
create table public.profile_request (
  id uuid primary key default nysana_private.uuid_v7(),
  kind text not null check (kind in ('claim_profile', 'merge', 'number_dispute')),
  person_id uuid not null references public.person (id),
  other_person_id uuid references public.person (id),
  requested_by uuid not null references public.app_user (id),
  note text,
  status text not null default 'pending' check (status in ('pending', 'approved', 'rejected')),
  created_at timestamptz not null default now(),
  resolved_by uuid references public.app_user (id),
  resolved_at timestamptz,
  resolution_note text,
  check ((status = 'pending') = (resolved_at is null))
);
create unique index profile_request_pending_claim_key on public.profile_request (person_id, requested_by)
  where status = 'pending' and kind = 'claim_profile';

-- Видимость детского профиля для персонала турнира идёт через entry_member
-- по person_id — индекса по этой колонке не было.
create index entry_member_person_idx on public.entry_member (person_id);

-- Пишут только функции ниже (security definer): у клиентов — лишь select.
alter table public.person_name enable row level security;
alter table public.person_manager enable row level security;
alter table public.profile_request enable row level security;
revoke all on public.person_name, public.person_manager, public.profile_request
  from anon, authenticated;
grant select on public.person_name, public.person_manager, public.profile_request to authenticated;
-- Воркер читает все таблицы public (20260924002200_roles_worker.sql).
grant select on public.person_name, public.person_manager, public.profile_request to nysana_worker;
create policy worker_read on public.person_name for select to nysana_worker using (true);
create policy worker_read on public.person_manager for select to nysana_worker using (true);
create policy worker_read on public.profile_request for select to nysana_worker using (true);

create trigger audit after insert or update or delete on public.person_name
  for each row execute function nysana_private.audit('columns');
create trigger audit after insert or update or delete on public.person_manager
  for each row execute function nysana_private.audit('values');
create trigger audit after insert or update or delete on public.profile_request
  for each row execute function nysana_private.audit('columns');

-- 7. Права на профиль: свой, подопечный (активный управляющий), оператор.
create function nysana_private.can_manage_person(p_person uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select auth.uid() is not null and (
    exists (select 1 from public.app_user u
            where u.id = auth.uid() and u.person_id = p_person)
    or exists (select 1 from public.person_manager m
               where m.person_id = p_person and m.user_id = auth.uid() and m.ended_at is null)
    or nysana_private.is_platform_operator())
$$;
revoke execute on function nysana_private.can_manage_person(uuid) from public;
grant execute on function nysana_private.can_manage_person(uuid) to authenticated;

-- Человек заявлен в турнире, который вызывающий вправе читать
-- (nysana_private.can_read: персонал турнира с назначением, администратор
-- организации турнира, оператор платформы).
create function nysana_private.sees_entered_person(p_person uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.entry_member m
                 where m.person_id = p_person and nysana_private.can_read(m.tournament_id))
$$;
revoke execute on function nysana_private.sees_entered_person(uuid) from public;
grant execute on function nysana_private.sees_entered_person(uuid) to authenticated;

-- Взрослые профили читаются как раньше (судейские и заявочные экраны на
-- этом стоят); детский (nysana_private.is_minor) — только свой, подопечный,
-- оператору и персоналу турнира, где ребёнок заявлен. Остальным —
-- public.person_public.
drop policy person_read on public.person;
create policy person_read on public.person for select to authenticated using (
  not nysana_private.is_minor(is_minor_profile, birth_date)
  or nysana_private.can_manage_person(id)
  or nysana_private.sees_entered_person(id));

create policy person_name_read on public.person_name for select to authenticated
  using (exists (select 1 from public.person p where p.id = person_name.person_id));
create policy person_manager_read on public.person_manager for select to authenticated
  using (user_id = auth.uid()
         or person_id = (select u.person_id from public.app_user u where u.id = auth.uid())
         or nysana_private.is_platform_operator());
create policy profile_request_read on public.profile_request for select to authenticated
  using (requested_by = auth.uid() or nysana_private.is_platform_operator());

-- Публикация имени (основная спецификация §3.9, решение владельца 5b в
-- docs/superpowers/specs/2026-09-29-nysana-import-design.md): имя на
-- публичных страницах — только при согласии granted с results_publication.
-- Одно правило для nysana_private.entry_display и person_public. Чистая
-- функция; в представлении вызывается с правами читающего — открыта anon.
create function nysana_private.name_published(
  p_status public.consent_status, p_scope text[]) returns boolean
language sql immutable as $$
  select p_status operator(pg_catalog.=) 'granted'
     and 'results_publication' operator(pg_catalog.=) any (p_scope)
$$;
revoke execute on function nysana_private.name_published(public.consent_status, text[]) from public;
grant execute on function nysana_private.name_published(public.consent_status, text[])
  to anon, authenticated;

-- Как в 20260924002100_public_realtime.sql, только условие согласия — через
-- общее name_published (поведение то же).
create or replace function nysana_private.entry_display(p_entry uuid) returns jsonb
language sql stable security definer set search_path = '' as $$
  select case
    when e.kind = 'team' then e.name
    when nysana_private.name_published(p.consent_status, p.consent_scope)
      then jsonb_build_object('family_name', p.family_name, 'given_name', p.given_name,
                              'latin_name', p.latin_name)
    else jsonb_build_object('placeholder', true, 'bib', e.bib)
  end
  from public.entry e
  left join lateral (
    select m.person_id from public.entry_member m
    where m.entry_id = e.id and e.kind = 'individual' and m.role = 'athlete'
    order by m.seq limit 1
  ) am on true
  left join public.person p on p.id = am.person_id
  where e.id = p_entry
$$;

-- Профиль занят, если с ним или с любой слитой в него записью (по цепочкам
-- merged_into) связана учётка: слияние не переносит app_user.person_id, и
-- без этого выживший дубль занятого профиля выглядел бы свободным. Одно
-- правило для request_profile, resolve_profile_request и
-- find_person_candidates.has_owner.
create index person_merged_into_idx on public.person (merged_into) where merged_into is not null;
create function nysana_private.person_owned(p_person uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  with recursive merged (id) as (
    select p_person
    union
    select p.id from public.person p join merged m on p.merged_into = m.id)
  select exists (select 1 from public.app_user u join merged m on m.id = u.person_id)
$$;
revoke execute on function nysana_private.person_owned(uuid) from public;

-- 8. Имена. Вход всех функций — p_names jsonb:
--   {"kk": {"family_name", "given_name", "patronymic"?},
--    "ru": {...то же...}, "latin": {"family_name", "given_name"}}.
-- names_norm проверяет форму и обрезает пробелы; форма из одних пустых
-- значений и JSON null — «формы нет» (в update_person — «удалить»).
-- Заполненная наполовину форма (нет фамилии или имени) — names_required.
create function nysana_private.names_norm(p_names jsonb) returns jsonb
language plpgsql immutable set search_path = '' as $$
declare
  v_out jsonb := '{}';
  v_key text;
  v_form jsonb;
  v_field text;
  v_value jsonb;
  v_clean jsonb;
begin
  if p_names is null or jsonb_typeof(p_names) <> 'object' then
    raise exception 'names_invalid' using errcode = '22023';
  end if;
  for v_key, v_form in select e.key, e.value from jsonb_each(p_names) e loop
    if v_key not in ('kk', 'ru', 'latin') then
      raise exception 'names_invalid' using errcode = '22023';
    end if;
    v_clean := null;
    if jsonb_typeof(v_form) = 'object' then
      v_clean := '{}';
      for v_field, v_value in select f.key, f.value from jsonb_each(v_form) f loop
        if v_field not in ('family_name', 'given_name', 'patronymic')
           or (v_key = 'latin' and v_field = 'patronymic')
           or jsonb_typeof(v_value) not in ('string', 'null') then
          raise exception 'names_invalid' using errcode = '22023';
        end if;
        if nullif(btrim(v_value #>> '{}'), '') is not null then
          v_clean := v_clean || jsonb_build_object(v_field, btrim(v_value #>> '{}'));
        end if;
      end loop;
      if v_clean = '{}'::jsonb then
        v_clean := null;
      elsif not (v_clean ? 'family_name' and v_clean ? 'given_name') then
        raise exception 'names_required' using errcode = 'P0001';
      end if;
    elsif jsonb_typeof(v_form) <> 'null' then
      raise exception 'names_invalid' using errcode = '22023';
    end if;
    v_out := v_out || jsonb_build_object(v_key, v_clean);
  end loop;
  return v_out;
end $$;
revoke execute on function nysana_private.names_norm(jsonb) from public;

-- Заполненные формы входа; хотя бы одна обязательна.
create function nysana_private.names_forms(p_names jsonb) returns jsonb
language plpgsql immutable set search_path = '' as $$
declare v jsonb := jsonb_strip_nulls(nysana_private.names_norm(p_names));
begin
  if v = '{}'::jsonb then
    raise exception 'names_required' using errcode = 'P0001';
  end if;
  return v;
end $$;
revoke execute on function nysana_private.names_forms(jsonb) from public;

-- Части имени через одиночные пробелы, пустые пропускаются; given_family
-- ставит имя первым. stable, а не immutable: concat_ws — stable, а
-- immutable-функцию с не-immutable телом планировщик не встраивает
-- (то же для display_name).
create function nysana_private.join_name(
  p_order text, p_family text, p_given text, p_patronymic text) returns text
language sql stable as $$
  select nullif(case when p_order = 'given_family'
    then concat_ws(' ', nullif(btrim(p_given), ''), nullif(btrim(p_patronymic), ''),
                   nullif(btrim(p_family), ''))
    else concat_ws(' ', nullif(btrim(p_family), ''), nullif(btrim(p_given), ''),
                   nullif(btrim(p_patronymic), '')) end, '')
$$;
revoke execute on function nysana_private.join_name(text, text, text, text) from public;

-- Выбор отображаемого имени из уже прочитанных значений (данных не
-- читает): kk/ru — своя форма, en — латиница; иначе базовые поля, иначе
-- латиница. Общая логика public.person_display_name и person_public_source.
-- Функции в представлении выполняются с правами читающего (даже в
-- представлении с правами владельца), поэтому обе чистые функции открыты
-- anon: они ничего не раскрывают сами по себе.
create function nysana_private.display_name(
  p_locale text, p_order text,
  p_form_family text, p_form_given text, p_form_patronymic text,
  p_family text, p_given text, p_patronymic text, p_latin text) returns text
language sql stable as $$
  select coalesce(
    nysana_private.join_name(p_order, p_form_family, p_form_given, p_form_patronymic),
    case when p_locale = 'en' then nullif(btrim(p_latin), '') end,
    nysana_private.join_name(p_order, p_family, p_given, p_patronymic),
    nullif(btrim(p_latin), ''))
$$;
revoke execute on function
  nysana_private.display_name(text, text, text, text, text, text, text, text, text) from public;
grant execute on function nysana_private.join_name(text, text, text, text) to anon, authenticated;
grant execute on function
  nysana_private.display_name(text, text, text, text, text, text, text, text, text)
  to anon, authenticated;

-- Применяет формы к существующему человеку: присутствующий ключ заменяет
-- только свою форму, JSON null её удаляет. Должна остаться хотя бы одна
-- полная форма. Базовые поля:
--   * после правки есть форма kk/ru — ru, иначе kk (R1.3);
--   * эта правка убрала последнюю форму kk/ru — латиница: из входа, если
--     она там есть, иначе разбиением latin_name по первому пробелу
--     (latin_name = фамилия || ' ' || имя, многословная фамилия теряется);
--   * kk/ru нет ни до, ни после правки, и правка несёт форму latin: если
--     базовые поля выведены из латиницы (отчества нет и фамилия || ' ' ||
--     имя = прежний latin_name — так их пишет create_person), они следуют
--     новой латинице;
--   * в остальных случаях (запись импорта или заявки со своими базовыми
--     именами, в том числе латиницей с отчеством; правка без формы latin)
--     базовые поля не трогаются, меняется только latin_name.
create function nysana_private.apply_names(p_person uuid, p_patch jsonb) returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_forms jsonb;
  v_had_local boolean;
  v_latin_base boolean;
  v_latin text;
  v_base jsonb;
begin
  select coalesce(jsonb_object_agg(n.locale, jsonb_strip_nulls(jsonb_build_object(
           'family_name', n.family_name, 'given_name', n.given_name,
           'patronymic', n.patronymic))), '{}')
  into v_forms from public.person_name n where n.person_id = p_person;
  v_had_local := v_forms ? 'kk' or v_forms ? 'ru';
  select btrim(p.latin_name),
         not v_had_local
           and coalesce(jsonb_typeof(p_patch -> 'latin') = 'object', false)
           and p.patronymic is null
           and coalesce(p.family_name || ' ' || p.given_name = p.latin_name, false)
  into v_latin, v_latin_base
  from public.person p where p.id = p_person;
  if strpos(v_latin, ' ') > 0 then
    v_forms := v_forms || jsonb_build_object('latin', jsonb_build_object(
      'family_name', split_part(v_latin, ' ', 1),
      'given_name', btrim(substr(v_latin, strpos(v_latin, ' ') + 1))));
  end if;
  v_forms := jsonb_strip_nulls(v_forms || p_patch);
  if not (v_forms ? 'kk' or v_forms ? 'ru' or v_forms ? 'latin') then
    raise exception 'names_required' using errcode = 'P0001';
  end if;

  delete from public.person_name n
  where n.person_id = p_person
    and n.locale in (select e.key from jsonb_each(p_patch) e
                     where e.key in ('kk', 'ru') and jsonb_typeof(e.value) = 'null');
  insert into public.person_name (person_id, locale, family_name, given_name, patronymic)
  select p_person, e.key, e.value ->> 'family_name', e.value ->> 'given_name',
         e.value ->> 'patronymic'
  from jsonb_each(p_patch) e
  where e.key in ('kk', 'ru') and jsonb_typeof(e.value) = 'object'
  on conflict (person_id, locale) do update
    set family_name = excluded.family_name, given_name = excluded.given_name,
        patronymic = excluded.patronymic;

  if v_forms ? 'ru' or v_forms ? 'kk' then
    v_base := coalesce(v_forms -> 'ru', v_forms -> 'kk');
  elsif v_had_local or v_latin_base then
    v_base := v_forms -> 'latin';
  end if;
  update public.person p
  set family_name = case when v_base is null then p.family_name
                         else v_base ->> 'family_name' end,
      given_name = case when v_base is null then p.given_name
                        else v_base ->> 'given_name' end,
      patronymic = case when v_base is null then p.patronymic
                        else v_base ->> 'patronymic' end,
      latin_name = case when p_patch ? 'latin'
                        then (p_patch #>> '{latin,family_name}') || ' '
                             || (p_patch #>> '{latin,given_name}')
                        else p.latin_name end
  where p.id = p_person;
end $$;
revoke execute on function nysana_private.apply_names(uuid, jsonb) from public;

-- Новый человек из заполненных форм (names_forms). Номер ставит триггер.
create function nysana_private.create_person(
  p_forms jsonb, p_birth_date date, p_sex text, p_country text, p_minor boolean)
returns public.person language plpgsql security definer set search_path = '' as $$
declare
  v_base jsonb := coalesce(p_forms -> 'ru', p_forms -> 'kk', p_forms -> 'latin');
  p public.person;
begin
  insert into public.person (family_name, given_name, patronymic, latin_name,
    birth_date, sex, country, is_minor_profile, guardian_consent_at, guardian_consent_by)
  values (v_base ->> 'family_name', v_base ->> 'given_name', v_base ->> 'patronymic',
    (p_forms #>> '{latin,family_name}') || ' ' || (p_forms #>> '{latin,given_name}'),
    p_birth_date, p_sex, p_country, p_minor,
    case when p_minor then now() end, case when p_minor then auth.uid() end)
  returning * into p;
  insert into public.person_name (person_id, locale, family_name, given_name, patronymic)
  select p.id, e.key, e.value ->> 'family_name', e.value ->> 'given_name',
         e.value ->> 'patronymic'
  from jsonb_each(p_forms) e where e.key in ('kk', 'ru');
  return p;
end $$;
revoke execute on function nysana_private.create_person(jsonb, date, text, text, boolean) from public;

create function nysana_private.created_json(p public.person) returns jsonb
language sql immutable set search_path = '' as $$
  select jsonb_build_object('status', 'created', 'person_id', p.id,
    'nysana_no', p.nysana_no, 'nysana_no_text', public.nysana_no_text(p.nysana_no))
$$;
revoke execute on function nysana_private.created_json(public.person) from public;

-- 9. Отображаемое имя по id (nysana_private.display_name). Только для
-- вошедших: по uuid функция отдала бы имя и слитой, обезличенной или
-- отозвавшей согласие записи. Гость читает имена только через
-- public.person_public с его фильтрами.
create function public.person_display_name(p_person uuid, p_locale text) returns text
language sql stable security definer set search_path = '' as $$
  select nysana_private.display_name(p_locale, p.name_order,
           n.family_name, n.given_name, n.patronymic,
           p.family_name, p.given_name, p.patronymic, p.latin_name)
  from public.person p
  left join public.person_name n on n.person_id = p.id and n.locale = p_locale
  where p.id = p_person
$$;
revoke execute on function public.person_display_name(uuid, text) from public, anon;
grant execute on function public.person_display_name(uuid, text) to authenticated;

-- 10. Поиск похожих (§3.2 «Дубли»): совпадение фамилии И имени (без учёта
-- регистра и крайних пробелов) с любой хранимой формой — базовой, kk/ru,
-- латиницей. Отдаёт ограниченные поля. У детских профилей
-- (nysana_private.is_minor) год рождения и страна скрыты, и фильтр по году к
-- ним не применяется: иначе перебором p_birth_year год рождения ребёнка
-- восстанавливался бы. has_owner — с учётом слияний (person_owned).
create function public.find_person_candidates(p_names jsonb, p_birth_year int default null)
returns table (person_id uuid, nysana_no_text text, display_name text, birth_year int,
               country text, has_owner boolean)
language plpgsql stable security definer set search_path = '' as $$
declare
  v_forms jsonb;
  v_locale text;
begin
  if auth.uid() is null then
    raise exception 'not_authorized' using errcode = '42501';
  end if;
  v_forms := nysana_private.names_forms(p_names);
  select u.locale into v_locale from public.app_user u where u.id = auth.uid();
  return query
  with q as (
    select lower(f.value ->> 'family_name') as fam, lower(f.value ->> 'given_name') as giv
    from jsonb_each(v_forms) f)
  select p.id,
         public.nysana_no_text(p.nysana_no),
         public.person_display_name(p.id, v_locale),
         case when not nysana_private.is_minor(p.is_minor_profile, p.birth_date)
              then extract(year from p.birth_date)::int end,
         case when not nysana_private.is_minor(p.is_minor_profile, p.birth_date)
              then p.country end,
         nysana_private.person_owned(p.id)
  from public.person p
  where p.merged_into is null and p.anonymized_at is null
    and (p_birth_year is null or p.birth_date is null
         or nysana_private.is_minor(p.is_minor_profile, p.birth_date)
         or extract(year from p.birth_date) = p_birth_year)
    and exists (
      select 1 from q
      where (lower(btrim(p.family_name)) = q.fam and lower(btrim(p.given_name)) = q.giv)
         or lower(btrim(p.latin_name)) = q.fam || ' ' || q.giv
         or exists (select 1 from public.person_name n
                    where n.person_id = p.id
                      and lower(btrim(n.family_name)) = q.fam
                      and lower(btrim(n.given_name)) = q.giv))
  order by p.nysana_no
  limit 10;
end $$;

-- Кандидаты для ответа register_self/create_managed_person; null — нет похожих.
create function nysana_private.candidates_json(p_names jsonb, p_birth_date date) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_agg(to_jsonb(c) - 'ord' order by c.ord)
  from public.find_person_candidates(p_names, extract(year from p_birth_date)::int)
       with ordinality as c (person_id, nysana_no_text, display_name, birth_year, country,
                             has_owner, ord)
$$;
revoke execute on function nysana_private.candidates_json(jsonb, date) from public;

-- 11. Свой профиль (§3.2). Ребёнок сам не регистрируется: его профиль
-- заводит представитель, а забирает он его позже заявкой. Дата рождения
-- обязательна — без неё возраст не проверить.
create function public.register_self(
  p_names jsonb, p_birth_date date, p_sex text, p_country text,
  p_confirm_new boolean default false)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_uid uuid := auth.uid();
  v_forms jsonb;
  v_user public.app_user;
  v_candidates jsonb;
  p public.person;
begin
  if v_uid is null then
    raise exception 'not_authorized' using errcode = '42501';
  end if;
  v_forms := nysana_private.names_forms(p_names);
  if p_birth_date is null then
    raise exception 'birth_date_required' using errcode = 'P0001';
  end if;
  insert into public.app_user (id) values (v_uid) on conflict (id) do nothing;
  select * into v_user from public.app_user u where u.id = v_uid for update;
  if v_user.person_id is not null then
    raise exception 'already_registered' using errcode = 'P0001';
  end if;
  if nysana_private.is_minor_age(p_birth_date) then
    raise exception 'minor_requires_guardian' using errcode = 'P0001';
  end if;
  if not coalesce(p_confirm_new, false) then
    v_candidates := nysana_private.candidates_json(p_names, p_birth_date);
    if v_candidates is not null then
      return jsonb_build_object('status', 'candidates', 'candidates', v_candidates);
    end if;
  end if;
  p := nysana_private.create_person(v_forms, p_birth_date, p_sex, p_country, false);
  update public.app_user set person_id = p.id where id = v_uid;
  return nysana_private.created_json(p);
end $$;

-- 12. Профиль за другого человека (§3.2): вызывающий становится его
-- управляющим. Детский профиль (флаг или возраст) — только с отметкой
-- согласия представителя.
create function public.create_managed_person(
  p_names jsonb, p_birth_date date, p_sex text, p_country text, p_relation text,
  p_is_minor boolean default false, p_guardian_consent boolean default false,
  p_confirm_new boolean default false)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_uid uuid := auth.uid();
  v_forms jsonb;
  v_minor boolean;
  v_candidates jsonb;
  p public.person;
begin
  if v_uid is null then
    raise exception 'not_authorized' using errcode = '42501';
  end if;
  v_forms := nysana_private.names_forms(p_names);
  if p_relation is null or p_relation not in ('creator', 'parent', 'coach', 'organizer') then
    raise exception 'relation_invalid' using errcode = '22023';
  end if;
  v_minor := coalesce(p_is_minor, false) or nysana_private.is_minor_age(p_birth_date);
  if v_minor and not coalesce(p_guardian_consent, false) then
    raise exception 'guardian_consent_required' using errcode = 'P0001';
  end if;
  if not coalesce(p_confirm_new, false) then
    v_candidates := nysana_private.candidates_json(p_names, p_birth_date);
    if v_candidates is not null then
      return jsonb_build_object('status', 'candidates', 'candidates', v_candidates);
    end if;
  end if;
  insert into public.app_user (id) values (v_uid) on conflict (id) do nothing;
  p := nysana_private.create_person(v_forms, p_birth_date, p_sex, p_country, v_minor);
  insert into public.person_manager (person_id, user_id, relation)
  values (p.id, v_uid, p_relation);
  return nysana_private.created_json(p);
end $$;

-- 13. Заявка на чужой (управляемый) профиль. Разбирает оператор.
create function public.request_profile(p_person uuid, p_note text default null)
returns uuid language plpgsql security definer set search_path = '' as $$
declare
  v_uid uuid := auth.uid();
  v_id uuid;
begin
  if v_uid is null then
    raise exception 'not_authorized' using errcode = '42501';
  end if;
  insert into public.app_user (id) values (v_uid) on conflict (id) do nothing;
  if exists (select 1 from public.app_user u where u.id = v_uid and u.person_id is not null) then
    raise exception 'already_registered' using errcode = 'P0001';
  end if;
  if not exists (select 1 from public.person p
                 where p.id = p_person and p.merged_into is null and p.anonymized_at is null) then
    raise exception 'unknown_person' using errcode = '22023';
  end if;
  if nysana_private.person_owned(p_person) then
    raise exception 'profile_owned' using errcode = 'P0001';
  end if;
  insert into public.profile_request (kind, person_id, requested_by, note)
  values ('claim_profile', p_person, v_uid, nullif(btrim(p_note), ''))
  on conflict (person_id, requested_by) where status = 'pending' and kind = 'claim_profile'
  do nothing
  returning id into v_id;
  if v_id is null then
    raise exception 'request_pending' using errcode = 'P0001';
  end if;
  return v_id;
end $$;

-- 14. Разбор заявки — только оператор платформы. Одобренная передача
-- профиля связывает учётку заявителя с человеком и (по умолчанию) закрывает
-- прежних управляющих; слияние и спорный номер оператор проводит сам
-- (merge_person и т. п.), здесь — только статус.
create function public.resolve_profile_request(
  p_request uuid, p_action text, p_end_managers boolean default true, p_note text default null)
returns void language plpgsql security definer set search_path = '' as $$
declare
  r public.profile_request;
  v_requester public.app_user;
  v_person public.person;
begin
  if not nysana_private.is_platform_operator() then
    raise exception 'not_authorized' using errcode = '42501';
  end if;
  if p_action is null or p_action not in ('approve', 'reject') then
    raise exception 'action_invalid' using errcode = '22023';
  end if;
  select * into r from public.profile_request q where q.id = p_request for update;
  if r.id is null then
    raise exception 'unknown_request' using errcode = '22023';
  end if;
  if r.status <> 'pending' then
    raise exception 'request_not_pending' using errcode = 'P0001';
  end if;
  if p_action = 'approve' and r.kind = 'claim_profile' then
    -- порядок блокировок как в register_self: учётка, затем человек
    select * into v_requester from public.app_user u where u.id = r.requested_by for update;
    select * into v_person from public.person p where p.id = r.person_id for update;
    if v_requester.person_id is not null
       or v_person.merged_into is not null or v_person.anonymized_at is not null
       or nysana_private.person_owned(r.person_id) then
      raise exception 'profile_conflict' using errcode = 'P0001';
    end if;
    update public.app_user set person_id = r.person_id where id = r.requested_by;
    if coalesce(p_end_managers, true) then
      update public.person_manager set ended_at = now()
      where person_id = r.person_id and ended_at is null;
    end if;
  end if;
  update public.profile_request
  set status = case p_action when 'approve' then 'approved' else 'rejected' end,
      resolved_by = auth.uid(), resolved_at = now(), resolution_note = nullif(btrim(p_note), '')
  where id = r.id;
end $$;

-- 15. Правка профиля: сам человек, активный управляющий, оператор. Прямой
-- UPDATE на person клиенту по-прежнему закрыт. null-аргумент — без
-- изменений. Если переданная дата рождения отличается от хранимой и делает
-- взрослого (по nysana_private.is_minor) ребёнком: владелец учётки о себе —
-- minor_requires_guardian (ребёнок сам не регистрируется); управляющий или
-- оператор — только с отметкой согласия представителя, и профиль становится
-- детским. Дату рождения того, кто сейчас ребёнок (по is_minor), меняет
-- только оператор: самому владельцу и управляющим (в том числе тренеру или
-- организатору) — minor_birth_date_locked, иначе одна правка снимала бы
-- защиту ребёнка; в 18 лет правка не нужна — правило is_minor решает само.
-- Прочие правки (пол, страна, имена) детского профиля не блокируются.
create function public.update_person(
  p_person uuid, p_names jsonb default null, p_birth_date date default null,
  p_sex text default null, p_country text default null,
  p_guardian_consent boolean default false)
returns void language plpgsql security definer set search_path = '' as $$
declare
  v_patch jsonb;
  v_person public.person;
  v_make_minor boolean := false;
begin
  if not nysana_private.can_manage_person(p_person) then
    raise exception 'not_authorized' using errcode = '42501';
  end if;
  select * into v_person from public.person p where p.id = p_person for update;
  if not found then
    raise exception 'unknown_person' using errcode = '22023';
  end if;
  if p_birth_date is not null
     and p_birth_date is distinct from v_person.birth_date
     and nysana_private.is_minor(v_person.is_minor_profile, v_person.birth_date)
     and not nysana_private.is_platform_operator() then
    raise exception 'minor_birth_date_locked' using errcode = 'P0001';
  end if;
  if p_birth_date is not null
     and p_birth_date is distinct from v_person.birth_date
     and not nysana_private.is_minor(v_person.is_minor_profile, v_person.birth_date)
     and nysana_private.is_minor_age(p_birth_date) then
    if exists (select 1 from public.app_user u
               where u.id = auth.uid() and u.person_id = p_person) then
      raise exception 'minor_requires_guardian' using errcode = 'P0001';
    end if;
    if not coalesce(p_guardian_consent, false) then
      raise exception 'guardian_consent_required' using errcode = 'P0001';
    end if;
    v_make_minor := true;
  end if;
  if p_names is not null then
    v_patch := nysana_private.names_norm(p_names);
    if v_patch <> '{}'::jsonb then
      perform nysana_private.apply_names(p_person, v_patch);
    end if;
  end if;
  update public.person p
  set birth_date = coalesce(p_birth_date, p.birth_date),
      sex = coalesce(p_sex, p.sex),
      country = coalesce(p_country, p.country),
      is_minor_profile = p.is_minor_profile or v_make_minor,
      guardian_consent_at = case when v_make_minor then now() else p.guardian_consent_at end,
      guardian_consent_by = case when v_make_minor then auth.uid() else p.guardian_consent_by end
  where p.id = p_person;
end $$;

-- 16. Полные данные (20260924001900_registry_functions.sql) — те же ветки
-- плюс свой профиль и активный управляющий.
create or replace function public.person_full(p_id uuid) returns public.person
language plpgsql stable security definer set search_path = '' as $$
declare p public.person;
begin
  select * into p from public.person where id = p_id;
  if p.id is null or not (
      nysana_private.is_platform_operator()
      or nysana_private.can_manage_person(p_id)
      or exists (select 1 from public.entry_member m
                 where m.person_id = p_id
                   and nysana_private.has_perm(m.tournament_id, 'entry.approve'))
      or exists (select 1 from public.organization o
                 where o.kind = 'federation' and o.country = p.country
                   and nysana_private.is_org_admin(o.id))) then
    raise exception 'not_authorized' using errcode = '42501';
  end if;
  return p;
end $$;

revoke execute on function public.register_self(jsonb, date, text, text, boolean) from public, anon;
revoke execute on function
  public.create_managed_person(jsonb, date, text, text, text, boolean, boolean, boolean)
  from public, anon;
revoke execute on function public.request_profile(uuid, text) from public, anon;
revoke execute on function public.resolve_profile_request(uuid, text, boolean, text) from public, anon;
revoke execute on function public.find_person_candidates(jsonb, int) from public, anon;
revoke execute on function public.update_person(uuid, jsonb, date, text, text, boolean)
  from public, anon;
grant execute on function public.register_self(jsonb, date, text, text, boolean) to authenticated;
grant execute on function
  public.create_managed_person(jsonb, date, text, text, text, boolean, boolean, boolean)
  to authenticated;
grant execute on function public.request_profile(uuid, text) to authenticated;
grant execute on function public.resolve_profile_request(uuid, text, boolean, text) to authenticated;
grant execute on function public.find_person_candidates(jsonb, int) to authenticated;
grant execute on function public.update_person(uuid, jsonb, date, text, text, boolean)
  to authenticated;

-- 17. Публичное представление человека (§3.2, §6): номер, имя, страна; у
-- детского профиля (nysana_private.is_minor) — без страны. Без даты
-- рождения, пола и идентификаторов; без слитых и обезличенных. Только люди с
-- согласием на публикацию результатов (name_published — то же правило, что
-- у entry_display: основная спецификация §3.9, решение владельца 5b);
-- регистрация согласие сама не записывает.
--
-- Представление намеренно обходит RLS на person: гость не читает person
-- вовсе, а детский профиль скрыт от посторонних политикой person_read.
-- Обход — в источнике nysana_private.person_public_source: обычное
-- представление (права владельца postgres, НЕ security_invoker) с
-- security_barrier, чтобы условия запроса не выполнялись раньше его
-- фильтра. Наружу оно выходит через public.person_public с
-- security_invoker = true: все представления схемы public — security_invoker
-- (инвариант rls.test.sql), а гранты на источник есть только на select.
-- Имена — из соединения с person_name и чистой nysana_private.display_name:
-- функции представления выполняются с правами читающего, а
-- public.person_display_name гостю закрыт.
create view nysana_private.person_public_source with (security_barrier = true) as
  select p.id as person_id,
         p.nysana_no,
         public.nysana_no_text(p.nysana_no) as nysana_no_text,
         nysana_private.display_name('kk', p.name_order,
           kk.family_name, kk.given_name, kk.patronymic,
           p.family_name, p.given_name, p.patronymic, p.latin_name) as display_name_kk,
         nysana_private.display_name('ru', p.name_order,
           ru.family_name, ru.given_name, ru.patronymic,
           p.family_name, p.given_name, p.patronymic, p.latin_name) as display_name_ru,
         nysana_private.display_name('en', p.name_order, null, null, null,
           p.family_name, p.given_name, p.patronymic, p.latin_name) as display_name_en,
         case when not nysana_private.is_minor(p.is_minor_profile, p.birth_date)
              then p.country end as country,
         nysana_private.is_minor(p.is_minor_profile, p.birth_date) as is_minor
  from public.person p
  left join public.person_name kk on kk.person_id = p.id and kk.locale = 'kk'
  left join public.person_name ru on ru.person_id = p.id and ru.locale = 'ru'
  where p.merged_into is null
    and p.anonymized_at is null
    and nysana_private.name_published(p.consent_status, p.consent_scope);
comment on view nysana_private.person_public_source is
  'Intentionally bypasses person RLS (owner rights, not security_invoker): '
  'public person view exposing only number, display names, country (null for minors), '
  'only for people whose consent is granted with results_publication. '
  'Read it through public.person_public.';
revoke all on nysana_private.person_public_source from public, anon, authenticated;
grant select on nysana_private.person_public_source to anon, authenticated;

create view public.person_public with (security_invoker = true) as
  select s.person_id, s.nysana_no, s.nysana_no_text, s.display_name_kk, s.display_name_ru,
         s.display_name_en, s.country, s.is_minor
  from nysana_private.person_public_source s;
comment on view public.person_public is
  'Public registry view (Nysana ID). Intentionally bypasses person RLS via '
  'nysana_private.person_public_source: no birth date, sex or identifiers; only people '
  'whose consent is granted with results_publication; merged and anonymized people are '
  'excluded; country is null for minors.';
revoke all on public.person_public from anon, authenticated;
grant select on public.person_public to anon, authenticated;

-- 18. Версия схемы: аддитивное изменение реестра.
insert into public.platform_setting (key, value) values ('schema_version', '"4.1"')
  on conflict (key) do update set value = excluded.value;
