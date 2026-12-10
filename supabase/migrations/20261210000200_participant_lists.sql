-- nysana:migration expand
-- Списки участников из Excel → Nysana ID и QR (спецификация
-- docs/superpowers/specs/2026-12-10-participant-list-import-design.md).
-- Организатор присылает список (команды регионов), оператор платформы
-- загружает его в админке: по каждой строке — новый человек реестра или уже
-- существующий (сверка с реестром), регион и команда строки, бумажное
-- согласие на публикацию имени. Для каждого незанятого профиля выдаётся
-- одноразовый код получения: он печатается в QR на листе аккредитации, и
-- спортсмен (или родитель/тренер ребёнка) забирает профиль, войдя в
-- приложение. Журнал событий, триггер приёма и проекции не затрагиваются.

-- 1. Таблицы — в закрытой схеме: клиенту ни строки, ни гранта; читают и
-- пишут только функции ниже (оператор — свои, владелец кода — получение).
create table nysana_private.participant_list (
  id uuid primary key,
  title text not null check (char_length(btrim(title)) between 1 and 200),
  created_by uuid not null references public.app_user (id),
  created_at timestamptz not null default now()
);

create table nysana_private.participant_list_row (
  list_id uuid not null references nysana_private.participant_list (id),
  row_no int not null check (row_no > 0),
  person_id uuid not null references public.person (id),
  outcome text not null check (outcome in ('created', 'linked')),
  -- год из строки: у людей с одним годом рождения дата в person пустая
  birth_year int check (birth_year between 1900 and 2100),
  region text check (char_length(region) <= 200),
  team text check (char_length(team) <= 200),
  primary key (list_id, row_no),
  unique (list_id, person_id)
);
create index participant_list_row_person_idx on nysana_private.participant_list_row (person_id);

-- Код получения профиля: 10 знаков без похожих (нет 0/O, 1/I/L), ~49 бит.
-- Хранится открытым: лист аккредитации печатают повторно. Действующий код у
-- человека один; новый выпуск отзывает прежний.
create table nysana_private.claim_code (
  code text primary key check (code ~ '^[A-HJKMNP-Z2-9]{10}$'),
  person_id uuid not null references public.person (id),
  issued_by uuid not null references public.app_user (id),
  issued_at timestamptz not null default now(),
  used_by uuid references public.app_user (id),
  used_at timestamptz,
  used_as text check (used_as in ('self', 'parent', 'coach')),
  revoked_at timestamptz,
  check ((used_at is null) = (used_by is null) and (used_at is null) = (used_as is null)),
  check (used_at is null or revoked_at is null)
);
create unique index claim_code_active_key on nysana_private.claim_code (person_id)
  where used_at is null and revoked_at is null;

revoke all on nysana_private.participant_list, nysana_private.participant_list_row,
  nysana_private.claim_code from public, anon, authenticated;

create trigger audit after insert or update or delete on nysana_private.participant_list
  for each row execute function nysana_private.audit('columns');
create trigger audit after insert or update or delete on nysana_private.participant_list_row
  for each row execute function nysana_private.audit('columns');
create trigger audit after insert or update or delete on nysana_private.claim_code
  for each row execute function nysana_private.audit('columns');

-- 2. Коды.
create function nysana_private.new_claim_code() returns text
language plpgsql volatile security definer set search_path = '' as $$
declare
  v_alphabet constant text := 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';
  v_bytes bytea;
  v_code text;
begin
  loop
    v_bytes := extensions.gen_random_bytes(10);
    v_code := '';
    for i in 0 .. 9 loop
      -- 256 mod 31 ≠ 0: смещение ~3 % к первым знакам — на ~49 битах неважно
      v_code := v_code || substr(v_alphabet, (get_byte(v_bytes, i) % 31) + 1, 1);
    end loop;
    exit when not exists (select 1 from nysana_private.claim_code c where c.code = v_code);
  end loop;
  return v_code;
end $$;
revoke execute on function nysana_private.new_claim_code() from public;

-- Ввод человека: регистр, пробелы и дефисы не важны (на листе — ABCDE-FGHJK).
create function nysana_private.claim_code_norm(p_code text) returns text
language sql immutable set search_path = '' as $$
  select upper(regexp_replace(coalesce(p_code, ''), '[\s-]', '', 'g'))
