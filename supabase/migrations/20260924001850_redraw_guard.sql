-- nysana:migration expand
-- Владелец, решение 2026-09-25: без полномочия — без переигровки. Жребий
-- группы, уже имеющей действующий жребий в этом же этапе, отклоняется
-- (redraw_requires_authority), если событие не проходит ту же проверку
-- полномочия, что seed.swapped/bracket.override в этой функции —
-- nysana_private.authority_ok (ревью: непустой authority_ref было слишком
-- слабым условием). Аннулированный (score.voided уровня этапа, admitted)
-- прежний жребий не считается действующим — новый жребий той же группы
-- тогда как первый. Правка проверки — в шаге условий этапных решений
-- (задача 17б, продолжение задачи 17); ниже её последнее определение
-- (задача 14), без иных изменений.

create or replace function nysana_private.cond_stage_decisions(e public.event_log, ctx jsonb)
returns nysana_private.verdict language plpgsql security definer set search_path = '' as $$
declare
  s public.stage;
  v_prev public.stage;
  v_seeds jsonb;
  v_size int;
begin
  select * into s from public.stage where id = e.stage_id;
  if e.type = 'stage.started' then
    if s.started_at is not null then
      return ('stage_already_started', null)::nysana_private.verdict;
    end if;
    select * into v_prev from public.stage p
    where p.competition_id = s.competition_id and p.seq < s.seq
    order by p.seq desc limit 1
    for share;
    if found and v_prev.lifecycle not in ('certified', 'published') then
      return ('previous_stage_not_certified', null)::nysana_private.verdict;
    end if;
    if exists (
        select 1 from jsonb_array_elements(e.payload -> 'entries') x
        where not exists (select 1 from public.entry en
                          where en.id = (x ->> 'entry_id')::uuid
                            and en.competition_id = s.competition_id))
       or (select count(*) from jsonb_array_elements(e.payload -> 'entries'))
          <> (select count(distinct x ->> 'entry_id') from jsonb_array_elements(e.payload -> 'entries') x)
       or exists (
        select 1 from jsonb_array_elements(e.payload -> 'entries') x
        where (x ? 'target_no') <> (x ? 'position'))
       or exists (
        select 1 from jsonb_array_elements(e.payload -> 'entries') x
        where x ? 'target_no'
        group by x ->> 'target_no', x ->> 'position' having count(*) > 1) then
      return ('snapshot_invalid', null)::nysana_private.verdict;
    end if;
    if s.kind = 'elimination' then
      if not nysana_private.bracket_snapshot_ok(e) then
        return ('snapshot_invalid', null)::nysana_private.verdict;
      end if;
      v_seeds := e.payload -> 'seeds';
      v_size := jsonb_array_length(v_seeds);
      if v_prev.id is not null and (
          exists (
            select 1 from generate_series(1, v_size) i
            where (v_seeds ->> (i - 1)) is distinct from (
              select ps.entry_id::text from public.proj_standing ps
              where ps.stage_id = v_prev.id and ps.seed = i))
          or exists (select 1 from public.proj_standing ps
                     where ps.stage_id = v_prev.id and ps.seed > v_size)) then
        return ('seeds_mismatch', null)::nysana_private.verdict;
      end if;
    elsif e.payload ? 'seeds' or e.payload ? 'matches' then
      return ('snapshot_invalid', null)::nysana_private.verdict;
    end if;
    return (null, null)::nysana_private.verdict;
  end if;
  if e.type in ('seed.swapped', 'bracket.override') and s.kind <> 'elimination' then
    return ('not_elimination_stage', null)::nysana_private.verdict;
  end if;
  if s.lifecycle <> 'open' then
    return ('stage_not_open', null)::nysana_private.verdict;
  end if;
  if e.type in ('seed.swapped', 'bracket.override') and not nysana_private.authority_ok(e) then
    return (null, 'authority_required')::nysana_private.verdict;
  end if;
  if e.type = 'target.reassigned' and exists (
      select 1 from public.target_assignment ta
      where ta.stage_id = s.id and ta.target_no = (e.payload ->> 'target_no')::int
        and ta.position = e.payload ->> 'position'
        and ta.entry_id <> (e.payload ->> 'entry_id')::uuid) then
    return ('target_occupied', null)::nysana_private.verdict;
  end if;
  -- Владелец, решение 2026-09-25 (правка ревью: та же проверка полномочия,
  -- что у seed.swapped/bracket.override в этой же функции — authority_ok, не
  -- просто непустой authority_ref): жребий (method: draw) группы, уже
  -- имеющей действующий жребий в этом этапе (тот же group_key, method: draw,
  -- admitted, не аннулированный admitted stage-level score.voided — см.
  -- nysana_private.in_force), без действующего полномочия — отклонён
  -- (redraw_requires_authority), не в карантин. Отсутствующий или
  -- недействительный authority_ref — тоже отказ. Аннулированный прежний
  -- жребий переигровку разрешает как первый жребий группы. Методы, отличные
  -- от draw, не затронуты.
  if e.type = 'tie.resolved' and not nysana_private.authority_ok(e) and exists (
      select 1 from jsonb_array_elements(e.payload -> 'groups') g
      where g ->> 'method' = 'draw'
        and exists (
          select 1 from public.event_log l
          where l.type = 'tie.resolved' and l.stage_id = e.stage_id
            and nysana_private.in_force(l)
            and exists (
              select 1 from jsonb_array_elements(l.payload -> 'groups') lg
              where lg ->> 'group_key' = g ->> 'group_key' and lg ->> 'method' = 'draw'))) then
    return ('redraw_requires_authority', null)::nysana_private.verdict;
  end if;
  return (null, null)::nysana_private.verdict;
