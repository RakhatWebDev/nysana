-- nysana:migration expand
-- T22 часть 4: сетка на своём движке. Сетку строит пульт главного судьи
-- (stage.started этапа elimination с посевом квалификации и матчами), матчи
-- вводят судьи сетки — назначенные на всю программу (без номеров мишеней):
-- судья сам выбирает матч, как в лиге ALTYN ORDA. Здесь — назначение такого
-- судьи и чтение сетки для пульта и приложения судьи.

-- Судья без мишеней — на всю программу (квалификация и сетка).
create or replace function public.operator_staff_assign(
  p_tournament uuid, p_person uuid, p_role text,
  p_competition uuid default null, p_targets int[] default null)
returns uuid language plpgsql security definer set search_path = '' as $$
declare v_role uuid; v_scope jsonb := '{}'; v_td uuid; v_cat uuid; v_max int; v_id uuid;
begin
  perform nysana_private.setup_require_operator();
  if not exists (select 1 from public.tournament t where t.id = p_tournament)
     or not exists (select 1 from public.person p where p.id = p_person and p.merged_into is null) then
    perform nysana_private.setup_fail('not_found');
  end if;
  if p_role is null or p_role not in ('director', 'technical_delegate', 'head_judge', 'judge', 'secretary') then
    perform nysana_private.setup_fail('bad_role');
  end if;
  select r.id into v_role from public.role r where r.org_id is null and r.key = p_role;
  if p_role = 'judge' then
    if p_competition is null then
      perform nysana_private.setup_fail('judge_scope_required');
    end if;
    select c.tournament_discipline_id, c.category_id into v_td, v_cat
    from public.competition c where c.id = p_competition and c.tournament_id = p_tournament;
    if v_td is null then
      perform nysana_private.setup_fail('not_found');
    end if;
    v_scope := jsonb_build_object(
      'disciplines', jsonb_build_array(v_td), 'categories', jsonb_build_array(v_cat));
    if coalesce(cardinality(p_targets), 0) > 0 then
      select max(ta.target_no) into v_max from public.target_assignment ta
      where ta.stage_id = nysana_private.setup_qualification(p_competition);
      if exists (select 1 from unnest(p_targets) n where n is null or n < 1 or n > coalesce(v_max, 0)) then
        perform nysana_private.setup_fail('bad_targets');
      end if;
      v_scope := v_scope || jsonb_build_object(
        'targets', (select jsonb_agg(distinct n order by n) from unnest(p_targets) n));
    end if;
  end if;
  insert into public.staff_assignment (tournament_id, person_id, role_id, scope, granted_by)
  values (p_tournament, p_person, v_role, v_scope, auth.uid())
  returning id into v_id;
  return v_id;
end $$;

-- Сетка этапа: состояние этапа и матчи с участниками и счётом воркера.
-- Вызывается только из функций, проверяющих доступ.
create function nysana_private.bracket_view(p_stage uuid, p_locale text)
returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'stage_id', s.id, 'lifecycle', s.lifecycle, 'seq', s.seq,
    'started_at', s.started_at, 'scoring_closed_at', s.scoring_closed_at,
    'phase', case when s.started_at is null then 'waiting'
                  when s.scoring_closed_at is not null or s.lifecycle <> 'open' then 'closed'
                  else 'scoring' end,
    'size', s.bracket_size, 'params', s.params,
    'flags', coalesce(to_jsonb(ps.flags), '[]'::jsonb), 'error', ps.error,
    'computed', ps.stage_id is not null,
    'protest_deadline', (select max(ru.protest_deadline) from public.result_unit ru where ru.stage_id = s.id),
    'matches', coalesce((
      select jsonb_agg(jsonb_build_object(
        'match_id', m.id, 'kind', m.kind, 'round', m.round, 'position', m.position,
        'entry1', pm.entry1, 'entry2', pm.entry2,
        'name1', (select public.person_display_name(em.person_id, p_locale)
                  from public.entry_member em where em.entry_id = pm.entry1 limit 1),
        'name2', (select public.person_display_name(em.person_id, p_locale)
                  from public.entry_member em where em.entry_id = pm.entry2 limit 1),
        'status', coalesce(pm.status, 'pending'), 'winner_entry', pm.winner_entry,
        'state', pm.state)
        order by m.kind, m.round, m.position)
      from public.match m
      left join public.proj_match pm on pm.match_id = m.id
      where m.stage_id = s.id), '[]'::jsonb))
  from public.stage s
  left join public.proj_stage_status ps on ps.stage_id = s.id
  where s.id = p_stage
