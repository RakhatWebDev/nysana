-- nysana:migration expand
-- Шаги 14–15: аренда и права (§2.2, §2.8, дополнение §4.2, §5.2).

create function nysana_private.event_areas(e public.event_log, ctx jsonb) returns jsonb[]
language plpgsql stable security definer set search_path = '' as $$
declare
  v_entries uuid[];
  v_unit uuid := (ctx ->> 'unit_id')::uuid;
  v_match uuid;
begin
  if ctx ->> 'level' = 'tournament' then
    return array[case when e.payload ? 'tournament_discipline_id'
      then jsonb_build_object('tournament_discipline_id', e.payload ->> 'tournament_discipline_id')
      else '{}'::jsonb end];
  end if;
  if ctx ? 'entry_id' then
    v_entries := array[(ctx ->> 'entry_id')::uuid];
  elsif v_unit is not null and ctx ? 'side' and ctx ->> 'side' is not null then
    select array[s.entry_id] into v_entries from public.result_unit_side s
    where s.unit_id = v_unit and s.side = (ctx ->> 'side')::smallint;
  elsif ctx ->> 'level' = 'match' then
    v_match := coalesce((ctx ->> 'match_id')::uuid,
      (select u.match_id from public.result_unit u where u.id = v_unit));
    if e.payload ? 'entry_id' then
      v_entries := array[(e.payload ->> 'entry_id')::uuid];
    else
      select array_agg(distinct x) into v_entries from (
        select s.entry_id x from public.result_unit_side s
        join public.result_unit u on u.id = s.unit_id where u.match_id = v_match
        union
        select unnest(array[p.entry1, p.entry2]) from public.proj_match p where p.match_id = v_match
      ) q where x is not null;
    end if;
  elsif coalesce(e.payload ->> 'entry_id', e.payload ->> 'winner_entry_id') is not null then
    v_entries := array[coalesce(e.payload ->> 'entry_id', e.payload ->> 'winner_entry_id')::uuid];
  end if;
  if v_entries is null or cardinality(v_entries) = 0 then
    return array[nysana_private.area_of(e.stage_id, null)];
  end if;
  return array(select nysana_private.area_of(e.stage_id, x) from unnest(v_entries) x);
end $$;
revoke execute on function nysana_private.event_areas(public.event_log, jsonb) from public;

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
  v_perms public.permission[] := nysana_private.required_perms(e, ctx);
  v_ok boolean;
begin
  select exists (
    select 1 from unnest(v_areas) a, unnest(v_perms) p
    where nysana_private.has_perm_person(e.tournament_id, e.author_person_id, p, a,
                                         e.server_received_at))
  into v_ok;
  if e.lease_id is not null then
    if not exists (select 1 from unnest(v_areas) a
                   where nysana_private.scope_covers(p_lease.scope, a)) then
      return ('outside_lease', null)::nysana_private.verdict;
    end if;
    if not v_ok then
      return (null, 'outside_assignment')::nysana_private.verdict;
    end if;
  elsif not v_ok then
    return ('no_permission', null)::nysana_private.verdict;
  end if;
  return (null, null)::nysana_private.verdict;
end $$;
revoke execute on function nysana_private.ingest_authorize(public.event_log, jsonb, public.scoring_lease) from public;
