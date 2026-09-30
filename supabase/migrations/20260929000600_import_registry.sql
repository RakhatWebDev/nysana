-- nysana:migration expand
-- Подпроект 5 (импорт ALTYN ORDA, задача 7): реестр людей для роли импорта.
--
-- §7.3 основной спецификации: атлеты импорта проходят ту же процедуру
-- person_claim → resolve_person_claim, что и новые записи, а решения
-- сохраняются и переиспользуются при повторном запуске. У nysana_import нет
-- ни гранта на person / person_claim, ни назначения в турнире: submit_/
-- resolve_person_claim проверяют has_perm(entry.submit | entry.approve) по
-- auth.uid(), а первое назначение нового турнира создать некому
-- (staff_assignment пишет только staff.manage). 20260924002200_roles_worker.sql
-- прямо оставил это подпроекту 5 («заявки на людей импорт проводит через
-- процедуру реестра — подпроект 5»), а §2.2 даёт роли импорта «заявки» своих
-- турниров.
--
-- Функция — та же процедура одним вызовом: строка person_claim от
-- вызывающего (submitted_by = auth.uid(), как у submit_person_claim),
-- решение link | create и очистка личных полей заявки (purged_at), как у
-- resolve_person_claim. Узко: только роль nysana_import (grant) и только её
-- собственный турнир в режиме импорта (import_tournament). Номеров
-- документов у старой системы нет — doc_hash не пишется. Новый person —
-- consent_status по умолчанию unknown (5b), consent_source legacy.
--
-- Идентификаторы заявки и нового person даёт импорт (UUID v5 от ключей
-- источника): повторный вызов с тем же решением возвращает того же
-- человека, а не создаёт второго; другое решение по уже разобранной заявке —
-- ошибка (сначала меняют решение оператором, не импортом).
create function public.import_person_claim(
  p_claim uuid, p_tournament uuid, p_delegation uuid,
  p_family_name text, p_given_name text, p_sex text, p_country text,
  p_action text, p_person uuid)
returns uuid language plpgsql security definer set search_path = '' as $$
declare
  c public.person_claim;
  v_status public.claim_status;
begin
  if not nysana_private.import_tournament(p_tournament) then
    raise exception 'not_authorized' using errcode = '42501';
  end if;
  if p_action is null or p_action not in ('link', 'create') or p_person is null then
    raise exception 'import_person_claim: action must be link or create with a person id'
      using errcode = '22023';
  end if;
  v_status := (case when p_action = 'link' then 'linked' else 'created' end)::public.claim_status;
  select * into c from public.person_claim where id = p_claim for update;
  if found then
    if c.tournament_id <> p_tournament then
      raise exception 'not_authorized' using errcode = '42501';
    end if;
    if c.status <> v_status or c.resolved_person_id is distinct from p_person then
      raise exception 'claim_already_resolved' using errcode = 'P0001';
    end if;
    return c.resolved_person_id;
  end if;
  if p_action = 'link' and not exists (select 1 from public.person p where p.id = p_person) then
    raise exception 'unknown person' using errcode = '22023';
  end if;
  insert into public.person_claim (id, tournament_id, delegation_id, submitted_by,
    family_name, given_name, sex, country)
  values (p_claim, p_tournament, p_delegation, auth.uid(),
    p_family_name, p_given_name, p_sex, p_country);
  if p_action = 'create' then
    insert into public.person (id, family_name, given_name, sex, country, consent_source)
    values (p_person, p_family_name, p_given_name, p_sex, p_country, 'legacy');
  end if;
  update public.person_claim
  set status = v_status,
      resolved_person_id = p_person, resolved_by = auth.uid(), purged_at = now(),
      family_name = null, given_name = null, patronymic = null, latin_name = null,
      birth_date = null, sex = null, country = null
  where id = p_claim;
  return p_person;
end $$;
-- authenticated получает функции схемы public правами по умолчанию —
-- отзываем явно: вызывать может только роль импорта.
revoke execute on function
  public.import_person_claim(uuid, uuid, uuid, text, text, text, text, text, uuid)
  from public, anon, authenticated;
grant execute on function
  public.import_person_claim(uuid, uuid, uuid, text, text, text, text, text, uuid) to nysana_import;
