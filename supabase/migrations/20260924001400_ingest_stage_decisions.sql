-- nysana:migration expand
-- stage.started (снимок, сетка, сверка посева — дополнение §6.5) и решения этапа.

create function nysana_private.bracket_snapshot_ok(e public.event_log) returns boolean
language plpgsql stable security definer set search_path = '' as $$
declare
  v_size int := jsonb_array_length(coalesce(e.payload -> 'seeds', '[]'));
  v_rounds int := 0;
  v_matches jsonb := coalesce(e.payload -> 'matches', '[]');
begin
  if v_size < 2 or (v_size & (v_size - 1)) <> 0 then
    return false;
  end if;
  while (1 << v_rounds) < v_size loop
    v_rounds := v_rounds + 1;
  end loop;
  if (select count(*) from jsonb_array_elements(v_matches) m where m ->> 'kind' = 'main') <> v_size - 1
     or (select count(*) from jsonb_array_elements(v_matches) m
         where m ->> 'kind' = 'third') > least(v_size / 4, 1) then
    return false;
  end if;
  if exists (
      select 1 from jsonb_array_elements(v_matches) m
      where (m ->> 'round')::int > v_rounds
         or (m ->> 'position')::int > (v_size >> (m ->> 'round')::int)
         or (m ->> 'kind' = 'third' and ((m ->> 'round')::int <> v_rounds or (m ->> 'position')::int <> 1))) then
    return false;
  end if;
  if exists (
      select 1 from jsonb_array_elements(v_matches) m
      group by m ->> 'kind', m ->> 'round', m ->> 'position' having count(*) > 1) then
    return false;
  end if;
  if (select count(distinct m ->> 'match_id') from jsonb_array_elements(v_matches) m)
     <> jsonb_array_length(v_matches) then
    return false;
  end if;
  if exists (select 1 from public.match mm
             where mm.id in (select (m ->> 'match_id')::uuid from jsonb_array_elements(v_matches) m)) then
    return false;
  end if;
  if exists (
      select 1 from jsonb_array_elements_text(e.payload -> 'seeds') sd
      where sd is not null group by sd having count(*) > 1) then
    return false;
  end if;
  if exists (
      select 1 from jsonb_array_elements_text(e.payload -> 'seeds') sd
      where sd is not null and sd not in (
        select x ->> 'entry_id' from jsonb_array_elements(e.payload -> 'entries') x)) then
    return false;
  end if;
  return true;
end $$;
revoke execute on function nysana_private.bracket_snapshot_ok(public.event_log) from public;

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
  return (null, null)::nysana_private.verdict;
end $$;
revoke execute on function nysana_private.cond_stage_decisions(public.event_log, jsonb) from public;

create or replace function nysana_private.apply_stage_decisions(e public.event_log, ctx jsonb)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if e.type = 'stage.started' then
    -- места этапа = места снимка: заявки вне снимка или без места теряют
    -- место (иначе отложенный target_assignment_place_key упал бы при
    -- фиксации). freeze_after_start пропускает: глубина триггеров > 1.
    delete from public.target_assignment ta
    where ta.stage_id = e.stage_id
      and not exists (
        select 1 from jsonb_array_elements(e.payload -> 'entries') x
        where (x ->> 'entry_id')::uuid = ta.entry_id and x ? 'target_no' and x ? 'position');
    insert into public.target_assignment (entry_id, stage_id, tournament_id, target_no, position)
    select (x ->> 'entry_id')::uuid, e.stage_id, e.tournament_id, (x ->> 'target_no')::int, x ->> 'position'
    from jsonb_array_elements(e.payload -> 'entries') x
    where x ? 'target_no' and x ? 'position'
    on conflict (entry_id, stage_id)
      do update set target_no = excluded.target_no, position = excluded.position;
    insert into public.stage_field (stage_id, entry_id, tournament_id)
    select e.stage_id, (x ->> 'entry_id')::uuid, e.tournament_id
    from jsonb_array_elements(e.payload -> 'entries') x;
    insert into public.match (id, stage_id, tournament_id, kind, round, position)
    select (m ->> 'match_id')::uuid, e.stage_id, e.tournament_id, m ->> 'kind',
           (m ->> 'round')::int, (m ->> 'position')::int
    from jsonb_array_elements(coalesce(e.payload -> 'matches', '[]')) m;
    update public.stage
    set started_at = e.effective_at,
        bracket_size = case when kind = 'elimination'
                            then jsonb_array_length(e.payload -> 'seeds') end
    where id = e.stage_id;
  elsif e.type = 'target.reassigned' then
    insert into public.target_assignment (entry_id, stage_id, tournament_id, target_no, position)
    values ((e.payload ->> 'entry_id')::uuid, e.stage_id, e.tournament_id,
            (e.payload ->> 'target_no')::int, e.payload ->> 'position')
    on conflict (entry_id, stage_id)
      do update set target_no = excluded.target_no, position = excluded.position;
  end if;
end $$;
revoke execute on function nysana_private.apply_stage_decisions(public.event_log, jsonb) from public;
