-- nysana:migration expand
-- T22 часть 2: пульт главного судьи в админке (план
-- docs/superpowers/plans/2026-12-15-head-judge-console.md). Решения пульта —
-- обычные события журнала через submit_events от имени вошедшего; здесь
-- только чтение для пульта и роль технического делегата в конструкторе
-- (rules.approve есть только у неё).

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
    if p_competition is null or coalesce(cardinality(p_targets), 0) = 0 then
      perform nysana_private.setup_fail('judge_scope_required');
    end if;
    select c.tournament_discipline_id, c.category_id into v_td, v_cat
    from public.competition c where c.id = p_competition and c.tournament_id = p_tournament;
    if v_td is null then
      perform nysana_private.setup_fail('not_found');
    end if;
    select max(ta.target_no) into v_max from public.target_assignment ta
    where ta.stage_id = nysana_private.setup_qualification(p_competition);
    if exists (select 1 from unnest(p_targets) n where n is null or n < 1 or n > coalesce(v_max, 0)) then
      perform nysana_private.setup_fail('bad_targets');
    end if;
    v_scope := jsonb_build_object(
      'disciplines', jsonb_build_array(v_td), 'categories', jsonb_build_array(v_cat),
      'targets', (select jsonb_agg(distinct n order by n) from unnest(p_targets) n));
  end if;
  insert into public.staff_assignment (tournament_id, person_id, role_id, scope, granted_by)
  values (p_tournament, p_person, v_role, v_scope, auth.uid())
  returning id into v_id;
  return v_id;
end $$;

-- Роли турнира, открывающие пульт.
create function nysana_private.console_roles() returns text[]
language sql immutable set search_path = '' as $$
  select array['director', 'technical_delegate', 'head_judge', 'chief_secretary']
$$;
revoke execute on function nysana_private.console_roles() from public;

-- Действующие роли вызывающего в турнире (ключи), пусто без входа с профилем.
create function nysana_private.console_my_roles(p_tournament uuid) returns text[]
language sql stable security definer set search_path = '' as $$
  select coalesce(array_agg(distinct r.key order by r.key), '{}')
  from public.staff_assignment a
  join public.role r on r.id = a.role_id
  join public.app_user u on u.person_id = a.person_id and u.id = auth.uid()
  where a.tournament_id = p_tournament
    and a.valid_from <= now() and (a.valid_to is null or a.valid_to > now())
$$;
revoke execute on function nysana_private.console_my_roles(uuid) from public;

create function public.console_tournaments(p_locale text default 'ru')
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_op boolean := nysana_private.is_platform_operator();
begin
  if auth.uid() is null then
    raise exception 'not_authorized' using errcode = '42501';
  end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', t.id, 'slug', t.slug, 'name', t.name, 'starts_on', t.starts_on,
      'roles', to_jsonb(nysana_private.console_my_roles(t.id)),
      'competitions', coalesce((
        select jsonb_agg(jsonb_build_object(
          'competition_id', c.id, 'preset_name', d.name, 'category', cat.key)
          order by d.key, cat.key)
        from public.competition c
        join public.tournament_discipline td on td.id = c.tournament_discipline_id
        join public.discipline d on d.id = td.discipline_id
        join public.category cat on cat.id = c.category_id
        where c.tournament_id = t.id), '[]'::jsonb))
      order by t.starts_on desc, t.slug)
    from public.tournament t
    where v_op or nysana_private.console_my_roles(t.id) && nysana_private.console_roles()), '[]'::jsonb);
end $$;
revoke execute on function public.console_tournaments(text) from public, anon;
grant execute on function public.console_tournaments(text) to authenticated;

create function public.console_competition(p_competition uuid, p_locale text default 'ru')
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
          'total', st.total, 'rank', st.rank, 'tie_group', st.tie_group)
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
    'quarantined', (
      select count(*) from public.event_log ev
      join public.stage s on s.id = ev.stage_id and s.competition_id = c.id
      where ev.ingest_status = 'quarantined'
        and not exists (select 1 from public.quarantine_outcome q where q.event_id = ev.event_id)));
end $$;
revoke execute on function public.console_competition(uuid, text) from public, anon;
grant execute on function public.console_competition(uuid, text) to authenticated;

insert into public.platform_setting (key, value) values ('schema_version', '"4.23"')
  on conflict (key) do update set value = excluded.value;
