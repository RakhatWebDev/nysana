-- nysana:migration expand
-- Шаги 14–15: аренда и права (§2.2, §2.8, дополнение §4.2, §5.2).

-- Заявки матча, известные серверу: стороны единиц матча и проекция матча.
create function nysana_private.match_entries(p_match uuid) returns uuid[]
language sql stable security definer set search_path = '' as $$
  select coalesce(array_agg(distinct x), '{}') from (
    select s.entry_id x from public.result_unit_side s
    join public.result_unit u on u.id = s.unit_id where u.match_id = p_match
    union
    select unnest(array[p.entry1, p.entry2]) from public.proj_match p where p.match_id = p_match
  ) q where x is not null
$$;
revoke execute on function nysana_private.match_entries(uuid) from public;

-- Заявка стороны матча, известная серверу: проекция матча по номеру стороны,
-- иначе строка этой стороны в единицах матча (сначала единица уровня матча).
create function nysana_private.match_side_entry(p_match uuid, p_side int) returns uuid
language sql stable security definer set search_path = '' as $$
  select coalesce(
    (select case p_side when 1 then p.entry1 when 2 then p.entry2 end
     from public.proj_match p where p.match_id = p_match),
    (select s.entry_id from public.result_unit_side s
     join public.result_unit u on u.id = s.unit_id
     where u.match_id = p_match and s.side = p_side
     order by u.kind = 'match' desc, u.seq, u.id limit 1))
$$;
revoke execute on function nysana_private.match_side_entry(uuid, int) from public;

-- Заявка стороны, известная серверу: строка стороны самой единицы события,
-- иначе проекция матча, иначе строки других единиц матча.
create function nysana_private.side_entry(p_unit uuid, p_match uuid, p_side int) returns uuid
language sql stable security definer set search_path = '' as $$
  select coalesce(
    (select s.entry_id from public.result_unit_side s
     where s.unit_id = p_unit and s.side = p_side),
    nysana_private.match_side_entry(coalesce(p_match,
      (select u.match_id from public.result_unit u where u.id = p_unit)), p_side))
$$;
revoke execute on function nysana_private.side_entry(uuid, uuid, int) from public;

-- Области-кандидаты: право или аренда подходят, если покрыта хоть одна.
-- Пустой массив — заявка события не из матча: не покрывается ничем.
create function nysana_private.event_areas(e public.event_log, ctx jsonb) returns jsonb[]
language plpgsql stable security definer set search_path = '' as $$
declare
  v_entries uuid[];
  v_unit uuid := (ctx ->> 'unit_id')::uuid;
  v_match uuid := (ctx ->> 'match_id')::uuid;
  v_known uuid[];
  v_claimed uuid;
  v_side_known uuid;
begin
  if ctx ->> 'level' = 'tournament' then
    return array[case when e.payload ? 'tournament_discipline_id'
      then jsonb_build_object('tournament_discipline_id', e.payload ->> 'tournament_discipline_id')
      else '{}'::jsonb end];
  end if;
  if ctx ->> 'side' is not null then
    -- сторона: заявленная заявка, иначе известная серверу;
    -- известная серверу проверяется ещё и в event_bound_areas
    v_entries := array[coalesce((ctx ->> 'entry_id')::uuid,
      nysana_private.side_entry(v_unit, v_match, (ctx ->> 'side')::int))];
  elsif ctx ->> 'level' = 'match' then
    v_match := coalesce(v_match,
      (select u.match_id from public.result_unit u where u.id = v_unit));
    v_known := nysana_private.match_entries(v_match);
    v_claimed := (e.payload ->> 'entry_id')::uuid;
    if v_claimed is not null and e.payload ? 'side' then
      -- заявка названной стороны (shootoff.measured): если сторона известна
      -- серверу, заявленная должна совпасть с ней
      v_side_known := nysana_private.side_entry(v_unit, v_match, (e.payload ->> 'side')::int);
      if v_side_known is not null and v_claimed <> v_side_known then
        return '{}'::jsonb[];
      end if;
      v_entries := array[v_claimed];
    elsif v_claimed is not null then
      if cardinality(v_known) > 0 and not v_claimed = any (v_known) then
        return '{}'::jsonb[];
      end if;
      v_entries := array[v_claimed];
    else
      v_entries := v_known;
    end if;
  elsif coalesce(e.payload ->> 'entry_id', e.payload ->> 'winner_entry_id') is not null then
    v_entries := array[coalesce(e.payload ->> 'entry_id', e.payload ->> 'winner_entry_id')::uuid];
  end if;
  v_entries := array_remove(v_entries, null);
  if v_entries is null or cardinality(v_entries) = 0 then
    return array[nysana_private.area_of(e.stage_id, null)];
  end if;
  return array(select nysana_private.area_of(e.stage_id, x) from unnest(v_entries) x);
