-- nysana:migration expand
-- Обезличивание по просьбе человека — кнопка в админке оператора (задача T18
-- карты системы; дизайн docs/superpowers/specs/2026-12-14-anonymization-design.md,
-- основа — основная спецификация §3.9). Необратимо. Результаты остаются: в
-- таблицах человек — «Участник № N» (entry_display уже так делает для
-- обезличенного), личная страница /p/, поиск «Это я» и QR его уже не находят.
--
-- Действует на всё дерево слияний (корень + слитые в него дубли) и на
-- аккаунты, привязанные к любому человеку дерева. Строка app_user остаётся
-- (её упоминают неизменяемый журнал событий, заявки, коды), а вход гасится в
-- auth так же, как мягкое удаление самого GoTrue.

-- 1. Журнал обезличиваний: без персональных данных. Пока в той же базе — на
-- бесплатном плане бэкапов нет; отдельное write-once хранилище и
-- reapply_anonymizations — вместе с T06 (Pro) или T12 (KZ).
create table nysana_private.anonymization_log (
  person_id uuid primary key references public.person (id),
  nysana_no bigint not null,
  at timestamptz not null default now(),
  reason text not null check (char_length(reason) between 1 and 200),
  operator_id uuid not null references public.app_user (id)
);
revoke all on nysana_private.anonymization_log from public, anon, authenticated;
create trigger anonymization_log_append_only before update or delete
  on nysana_private.anonymization_log
  for each row execute function nysana_private.deny_mutation();

-- 2. Обезличить. p_confirm_no — KZ-номер, набранный оператором руками.
create function public.operator_anonymize_person(
  p_person uuid, p_reason text, p_confirm_no text)
returns void language plpgsql security definer set search_path = '' as $$
declare
  v_person public.person;
  v_reason text := nullif(btrim(p_reason), '');
  v_tree uuid[];
  v_kz text[];
  v_users uuid[];
begin
  if not nysana_private.is_platform_operator() then
    raise exception 'not_authorized' using errcode = '42501';
  end if;
  if v_reason is null or char_length(v_reason) > 200 then
    raise exception 'anonymize_invalid' using errcode = '22023';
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
  if upper(btrim(coalesce(p_confirm_no, ''))) <> public.nysana_no_text(v_person.nysana_no) then
    raise exception 'anonymize_confirm' using errcode = '22023';
  end if;

  select array_agg(p.id), array_agg(public.nysana_no_text(p.nysana_no))
    into v_tree, v_kz
  from public.person p
  where nysana_private.person_root(p.id) = p_person;
  select coalesce(array_agg(u.id), '{}') into v_users
  from public.app_user u where u.person_id = any (v_tree);

  if exists (select 1 from public.platform_staff s where s.user_id = any (v_users)) then
    raise exception 'anonymize_staff' using errcode = '22023';
  end if;

  insert into nysana_private.anonymization_log (person_id, nysana_no, reason, operator_id)
  values (p_person, v_person.nysana_no, v_reason, auth.uid());

  -- Люди дерева.
  update public.person p
     set family_name = '—', given_name = '—', patronymic = null, latin_name = null,
         birth_date = null, country = null,
         consent_status = 'withdrawn', consent_scope = '{}',
         anonymized_at = now()
   where p.id = any (v_tree);
  delete from public.person_name n where n.person_id = any (v_tree);
  delete from public.person_identifier i where i.person_id = any (v_tree);
  delete from nysana_private.claim_code c where c.person_id = any (v_tree);
  delete from nysana_private.name_hide h where h.person_id = any (v_tree);
  update public.person_claim c
     set family_name = null, given_name = null, patronymic = null, latin_name = null,
         birth_date = null, country = null, doc_hash = null, key_version = null,
         purged_at = coalesce(c.purged_at, now())
   where c.resolved_person_id = any (v_tree);
  update public.profile_request r
     set note = null, resolution_note = null
   where r.person_id = any (v_tree) or r.other_person_id = any (v_tree)
      or r.requested_by = any (v_users);
  update nysana_private.participant_list_row r
     set birth_year = null, region = null, team = null
   where r.person_id = any (v_tree);
  update public.person_manager m
     set ended_at = now()
   where (m.person_id = any (v_tree) or m.user_id = any (v_users))
     and m.ended_at is null;
  update public.event_note n
     set text = '', anonymized_at = now()
   where n.event_id in (select e.event_id from public.event_log e
                        where e.author_person_id = any (v_tree));
  -- Его имя соперником в копиях клубных соревнований и матчах у других.
  update public.training_block b
     set opponent_name = '—', client_updated_at = greatest(b.client_updated_at, now())
   where b.opponent_person_id = any (v_kz)
     and not (b.owner_id = any (v_users));

  -- Аккаунты: тренировки удаляются, клубные соревнования, которые он вёл,
  -- остаются у клуба.
  update public.training_comp c set session_id = null
   where c.owner_id = any (v_users) and c.session_id is not null;
  update public.training_comp_entry e
     set display_name = '—', client_updated_at = greatest(e.client_updated_at, now())
   where e.member_user_id = any (v_users);
  delete from public.training_end t where t.owner_id = any (v_users);
  delete from public.training_block t where t.owner_id = any (v_users);
  delete from public.training_drill_log t where t.owner_id = any (v_users);
  delete from public.training_session t where t.owner_id = any (v_users);
  delete from public.training_template t where t.owner_id = any (v_users);
  delete from public.training_month_goal t where t.owner_id = any (v_users);
  delete from public.training_routine t where t.owner_id = any (v_users);
  delete from public.club_member m where m.user_id = any (v_users);
  update public.app_user u set person_id = null where u.id = any (v_users);

  -- Вход: как мягкое удаление GoTrue.
  delete from auth.identities i where i.user_id = any (v_users);
  delete from auth.sessions s where s.user_id = any (v_users);
  delete from auth.mfa_factors f where f.user_id = any (v_users);
  delete from auth.one_time_tokens t where t.user_id = any (v_users);
  update auth.users u
     set email = null, phone = null, encrypted_password = null,
         email_change = '', phone_change = '',
         raw_user_meta_data = '{}', raw_app_meta_data = '{}',
         banned_until = 'infinity', deleted_at = now(), updated_at = now()
   where u.id = any (v_users);
end $$;
revoke execute on function public.operator_anonymize_person(uuid, text, text) from public, anon;
grant execute on function public.operator_anonymize_person(uuid, text, text) to authenticated;

-- 3. Карточка оператора: + anonymization (запись журнала у обезличенного;
-- у дубля — запись корня). Тело как в 20261211001100_name_hide.sql, п. 6.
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
                  order by h.hidden_at limit 1),
    'anonymization', (select jsonb_build_object(
                        'at', l.at, 'reason', l.reason, 'email', au.email)
                      from nysana_private.anonymization_log l
                      left join auth.users au on au.id = l.operator_id
                      where l.person_id = nysana_private.person_root(p.id)));
end $$;

-- 4. Версия схемы: аддитивное изменение.
insert into public.platform_setting (key, value) values ('schema_version', '"4.17"')
  on conflict (key) do update set value = excluded.value;
