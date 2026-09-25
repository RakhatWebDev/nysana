-- nysana:migration expand
-- Шаги 8–11: тип, срез v1, схема payload, проверки validateEvent без БД
-- (дополнение §6.2; соответствие с ядром — generated/conformance.test.sql).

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
  return null;
end $$;
revoke execute on function nysana_private.ingest_content(public.event_log) from public;
