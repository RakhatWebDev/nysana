-- nysana:migration expand
-- Шаги 16–18: блокировки (§2.8, дополнение §6.4), счётчики, диспетчеры
-- условий и применения; очки и подтверждения по сторонам (дополнение §5.2).

-- Заглушки других задач
create function nysana_private.recompute_unit_deadlines(p_unit uuid) returns void
language plpgsql security definer set search_path = '' as $$ begin return; end $$;
revoke execute on function nysana_private.recompute_unit_deadlines(uuid) from public;
create function nysana_private.recompute_match_deadlines(p_match uuid) returns void
language plpgsql security definer set search_path = '' as $$ begin return; end $$;
revoke execute on function nysana_private.recompute_match_deadlines(uuid) from public;
create function nysana_private.lock_quarantine(e public.event_log) returns void
language plpgsql security definer set search_path = '' as $$ begin return; end $$;
revoke execute on function nysana_private.lock_quarantine(public.event_log) from public;
-- После вставки строки: то, что зависит от самого события в журнале
-- (действующее match.completed) — задача 13.
create function nysana_private.after_protests(e public.event_log) returns void
language plpgsql security definer set search_path = '' as $$ begin return; end $$;
revoke execute on function nysana_private.after_protests(public.event_log) from public;
-- Служебный канал Realtime (id и статусы) — задача 21.
create function nysana_private.after_broadcast(e public.event_log) returns void
language plpgsql security definer set search_path = '' as $$ begin return; end $$;
revoke execute on function nysana_private.after_broadcast(public.event_log) from public;

do $$
declare g text;
begin
  foreach g in array array['protests', 'stage_decisions', 'lifecycle', 'rules_quarantine', 'timer'] loop
    execute format($f$
      create function nysana_private.cond_%1$s(e public.event_log, ctx jsonb)
      returns nysana_private.verdict language plpgsql security definer set search_path = '' as
      'begin return (null, null)::nysana_private.verdict; end';
      create function nysana_private.apply_%1$s(e public.event_log, ctx jsonb)
      returns void language plpgsql security definer set search_path = '' as
      'begin return; end';
      revoke execute on function nysana_private.cond_%1$s(public.event_log, jsonb) from public;
      revoke execute on function nysana_private.apply_%1$s(public.event_log, jsonb) from public;$f$, g);
  end loop;
end $$;

create function nysana_private.ensure_unit(p_stage uuid, p_tournament uuid, ctx jsonb)
returns uuid language plpgsql security definer set search_path = '' as $$
declare v uuid;
begin
  if ctx ->> 'unit_kind' = 'end' then
    insert into public.result_unit (stage_id, tournament_id, kind, entry_id, seq)
    values (p_stage, p_tournament, 'end', (ctx ->> 'unit_entry_id')::uuid, (ctx ->> 'unit_seq')::int)
    on conflict (stage_id, entry_id, seq) where kind = 'end' do nothing;
    select u.id into v from public.result_unit u
    where u.kind = 'end' and u.stage_id = p_stage
      and u.entry_id = (ctx ->> 'unit_entry_id')::uuid and u.seq = (ctx ->> 'unit_seq')::int;
  else
    insert into public.result_unit (stage_id, tournament_id, kind, match_id, seq)
    values (p_stage, p_tournament, (ctx ->> 'unit_kind')::public.unit_kind,
            (ctx ->> 'match_id')::uuid, (ctx ->> 'unit_seq')::int)
    on conflict (match_id, kind, seq) where match_id is not null do nothing;
    select u.id into v from public.result_unit u
    where u.match_id = (ctx ->> 'match_id')::uuid
      and u.kind = (ctx ->> 'unit_kind')::public.unit_kind and u.seq = (ctx ->> 'unit_seq')::int;
  end if;
  return v;
end $$;
revoke execute on function nysana_private.ensure_unit(uuid, uuid, jsonb) from public;

