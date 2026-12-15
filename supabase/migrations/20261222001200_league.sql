-- nysana:migration expand
-- T23 часть 2: лига на новом движке. Круговой этап (league.round_robin@1)
-- — новый вид этапа round_robin. Каждая лига — своя программа: категория
-- men_top, men_a … men_h (и women_…), «Мужчины — Высшая лига» и т. п.
-- Матчи всего этапа создаются его stage.started (как матчи сетки), тур —
-- match.round, пара — match.position. Счёт — существующие score.* по
-- subject 'round' (раунд = подход матча), итог матча — match.completed.
-- Таблицу лиги считает воркер (proj_standing: total — очки, tiebreak —
-- ЖПС, ТОС, В/Н/П; proj_final_ranking — когда сыграны все матчи).

alter type public.stage_kind add value if not exists 'round_robin';

-- Название категории: пол и лига.
create function nysana_private.league_category_name(p_key text) returns jsonb
language sql immutable set search_path = '' as $$
  select case
    when p_key in ('men', 'women') then
      case p_key
        when 'men' then '{"kk": "Ерлер", "ru": "Мужчины", "en": "Men"}'::jsonb
        else '{"kk": "Әйелдер", "ru": "Женщины", "en": "Women"}'::jsonb end
    else jsonb_build_object(
      'kk', case when p_key like 'men%' then 'Ерлер' else 'Әйелдер' end || ' — '
            || case when p_key like '%_top' then 'Жоғары лига'
                    else upper(right(p_key, 1)) || ' лигасы' end,
      'ru', case when p_key like 'men%' then 'Мужчины' else 'Женщины' end || ' — '
            || case when p_key like '%_top' then 'Высшая лига'
                    else 'Лига ' || upper(right(p_key, 1)) end,
      'en', case when p_key like 'men%' then 'Men' else 'Women' end || ' — '
            || case when p_key like '%_top' then 'Top league'
                    else 'League ' || upper(right(p_key, 1)) end)
  end
$$;
revoke execute on function nysana_private.league_category_name(text) from public;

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
    elsif s.kind = 'round_robin' then
      -- Лига (T23): матчи всего кругового этапа идут в снимке; посева нет.
      -- Каждый матч — main, тур 1..n-1 (n чётное) или 1..n, позиция
      -- 1..⌈n/2⌉, место (тур, позиция) не повторяется, матчей n(n-1)/2.
      -- Что матчи совпадают с расписанием Бергера по порядку entries,
      -- проверяет воркер (ядро): иначе свёртка этапа — error.
      v_size := jsonb_array_length(e.payload -> 'entries');
      if e.payload ? 'seeds'
         or v_size < 2
         or jsonb_typeof(e.payload -> 'matches') is distinct from 'array'
         or jsonb_array_length(e.payload -> 'matches') <> v_size * (v_size - 1) / 2
         or exists (
           select 1 from jsonb_array_elements(e.payload -> 'matches') m
           where m ->> 'kind' <> 'main'
              or (m ->> 'round')::int > case when v_size % 2 = 0 then v_size - 1 else v_size end
              or (m ->> 'position')::int > (v_size + 1) / 2)
         or (select count(distinct (m ->> 'round') || ':' || (m ->> 'position'))
             from jsonb_array_elements(e.payload -> 'matches') m)
            <> jsonb_array_length(e.payload -> 'matches') then
        return ('snapshot_invalid', null)::nysana_private.verdict;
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

create or replace function public.operator_program_add(
  p_tournament uuid, p_preset_key text, p_preset_name jsonb, p_params jsonb, p_category text)
returns uuid language plpgsql security definer set search_path = '' as $$
declare
  v_org uuid; v_cat uuid; v_disc uuid; v_td uuid; v_comp uuid;
  st record;
begin
  perform nysana_private.setup_require_operator();
  select t.org_id into v_org from public.tournament t where t.id = p_tournament;
  if v_org is null then
    perform nysana_private.setup_fail('not_found');
  end if;
  if p_category is null or p_category !~ '^(men|women)(_(top|[a-h]))?$'
     or (p_category ~ '_' and p_params -> 'stages' -> 0 ->> 'format' not like 'league.%')
     or p_preset_key is null or p_preset_key !~ '^[a-z0-9_]{1,40}$'
     or jsonb_typeof(p_params -> 'stages') is distinct from 'array'
     or jsonb_array_length(p_params -> 'stages') = 0 then
    perform nysana_private.setup_fail('bad_program');
  end if;

  select c.id into v_cat from public.category c
  where c.tournament_id = p_tournament and c.key = p_category;
  if v_cat is null then
    insert into public.category (tournament_id, key, name, sex)
    values (p_tournament, p_category,
            nysana_private.league_category_name(p_category),
            case when p_category like 'men%' then 'm' else 'f' end)
    returning id into v_cat;
  end if;

  insert into public.discipline (org_id, key, name, format_key, format_version, params)
  values (v_org, p_preset_key, coalesce(p_preset_name, jsonb_build_object('en', p_preset_key)),
          'altyn_orda.' || p_preset_key, 1, p_params)
  on conflict (org_id, key) do nothing;
  select d.id into v_disc from public.discipline d
  where d.org_id = v_org and d.key = p_preset_key;

  if exists (select 1 from public.competition c
             join public.tournament_discipline td on td.id = c.tournament_discipline_id
             where c.tournament_id = p_tournament and c.category_id = v_cat
               and td.discipline_id = v_disc) then
    perform nysana_private.setup_fail('program_exists');
  end if;

  insert into public.tournament_discipline (tournament_id, discipline_id, params, format_version)
  values (p_tournament, v_disc, p_params, 1) returning id into v_td;
  insert into public.competition (tournament_id, tournament_discipline_id, category_id, kind)
  values (p_tournament, v_td, v_cat, 'individual') returning id into v_comp;
  for st in
    select e.value as spec, e.ordinality::int as seq
    from jsonb_array_elements(p_params -> 'stages') with ordinality e
  loop
    insert into public.stage (competition_id, tournament_id, kind, seq, params, protest_window)
    values (v_comp, p_tournament,
            case when st.spec ->> 'format' like 'qualification.%' then 'qualification'
                 when st.spec ->> 'format' like 'league.%' then 'round_robin'
                 else 'elimination' end::public.stage_kind,
            st.seq, st.spec, st.spec -> 'params' -> 'protest_window');
  end loop;
  return v_comp;
end $$;
revoke execute on function public.operator_program_add(uuid, text, jsonb, jsonb, text) from public, anon;
grant execute on function public.operator_program_add(uuid, text, jsonb, jsonb, text) to authenticated;

insert into public.platform_setting (key, value) values ('schema_version', '"4.27"')
  on conflict (key) do update set value = excluded.value;
