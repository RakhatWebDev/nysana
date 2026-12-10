-- nysana:migration expand
-- Согласие на публичную страницу (план этапа 1, задача 6): человек (или
-- управляющий его профилем, или оператор) включает и выключает показ
-- профиля на /p/KZ-… . Публичное представление person_public уже
-- показывает только людей с consent_status = granted и results_publication
-- в consent_scope (nysana_private.name_published); здесь — единственный
-- путь записать это согласие из приложения. Прямой UPDATE на person клиенту
-- по-прежнему закрыт.

-- 1. Включить или выключить публичную страницу.
--   * включить: consent_status = granted, results_publication добавляется
--     к consent_scope (остальные пункты не трогаются);
--   * выключить: results_publication убирается из consent_scope; если
--     других пунктов не осталось — consent_status = withdrawn, иначе
--     статус остаётся (согласие на остальное в силе).
-- Источник — app, кто записал — вызывающий, время — now(). Детский профиль
-- включает его управляющий (родитель, тренер) или оператор: публичная
-- страница ребёнка и так показывает только имя (person_public без страны).
create function public.set_publication_consent(p_person uuid, p_granted boolean)
returns void language plpgsql security definer set search_path = '' as $$
declare
  v_person public.person;
  v_scope text[];
begin
  if auth.uid() is null or not nysana_private.can_manage_person(p_person) then
    raise exception 'not_authorized' using errcode = '42501';
  end if;
  if p_granted is null then
    raise exception 'consent_invalid' using errcode = '22023';
  end if;
  select * into v_person from public.person p
  where p.id = p_person and p.merged_into is null and p.anonymized_at is null
  for update;
  if not found then
    raise exception 'unknown_person' using errcode = '22023';
  end if;
  if p_granted then
    v_scope := case when 'results_publication' = any (v_person.consent_scope)
                    then v_person.consent_scope
                    else v_person.consent_scope || 'results_publication'::text end;
    update public.person p
    set consent_status = 'granted', consent_scope = v_scope,
        consent_source = 'app', consent_recorded_by = auth.uid(), consent_at = now()
    where p.id = p_person;
  else
    v_scope := array_remove(v_person.consent_scope, 'results_publication');
    update public.person p
    set consent_status = case when cardinality(v_scope) = 0 then 'withdrawn'::public.consent_status
                              else p.consent_status end,
        consent_scope = v_scope,
        consent_source = 'app', consent_recorded_by = auth.uid(), consent_at = now()
    where p.id = p_person;
  end if;
end $$;

revoke execute on function public.set_publication_consent(uuid, boolean) from public, anon;
grant execute on function public.set_publication_consent(uuid, boolean) to authenticated;

-- 2. Версия схемы: аддитивное изменение реестра.
insert into public.platform_setting (key, value) values ('schema_version', '"4.2"')
  on conflict (key) do update set value = excluded.value;
