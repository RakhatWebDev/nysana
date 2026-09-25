-- nysana:migration expand
-- Жизненный цикл этапа (§2.5), проверка актуальности (§2.8), подписи
-- сертификации, отзыв, публикация, legacy-сертификация (§7.5).

create function nysana_private.blocking_flags() returns text[]
language sql immutable set search_path = '' as $$
  select array['score_conflict', 'tie_unresolved', 'tie_resolution_stale',
               'tie_order_contradicts_score', 'invalid_value', 'incomplete_value',
               'bracket_conflict', 'protest_board_disagreement', 'match_completion_missing',
               'match_completion_invalid', 'shootoff_exhausted']
$$;
revoke execute on function nysana_private.blocking_flags() from public;

create function nysana_private.stage_fresh(p_stage uuid) returns boolean
language plpgsql stable security definer set search_path = '' as $$
declare p public.proj_stage_status;
begin
  select * into p from public.proj_stage_status where stage_id = p_stage;
  if not found or p.error is not null then
    return false;
  end if;
  if exists (
      select 1 from public.event_log l
      where l.stage_id = p_stage and l.ingest_status in ('accepted', 'quarantined')
        and (l.tx_id, l.seq) > (p.cursor_tx, p.cursor_seq)
        -- своя транзакция не мешает только своим событиям цикла (ревью):
        -- исправление очков в той же транзакции проекцией ещё не учтено
        and not (l.tx_id = pg_current_xact_id()
                 and l.type in ('stage.scoring_closed', 'stage.validated', 'stage.certified'))) then
    return false;
  end if;
  if exists (
      select 1 from public.event_log l
      where l.stage_id = p_stage and l.ingest_status = 'quarantined'
        and not exists (select 1 from public.quarantine_outcome q where q.event_id = l.event_id)) then
    return false;
  end if;
  if exists (select 1 from unnest(p.flags) f
             where split_part(f, ':', 1) = any (nysana_private.blocking_flags())) then
    return false;
  end if;
  return true;
end $$;
revoke execute on function nysana_private.stage_fresh(uuid) from public;