end $$;
revoke execute on function nysana_private.event_areas(public.event_log, jsonb) from public;

-- Области, которые должны быть покрыты все (вдобавок к одной из event_areas):
-- для стороны — заявка стороны, известная серверу, какой бы ни была заявленная.
create function nysana_private.event_bound_areas(e public.event_log, ctx jsonb) returns jsonb[]
language plpgsql stable security definer set search_path = '' as $$
declare v_known uuid;
begin
  if ctx ->> 'level' = 'tournament' or ctx ->> 'side' is null then
    return '{}'::jsonb[];
  end if;
  v_known := nysana_private.side_entry((ctx ->> 'unit_id')::uuid,
    (ctx ->> 'match_id')::uuid, (ctx ->> 'side')::int);
  if v_known is null then
    return '{}'::jsonb[];
  end if;
  return array[nysana_private.area_of(e.stage_id, v_known)];
end $$;
revoke execute on function nysana_private.event_bound_areas(public.event_log, jsonb) from public;

-- Есть ли у лица на момент p_at одно из прав, покрывающее хоть одну из p_any и все p_all.
create function nysana_private.perm_covers(
  p_tournament uuid, p_person uuid, p_perms public.permission[],
  p_any jsonb[], p_all jsonb[], p_at timestamptz)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from unnest(p_perms) p
    where exists (select 1 from unnest(p_any) a
                  where nysana_private.has_perm_person(p_tournament, p_person, p, a, p_at))
      and not exists (select 1 from unnest(p_all) b
                      where not nysana_private.has_perm_person(p_tournament, p_person, p, b, p_at)))
$$;
revoke execute on function
  nysana_private.perm_covers(uuid, uuid, public.permission[], jsonb[], jsonb[], timestamptz)
  from public;

create function nysana_private.required_perms(e public.event_log, ctx jsonb)
returns public.permission[] language plpgsql stable security definer set search_path = '' as $$
declare r public.event_type_rule;
begin
  select * into r from public.event_type_rule t where t.type = e.type;
  if e.type in ('score.entered', 'score.submitted') then
    return case when e.on_behalf_of_person_id is not null
      then array['score.enter_on_behalf']::public.permission[]
      else array['score.write']::public.permission[] end;
  end if;
  if e.type = 'match.completed' then
    return array['score.write', 'score.correct']::public.permission[];
  end if;
  if e.type in ('score.corrected', 'score.voided') then
    if ctx ->> 'level' <> 'stage'
       and (ctx ->> 'target_author_person_id')::uuid = e.author_person_id
       and (ctx ->> 'level' = 'match' or exists (
         select 1 from public.result_unit_side s
         where s.unit_id = (ctx ->> 'unit_id')::uuid and s.side = (ctx ->> 'side')::smallint
           and s.authority_state in ('entered', 'submitted'))) then
      return array['score.write', 'score.correct']::public.permission[];
    end if;
    return array['score.correct']::public.permission[];
  end if;
  return array[r.permission];
end $$;
revoke execute on function nysana_private.required_perms(public.event_log, jsonb) from public;

create or replace function nysana_private.ingest_authorize(
  e public.event_log, ctx jsonb, p_lease public.scoring_lease)
returns nysana_private.verdict
language plpgsql stable security definer set search_path = '' as $$
declare
  v_areas jsonb[] := nysana_private.event_areas(e, ctx);
  v_bound jsonb[] := nysana_private.event_bound_areas(e, ctx);
  v_perms public.permission[] := nysana_private.required_perms(e, ctx);
  v_ok boolean := nysana_private.perm_covers(e.tournament_id, e.author_person_id,
    v_perms, v_areas, v_bound, e.server_received_at);
begin
  if e.lease_id is null then
    return case when v_ok then (null, null)::nysana_private.verdict
                else ('no_permission', null)::nysana_private.verdict end;
  end if;
  if not exists (select 1 from unnest(v_areas) a
                 where nysana_private.scope_covers(p_lease.scope, a))
     or exists (select 1 from unnest(v_bound) b
                where not nysana_private.scope_covers(p_lease.scope, b)) then
    return ('outside_lease', null)::nysana_private.verdict;
  end if;
  if v_ok then
    return (null, null)::nysana_private.verdict;
  end if;
  -- карантин, только если право было у автора при выдаче аренды
  if nysana_private.perm_covers(e.tournament_id, e.author_person_id,
       v_perms, v_areas, v_bound, p_lease.issued_at) then
    return (null, 'outside_assignment')::nysana_private.verdict;
  end if;
  return ('no_permission', null)::nysana_private.verdict;
end $$;
revoke execute on function nysana_private.ingest_authorize(public.event_log, jsonb, public.scoring_lease) from public;
