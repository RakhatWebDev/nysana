-- nysana:migration expand
-- Шаги 12–13: сущности этого турнира, ключ единицы, классы целей
-- исправлений, структурные проверки §2.9 (дополнение §5.1, §6.3).

create function nysana_private.stage_class_types() returns text[]
language sql immutable set search_path = '' as $$
  select array['bracket.override', 'seed.swapped', 'entry.status_changed',
               'tie.resolved', 'match.legacy_result']
$$;
revoke execute on function nysana_private.stage_class_types() from public;

create function nysana_private.in_field(p_stage uuid, p_entry uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.stage_field f
                 where f.stage_id = p_stage and f.entry_id = p_entry)
$$;
revoke execute on function nysana_private.in_field(uuid, uuid) from public;

create or replace function nysana_private.ingest_resolve(e public.event_log) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  v_level text;
  s public.stage;
  v_ctx jsonb;
  v_sub jsonb;
  v_entry uuid;
  v_match public.match;
  v_kind text;
  v_seq int;
  v_target public.event_log;
  v_case public.protest_case;
  v_id uuid;
begin
  select r.level into v_level from public.event_type_rule r where r.type = e.type;

  -- только персонал этого турнира (любое окно действия): иначе поле
  -- стало бы оракулом существования людей других турниров
  if e.on_behalf_of_person_id is not null
     and not exists (select 1 from public.staff_assignment a
                     where a.tournament_id = e.tournament_id
                       and a.person_id = e.on_behalf_of_person_id) then
    return jsonb_build_object('stage_id', null, 'reject', 'unknown_entity');
  end if;

  -- уровень турнира
  if v_level = 'tournament' then
    if e.stage_id is not null then
      return jsonb_build_object('stage_id', null, 'level', 'tournament', 'reject', 'unknown_entity');
    end if;
    if e.type in ('rules.approve', 'rules.reapproval_signed') and not exists (
        select 1 from public.tournament_discipline td
        where td.id = (e.payload ->> 'tournament_discipline_id')::uuid
          and td.tournament_id = e.tournament_id) then
      return jsonb_build_object('level', 'tournament', 'reject', 'unknown_entity');
    end if;
    return jsonb_build_object('level', 'tournament');
  end if;

  -- этап только этого турнира: чужой неотличим от несуществующего
  select * into s from public.stage st
  where st.id = e.stage_id and st.tournament_id = e.tournament_id;
  if not found then
    return jsonb_build_object('stage_id', null, 'reject', 'unknown_entity');
  end if;
  v_ctx := jsonb_build_object('stage_id', s.id, 'stage_kind', s.kind);

  -- исправления: уровень и единица — от цели
  if e.type in ('score.corrected', 'score.voided') then
    select * into v_target from public.event_log l
    where l.event_id = e.supersedes_event_id and l.tournament_id = e.tournament_id;
    if not found then
      return v_ctx || '{"level": "stage", "reject": "supersedes_target_unknown"}';
    end if;
    if v_target.ingest_status = 'rejected' then
      return v_ctx || '{"level": "stage", "reject": "supersedes_target_rejected"}';
    end if;
    if v_target.stage_id is distinct from s.id then
      return v_ctx || '{"level": "stage", "reject": "supersedes_target_other_stage"}';
    end if;
    v_ctx := v_ctx || jsonb_build_object(
      'target_event_id', v_target.event_id, 'target_type', v_target.type,
      'target_level', v_target.level, 'target_author_person_id', v_target.author_person_id,
      'target_unit_id', v_target.unit_id);
    if v_target.type in ('score.entered', 'score.submitted', 'score.corrected')
       or (v_target.type = 'score.voided' and v_target.level = 'unit') then
      return v_ctx || jsonb_build_object('level', 'unit', 'unit_id', v_target.unit_id,
        'side', v_target.side);
    end if;
    if v_target.type in ('match.completed', 'shootoff.measured', 'shootoff.judged')
       or (v_target.type = 'score.voided' and v_target.level = 'match') then
      if e.type = 'score.corrected' then
        return v_ctx || '{"level": "match", "reject": "supersedes_target_invalid"}';
      end if;
      return v_ctx || jsonb_build_object('level', 'match', 'unit_id', v_target.unit_id);
    end if;
    if v_target.type = any (nysana_private.stage_class_types()) then
      if e.type = 'score.corrected' then
        return v_ctx || '{"level": "stage", "reject": "supersedes_target_invalid"}';
      end if;
      return v_ctx || '{"level": "stage"}';
    end if;
    if v_target.type = 'score.voided' and v_target.level = 'stage' then
      if e.type = 'score.corrected' then
        return v_ctx || '{"level": "stage", "reject": "correct_of_stage_annulment"}';
      end if;
      return v_ctx || '{"level": "stage"}';
    end if;
    return v_ctx || '{"level": "stage", "reject": "supersedes_target_invalid"}';
  end if;

  -- события по subject (§5.1 дополнения)
  if e.payload ? 'subject' then
    v_sub := e.payload -> 'subject';
    v_entry := (v_sub ->> 'entry_id')::uuid;
    if s.started_at is null then
      return v_ctx || '{"level": "unit", "reject": "stage_not_started"}';
    end if;
    if not nysana_private.in_field(s.id, v_entry) then
      return v_ctx || '{"level": "unit", "reject": "not_in_stage_field"}';
    end if;
    if v_sub ->> 'subject' = 'end' then
      if s.kind <> 'qualification' then
        return v_ctx || '{"level": "unit", "reject": "unknown_entity"}';
      end if;
      v_seq := (v_sub ->> 'end')::int;
      select u.id into v_id from public.result_unit u
      where u.kind = 'end' and u.stage_id = s.id and u.entry_id = v_entry and u.seq = v_seq;
      v_ctx := v_ctx || jsonb_build_object('level', 'unit', 'unit_kind', 'end',
        'unit_seq', v_seq, 'unit_entry_id', v_entry, 'side', 1, 'entry_id', v_entry,
        'unit_id', v_id);
    else
      select * into v_match from public.match m
      where m.id = (v_sub ->> 'match_id')::uuid and m.stage_id = s.id;
      if not found then
        return v_ctx || '{"level": "unit", "reject": "unknown_entity"}';
      end if;
      v_kind := v_sub ->> 'subject';
      v_seq := coalesce((v_sub ->> 'round')::int, (v_sub ->> 'phase')::int);
      select u.id into v_id from public.result_unit u
      where u.match_id = v_match.id and u.kind = v_kind::public.unit_kind and u.seq = v_seq;
      v_ctx := v_ctx || jsonb_build_object('level', 'unit', 'unit_kind', v_kind,
        'unit_seq', v_seq, 'match_id', v_match.id, 'side', (v_sub ->> 'side')::int,
        'entry_id', v_entry, 'unit_id', v_id);
    end if;
    if e.type = 'protest.filed' then
      v_ctx := v_ctx || jsonb_build_object('protest_id', e.payload ->> 'protest_id');
    end if;
    return v_ctx;
  end if;

  -- события уровня матча
  if e.type in ('match.completed', 'shootoff.measured', 'shootoff.judged') then
    if s.started_at is null then
      return v_ctx || '{"level": "match", "reject": "stage_not_started"}';
    end if;
    select * into v_match from public.match m
    where m.id = (e.payload ->> 'match_id')::uuid and m.stage_id = s.id;
    if not found then
      return v_ctx || '{"level": "match", "reject": "unknown_entity"}';
    end if;
    if e.type = 'shootoff.measured'
       and not nysana_private.in_field(s.id, (e.payload ->> 'entry_id')::uuid) then
      return v_ctx || '{"level": "match", "reject": "not_in_stage_field"}';
    end if;
    select u.id into v_id from public.result_unit u
    where u.match_id = v_match.id and u.kind = 'match' and u.seq = 0;
    return v_ctx || jsonb_build_object('level', 'match', 'unit_kind', 'match',
      'unit_seq', 0, 'match_id', v_match.id, 'unit_id', v_id);
  end if;

  -- решения по протесту
  if e.type in ('protest.decision_signed', 'protest.legacy_decided') then
    select * into v_case from public.protest_case c
    where c.id = (e.payload ->> 'protest_id')::uuid and c.tournament_id = e.tournament_id;
    if not found or v_case.stage_id <> s.id then
      return v_ctx || '{"level": "unit", "reject": "unknown_entity"}';
    end if;
    return v_ctx || jsonb_build_object('level', 'unit', 'unit_id', v_case.unit_id,
      'side', v_case.side, 'protest_id', v_case.id);
  end if;

  -- уровень этапа
  v_ctx := v_ctx || '{"level": "stage"}';
  if e.type in ('entry.status_changed', 'target.reassigned') then
    if s.started_at is null then
      return v_ctx || '{"reject": "stage_not_started"}';
    end if;
    if not nysana_private.in_field(s.id, (e.payload ->> 'entry_id')::uuid) then
      return v_ctx || '{"reject": "not_in_stage_field"}';
    end if;
  elsif e.type in ('bracket.override', 'match.legacy_result') then
    if s.started_at is null then
      return v_ctx || '{"reject": "stage_not_started"}';
    end if;
    if not exists (select 1 from public.match m
                   where m.id = (e.payload ->> 'match_id')::uuid and m.stage_id = s.id) then
      return v_ctx || '{"reject": "unknown_entity"}';
    end if;
    v_entry := coalesce(e.payload ->> 'entry_id', e.payload ->> 'winner_entry_id')::uuid;
    if v_entry is not null and not nysana_private.in_field(s.id, v_entry) then
      return v_ctx || '{"reject": "not_in_stage_field"}';
    end if;
  elsif e.type = 'tie.resolved' then
    if exists (
        select 1
        from jsonb_array_elements(e.payload -> 'groups') g,
             lateral (select jsonb_array_elements_text(g -> 'members') x
                      union all select jsonb_array_elements_text(g -> 'order')
                      union all select jsonb_array_elements(coalesce(g -> 'shootoff_scores', '[]')) ->> 'entry_id') ids
        where not nysana_private.in_field(s.id, ids.x::uuid)) then
      return v_ctx || '{"reject": "not_in_stage_field"}';
    end if;
  end if;
  return v_ctx;