-- Решение окончательной инстанции (§2.5): жюри, если апелляции включены,
-- иначе решение коллегии по протестам (в силе) или перенесённое решение.
create function nysana_private.final_instance_ok(e public.event_log) returns boolean
language sql stable security definer set search_path = '' as $$
  select e.authority_ref is not null and exists (
    select 1 from public.event_log a
    join public.tournament t on t.id = a.tournament_id
    where a.event_id = e.authority_ref
      and a.tournament_id = e.tournament_id
      and a.ingest_status = 'accepted'
      -- без case … end: разделитель операторов Supabase CLI ломается на нём
      and ((coalesce((t.settings #>> '{appeals,enabled}')::boolean, false)
            and a.type = 'appeal.decided')
           or (not coalesce((t.settings #>> '{appeals,enabled}')::boolean, false)
               and (a.type = 'protest.legacy_decided'
                    or (a.type = 'protest.decision_signed' and exists (
                          select 1 from public.protest_case c
                          where c.id = (a.payload ->> 'protest_id')::uuid and c.status = 'decided'))))))
$$;
revoke execute on function nysana_private.final_instance_ok(public.event_log) from public;

create function nysana_private.cert_cycle_start(p_stage uuid) returns int
language sql stable security definer set search_path = '' as $$
  select coalesce(max(l.stage_event_no), 0) from public.event_log l
  where l.stage_id = p_stage and l.type = 'stage.validated' and l.ingest_status = 'accepted'
$$;
revoke execute on function nysana_private.cert_cycle_start(uuid) from public;

create or replace function nysana_private.cond_lifecycle(e public.event_log, ctx jsonb)
returns nysana_private.verdict language plpgsql security definer set search_path = '' as $$
declare
  s public.stage;
  v_signers text[];
begin
  select * into s from public.stage where id = e.stage_id;
  if s.started_at is null then
    return ('stage_not_started', null)::nysana_private.verdict;
  end if;
  if e.type = 'stage.scoring_closed' then
    if s.lifecycle <> 'open' then
      return ('stage_not_open', null)::nysana_private.verdict;
    end if;
    if s.scoring_closed_at is not null then
      return ('scoring_closed', null)::nysana_private.verdict;
    end if;
    if exists (select 1 from public.result_unit_side sd
               join public.result_unit u on u.id = sd.unit_id
               where u.stage_id = s.id and sd.authority_state = 'entered') then
      return ('units_not_submitted', null)::nysana_private.verdict;
    end if;
  elsif e.type = 'stage.validated' then
    if s.lifecycle <> 'open' then
      return ('stage_not_open', null)::nysana_private.verdict;
    end if;
    if s.scoring_closed_at is null then
      return ('scoring_not_closed', null)::nysana_private.verdict;
    end if;
    if not nysana_private.stage_fresh(s.id) then
      return ('not_fresh', null)::nysana_private.verdict;
    end if;
    if exists (select 1 from public.protest_case c
               where c.stage_id = s.id and c.status in ('open', 'disagreement')) then
      return ('open_protests', null)::nysana_private.verdict;
    end if;
    if exists (select 1 from public.result_unit_side sd
               join public.result_unit u on u.id = sd.unit_id
               where u.stage_id = s.id
                 and (sd.protest_deadline > e.server_received_at
                      -- окно ещё не открылось (нет якоря) — тоже открыто
                      or (sd.protest_deadline is null and s.protest_window is not null))) then
      return ('protest_window_open', null)::nysana_private.verdict;
    end if;
  elsif e.type = 'stage.certified' then
    if s.lifecycle <> 'validated' then
      return ('stage_not_validated', null)::nysana_private.verdict;
    end if;
    if not nysana_private.stage_fresh(s.id) then
      return ('not_fresh', null)::nysana_private.verdict;
    end if;
    select array(select jsonb_array_elements_text(t.settings #> '{certification,signer_roles}'))
    into v_signers from public.tournament t where t.id = e.tournament_id;
    if not (nysana_private.role_keys(e.tournament_id, e.author_person_id, e.server_received_at)
            && v_signers) then
      return ('not_signer', null)::nysana_private.verdict;
    end if;
    if exists (select 1 from public.event_log l
               where l.stage_id = s.id and l.type = 'stage.certified' and l.ingest_status = 'accepted'
                 and l.stage_event_no > nysana_private.cert_cycle_start(s.id)
                 and l.author_person_id = e.author_person_id) then
      return ('duplicate_signature', null)::nysana_private.verdict;
    end if;
  elsif e.type = 'stage.published' then
    if s.lifecycle <> 'certified' then
      return ('stage_not_certified', null)::nysana_private.verdict;
    end if;
  elsif e.type = 'certification.revoked' then
    if s.lifecycle = 'open' then
      return ('stage_not_validated', null)::nysana_private.verdict;
    end if;
    -- решение окончательной инстанции — по этому этапу; из решений коллегии
    -- считается только решающая подпись дела
    if s.lifecycle in ('certified', 'published') and not (
        nysana_private.final_instance_ok(e)
        and exists (
          select 1 from public.event_log a
          where a.event_id = e.authority_ref and a.stage_id = e.stage_id
            and (a.type <> 'protest.decision_signed'
                 or exists (select 1 from public.protest_case c
                            where c.decided_event_id = a.event_id)))) then
      return (null, 'authority_required')::nysana_private.verdict;
    end if;
  elsif e.type = 'stage.legacy_certified' then
    if s.lifecycle <> 'open' then
      return ('stage_not_open', null)::nysana_private.verdict;
    end if;
  end if;
  return (null, null)::nysana_private.verdict;
end $$;
revoke execute on function nysana_private.cond_lifecycle(public.event_log, jsonb) from public;

create or replace function nysana_private.apply_lifecycle(e public.event_log, ctx jsonb)
returns void language plpgsql security definer set search_path = '' as $$
declare
  v_required int;
  v_signed int;
begin
  if e.type = 'stage.scoring_closed' then
    update public.stage set scoring_closed_at = e.effective_at where id = e.stage_id;
    perform nysana_private.recompute_stage_deadlines(e.stage_id);
  elsif e.type = 'stage.validated' then
    update public.stage set lifecycle = 'validated' where id = e.stage_id;
  elsif e.type = 'stage.certified' then
    select coalesce((t.settings #>> '{certification,required_signers}')::int, 1)
    into v_required from public.tournament t where t.id = e.tournament_id;
    select count(distinct p) into v_signed from (
      select l.author_person_id p from public.event_log l
      where l.stage_id = e.stage_id and l.type = 'stage.certified' and l.ingest_status = 'accepted'
        and l.stage_event_no > nysana_private.cert_cycle_start(e.stage_id)
      union all select e.author_person_id) sig;
    if v_signed >= v_required then
      update public.stage set lifecycle = 'certified' where id = e.stage_id;
    end if;
  elsif e.type = 'stage.published' then
    update public.stage set lifecycle = 'published' where id = e.stage_id;
  elsif e.type = 'certification.revoked' then
    update public.stage set lifecycle = 'open' where id = e.stage_id;
  elsif e.type = 'stage.legacy_certified' then
    update public.stage set lifecycle = 'certified' where id = e.stage_id;
  end if;
end $$;
revoke execute on function nysana_private.apply_lifecycle(public.event_log, jsonb) from public;
