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

-- Решения владельца (задача 13, ревью 2): считается последняя подпись каждого
-- человека; all — каждая роль коллегии покрыта хотя бы одним подписавшим
-- (человек с двумя ролями покрывает обе, но это одна подпись); majority —
-- подписавших больше половины числа ролей. Решено, если кворум набрал ровно
-- один исход; иначе разные исходы — disagreement, иначе open.
create function nysana_private.protest_tally(e public.event_log) returns void
language plpgsql security definer set search_path = '' as $$
declare
  c public.protest_case;
  v_board text[];
  v_quorum text;
  v_need int;
  v_outcomes text[];
  v_reached text[] := '{}';
  v_o text;
  v_people int;
  v_covered text[];
  v_p uuid[];
  v_os text[];
  v_at timestamptz[];
begin
  select * into c from public.protest_case where id = (e.payload ->> 'protest_id')::uuid;
  select array(select jsonb_array_elements_text(t.settings #> '{protest_board,roles}')),
         coalesce(t.settings #>> '{protest_board,quorum}', 'all')
  into v_board, v_quorum
  from public.tournament t where t.id = e.tournament_id;
  v_need := cardinality(v_board) / 2 + 1;
  select array_agg(x.p order by x.p), array_agg(x.o order by x.p), array_agg(x.at order by x.p)
  into v_p, v_os, v_at
  from (
    select distinct on (sig.p) sig.p, sig.o, sig.at
    from (
      select l.author_person_id as p, l.payload ->> 'outcome' as o,
             l.server_received_at as at, l.unit_event_no::bigint as n
      from public.event_log l
      where l.type = 'protest.decision_signed' and l.ingest_status = 'accepted'
        and l.payload ->> 'protest_id' = e.payload ->> 'protest_id'
      union all
      select e.author_person_id, e.payload ->> 'outcome', e.server_received_at,
             9223372036854775807
    ) sig
    order by sig.p, sig.n desc
  ) x;
  select array_agg(distinct o) into v_outcomes from unnest(v_os) o;
  foreach v_o in array v_outcomes loop
    select count(*)::int into v_people from unnest(v_os) o where o = v_o;
    select array(select distinct k from unnest(v_p, v_os, v_at) x(p, o, at),
                   unnest(nysana_private.role_keys(e.tournament_id, x.p, x.at)) k
                 where x.o = v_o and k = any (v_board))
    into v_covered;
    if (v_quorum = 'majority' and v_people >= v_need)
       or (v_quorum <> 'majority' and v_board <@ v_covered) then
      v_reached := v_reached || v_o;
    end if;
  end loop;
  if cardinality(v_reached) = 1 then
    update public.protest_case
    set status = 'decided', outcome = v_reached[1], decided_event_id = e.event_id
    where id = c.id;
    update public.result_unit_side set authority_state = 'confirmed'
    where unit_id = c.unit_id and side = c.side;
    perform nysana_private.refresh_unit(c.unit_id, e.effective_at);
  else
    update public.protest_case
    set status = case when cardinality(v_outcomes) > 1 then 'disagreement' else 'open' end,
        outcome = null
    where id = c.id;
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
    -- глобально: id — первичный ключ, чужой id иначе вечно давал бы retry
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
    -- disagreement не окончательно: подписи принимаются, пока нет решения
    if c.status not in ('open', 'disagreement') then
      return ('protest_not_open', null)::nysana_private.verdict;
    end if;
    if e.type = 'protest.decision_signed' then
      select array(select jsonb_array_elements_text(t.settings #> '{protest_board,roles}'))
      into v_board from public.tournament t where t.id = e.tournament_id;
      if not (nysana_private.role_keys(e.tournament_id, e.author_person_id, e.server_received_at)
              && v_board) then
        return ('not_board_member', null)::nysana_private.verdict;
      end if;
      -- переподписать можно, но не тем же исходом, что последняя подпись
      if (select l.payload ->> 'outcome' from public.event_log l
          where l.type = 'protest.decision_signed' and l.ingest_status = 'accepted'
            and l.payload ->> 'protest_id' = e.payload ->> 'protest_id'
            and l.author_person_id = e.author_person_id
          order by l.unit_event_no desc limit 1) = e.payload ->> 'outcome' then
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


-- Одновременные protest.filed с одним protest_id (разные единицы): оба прошли
-- protest_exists под своей блокировкой; второй — повтор, как concurrent_duplicate.
-- Остальное — без изменений (задача 12).
create or replace function nysana_private.submit_one(p jsonb) returns jsonb
language plpgsql security invoker set search_path = '' as $$
declare
  v_event_id text := p ->> 'event_id';
  v public.event_log;
  v_res text;
  v_constraint text;
begin
  perform set_config('nysana.ingest_result', '', true);

  -- Разбор конверта: только его ошибки — malformed_envelope (не пишется).
  begin
    if jsonb_typeof(p) is distinct from 'object'
       or p ->> 'event_id' is null or p ->> 'tournament_id' is null
       or p ->> 'type' is null then
      return jsonb_build_object('event_id', v_event_id, 'status', 'rejected',
        'reason', 'malformed_envelope');
    end if;
    v.event_id := (p ->> 'event_id')::uuid;
    v.tournament_id := (p ->> 'tournament_id')::uuid;
    v.stage_id := (p ->> 'stage_id')::uuid;
    v.device_id := (p ->> 'device_id')::uuid;
    v.lease_id := (p ->> 'lease_id')::uuid;
    v.author_user_id := coalesce((p ->> 'author_user_id')::uuid, nysana_private.current_uid());
    v.on_behalf_of_person_id := (p ->> 'on_behalf_of_person_id')::uuid;
    v.source := coalesce(p ->> 'source', 'device')::public.event_source;
    v.client_seq := (p ->> 'client_seq')::bigint;
    v.type := p ->> 'type';
    v.payload := coalesce(p -> 'payload', 'null'::jsonb);
    v.supersedes_event_id := (p ->> 'supersedes_event_id')::uuid;
    v.authority_ref := (p ->> 'authority_ref')::uuid;
    v.client_recorded_at := (p ->> 'client_recorded_at')::timestamptz;
  exception
    when data_exception then
      return jsonb_build_object('event_id', v_event_id, 'status', 'rejected',
        'reason', 'malformed_envelope');
  end;

  -- Вставка: всё, кроме перечисленного, — ошибка сервера, не ответ.
  begin
    insert into public.event_log (
      event_id, tournament_id, org_id, stage_id, device_id, lease_id,
      author_user_id, author_person_id, on_behalf_of_person_id, source,
      client_seq, type, payload, payload_hash, supersedes_event_id,
      authority_ref, client_recorded_at, effective_at, ingest_status)
    values (
      v.event_id, v.tournament_id, null, v.stage_id, v.device_id, v.lease_id,
      v.author_user_id, null, v.on_behalf_of_person_id, v.source,
      v.client_seq, v.type, v.payload, '\x'::bytea, v.supersedes_event_id,
      v.authority_ref, v.client_recorded_at, now(), 'rejected');
  exception
    when lock_not_available then
      return jsonb_build_object('event_id', v_event_id, 'status', 'retry',
        'reason', 'lock_timeout', 'retry_after_ms', 500);
    when deadlock_detected then
      return jsonb_build_object('event_id', v_event_id, 'status', 'retry',
        'reason', 'deadlock', 'retry_after_ms', 500);
    when unique_violation then
      get stacked diagnostics v_constraint = constraint_name;
      if v_constraint in ('event_log_event_id_key', 'event_log_device_id_client_seq_key',
                          'protest_case_pkey') then
        return jsonb_build_object('event_id', v_event_id, 'status', 'retry',
          'reason', 'concurrent_duplicate', 'retry_after_ms', 100);
      end if;
      raise;
    when insufficient_privilege then
      return jsonb_build_object('event_id', v_event_id, 'status', 'rejected',
        'reason', 'not_authorized');
  end;
  v_res := nullif(current_setting('nysana.ingest_result', true), '');
  if v_res is null then
    raise exception 'ingest produced no result for %', v_event_id;
  end if;
  return v_res::jsonb || jsonb_build_object('event_id', v_event_id);
end $$;
revoke execute on function nysana_private.submit_one(jsonb) from public;
grant execute on function nysana_private.submit_one(jsonb) to authenticated, nysana_import;