$$;
revoke execute on function nysana_private.bracket_view(uuid, text) from public;

create or replace function public.console_competition(p_competition uuid, p_locale text default 'ru')
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  c public.competition;
  td public.tournament_discipline;
  v_q uuid;
  v_perms text[];
begin
  select * into c from public.competition where id = p_competition;
  if c.id is null then
    raise exception 'not_found' using errcode = '22023';
  end if;
  if not nysana_private.is_platform_operator()
     and cardinality(nysana_private.console_my_roles(c.tournament_id)) = 0 then
    raise exception 'not_authorized' using errcode = '42501';
  end if;
  select * into td from public.tournament_discipline where id = c.tournament_discipline_id;
  select s.id into v_q from public.stage s
  where s.competition_id = c.id and s.kind = 'qualification' order by s.seq limit 1;
  select coalesce(array_agg(distinct p order by p), '{}') into v_perms
  from public.staff_assignment a
  join public.role r on r.id = a.role_id
  join public.app_user u on u.person_id = a.person_id and u.id = auth.uid()
  cross join lateral unnest(r.permissions) p
  where a.tournament_id = c.tournament_id
    and a.valid_from <= now() and (a.valid_to is null or a.valid_to > now());
  return jsonb_build_object(
    'competition_id', c.id,
    'tournament_id', c.tournament_id,
    'tournament_name', (select t.name from public.tournament t where t.id = c.tournament_id),
    'preset_name', (select d.name from public.discipline d where d.id = td.discipline_id),
    'category', (select cat.key from public.category cat where cat.id = c.category_id),
    'permissions', to_jsonb(v_perms),
    'rules', jsonb_build_object(
      'tournament_discipline_id', td.id,
      'validated_hash', td.params_validated_hash,
      'approved', td.approved_event_id is not null,
      'errors', td.params_errors),
    'stages', coalesce((
      select jsonb_agg(jsonb_build_object(
        'stage_id', s.id, 'kind', s.kind, 'seq', s.seq, 'lifecycle', s.lifecycle,
        'started_at', s.started_at, 'scoring_closed_at', s.scoring_closed_at, 'params', s.params,
        'flags', coalesce(to_jsonb(ps.flags), '[]'::jsonb), 'error', ps.error,
        'computed', ps.stage_id is not null)
        order by s.seq)
      from public.stage s
      left join public.proj_stage_status ps on ps.stage_id = s.id
      where s.competition_id = c.id), '[]'::jsonb),
    'qualification', jsonb_build_object(
      'stage_id', v_q,
      'entries', coalesce((
        select jsonb_agg(jsonb_build_object(
          'entry_id', e.id, 'nysana_no', p.nysana_no,
          'name', public.person_display_name(p.id, p_locale),
          'target_no', ta.target_no, 'position', ta.position,
          'ends_entered', (select count(*) from public.result_unit ru
                           where ru.stage_id = v_q and ru.entry_id = e.id and ru.kind = 'end'),
          'ends_submitted', (select count(*) from public.result_unit ru
                             where ru.stage_id = v_q and ru.entry_id = e.id and ru.kind = 'end'
                               and ru.authority_state in ('submitted', 'confirmed')),
          'total', st.total, 'rank', st.rank, 'tie_group', st.tie_group, 'seed', st.seed)
          order by ta.target_no nulls last, ta.position, p.nysana_no)
        from public.entry e
        join public.entry_member m on m.entry_id = e.id
        join public.person p on p.id = m.person_id
        left join public.target_assignment ta on ta.entry_id = e.id and ta.stage_id = v_q
        left join public.proj_standing st on st.entry_id = e.id and st.stage_id = v_q
        where e.competition_id = c.id), '[]'::jsonb)),
    -- Проверку этапа сервер принимает только после окон протестов (§2.5).
    'protest_deadline', (
      select max(ru.protest_deadline) from public.result_unit ru where ru.stage_id = v_q),
    'bracket', (
      select nysana_private.bracket_view(s.id, p_locale) from public.stage s
      where s.competition_id = c.id and s.kind = 'elimination' order by s.seq limit 1),
    'quarantined', (
      select count(*) from public.event_log ev
      join public.stage s on s.id = ev.stage_id and s.competition_id = c.id
      where ev.ingest_status = 'quarantined'
        and not exists (select 1 from public.quarantine_outcome q where q.event_id = ev.event_id)));
