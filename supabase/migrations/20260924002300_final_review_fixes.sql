-- nysana:migration expand
-- Финальная волна фиксов после сквозного ревью всей ветки (см.
-- .superpowers/sdd/2026-09-24-nysana-db/progress.md, FINAL REVIEW).

-- 1) organization: UPDATE держал полный набор колонок — админ организации
-- мог переставить kind/country и стать federation своей же страны, открыв
-- себе public.person_full любого человека этой страны (ревью «важно» #1).
-- Разрешаем то же, что уже разрешено любому пользователю на себе —
-- название и локаль по умолчанию; kind/country меняет только платформа.
revoke update on public.organization from authenticated;
grant update (name, default_locale) on public.organization to authenticated;

-- 2) nysana_import: политика UPDATE на tournament проверяла только
-- import_owned (эта колонка не сбрасывается никогда), поэтому импорт мог
-- продолжать писать турнир и после выключения import_mode (ревью «важно»
-- #2). USING теперь требует ещё и import_mode = true у уже
-- существующей (старой) строки — nysana_private.import_tournament(id)
-- проверяет обе; сам выход из режима (тот UPDATE, что гасит import_mode)
-- проходит, потому что читает ещё не изменённую строку. WITH CHECK
-- остаётся import_owned — результату не нужно снова проходить
-- import_tournament, иначе сам выход стал бы невозможен.
drop policy import_tournament_update on public.tournament;
create policy import_tournament_update on public.tournament for update to nysana_import
  using (nysana_private.import_tournament(id)) with check (import_owned);

-- 3) org_read: `id` внутри exists-подзапроса (from tournament t) резолвится
-- в t.id (турнир), а не в organization.id из внешнего запроса — ветка
-- «персонал турнира видит организацию» была всегда ложна (ревью, минор).
drop policy org_read on public.organization;
create policy org_read on public.organization for select to authenticated using (
  nysana_private.is_org_admin(id) or nysana_private.is_platform_operator()
  or exists (select 1 from public.tournament t
             where t.org_id = organization.id and nysana_private.is_staff(t.id)));

-- 4) discipline: импорт мог вставлять/переписывать дисциплины без org_id,
-- подмешивая их к платформенному (org_id null) каталогу (ревью, минор).
drop policy import_discipline on public.discipline;
create policy import_discipline on public.discipline for all to nysana_import
  using (true) with check (org_id is not null);

-- 5) rules.reapproval_signed принимал любую admitted-подпись решённого
-- протеста как основание для правки certified/published этапа, а не
-- решающую — certification.revoked (ниже, в этом же условии) уже требует
-- именно decided_event_id отдельным exists; reapproval этот exists не
-- повторял. final_instance_ok намеренно общий (не завязан на этап и
-- решающую подпись, см. lifecycle.test.sql), поэтому решающую подпись
-- проверяем тем же способом, что и certification.revoked — в exists
-- рядом со сверкой этапа, не трогая final_instance_ok. У коллегии с
-- кворумом «all» решает последняя нужная подпись, с «majority» — та, что
-- набрала кворум; более ранние подписи того же дела основанием не
-- считаются.
create or replace function nysana_private.cond_rules_quarantine(e public.event_log, ctx jsonb)
returns nysana_private.verdict language plpgsql security definer set search_path = '' as $$
declare
  td public.tournament_discipline;
  v_signers text[];
begin
  if e.type = 'quarantine.resolved' then
    if coalesce(jsonb_array_length(ctx -> 'quarantine_ids'), 0) = 0 then
      return ('nothing_to_resolve', null)::nysana_private.verdict;
    end if;
    return (null, null)::nysana_private.verdict;
  end if;
  select * into td from public.tournament_discipline t
  where t.id = (e.payload ->> 'tournament_discipline_id')::uuid;
  if e.type = 'rules.approve' then
    if td.approved_event_id is not null then
      return ('rules_already_approved', null)::nysana_private.verdict;
    end if;
    if td.params_validated_hash is null or td.params_errors is not null
       or td.params_validated_hash <> e.payload ->> 'rules_hash' then
      return ('params_not_validated', null)::nysana_private.verdict;
    end if;
  elsif e.type = 'rules.reapproval_signed' then
    if td.approved_event_id is null then
      return ('rules_not_approved', null)::nysana_private.verdict;
    end if;
    if (e.payload ->> 'from_version')::int <> td.format_version then
      return ('reapproval_from_mismatch', null)::nysana_private.verdict;
    end if;
    select array(select jsonb_array_elements_text(t.settings #> '{reapproval,signer_roles}'))
    into v_signers from public.tournament t where t.id = e.tournament_id;
    if not (nysana_private.role_keys(e.tournament_id, e.author_person_id, e.server_received_at)
            && v_signers) then
      return ('not_signer', null)::nysana_private.verdict;
    end if;
    if exists (select 1 from public.event_log l
               where l.type = 'rules.reapproval_signed' and nysana_private.admitted(l)
                 and l.tournament_id = e.tournament_id
                 and l.payload ->> 'tournament_discipline_id' = e.payload ->> 'tournament_discipline_id'
                 and l.payload ->> 'from_version' = e.payload ->> 'from_version'
                 and l.payload ->> 'to_version' = e.payload ->> 'to_version'
                 and l.author_person_id = e.author_person_id) then
      return ('duplicate_signature', null)::nysana_private.verdict;
    end if;
    -- §4.6, решение плана 13: затронут certified/published этап — нужно
    -- решение окончательной инстанции; без него событие отклоняется
    if exists (select 1 from nysana_private.reapproval_stages(td.id) s
               where s.lifecycle in ('certified', 'published'))
       and not (nysana_private.final_instance_ok(e)
                -- решение — по этапу этой дисциплины (ревью 1); из решений
                -- коллегии считается только решающая подпись дела, как у
                -- certification.revoked (финальная волна)
                and exists (select 1 from public.event_log a
                            where a.event_id = e.authority_ref
                              and a.stage_id in (select s.id from nysana_private.reapproval_stages(td.id) s)
                              and (a.type <> 'protest.decision_signed'
                                   or exists (select 1 from public.protest_case c
                                              where c.decided_event_id = a.event_id)))) then
      return ('authority_required', null)::nysana_private.verdict;
    end if;
  end if;
  return (null, null)::nysana_private.verdict;
end $$;
revoke execute on function nysana_private.cond_rules_quarantine(public.event_log, jsonb) from public;
