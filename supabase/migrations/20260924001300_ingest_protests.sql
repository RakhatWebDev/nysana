-- nysana:migration expand
-- Протесты и коллегия (§2.5), окна протеста и действующее match.completed.

create function nysana_private.in_force(l public.event_log) returns boolean
language sql stable security definer set search_path = '' as $$
  select (l.ingest_status = 'accepted' or exists (
            select 1 from public.quarantine_outcome q
            where q.event_id = l.event_id and q.outcome = 'accept'))
    and not exists (
      select 1 from public.event_log v
      where v.supersedes_event_id = l.event_id and v.type = 'score.voided'
        and (v.ingest_status = 'accepted' or exists (
               select 1 from public.quarantine_outcome q
               where q.event_id = v.event_id and q.outcome = 'accept')))
$$;
revoke execute on function nysana_private.in_force(public.event_log) from public;

create function nysana_private.match_completed_at(p_match uuid) returns timestamptz
language sql stable security definer set search_path = '' as $$
  select l.effective_at
  from public.event_log l
  join public.result_unit u on u.id = l.unit_id
  where u.match_id = p_match and u.kind = 'match' and l.type = 'match.completed'
    and nysana_private.in_force(l)
  order by l.unit_event_no desc
  limit 1
$$;
revoke execute on function nysana_private.match_completed_at(uuid) from public;