$$;
revoke execute on function nysana_private.claim_code_norm(text) from public;

create function nysana_private.claim_code_text(p_code text) returns text
language sql immutable set search_path = '' as $$
  select case when p_code is null then null
              else substr(p_code, 1, 5) || '-' || substr(p_code, 6, 5) end
$$;
revoke execute on function nysana_private.claim_code_text(text) from public;

-- Выдаёт код незанятому человеку без действующего кода; занятому (есть
-- учётка, с учётом слияний) — ничего: он уже в приложении.
create function nysana_private.ensure_claim_code(p_person uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if nysana_private.person_owned(p_person) then
    return;
  end if;
  if exists (select 1 from nysana_private.claim_code c
             where c.person_id = p_person and c.used_at is null and c.revoked_at is null) then
    return;
  end if;
  insert into nysana_private.claim_code (code, person_id, issued_by)
  values (nysana_private.new_claim_code(), p_person, auth.uid());
end $$;
revoke execute on function nysana_private.ensure_claim_code(uuid) from public;

-- Корень цепочки слияний: код, выданный до слияния дубля, ведёт к выжившей
-- записи.
create function nysana_private.person_root(p_person uuid) returns uuid
language plpgsql stable security definer set search_path = '' as $$
declare
  v_id uuid := p_person;
  v_next uuid;
begin
  for i in 1 .. 100 loop
    select p.merged_into into v_next from public.person p where p.id = v_id;
    exit when v_next is null;
    v_id := v_next;
  end loop;
  return v_id;
end $$;
revoke execute on function nysana_private.person_root(uuid) from public;

-- 3. Бумажное согласие на публикацию имени (основная спецификация §3.9):
-- как set_publication_consent, только источник — paper_form и записывает
-- оператор. null — не собрано, ничего не меняется.
create function nysana_private.record_paper_consent(p_person uuid, p_granted boolean)
returns void language plpgsql security definer set search_path = '' as $$
declare
  v_scope text[];
begin
  if p_granted is null then
    return;
  end if;
  select p.consent_scope into v_scope from public.person p where p.id = p_person for update;
  if p_granted then
    update public.person p
    set consent_status = 'granted',
        consent_scope = case when 'results_publication' = any (v_scope) then v_scope
                             else v_scope || 'results_publication'::text end,
        consent_source = 'paper_form', consent_recorded_by = auth.uid(), consent_at = now()
    where p.id = p_person;
  else
    v_scope := array_remove(v_scope, 'results_publication');
    update public.person p
    set consent_status = case when cardinality(v_scope) = 0
                              then 'withdrawn'::public.consent_status else p.consent_status end,
        consent_scope = v_scope,
        consent_source = 'paper_form', consent_recorded_by = auth.uid(), consent_at = now()
    where p.id = p_person;
  end if;
end $$;
revoke execute on function nysana_private.record_paper_consent(uuid, boolean) from public;

-- 4. Сверка строк списка с реестром (до загрузки). Вход — массив
-- {row_no, names, birth_year?}; names — как у register_self. Ответ — только
-- строки с похожими: [{row_no, candidates: [карточка оператора +
-- year_match]}]. Похожий — совпадение фамилии И имени с любой формой (как
-- find_person_candidates), без слитых и обезличенных. year_match — год
-- рождения в реестре (из даты или из прежних списков) равен году строки.
create function public.operator_match_participants(p_rows jsonb, p_locale text default 'ru')
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  v_locale text := nysana_private.operator_locale(p_locale);
  v_row jsonb;
  v_forms jsonb;
  v_year int;
  v_found jsonb;
  v_out jsonb := '[]';
begin
  if not nysana_private.is_platform_operator() then
    raise exception 'not_authorized' using errcode = '42501';
  end if;
  if p_rows is null or jsonb_typeof(p_rows) <> 'array' or jsonb_array_length(p_rows) > 2000 then
    raise exception 'rows_invalid' using errcode = '22023';
  end if;
  for v_row in select e.value from jsonb_array_elements(p_rows) e loop
    begin
      v_forms := nysana_private.names_forms(v_row -> 'names');
      v_year := (v_row ->> 'birth_year')::int;
    exception when others then
      raise exception 'row_names_invalid' using errcode = '22023',
        detail = coalesce(v_row ->> 'row_no', '');
    end;
    with q as (
      select lower(f.value ->> 'family_name') as fam, lower(f.value ->> 'given_name') as giv
      from jsonb_each(v_forms) f),
    c as (
      select p.id, p.nysana_no,
             coalesce(extract(year from p.birth_date)::int,
                      (select max(r.birth_year) from nysana_private.participant_list_row r
                       where r.person_id = p.id)) as year
      from public.person p
      where p.merged_into is null and p.anonymized_at is null
        and exists (
          select 1 from q
          where (lower(btrim(p.family_name)) = q.fam and lower(btrim(p.given_name)) = q.giv)
             or lower(btrim(p.latin_name)) = q.fam || ' ' || q.giv
             or exists (select 1 from public.person_name n
                        where n.person_id = p.id
                          and lower(btrim(n.family_name)) = q.fam
                          and lower(btrim(n.given_name)) = q.giv))
      order by p.nysana_no
      limit 10)
    select jsonb_agg(nysana_private.operator_person_brief(c.id, v_locale)
                     || jsonb_build_object('year_match', v_year is not null and c.year = v_year)
                     order by (v_year is not null and c.year = v_year) desc, c.nysana_no)
    into v_found from c;
    if v_found is not null then
      v_out := v_out || jsonb_build_array(jsonb_build_object(
        'row_no', (v_row ->> 'row_no')::int, 'candidates', v_found));
    end if;
  end loop;
  return v_out;
end $$;

-- 5. Загрузка списка — одной транзакцией. p_list — id, выданный клиентом:
-- повторная отправка того же списка (обрыв связи после записи) не создаёт
-- людей второй раз, а отвечает list_exists. Строка:
--   {row_no, action: 'create' | 'link', person_id (для link),
--    names (для create), birth_date? 'YYYY-MM-DD', birth_year?, sex? m|f,
--    country? (по умолчанию KZ), region?, team?, consent? true|false|null}
-- create: новый человек. Ребёнок — по дате (младше 18), а при одном годе —
-- если в этом году ему может не быть 18; профиль детский, согласие
-- представителя — список подала команда (записывает оператор, как
-- create_managed_person с отметкой согласия).
-- link: существующий человек, не слитый и не обезличенный; его данные не
-- меняются (кроме согласия, если оно указано).
-- Ошибка строки — исключение с номером строки в detail; ничего не пишется.
create function public.operator_import_participants(
  p_list uuid, p_title text, p_rows jsonb, p_locale text default 'ru')
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_row jsonb;
  v_no int;
  v_action text;
  v_person uuid;
  v_forms jsonb;
  v_birth date;
  v_year int;
  v_sex text;
  v_minor boolean;
  p public.person;
begin
  if not nysana_private.is_platform_operator() then
    raise exception 'not_authorized' using errcode = '42501';
  end if;
  if p_list is null or nullif(btrim(p_title), '') is null or char_length(btrim(p_title)) > 200 then
    raise exception 'list_invalid' using errcode = '22023';
  end if;
  if p_rows is null or jsonb_typeof(p_rows) <> 'array'
     or jsonb_array_length(p_rows) not between 1 and 2000 then
    raise exception 'rows_invalid' using errcode = '22023';
  end if;
  insert into public.app_user (id) values (auth.uid()) on conflict (id) do nothing;
  insert into nysana_private.participant_list (id, title, created_by)
  values (p_list, btrim(p_title), auth.uid())
  on conflict (id) do nothing;
  if not found then
    raise exception 'list_exists' using errcode = 'P0001';
  end if;

  for v_row in select e.value from jsonb_array_elements(p_rows) e loop
    v_no := (v_row ->> 'row_no')::int;
    v_action := v_row ->> 'action';
    begin
      v_birth := (v_row ->> 'birth_date')::date;
      v_year := coalesce(extract(year from v_birth)::int, (v_row ->> 'birth_year')::int);
    exception when others then
      raise exception 'row_invalid' using errcode = '22023', detail = coalesce(v_no::text, '');
    end;
    v_sex := nullif(v_row ->> 'sex', '');
    if v_no is null or v_no < 1
       or v_action is null or v_action not in ('create', 'link')
       or (v_sex is not null and v_sex not in ('m', 'f'))
       or (v_year is not null and v_year not between 1900 and extract(year from current_date)::int)
       or jsonb_typeof(coalesce(v_row -> 'consent', 'null')) not in ('boolean', 'null')
       or char_length(coalesce(v_row ->> 'region', '')) > 200
       or char_length(coalesce(v_row ->> 'team', '')) > 200 then
      raise exception 'row_invalid' using errcode = '22023', detail = coalesce(v_no::text, '');
    end if;

    if v_action = 'create' then
      begin
        v_forms := nysana_private.names_forms(v_row -> 'names');
      exception when others then
        raise exception 'row_names_invalid' using errcode = '22023', detail = v_no::text;
      end;
      v_minor := case when v_birth is not null then nysana_private.is_minor_age(v_birth)
                      when v_year is not null
                        then v_year >= extract(year from current_date)::int - 18
                      else false end;
      p := nysana_private.create_person(v_forms, v_birth, v_sex,
             coalesce(nullif(btrim(v_row ->> 'country'), ''), 'KZ'), v_minor);
      v_person := p.id;
    else
      begin
        v_person := (v_row ->> 'person_id')::uuid;
      exception when others then
        v_person := null;
      end;
      if v_person is null or not exists (
          select 1 from public.person x
          where x.id = v_person and x.merged_into is null and x.anonymized_at is null) then
        raise exception 'row_person_invalid' using errcode = '22023', detail = v_no::text;
      end if;
    end if;

    begin
      insert into nysana_private.participant_list_row
        (list_id, row_no, person_id, outcome, birth_year, region, team)
      values (p_list, v_no, v_person, case v_action when 'create' then 'created' else 'linked' end,
              v_year, nullif(btrim(v_row ->> 'region'), ''), nullif(btrim(v_row ->> 'team'), ''));
    exception when unique_violation then
      raise exception 'row_duplicate' using errcode = 'P0001', detail = v_no::text;
    end;
    perform nysana_private.record_paper_consent(v_person, (v_row ->> 'consent')::boolean);
    perform nysana_private.ensure_claim_code(v_person);
  end loop;

  return public.operator_participant_list(p_list, p_locale);
end $$;

-- 6. Списки: все (свежие первыми) и один — строки с карточкой человека,
-- согласием, действующим кодом и тем, забран ли профиль.
create function public.operator_participant_lists() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  if not nysana_private.is_platform_operator() then
    raise exception 'not_authorized' using errcode = '42501';
  end if;
  return (
    select coalesce(jsonb_agg(jsonb_build_object(
             'id', l.id, 'title', l.title, 'created_at', l.created_at,
             'rows', (select count(*) from nysana_private.participant_list_row r
                      where r.list_id = l.id),
             'claimed', (select count(*) from nysana_private.participant_list_row r
                         where r.list_id = l.id and nysana_private.person_owned(r.person_id)))
           order by l.created_at desc, l.id), '[]'::jsonb)
    from nysana_private.participant_list l);
end $$;

create function public.operator_participant_list(p_list uuid, p_locale text default 'ru')
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  v_locale text := nysana_private.operator_locale(p_locale);
  l nysana_private.participant_list;
begin
  if not nysana_private.is_platform_operator() then
    raise exception 'not_authorized' using errcode = '42501';
  end if;
  select * into l from nysana_private.participant_list x where x.id = p_list;
  if l.id is null then
    raise exception 'unknown_list' using errcode = '22023';
  end if;
  return jsonb_build_object(
    'id', l.id, 'title', l.title, 'created_at', l.created_at,
    'rows', (
      select coalesce(jsonb_agg(jsonb_build_object(
               'row_no', r.row_no,
               'outcome', r.outcome,
               'birth_year', coalesce(extract(year from p.birth_date)::int, r.birth_year),
               'region', r.region,
               'team', r.team,
               'person', nysana_private.operator_person_brief(r.person_id, v_locale),
               'consent', case
                 when nysana_private.name_published(p.consent_status, p.consent_scope) then 'granted'
                 when p.consent_status = 'withdrawn'
                      or (p.consent_source is not null
                          and not 'results_publication' = any (p.consent_scope)) then 'refused'
                 else 'unknown' end,
               'claim_code', nysana_private.claim_code_text(
                 (select c.code from nysana_private.claim_code c
                  where c.person_id = r.person_id and c.used_at is null and c.revoked_at is null)),
               'claimed', nysana_private.person_owned(r.person_id),
               'managed', exists (select 1 from public.person_manager m
                                  where m.person_id = r.person_id and m.ended_at is null))
             order by r.row_no), '[]'::jsonb)
      from nysana_private.participant_list_row r
      join public.person p on p.id = r.person_id
      where r.list_id = l.id));
end $$;

-- 7. Действия оператора по человеку списка.
-- Новый код (лист потерян, ребёнка забирает второй родитель): прежний
-- действующий отзывается. Занятому профилю код не нужен — profile_owned.
create function public.operator_reissue_claim_code(p_person uuid) returns text
language plpgsql security definer set search_path = '' as $$
declare v_code text;
begin
  if not nysana_private.is_platform_operator() then
    raise exception 'not_authorized' using errcode = '42501';
  end if;
  perform 1 from public.person p
  where p.id = p_person and p.merged_into is null and p.anonymized_at is null for update;
  if not found then
    raise exception 'unknown_person' using errcode = '22023';
  end if;
  if nysana_private.person_owned(p_person) then
    raise exception 'profile_owned' using errcode = 'P0001';
  end if;
  update nysana_private.claim_code set revoked_at = now()
  where person_id = p_person and used_at is null and revoked_at is null;
  insert into nysana_private.claim_code (code, person_id, issued_by)
  values (nysana_private.new_claim_code(), p_person, auth.uid())
  returning code into v_code;
  return nysana_private.claim_code_text(v_code);
end $$;

-- Бумажное согласие, собранное на аккредитации (после загрузки списка).
create function public.operator_record_consent(p_person uuid, p_granted boolean) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if not nysana_private.is_platform_operator() then
    raise exception 'not_authorized' using errcode = '42501';
  end if;
  if p_granted is null then
    raise exception 'consent_invalid' using errcode = '22023';
  end if;
  if not exists (select 1 from public.person p
                 where p.id = p_person and p.merged_into is null and p.anonymized_at is null) then
    raise exception 'unknown_person' using errcode = '22023';
  end if;
  perform nysana_private.record_paper_consent(p_person, p_granted);
end $$;

-- 8. Получение профиля по коду (вошедший пользователь).
-- Что за профиль — номер, имя, детский ли, свободен ли. Имя видит только
-- держатель кода (код — секрет с листа аккредитации).
create function public.claim_code_preview(p_code text, p_locale text default 'kk')
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  c nysana_private.claim_code;
  v_person uuid;
  p public.person;
begin
  if auth.uid() is null then
    raise exception 'not_authorized' using errcode = '42501';
  end if;
  select * into c from nysana_private.claim_code x
  where x.code = nysana_private.claim_code_norm(p_code);
  if c.code is null or c.revoked_at is not null then
    raise exception 'claim_code_invalid' using errcode = 'P0001';
  end if;
  v_person := nysana_private.person_root(c.person_id);
  select * into p from public.person x where x.id = v_person;
  if p.anonymized_at is not null then
    raise exception 'claim_code_invalid' using errcode = 'P0001';
  end if;
  return jsonb_build_object(
    'person_id', p.id,
    'nysana_no', p.nysana_no,
    'nysana_no_text', public.nysana_no_text(p.nysana_no),
    'display_name', public.person_display_name(p.id, nysana_private.operator_locale(p_locale)),
    'is_minor', nysana_private.is_minor(p.is_minor_profile, p.birth_date),
    'status', case
      when c.used_at is not null and c.used_by = auth.uid() then 'mine'
      when c.used_at is not null then 'used'
      when nysana_private.person_owned(p.id) then 'owned'
      else 'available' end);
end $$;

-- p_as: self — профиль взрослого становится профилем учётки (как одобренная
-- заявка на профиль; без очереди оператора: код с листа — доказательство);
-- parent | coach — детский профиль, вызывающий становится его управляющим.
-- Ребёнок сам не забирает (minor_requires_guardian), взрослый — только сам
-- (adult_claims_self). Код одноразовый.
create function public.claim_profile_with_code(p_code text, p_as text default 'self')
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_uid uuid := auth.uid();
  c nysana_private.claim_code;
  v_user public.app_user;
  v_person uuid;
  p public.person;
  v_minor boolean;
begin
  if v_uid is null then
    raise exception 'not_authorized' using errcode = '42501';
  end if;
  if p_as is null or p_as not in ('self', 'parent', 'coach') then
    raise exception 'claim_as_invalid' using errcode = '22023';
  end if;
  -- порядок блокировок как в resolve_profile_request: учётка, затем человек
  insert into public.app_user (id) values (v_uid) on conflict (id) do nothing;
  select * into v_user from public.app_user u where u.id = v_uid for update;
  select * into c from nysana_private.claim_code x
  where x.code = nysana_private.claim_code_norm(p_code) for update;
  if c.code is null or c.revoked_at is not null then
    raise exception 'claim_code_invalid' using errcode = 'P0001';
  end if;
  if c.used_at is not null then
    raise exception 'claim_code_used' using errcode = 'P0001';
  end if;
  v_person := nysana_private.person_root(c.person_id);
  select * into p from public.person x where x.id = v_person for update;
  if p.anonymized_at is not null then
    raise exception 'claim_code_invalid' using errcode = 'P0001';
  end if;
  v_minor := nysana_private.is_minor(p.is_minor_profile, p.birth_date);

  if p_as = 'self' then
    if v_minor then
      raise exception 'minor_requires_guardian' using errcode = 'P0001';
    end if;
    if v_user.person_id is not null then
      raise exception 'already_registered' using errcode = 'P0001';
    end if;
    if nysana_private.person_owned(v_person) then
      raise exception 'profile_owned' using errcode = 'P0001';
    end if;
    update public.app_user set person_id = v_person where id = v_uid;
    update public.person_manager set ended_at = now()
    where person_id = v_person and ended_at is null;
  else
    if not v_minor then
      raise exception 'adult_claims_self' using errcode = 'P0001';
    end if;
    if nysana_private.person_owned(v_person) then
      raise exception 'profile_owned' using errcode = 'P0001';
    end if;
    insert into public.person_manager (person_id, user_id, relation)
    values (v_person, v_uid, p_as)
    on conflict (person_id, user_id) where ended_at is null do nothing;
  end if;

  update nysana_private.claim_code
  set used_at = now(), used_by = v_uid, used_as = p_as
  where code = c.code;
  return jsonb_build_object(
    'person_id', v_person,
    'nysana_no_text', public.nysana_no_text(p.nysana_no),
    'role', case p_as when 'self' then 'owner' else 'manager' end);
end $$;

revoke execute on function public.operator_match_participants(jsonb, text) from public, anon;
revoke execute on function public.operator_import_participants(uuid, text, jsonb, text)
  from public, anon;
revoke execute on function public.operator_participant_lists() from public, anon;
revoke execute on function public.operator_participant_list(uuid, text) from public, anon;
revoke execute on function public.operator_reissue_claim_code(uuid) from public, anon;
revoke execute on function public.operator_record_consent(uuid, boolean) from public, anon;
revoke execute on function public.claim_code_preview(text, text) from public, anon;
revoke execute on function public.claim_profile_with_code(text, text) from public, anon;
grant execute on function public.operator_match_participants(jsonb, text) to authenticated;
grant execute on function public.operator_import_participants(uuid, text, jsonb, text)
  to authenticated;
grant execute on function public.operator_participant_lists() to authenticated;
grant execute on function public.operator_participant_list(uuid, text) to authenticated;
grant execute on function public.operator_reissue_claim_code(uuid) to authenticated;
grant execute on function public.operator_record_consent(uuid, boolean) to authenticated;
grant execute on function public.claim_code_preview(text, text) to authenticated;
grant execute on function public.claim_profile_with_code(text, text) to authenticated;

-- 9. Версия схемы.
insert into public.platform_setting (key, value) values ('schema_version', '"4.5"')
  on conflict (key) do update set value = excluded.value;
