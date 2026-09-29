-- nysana:migration expand
-- Подпроект 5 (ответ 5c, ревью задач 9–10): entry.status_changed от
-- legacy_import — только статус dns и только на этапе сетки (elimination);
-- иначе отказ с причиной legacy_status_not_dns / legacy_status_not_elimination.
-- Функция ingest_content переопределяется целиком (тело из
-- 20260924000900_ingest_content.sql плюс эта проверка).

create or replace function nysana_private.ingest_content(e public.event_log) returns text
language plpgsql stable security definer set search_path = '' as $$
declare s public.event_payload_schema;
begin
  select * into s from public.event_payload_schema p where p.type = e.type;
  if not found then
    return 'unknown_type';
  end if;
  if not s.enabled_in_v1 then
    return 'not_enabled_in_v1';
  end if;
  if not extensions.jsonb_matches_schema(s.schema::json, e.payload) then
    return 'payload_schema';
  end if;
  if s.legacy_only and e.source <> 'legacy_import' then
    return 'legacy_only';
  end if;
  if e.source = 'legacy_import' then
    if not s.legacy_import_allowed then
      return 'not_allowed_for_legacy_import';
    end if;
    if e.type = 'tie.resolved' and exists (
        select 1 from jsonb_array_elements(e.payload -> 'groups') g
        where g ->> 'method' = 'draw') then
      return 'draw_not_allowed_for_legacy_import';
    end if;
  end if;
  if e.type in ('score.corrected', 'score.voided') then
    if e.supersedes_event_id is null then
      return 'supersedes_required';
    end if;
  elsif e.supersedes_event_id is not null then
    return 'supersedes_not_allowed';
  end if;
  if e.source = 'paper' and e.on_behalf_of_person_id is null then
    return 'paper_requires_on_behalf_of';
  end if;
  if e.source = 'paper' and not (e.payload ? 'reason_code') then
    return 'paper_requires_reason';
  end if;
  if e.on_behalf_of_person_id is not null and e.source <> 'paper' then
    return 'on_behalf_requires_paper';
  end if;
  -- Только БД, не причина ядра: после всех проверок, зеркальных ядру (§3).
  if e.source = 'legacy_import' and e.client_recorded_at is null then
    return 'client_recorded_at_required';
  end if;
  -- Подпроект 5 (ответ 5c): импорт записывает entry.status_changed только
  -- для несостоявшегося финала — dns на этапе сетки; квалификацию он не
  -- трогает. Правило БД, не причина ядра.
  if e.source = 'legacy_import' and e.type = 'entry.status_changed' then
    if e.payload ->> 'status' is distinct from 'dns' then
      return 'legacy_status_not_dns';
    end if;
    if not exists (select 1 from public.stage st
                   where st.id = e.stage_id and st.kind = 'elimination') then
      return 'legacy_status_not_elimination';
    end if;
  end if;
  return null;
end $$;
revoke execute on function nysana_private.ingest_content(public.event_log) from public;