create or replace function nysana_private.recompute_unit_deadlines(p_unit uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare
  u public.result_unit;
  s public.stage;
  v_at timestamptz;
  v_deadline timestamptz;
begin
  select * into u from public.result_unit where id = p_unit;
  select * into s from public.stage where id = u.stage_id;
  if s.protest_window is not null then
    v_at := case s.protest_window ->> 'anchor'
      when 'unit_submitted' then u.submitted_at
      when 'match_completed' then nysana_private.match_completed_at(u.match_id)
      when 'stage_completed' then s.scoring_closed_at
    end;
    v_deadline := v_at + make_interval(secs => (s.protest_window ->> 'duration_s')::int);
  end if;
  update public.result_unit set protest_deadline = v_deadline
  where id = p_unit and protest_deadline is distinct from v_deadline;
  update public.result_unit_side set protest_deadline = v_deadline
  where unit_id = p_unit and protest_deadline is distinct from v_deadline;
end $$;
revoke execute on function nysana_private.recompute_unit_deadlines(uuid) from public;

create or replace function nysana_private.recompute_match_deadlines(p_match uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare v uuid;
begin
  for v in select u.id from public.result_unit u where u.match_id = p_match order by u.id loop
    perform nysana_private.recompute_unit_deadlines(v);
  end loop;
end $$;
revoke execute on function nysana_private.recompute_match_deadlines(uuid) from public;

create function nysana_private.recompute_stage_deadlines(p_stage uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare v uuid;
begin
  for v in select u.id from public.result_unit u where u.stage_id = p_stage order by u.id loop
    perform nysana_private.recompute_unit_deadlines(v);
  end loop;
end $$;
revoke execute on function nysana_private.recompute_stage_deadlines(uuid) from public;

create function nysana_private.protest_tally(e public.event_log) returns void
language plpgsql security definer set search_path = '' as $$
declare
  c public.protest_case;
  v_board text[];
  v_quorum text;
  v_people int;
  v_outcomes int;
  v_need int;
begin
  select * into c from public.protest_case where id = (e.payload ->> 'protest_id')::uuid;
  select array(select jsonb_array_elements_text(t.settings #> '{protest_board,roles}')),
         coalesce(t.settings #>> '{protest_board,quorum}', 'all')
  into v_board, v_quorum
  from public.tournament t where t.id = e.tournament_id;
  with sig as (
    select l.author_person_id as p, l.payload ->> 'outcome' as o
    from public.event_log l
    where l.type = 'protest.decision_signed' and l.ingest_status = 'accepted'
      and l.payload ->> 'protest_id' = e.payload ->> 'protest_id'
    union all
    select e.author_person_id, e.payload ->> 'outcome'
  )
  select count(distinct p), count(distinct o) into v_people, v_outcomes from sig;
  v_need := case when v_quorum = 'majority' then cardinality(v_board) / 2 + 1
                 else cardinality(v_board) end;
  if v_outcomes > 1 then
    update public.protest_case set status = 'disagreement' where id = c.id;
  elsif v_people >= v_need then
    update public.protest_case
    set status = 'decided', outcome = e.payload ->> 'outcome', decided_event_id = e.event_id
    where id = c.id;
    update public.result_unit_side set authority_state = 'confirmed'
    where unit_id = c.unit_id and side = c.side;
    perform nysana_private.refresh_unit(c.unit_id, e.effective_at);
  end if;
end $$;
revoke execute on function nysana_private.protest_tally(public.event_log) from public;

create or replace function nysana_private.cond_protests(e public.event_log, ctx jsonb)
returns nysana_private.verdict language plpgsql security definer set search_path = '' as $$
declare
  s public.stage;
  c public.protest_case;
  v_deadline timestamptz;
  v_board text[];
begin
  select * into s from public.stage where id = e.stage_id;
  if e.type = 'stage.protest_window_changed' then
    if s.started_at is null then
      return ('stage_not_started', null)::nysana_private.verdict;
    end if;
    return (null, null)::nysana_private.verdict;
  end if;
  if s.lifecycle <> 'open' then
    return ('stage_not_open', null)::nysana_private.verdict;
  end if;
  if e.type = 'protest.filed' then
    if exists (select 1 from public.protest_case pc where pc.id = (e.payload ->> 'protest_id')::uuid) then
      return ('protest_exists', null)::nysana_private.verdict;
    end if;
    if not coalesce((ctx ->> 'internal')::boolean, false) and e.source <> 'legacy_import' then
      select sd.protest_deadline into v_deadline from public.result_unit_side sd
      where sd.unit_id = e.unit_id and sd.side = e.side;
      if v_deadline is null or e.server_received_at >= v_deadline then
        return ('protest_window_not_open', null)::nysana_private.verdict;
      end if;
    end if;
  elsif e.type in ('protest.decision_signed', 'protest.legacy_decided') then
    select * into c from public.protest_case where id = (ctx ->> 'protest_id')::uuid;
    if c.status <> 'open' then
      return ('protest_not_open', null)::nysana_private.verdict;
    end if;
    if e.type = 'protest.decision_signed' then
      select array(select jsonb_array_elements_text(t.settings #> '{protest_board,roles}'))
      into v_board from public.tournament t where t.id = e.tournament_id;
      if not (nysana_private.role_keys(e.tournament_id, e.author_person_id, e.server_received_at)
              && v_board) then
        return ('not_board_member', null)::nysana_private.verdict;
      end if;
      if exists (select 1 from public.event_log l
                 where l.type = 'protest.decision_signed' and l.ingest_status = 'accepted'
                   and l.payload ->> 'protest_id' = e.payload ->> 'protest_id'
                   and l.author_person_id = e.author_person_id) then
        return ('duplicate_signature', null)::nysana_private.verdict;
      end if;
    end if;
  end if;
  return (null, null)::nysana_private.verdict;
end $$;
revoke execute on function nysana_private.cond_protests(public.event_log, jsonb) from public;

create or replace function nysana_private.apply_protests(e public.event_log, ctx jsonb) returns void
language plpgsql security definer set search_path = '' as $$
declare c public.protest_case;
begin
  if e.type = 'protest.filed' then
    insert into public.protest_case (id, tournament_id, org_id, stage_id, unit_id, side, filed_event_id)
    values ((e.payload ->> 'protest_id')::uuid, e.tournament_id, e.org_id, e.stage_id,
            e.unit_id, e.side, e.event_id);
  elsif e.type = 'protest.decision_signed' then
    perform nysana_private.protest_tally(e);
  elsif e.type = 'protest.legacy_decided' then
    update public.protest_case
    set status = 'decided', outcome = e.payload ->> 'outcome', decided_event_id = e.event_id
    where id = (ctx ->> 'protest_id')::uuid
    returning * into c;
    update public.result_unit_side set authority_state = 'confirmed'
    where unit_id = c.unit_id and side = c.side;
    perform nysana_private.refresh_unit(c.unit_id, e.effective_at);
  elsif e.type = 'stage.protest_window_changed' then
    update public.stage
    set protest_window = jsonb_build_object(
      'duration_s', (e.payload ->> 'duration_s')::int, 'anchor', e.payload ->> 'anchor')
    where id = e.stage_id;
    perform nysana_private.recompute_stage_deadlines(e.stage_id);
  end if;
end $$;
revoke execute on function nysana_private.apply_protests(public.event_log, jsonb) from public;

-- Строка события уже в журнале: действующее match.completed считается с ним.
create or replace function nysana_private.after_protests(e public.event_log) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if e.type = 'match.completed'
     or (e.type = 'score.voided' and e.level = 'match' and exists (
           select 1 from public.event_log t
           where t.event_id = e.supersedes_event_id and t.type = 'match.completed')) then
    perform nysana_private.recompute_match_deadlines(
      (select u.match_id from public.result_unit u where u.id = e.unit_id));
  end if;
end $$;
revoke execute on function nysana_private.after_protests(public.event_log) from public;