create or replace function nysana_private.ingest_lock(e public.event_log, ctx jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_class text;
  v_stage public.stage;
  v_unit uuid := (ctx ->> 'unit_id')::uuid;
  v_match uuid;
  v_td uuid := (e.payload ->> 'tournament_discipline_id')::uuid;
begin
  select r.lock_class into v_class from public.event_type_rule r where r.type = e.type;
  if v_class = 'by_target' then
    v_class := case ctx ->> 'level' when 'unit' then 'unit'
                                    when 'match' then 'match_units'
                                    else 'stage_exclusive' end;
  end if;
  if v_class = 'unit' then
    select * into v_stage from public.stage s where s.id = e.stage_id for share;
    if v_unit is null and ctx ? 'unit_kind' then
      v_unit := nysana_private.ensure_unit(e.stage_id, e.tournament_id, ctx);
    end if;
    perform 1 from public.result_unit u where u.id = v_unit for update;
  elsif v_class = 'match_units' then
    select * into v_stage from public.stage s where s.id = e.stage_id for share;
    if v_unit is null and ctx ? 'unit_kind' then
      v_unit := nysana_private.ensure_unit(e.stage_id, e.tournament_id, ctx);
    end if;
    v_match := coalesce((ctx ->> 'match_id')::uuid,
      (select u.match_id from public.result_unit u where u.id = v_unit));
    perform 1 from public.result_unit u where u.match_id = v_match order by u.id for update;
  elsif v_class = 'stage_exclusive' then
    select * into v_stage from public.stage s where s.id = e.stage_id for update;
  elsif v_class = 'timer' then
    select * into v_stage from public.stage s where s.id = e.stage_id for share;
    perform 1 from public.live_timer t where t.stage_id = e.stage_id for update;
  elsif v_class = 'discipline_row' then
    perform 1 from public.tournament_discipline td where td.id = v_td for update;
  elsif v_class = 'discipline_stages' then
    perform 1 from public.tournament_discipline td where td.id = v_td for update;
    perform 1 from public.stage s
      join public.competition c on c.id = s.competition_id
      where c.tournament_discipline_id = v_td
      order by s.id for update of s;
  elsif v_class = 'quarantine' then
    perform nysana_private.lock_quarantine(e);
  end if;
  return ctx || jsonb_build_object('unit_id', v_unit);
end $$;
revoke execute on function nysana_private.ingest_lock(public.event_log, jsonb) from public;

create or replace function nysana_private.ingest_counters(e public.event_log, ctx jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare v_no int; v_seen int;
begin
  if e.level in ('unit', 'match') then
    update public.result_unit set unit_event_no = unit_event_no + 1
    where id = e.unit_id returning unit_event_no into v_no;
    select s.stage_event_no into v_seen from public.stage s where s.id = e.stage_id;
    if e.level = 'unit' and e.side is not null and ctx ? 'entry_id' then
      insert into public.result_unit_side (unit_id, side, entry_id, tournament_id)
      values (e.unit_id, e.side, (ctx ->> 'entry_id')::uuid, e.tournament_id)
      on conflict do nothing;
    end if;
    return jsonb_build_object('unit_event_no', v_no, 'stage_event_no_seen', v_seen);
  elsif e.level = 'stage' then
    update public.stage set stage_event_no = stage_event_no + 1
    where id = e.stage_id returning stage_event_no into v_no;
    return jsonb_build_object('stage_event_no', v_no);
  end if;
  return '{}'::jsonb;
end $$;
revoke execute on function nysana_private.ingest_counters(public.event_log, jsonb) from public;

create function nysana_private.authority_ok(e public.event_log) returns boolean
language sql stable security definer set search_path = '' as $$
  select e.authority_ref is not null and exists (
    select 1 from public.event_log a
    where a.event_id = e.authority_ref
      and a.tournament_id = e.tournament_id
      and a.ingest_status = 'accepted'
      and a.type in ('protest.decision_signed', 'protest.legacy_decided',
                     'quarantine.resolved', 'appeal.decided', 'certification.revoked')
      and (a.type <> 'protest.decision_signed' or exists (
        select 1 from public.protest_case c
        where c.id = (a.payload ->> 'protest_id')::uuid and c.status = 'decided')))
$$;
revoke execute on function nysana_private.authority_ok(public.event_log) from public;

create function nysana_private.refresh_unit(p_unit uuid, p_at timestamptz) returns void
language plpgsql security definer set search_path = '' as $$
declare
  u public.result_unit;
  v_need int;
  v_new public.authority_state;
begin
  select * into u from public.result_unit where id = p_unit;
  v_need := case when u.kind = 'end' then 1 else 2 end;
  select case
      when coalesce(bool_or(s.authority_state = 'disputed'), false) then 'disputed'
      when count(*) < v_need or coalesce(bool_or(s.authority_state = 'entered'), true) then 'entered'
      when bool_and(s.authority_state = 'confirmed') then 'confirmed'
      else 'submitted' end::public.authority_state
  into v_new
  from public.result_unit_side s where s.unit_id = p_unit;
  update public.result_unit
  set authority_state = v_new,
      submitted_at = case when v_new = 'entered' then null else coalesce(u.submitted_at, p_at) end
  where id = p_unit;
  perform nysana_private.recompute_unit_deadlines(p_unit);
end $$;
revoke execute on function nysana_private.refresh_unit(uuid, timestamptz) from public;

create function nysana_private.cond_scores(e public.event_log, ctx jsonb)
returns nysana_private.verdict language plpgsql security definer set search_path = '' as $$
declare
  s public.stage;
  v_state public.authority_state;
begin
  select * into s from public.stage st where st.id = e.stage_id;
  if s.started_at is null then
    return ('stage_not_started', null)::nysana_private.verdict;
  end if;
  if s.lifecycle <> 'open' then
    return ('stage_not_open', null)::nysana_private.verdict;
  end if;
  if e.level = 'stage' then
    if not nysana_private.authority_ok(e) then
      return (null, 'authority_required')::nysana_private.verdict;
    end if;
    return (null, null)::nysana_private.verdict;
  end if;
  if e.level = 'match' then
    return (null, null)::nysana_private.verdict;
  end if;
  select sd.authority_state into v_state from public.result_unit_side sd
  where sd.unit_id = e.unit_id and sd.side = e.side;
  v_state := coalesce(v_state, 'entered');
  if e.type in ('score.entered', 'score.submitted') then
    if s.scoring_closed_at is not null then
      return ('scoring_closed', null)::nysana_private.verdict;
    end if;
    if v_state = 'submitted' then
      return ('side_submitted', null)::nysana_private.verdict;
    end if;
    if v_state in ('confirmed', 'disputed') then
      return ('unit_locked', null)::nysana_private.verdict;
    end if;
  elsif e.type = 'confirmation.recorded' then
    if v_state <> 'submitted' then
      return ('side_not_submitted', null)::nysana_private.verdict;
    end if;
  elsif v_state in ('confirmed', 'disputed') and not nysana_private.authority_ok(e) then
    return (null, 'authority_required')::nysana_private.verdict;
  end if;
  return (null, null)::nysana_private.verdict;
end $$;
revoke execute on function nysana_private.cond_scores(public.event_log, jsonb) from public;

create function nysana_private.apply_scores(e public.event_log, ctx jsonb) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if e.type = 'score.submitted' then
    update public.result_unit_side set authority_state = 'submitted', submitted_at = e.effective_at
    where unit_id = e.unit_id and side = e.side;
    perform nysana_private.refresh_unit(e.unit_id, e.effective_at);
  elsif e.type = 'confirmation.recorded' then
    update public.result_unit_side
    set authority_state = case when e.payload ->> 'outcome' = 'accepted'
                               then 'confirmed' else 'disputed' end::public.authority_state
    where unit_id = e.unit_id and side = e.side;
    perform nysana_private.refresh_unit(e.unit_id, e.effective_at);
  elsif e.type = 'score.voided' and e.level = 'unit' and ctx ->> 'target_type' = 'score.submitted' then
    if not exists (
        select 1 from public.event_log l
        where l.unit_id = e.unit_id and l.side = e.side and l.type = 'score.submitted'
          and l.ingest_status = 'accepted'
          and l.event_id <> (ctx ->> 'target_event_id')::uuid
          and not exists (select 1 from public.event_log v
                          where v.supersedes_event_id = l.event_id and v.type = 'score.voided'
                            and v.ingest_status = 'accepted')) then
      update public.result_unit_side set authority_state = 'entered', submitted_at = null
      where unit_id = e.unit_id and side = e.side and authority_state = 'submitted';
      perform nysana_private.refresh_unit(e.unit_id, e.effective_at);
    end if;
  end if;
end $$;
revoke execute on function nysana_private.apply_scores(public.event_log, jsonb) from public;

create or replace function nysana_private.ingest_conditions(e public.event_log, ctx jsonb)
returns nysana_private.verdict language plpgsql security definer set search_path = '' as $$
begin
  if e.type in ('score.entered', 'score.submitted', 'score.corrected', 'score.voided',
                'confirmation.recorded') then
    return nysana_private.cond_scores(e, ctx);
  elsif e.type in ('match.completed', 'shootoff.measured', 'shootoff.judged', 'protest.filed',
                   'protest.decision_signed', 'protest.legacy_decided',
                   'stage.protest_window_changed') then
    return nysana_private.cond_protests(e, ctx);
  elsif e.type in ('stage.started', 'entry.status_changed', 'target.reassigned', 'seed.swapped',
                   'bracket.override', 'tie.resolved', 'match.legacy_result') then
    return nysana_private.cond_stage_decisions(e, ctx);
  elsif e.type in ('stage.scoring_closed', 'stage.validated', 'stage.certified',
                   'stage.published', 'certification.revoked', 'stage.legacy_certified') then
    return nysana_private.cond_lifecycle(e, ctx);
  elsif e.type in ('rules.approve', 'rules.reapproval_signed', 'quarantine.resolved') then
    return nysana_private.cond_rules_quarantine(e, ctx);
  elsif e.type like 'timer.%' then
    return nysana_private.cond_timer(e, ctx);
  end if;
  return (null, null)::nysana_private.verdict;
end $$;
revoke execute on function nysana_private.ingest_conditions(public.event_log, jsonb) from public;

create or replace function nysana_private.ingest_apply(e public.event_log, ctx jsonb) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if e.type in ('score.entered', 'score.submitted', 'score.corrected', 'score.voided',
                'confirmation.recorded') then
    perform nysana_private.apply_scores(e, ctx);
  elsif e.type in ('match.completed', 'shootoff.measured', 'shootoff.judged', 'protest.filed',
                   'protest.decision_signed', 'protest.legacy_decided',
                   'stage.protest_window_changed') then
    perform nysana_private.apply_protests(e, ctx);
  elsif e.type in ('stage.started', 'entry.status_changed', 'target.reassigned', 'seed.swapped',
                   'bracket.override', 'tie.resolved', 'match.legacy_result') then
    perform nysana_private.apply_stage_decisions(e, ctx);
  elsif e.type in ('stage.scoring_closed', 'stage.validated', 'stage.certified',
                   'stage.published', 'certification.revoked', 'stage.legacy_certified') then
    perform nysana_private.apply_lifecycle(e, ctx);
  elsif e.type in ('rules.approve', 'rules.reapproval_signed', 'quarantine.resolved') then
    perform nysana_private.apply_rules_quarantine(e, ctx);
  elsif e.type like 'timer.%' then
    perform nysana_private.apply_timer(e, ctx);
  end if;
end $$;
revoke execute on function nysana_private.ingest_apply(public.event_log, jsonb) from public;

-- Автопротест при disputed (§2.5): внутреннее событие от автора
-- подтверждения. Ответ submit_events — о внешнем событии.
create or replace function nysana_private.ingest_after(e public.event_log) returns void
language plpgsql security definer set search_path = '' as $$
declare v_saved text;
begin
  if e.ingest_status <> 'rejected' then
    perform pg_notify('events', e.tournament_id::text);
    perform nysana_private.after_broadcast(e);
  end if;
  if e.ingest_status = 'accepted' then
    perform nysana_private.after_protests(e);
  end if;
  if e.ingest_status = 'accepted' and e.type = 'confirmation.recorded'
     and e.payload ->> 'outcome' = 'disputed' and e.source <> 'legacy_import' then
    v_saved := current_setting('nysana.ingest_result', true);
    insert into public.event_log (
      event_id, tournament_id, org_id, stage_id, device_id, lease_id,
      author_user_id, author_person_id, source, type, payload, payload_hash,
      effective_at, ingest_status)
    values (
      nysana_private.uuid_v7(), e.tournament_id, e.org_id, e.stage_id, e.device_id, e.lease_id,
      e.author_user_id, e.author_person_id, 'device', 'protest.filed',
      jsonb_build_object('protest_id', nysana_private.uuid_v7(), 'subject', e.payload -> 'subject'),
      '\x'::bytea, now(), 'rejected');
    perform set_config('nysana.ingest_result', coalesce(v_saved, ''), true);
  end if;
end $$;
revoke execute on function nysana_private.ingest_after(public.event_log) from public;