end $$;
revoke execute on function public.console_competition(uuid, text) from public, anon;
grant execute on function public.console_competition(uuid, text) to authenticated;

create or replace function public.judge_work(p_locale text default 'ru')
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_person uuid;
begin
  if auth.uid() is null then
    raise exception 'not_authorized' using errcode = '42501';
  end if;
  select u.person_id into v_person from public.app_user u where u.id = auth.uid();
  if v_person is null then
    return '[]'::jsonb;
  end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'assignment_id', a.id,
      'tournament_id', t.id, 'tournament_slug', t.slug, 'tournament_name', t.name,
      'starts_on', t.starts_on,
      'scope', a.scope,
      'targets', coalesce(a.scope -> 'targets', '[]'::jsonb),
      'competitions', coalesce((
        select jsonb_agg(jsonb_build_object(
          'competition_id', c.id, 'preset_name', d.name, 'category', cat.key,
          'category_name', cat.name,
          'stage_id', q.id, 'lifecycle', q.lifecycle,
          -- Ввод открыт между stage.started и stage.scoring_closed.
          'phase', case when q.id is null or q.started_at is null then 'waiting'
                        when q.scoring_closed_at is not null or q.lifecycle <> 'open' then 'closed'
                        else 'scoring' end,
          'params', coalesce(td.params #> '{stages,0,params}', '{}'::jsonb),
          'bracket', (
            select nysana_private.bracket_view(s.id, p_locale) from public.stage s
            where s.competition_id = c.id and s.kind = 'elimination' order by s.seq limit 1),
          'entries', coalesce((
            select jsonb_agg(jsonb_build_object(
              'entry_id', e.id, 'nysana_no', p.nysana_no,
              'name', public.person_display_name(p.id, p_locale),
              'target_no', ta.target_no, 'position', ta.position)
              order by ta.target_no, ta.position)
            from public.target_assignment ta
            join public.entry e on e.id = ta.entry_id
            join public.entry_member m on m.entry_id = e.id
            join public.person p on p.id = m.person_id
            where ta.stage_id = q.id
              and (a.scope -> 'targets' is null
                   or (a.scope -> 'targets') @> to_jsonb(ta.target_no))), '[]'::jsonb))
          order by d.key, cat.key)
        from public.competition c
        join public.tournament_discipline td on td.id = c.tournament_discipline_id
        join public.discipline d on d.id = td.discipline_id
        join public.category cat on cat.id = c.category_id
        left join lateral (
          select s.id, s.lifecycle, s.started_at, s.scoring_closed_at from public.stage s
          where s.competition_id = c.id and s.kind = 'qualification'
          order by s.seq limit 1) q on true
        where c.tournament_id = t.id
          and (a.scope -> 'disciplines' is null
               or (a.scope -> 'disciplines') @> to_jsonb(td.id::text))
          and (a.scope -> 'categories' is null
               or (a.scope -> 'categories') @> to_jsonb(c.category_id::text))), '[]'::jsonb))
      order by t.starts_on desc, t.slug, a.id)
    from public.staff_assignment a
    join public.role r on r.id = a.role_id and r.key = 'judge'
    join public.tournament t on t.id = a.tournament_id
    where a.person_id = v_person
      and a.valid_from <= now() and (a.valid_to is null or a.valid_to > now())), '[]'::jsonb);
end $$;
revoke execute on function public.judge_work(text) from public, anon;
grant execute on function public.judge_work(text) to authenticated;

insert into public.platform_setting (key, value) values ('schema_version', '"4.25"')
  on conflict (key) do update set value = excluded.value;
