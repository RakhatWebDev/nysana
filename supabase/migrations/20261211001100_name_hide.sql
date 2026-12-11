-- nysana:migration expand
-- «Скрыть имя» по просьбе человека — кнопка в админке оператора (задача T07
-- карты системы; раньше — SQL-запросом). Правило: скрытие сильнее всего —
-- и основания организатора (settings.results_publication = 'organizer'), и
-- согласия самого человека (granted + results_publication). Скрытый человек
-- в таблицах и сетках показывается как «Участник № N» (public_entry.display —
-- placeholder с номером), место и счёт остаются; личная страница /p/
-- (person_public) его не показывает. Согласие не стирается: оно остаётся
-- записанным, а скрытие снимается отдельно (оператор — «Показать имя»).
--
-- Скрытие действует на всё дерево слияний: отметка на любом человеке
-- дерева (дубль, слитый в выжившего, или сам выживший) скрывает имя во
-- всех записях дерева — заявки могут ссылаться на слитый дубль.

-- 1. Отметка — в закрытой схеме: клиенту ни строки, ни гранта; пишет только
-- оператор через функцию ниже, кто и когда — в журнале audit.
create table nysana_private.name_hide (
  person_id uuid primary key references public.person (id),
  hidden_by uuid not null references public.app_user (id),
  hidden_at timestamptz not null default now(),
  note text check (char_length(note) <= 500)
);
revoke all on nysana_private.name_hide from public, anon, authenticated;
create trigger audit after insert or update or delete on nysana_private.name_hide
  for each row execute function nysana_private.audit('columns');

-- 2. Признак «имя скрыто» (корень дерева — nysana_private.person_root из
-- 20261210000200_participant_lists.sql). name_hidden вызывается в
-- person_public_source с правами читающего, поэтому security definer и
-- открыта anon: наружу отдаёт только да/нет.
create function nysana_private.name_hidden(p_person uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select p_person is not null and exists (
    select 1 from nysana_private.name_hide h
    where nysana_private.person_root(h.person_id) = nysana_private.person_root(p_person))
$$;
revoke execute on function nysana_private.name_hidden(uuid) from public;
grant execute on function nysana_private.name_hidden(uuid) to anon, authenticated;

-- 3. Таблицы и сетки: скрытый — всегда placeholder с номером.
create or replace function nysana_private.entry_display(p_entry uuid) returns jsonb
language sql stable security definer set search_path = '' as $$
  select case
    when e.kind = 'team' then e.name
    when p.id is not null and nysana_private.name_hidden(p.id)
      then jsonb_build_object('placeholder', true, 'bib', e.bib)
    when nysana_private.name_published(p.consent_status, p.consent_scope)
      or (p.id is not null
          and p.anonymized_at is null
          and p.consent_status <> 'withdrawn'
          and nysana_private.results_by_organizer(e.tournament_id))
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

-- 4. Личная страница /p/: то же представление (20261117000100_nysana_id.sql,
-- п. 17) с ещё одним условием — имя не скрыто.
create or replace view nysana_private.person_public_source with (security_barrier = true) as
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
    and nysana_private.name_published(p.consent_status, p.consent_scope)
    and not nysana_private.name_hidden(p.id);

-- 5. Оператор скрывает / показывает имя. Только у корня дерева (не у
-- слитого дубля — его карточка ведёт к выжившему) и не у обезличенного
-- (он и так скрыт). Повтор безопасен: скрыть скрытого — обновить заметку,
-- показать нескрытого — ничего. «Показать» снимает отметки со всего
-- дерева. Заметка — по желанию (кто попросил, откуда), до 500 знаков.
create function public.operator_set_name_hidden(
  p_person uuid, p_hidden boolean, p_note text default null)
returns void language plpgsql security definer set search_path = '' as $$
declare
  v_person public.person;
  v_note text := nullif(btrim(p_note), '');
begin
  if not nysana_private.is_platform_operator() then
    raise exception 'not_authorized' using errcode = '42501';
  end if;
  if p_hidden is null or char_length(v_note) > 500 then
    raise exception 'hide_invalid' using errcode = '22023';
  end if;
  select * into v_person from public.person p where p.id = p_person for update;
  if not found then
    raise exception 'unknown_person' using errcode = '22023';
  end if;
  if v_person.merged_into is not null then
    raise exception 'merge_source_merged' using errcode = '22023';
  end if;
  if v_person.anonymized_at is not null then
    raise exception 'merge_anonymized' using errcode = '22023';
  end if;
  if p_hidden then
    insert into nysana_private.name_hide (person_id, hidden_by, note)
    values (p_person, auth.uid(), v_note)
    on conflict (person_id) do update
      set note = excluded.note, hidden_by = excluded.hidden_by;
  else
    delete from nysana_private.name_hide h
    where nysana_private.person_root(h.person_id) = p_person;
  end if;
end $$;
revoke execute on function public.operator_set_name_hidden(uuid, boolean, text) from public, anon;
grant execute on function public.operator_set_name_hidden(uuid, boolean, text) to authenticated;

-- 6. Карточка оператора: + name_hide (null — не скрыто; у дубля — отметка
-- дерева). Тело как в 20261209000200_operator_console.sql, п. 4.
create or replace function public.operator_person(p_person uuid, p_locale text default 'ru')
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
                 where r.person_id = p.id or r.other_person_id = p.id),
    'name_hide', (select jsonb_build_object(
                    'hidden_at', h.hidden_at, 'note', h.note, 'email', au.email)
                  from nysana_private.name_hide h
                  left join auth.users au on au.id = h.hidden_by
                  where nysana_private.person_root(h.person_id)
                        = nysana_private.person_root(p.id)
                  order by h.hidden_at limit 1));
end $$;

-- 7. Версия схемы: аддитивное изменение.
insert into public.platform_setting (key, value) values ('schema_version', '"4.8"')
  on conflict (key) do update set value = excluded.value;
