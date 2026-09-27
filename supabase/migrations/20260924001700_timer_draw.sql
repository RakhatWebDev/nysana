-- nysana:migration expand
-- Таймер: зеркало live_timer и трансляция без воркера (§3.6).
-- Жребий только на сервере (§4.3; решение плана 10).

create or replace function nysana_private.apply_timer(e public.event_log, ctx jsonb)
returns void language plpgsql security definer set search_path = '' as $$
declare v_state jsonb;
begin
  select t.state into v_state from public.live_timer t where t.stage_id = e.stage_id;
  v_state := coalesce(v_state, '{}'::jsonb) || case e.type
    when 'timer.started' then jsonb_build_object('status', 'running',
      'phase', e.payload ->> 'phase', 'duration_s', (e.payload ->> 'duration_s')::int,
      'started_at', e.effective_at)
    when 'timer.paused' then jsonb_build_object('status', 'paused',
      'remaining_ms', (e.payload ->> 'remaining_ms')::int)
    else jsonb_build_object('status', 'stopped') end;
  insert into public.live_timer (stage_id, tournament_id, org_id, state, updated_at)
  values (e.stage_id, e.tournament_id, e.org_id, v_state, e.effective_at)
  on conflict (stage_id) do update set state = excluded.state, updated_at = excluded.updated_at;
  perform realtime.send(
    jsonb_build_object('kind', 'timer', 'stage_id', e.stage_id, 'state', v_state),
    'timer', 't:' || e.tournament_id || ':public', true);
end $$;
revoke execute on function nysana_private.apply_timer(public.event_log, jsonb) from public;

create function public.draw_lots(p_stage uuid, p_group_keys text[]) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  s public.stage;
  v_token uuid := gen_random_uuid();
  v_groups jsonb := '[]';
  v_key text;
  v_members uuid[];
  v_bytes bytea;
  v_order uuid[];
  v_res jsonb;
begin
  select * into s from public.stage where id = p_stage;
  if not found or not nysana_private.has_perm(s.tournament_id, 'tie.resolve',
                                              nysana_private.area_of(s.id, null)) then
    raise exception 'not_authorized' using errcode = '42501';
  end if;
  if coalesce(cardinality(p_group_keys), 0) = 0 then
    raise exception 'group keys required' using errcode = '22023';
  end if;
  if cardinality(p_group_keys) <> (select count(distinct k) from unnest(p_group_keys) k) then
    raise exception 'group keys must be distinct and not null' using errcode = '22023';
  end if;
  foreach v_key in array p_group_keys loop
    select array_agg(ps.entry_id order by ps.entry_id) into v_members
    from public.proj_standing ps where ps.stage_id = p_stage and ps.tie_group = v_key;
    if coalesce(cardinality(v_members), 0) < 2 then
      raise exception 'unknown tie group %', v_key using errcode = '22023';
    end if;
    if cardinality(v_members) > 256 then
      raise exception 'tie group too large' using errcode = '22023';
    end if;
    v_bytes := extensions.gen_random_bytes(2 * cardinality(v_members));
    select array_agg(m order by k, m) into v_order from (
      select u.m, (get_byte(v_bytes, 2 * (u.n::int - 1)) << 8)
                  | get_byte(v_bytes, 2 * (u.n::int - 1) + 1) as k
      from unnest(v_members) with ordinality u (m, n)) q;
    v_groups := v_groups || jsonb_build_array(jsonb_build_object(
      'group_key', v_key, 'members', to_jsonb(v_members), 'order', to_jsonb(v_order),
      'method', 'draw', 'reason_code', 'draw', 'draw_entropy', encode(v_bytes, 'hex')));
  end loop;
  insert into public.draw_ticket (token) values (v_token);
  perform set_config('nysana.draw_ticket', v_token::text, true);
  v_res := nysana_private.submit_one(jsonb_build_object(
    'event_id', nysana_private.uuid_v7(), 'tournament_id', s.tournament_id,
    'stage_id', s.id, 'type', 'tie.resolved', 'source', 'device',
    'payload', jsonb_build_object('groups', v_groups)));
  delete from public.draw_ticket where token = v_token;
  perform set_config('nysana.draw_ticket', '', true);
  return v_res;
end $$;
revoke execute on function public.draw_lots(uuid, text[]) from public, anon;
grant execute on function public.draw_lots(uuid, text[]) to authenticated;