end $$;
revoke execute on function nysana_private.cond_stage_decisions(public.event_log, jsonb) from public;

-- draw_lots (задача 17) с добавленным необязательным p_authority_ref: старая
-- 2-аргументная форма звалась бы неоднозначно рядом с трёхаргументной с
-- default (проверено), поэтому старая сигнатура заменяется этой же функцией
-- с третьим параметром по умолчанию null — вызов с двумя аргументами
-- по-прежнему работает. Тело иначе байт-в-байт, только authority_ref
-- передаётся в конверт события.
drop function public.draw_lots(uuid, text[]);
create function public.draw_lots(p_stage uuid, p_group_keys text[], p_authority_ref uuid default null)
returns jsonb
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
    'authority_ref', p_authority_ref,
    'payload', jsonb_build_object('groups', v_groups)));
  delete from public.draw_ticket where token = v_token;
  perform set_config('nysana.draw_ticket', '', true);
  return v_res;
end $$;
revoke execute on function public.draw_lots(uuid, text[], uuid) from public, anon;
grant execute on function public.draw_lots(uuid, text[], uuid) to authenticated;

-- Правка ревью задачи 18: неразобранный p_after_tx также раскладывается в
-- ошибку значения вне диапазона (numeric_value_out_of_range), не только в
-- неверный синтаксис текста — обе дают клиенту invalid_cursor/22023. Тело
-- иначе байт-в-байт.
create or replace function public.events_since(p_tournament uuid, p_after_tx text default null,
  p_after_seq bigint default null, p_limit int default 1000, p_after_own_seq bigint default null)
returns table (event_id uuid, tx_id text, seq bigint, own_seq bigint, type text, stage_id uuid,
               unit_id uuid, side smallint, level text, author_person_id uuid,
               on_behalf_of_person_id uuid, source text, payload jsonb,
               supersedes_event_id uuid, effective_at timestamptz, unit_event_no int,
               stage_event_no int, stage_event_no_seen int)
language plpgsql stable security definer set search_path = '' as $$
declare v_after_tx xid8;
begin
  if p_limit is not null and p_limit < 0 then
    raise exception 'invalid_limit' using errcode = '22023';
  end if;
  begin
    v_after_tx := p_after_tx::xid8;
  exception
    when invalid_text_representation or numeric_value_out_of_range then
      raise exception 'invalid_cursor' using errcode = '22023';
  end;
  return query
    select * from nysana_private.events_visible(p_tournament, v_after_tx, p_after_seq,
      pg_snapshot_xmin(pg_current_snapshot()), least(coalesce(p_limit, 1000), 1000),
      p_after_own_seq);
end $$;
revoke execute on function public.events_since(uuid, text, bigint, int, bigint) from public, anon;
grant execute on function public.events_since(uuid, text, bigint, int, bigint) to authenticated;
