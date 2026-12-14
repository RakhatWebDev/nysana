-- nysana:migration expand
-- Ребёнку 18 — профиль передаёт управляющий (задача T19 карты системы;
-- одобрено Rakhat 2026-12-14). Раньше — только через заявку оператору или
-- перевыпуск кода оператором. Управляющий (родитель, тренер) взрослого уже
-- подопечного выпускает одноразовый код; подопечный входит у себя и
-- забирает профиль кодом (claim_profile_with_code, p_as = 'self') — тот
-- сам заканчивает управление всех управляющих. До 18 нельзя: ребёнок
-- профилем не владеет (minor_requires_guardian).

create function public.manager_issue_handover_code(p_person uuid) returns text
language plpgsql security definer set search_path = '' as $$
declare
  v_person public.person;
  v_code text;
begin
  if auth.uid() is null or not exists (
       select 1 from public.person_manager m
       where m.person_id = p_person and m.user_id = auth.uid() and m.ended_at is null) then
    raise exception 'not_authorized' using errcode = '42501';
  end if;
  select * into v_person from public.person p where p.id = p_person for update;
  if v_person.id is null or v_person.merged_into is not null
     or v_person.anonymized_at is not null then
    raise exception 'unknown_person' using errcode = '22023';
  end if;
  if nysana_private.is_minor(v_person.is_minor_profile, v_person.birth_date) then
    raise exception 'minor_requires_guardian' using errcode = 'P0001';
  end if;
  if nysana_private.person_owned(p_person) then
    raise exception 'profile_owned' using errcode = 'P0001';
  end if;
  -- Новый код отменяет прежний неиспользованный (свой, второго родителя,
  -- оператора, с листа аккредитации).
  update nysana_private.claim_code set revoked_at = now()
  where person_id = p_person and used_at is null and revoked_at is null;
  insert into nysana_private.claim_code (code, person_id, issued_by)
  values (nysana_private.new_claim_code(), p_person, auth.uid())
  returning code into v_code;
  return nysana_private.claim_code_text(v_code);
end $$;
revoke execute on function public.manager_issue_handover_code(uuid) from public, anon;
grant execute on function public.manager_issue_handover_code(uuid) to authenticated;

insert into public.platform_setting (key, value) values ('schema_version', '"4.18"')
  on conflict (key) do update set value = excluded.value;