end $$;
revoke execute on function nysana_private.ingest_resolve(public.event_log) from public;

create or replace function nysana_private.ingest_structure(e public.event_log, ctx jsonb) returns text
language plpgsql security definer set search_path = '' as $$
declare
  g jsonb;
  v_size int;
  v_members text[];
  v_order text[];
  v_scores text[];
begin
  if e.type = 'tie.resolved' then
    for g in select value from jsonb_array_elements(e.payload -> 'groups') loop
      select array_agg(x order by x) into v_members from jsonb_array_elements_text(g -> 'members') x;
      select array_agg(x order by x) into v_order from jsonb_array_elements_text(g -> 'order') x;
      if v_members is distinct from v_order
         or cardinality(v_members) <> (select count(distinct x) from unnest(v_members) x) then
        return 'tie_order_not_permutation';
      end if;
      if g ? 'shootoff_scores' then
        select array_agg(x ->> 'entry_id' order by x ->> 'entry_id') into v_scores
        from jsonb_array_elements(g -> 'shootoff_scores') x;
        if g ->> 'method' <> 'shootoff' or v_scores is distinct from v_members then
          return 'tie_shootoff_scores_invalid';
        end if;
      end if;
      if g ->> 'method' = 'draw' and not exists (
          select 1 from public.draw_ticket t
          where t.token::text = current_setting('nysana.draw_ticket', true)
            and t.tx_id = pg_current_xact_id()) then
        return 'draw_outside_draw_lots';
      end if;
    end loop;
  elsif e.type = 'seed.swapped' then
    select st.bracket_size into v_size from public.stage st where st.id = e.stage_id;
    if v_size is null or (e.payload ->> 'seed_a')::int > v_size
       or (e.payload ->> 'seed_b')::int > v_size then
      return 'seed_out_of_range';
    end if;
  elsif e.type = 'quarantine.resolved' then
    -- нужен event_ids или непустой filter (пустой filter разрешил бы весь карантин)
    if not (coalesce(e.payload ? 'event_ids', false)
            or coalesce(e.payload -> 'filter', '{}'::jsonb) <> '{}'::jsonb) then
      return 'quarantine_selector_invalid';
    end if;
    if (e.payload #>> '{filter,client_seq_from}')::bigint
       > (e.payload #>> '{filter,client_seq_to}')::bigint then
      return 'quarantine_selector_invalid';
    end if;
  elsif e.type = 'rules.reapproval_signed' then
    if (e.payload ->> 'to_version')::int <= (e.payload ->> 'from_version')::int then
      return 'reapproval_version_order';
    end if;
  end if;
  return null;
end $$;
revoke execute on function nysana_private.ingest_structure(public.event_log, jsonb) from public;
