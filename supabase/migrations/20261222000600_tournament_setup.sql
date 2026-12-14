-- nysana:migration expand
-- T22 часть 1: конструктор турнира для оператора платформы (админка).
-- RLS пускает к заявкам, мишеням и назначениям только персонал турнира с
-- правами (entry.approve, draw.manage, staff.manage); оператор платформы
-- собирает турнир этими функциями. Структура программы меняется только до
-- старта её квалификации. Ошибки: 42501 not_authorized, иначе 22023 <код>.

create function nysana_private.setup_require_operator() returns void
language plpgsql stable security definer set search_path = '' as $$
begin
  if not nysana_private.is_platform_operator() then
    raise exception 'not_authorized' using errcode = '42501';
  end if;
end $$;
revoke execute on function nysana_private.setup_require_operator() from public;

-- Квалификация программы уже стартовала?
create function nysana_private.setup_started(p_competition uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.stage s
                 where s.competition_id = p_competition and s.started_at is not null)
$$;
revoke execute on function nysana_private.setup_started(uuid) from public;

create function nysana_private.setup_qualification(p_competition uuid) returns uuid
language sql stable security definer set search_path = '' as $$
  select s.id from public.stage s
  where s.competition_id = p_competition and s.kind = 'qualification'
  order by s.seq limit 1
$$;
revoke execute on function nysana_private.setup_qualification(uuid) from public;

create function nysana_private.setup_fail(p_code text) returns void
language plpgsql immutable set search_path = '' as $$
begin
  raise exception '%', p_code using errcode = '22023';
end $$;
revoke execute on function nysana_private.setup_fail(text) from public;

create function public.operator_organizations()
returns table (id uuid, name jsonb) language plpgsql stable security definer
set search_path = '' as $$
begin
  perform nysana_private.setup_require_operator();
  return query select o.id, o.name from public.organization o order by o.created_at;
end $$;
revoke execute on function public.operator_organizations() from public, anon;
grant execute on function public.operator_organizations() to authenticated;

create function public.operator_tournament_create(
  p_org uuid, p_slug text, p_name jsonb, p_starts date, p_ends date,
  p_venue text, p_tz text)
returns uuid language plpgsql security definer set search_path = '' as $$
declare v_id uuid;
begin
  perform nysana_private.setup_require_operator();
  if not exists (select 1 from public.organization o where o.id = p_org) then
    perform nysana_private.setup_fail('not_found');
  end if;
  if p_slug is null or p_slug !~ '^[a-z0-9-]{3,64}$' then
    perform nysana_private.setup_fail('bad_slug');
  end if;
  if exists (select 1 from public.tournament t where t.slug = p_slug) then
    perform nysana_private.setup_fail('slug_taken');
  end if;
  if p_starts is null or p_ends is null or p_ends < p_starts then
    perform nysana_private.setup_fail('bad_dates');
  end if;
  insert into public.tournament
    (org_id, slug, name, starts_on, ends_on, venue, timezone, visibility, status, settings)
  values (p_org, p_slug, p_name, p_starts, p_ends, coalesce(p_venue, ''),
          coalesce(nullif(p_tz, ''), 'Asia/Almaty'), 'private', 'draft',
          jsonb_build_object(
            'protest_board', jsonb_build_object(
              'roles', jsonb_build_array('credentials_chair', 'head_judge', 'chief_secretary'),
              'quorum', 'majority'),
            'certification', jsonb_build_object(
              'required_signers', 1,
              'signer_roles', jsonb_build_array('technical_delegate', 'head_judge')),
            'appeals', jsonb_build_object('enabled', false)))
  returning id into v_id;
  return v_id;
end $$;
revoke execute on function public.operator_tournament_create(uuid, text, jsonb, date, date, text, text)
  from public, anon;
grant execute on function public.operator_tournament_create(uuid, text, jsonb, date, date, text, text)
  to authenticated;

create function public.operator_tournament_update(
  p_tournament uuid, p_name jsonb, p_starts date, p_ends date, p_venue text, p_tz text,
  p_visibility public.visibility)
returns void language plpgsql security definer set search_path = '' as $$
begin
  perform nysana_private.setup_require_operator();
  if not exists (select 1 from public.tournament t where t.id = p_tournament) then
    perform nysana_private.setup_fail('not_found');
  end if;
  if p_starts is null or p_ends is null or p_ends < p_starts then
    perform nysana_private.setup_fail('bad_dates');
  end if;
  update public.tournament
  set name = p_name, starts_on = p_starts, ends_on = p_ends, venue = coalesce(p_venue, ''),
      timezone = coalesce(nullif(p_tz, ''), timezone), visibility = p_visibility
  where id = p_tournament;
end $$;
revoke execute on function public.operator_tournament_update(uuid, jsonb, date, date, text, text, public.visibility)
  from public, anon;
grant execute on function public.operator_tournament_update(uuid, jsonb, date, date, text, text, public.visibility)
  to authenticated;

create function public.operator_program_add(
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
  if p_category is null or p_category not in ('men', 'women')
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
            case p_category
              when 'men' then '{"kk": "Ерлер", "ru": "Мужчины", "en": "Men"}'::jsonb
              else '{"kk": "Әйелдер", "ru": "Женщины", "en": "Women"}'::jsonb end,
            case p_category when 'men' then 'm' else 'f' end)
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
            case when st.spec ->> 'format' like 'qualification.%'
                 then 'qualification' else 'elimination' end::public.stage_kind,
            st.seq, st.spec, st.spec -> 'params' -> 'protest_window');
  end loop;
  return v_comp;
end $$;
revoke execute on function public.operator_program_add(uuid, text, jsonb, jsonb, text) from public, anon;
grant execute on function public.operator_program_add(uuid, text, jsonb, jsonb, text) to authenticated;

create function public.operator_program_remove(p_competition uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare v_td uuid;
begin
  perform nysana_private.setup_require_operator();
  select c.tournament_discipline_id into v_td from public.competition c where c.id = p_competition;
  if v_td is null then
    perform nysana_private.setup_fail('not_found');
  end if;
  if nysana_private.setup_started(p_competition) then
    perform nysana_private.setup_fail('already_started');
  end if;
  if exists (select 1 from public.entry e where e.competition_id = p_competition) then
    perform nysana_private.setup_fail('has_entries');
  end if;
  delete from public.stage where competition_id = p_competition;
  delete from public.competition where id = p_competition;
  delete from public.tournament_discipline td
  where td.id = v_td
    and not exists (select 1 from public.competition c where c.tournament_discipline_id = v_td);
end $$;
revoke execute on function public.operator_program_remove(uuid) from public, anon;
grant execute on function public.operator_program_remove(uuid) to authenticated;

-- Заявка одного человека в программу; делегация — по стране человека.
create function nysana_private.setup_entry_add(p_competition uuid, p_person uuid)
returns uuid language plpgsql security definer set search_path = '' as $$
declare v_t uuid; v_country text; v_del uuid; v_e uuid;
begin
  select c.tournament_id into v_t from public.competition c where c.id = p_competition;
  v_country := coalesce(nullif((select p.country from public.person p where p.id = p_person), ''), '—');
  select d.id into v_del from public.delegation d
  where d.tournament_id = v_t and d.country = v_country
  order by d.id limit 1;
  if v_del is null then
    insert into public.delegation (tournament_id, name, country)
    values (v_t, jsonb_build_object('en', v_country), v_country)
    returning id into v_del;
  end if;
  insert into public.entry (tournament_id, competition_id, delegation_id, kind)
  values (v_t, p_competition, v_del, 'individual') returning id into v_e;
  insert into public.entry_member (entry_id, tournament_id, person_id)
  values (v_e, v_t, p_person);
  return v_e;
end $$;
revoke execute on function nysana_private.setup_entry_add(uuid, uuid) from public;

create function nysana_private.setup_has_entry(p_competition uuid, p_person uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.entry e
                 join public.entry_member m on m.entry_id = e.id
                 where e.competition_id = p_competition and m.person_id = p_person)
$$;
revoke execute on function nysana_private.setup_has_entry(uuid, uuid) from public;

create function public.operator_entry_add(p_competition uuid, p_person uuid)
returns uuid language plpgsql security definer set search_path = '' as $$
begin
  perform nysana_private.setup_require_operator();
  if not exists (select 1 from public.competition c where c.id = p_competition)
     or not exists (select 1 from public.person p where p.id = p_person and p.merged_into is null
                    and p.anonymized_at is null) then
    perform nysana_private.setup_fail('not_found');
  end if;
  if nysana_private.setup_started(p_competition) then
    perform nysana_private.setup_fail('already_started');
  end if;
  if nysana_private.setup_has_entry(p_competition, p_person) then
    perform nysana_private.setup_fail('entry_exists');
  end if;
  return nysana_private.setup_entry_add(p_competition, p_person);
end $$;
revoke execute on function public.operator_entry_add(uuid, uuid) from public, anon;
grant execute on function public.operator_entry_add(uuid, uuid) to authenticated;

create function public.operator_entries_from_list(p_competition uuid, p_list uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_sex text; r record;
  n_added int := 0; n_existing int := 0; n_wrong int := 0; n_nosex int := 0;
begin
  perform nysana_private.setup_require_operator();
  select cat.sex into v_sex from public.competition c
  join public.category cat on cat.id = c.category_id where c.id = p_competition;
  if not found or not exists (select 1 from nysana_private.participant_list l where l.id = p_list) then
    perform nysana_private.setup_fail('not_found');
  end if;
  if nysana_private.setup_started(p_competition) then
    perform nysana_private.setup_fail('already_started');
  end if;
  for r in
    select p.id, p.sex from nysana_private.participant_list_row lr
    join public.person p on p.id = coalesce(
      (select p0.merged_into from public.person p0 where p0.id = lr.person_id), lr.person_id)
    where lr.list_id = p_list and p.anonymized_at is null
    order by lr.row_no
  loop
    if r.sex is null then
      n_nosex := n_nosex + 1;
    elsif v_sex is not null and r.sex <> v_sex then
      n_wrong := n_wrong + 1;
    elsif nysana_private.setup_has_entry(p_competition, r.id) then
      n_existing := n_existing + 1;
    else
      perform nysana_private.setup_entry_add(p_competition, r.id);
      n_added := n_added + 1;
    end if;
  end loop;
  return jsonb_build_object('added', n_added, 'existing', n_existing,
                            'wrong_sex', n_wrong, 'no_sex', n_nosex);
end $$;
revoke execute on function public.operator_entries_from_list(uuid, uuid) from public, anon;
grant execute on function public.operator_entries_from_list(uuid, uuid) to authenticated;

create function public.operator_entry_remove(p_entry uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare v_comp uuid;
begin
  perform nysana_private.setup_require_operator();
  select e.competition_id into v_comp from public.entry e where e.id = p_entry;
  if v_comp is null then
    perform nysana_private.setup_fail('not_found');
  end if;
  if nysana_private.setup_started(v_comp) then
    perform nysana_private.setup_fail('already_started');
  end if;
  delete from public.target_assignment where entry_id = p_entry;
  delete from public.entry_member where entry_id = p_entry;
  delete from public.entry where id = p_entry;
end $$;
revoke execute on function public.operator_entry_remove(uuid) from public, anon;
grant execute on function public.operator_entry_remove(uuid) to authenticated;

create function public.operator_targets_auto(p_competition uuid, p_per_target int default 4)
returns int language plpgsql security definer set search_path = '' as $$
declare v_stage uuid; v_t uuid; n int;
begin
  perform nysana_private.setup_require_operator();
  select c.tournament_id into v_t from public.competition c where c.id = p_competition;
  v_stage := nysana_private.setup_qualification(p_competition);
  if v_t is null or v_stage is null then
    perform nysana_private.setup_fail('not_found');
  end if;
  if p_per_target is null or p_per_target not between 1 and 4 then
    perform nysana_private.setup_fail('bad_targets');
  end if;
  if nysana_private.setup_started(p_competition) then
    perform nysana_private.setup_fail('already_started');
  end if;
  delete from public.target_assignment where stage_id = v_stage;
  insert into public.target_assignment (entry_id, stage_id, tournament_id, target_no, position)
  select e.id, v_stage, v_t,
         (row_number() over (order by e.id) - 1)::int / p_per_target + 1,
         chr(65 + ((row_number() over (order by e.id) - 1)::int % p_per_target))
  from public.entry e
  where e.competition_id = p_competition and e.status = 'active';
  select coalesce(max(target_no), 0) into n from public.target_assignment where stage_id = v_stage;
  return n;
end $$;
revoke execute on function public.operator_targets_auto(uuid, int) from public, anon;
grant execute on function public.operator_targets_auto(uuid, int) to authenticated;

create function public.operator_target_set(p_entry uuid, p_target int, p_position text)
returns void language plpgsql security definer set search_path = '' as $$
declare v_comp uuid; v_t uuid; v_stage uuid; v_other uuid; v_old record;
begin
  perform nysana_private.setup_require_operator();
  select e.competition_id, e.tournament_id into v_comp, v_t from public.entry e where e.id = p_entry;
  if v_comp is null then
    perform nysana_private.setup_fail('not_found');
  end if;
  if p_target is null or p_target < 1 or p_position is null or p_position !~ '^[A-D]$' then
    perform nysana_private.setup_fail('bad_targets');
  end if;
  if nysana_private.setup_started(v_comp) then
    perform nysana_private.setup_fail('already_started');
  end if;
  v_stage := nysana_private.setup_qualification(v_comp);
  select ta.target_no, ta.position into v_old from public.target_assignment ta
  where ta.entry_id = p_entry and ta.stage_id = v_stage;
  select ta.entry_id into v_other from public.target_assignment ta
  where ta.stage_id = v_stage and ta.target_no = p_target and ta.position = p_position
    and ta.entry_id <> p_entry;
  if v_other is not null then
    if v_old.target_no is null then
      delete from public.target_assignment where entry_id = v_other and stage_id = v_stage;
    else
      update public.target_assignment set target_no = v_old.target_no, position = v_old.position
      where entry_id = v_other and stage_id = v_stage;
    end if;
  end if;
  insert into public.target_assignment (entry_id, stage_id, tournament_id, target_no, position)
  values (p_entry, v_stage, v_t, p_target, p_position)
  on conflict (entry_id, stage_id) do update
    set target_no = excluded.target_no, position = excluded.position;
end $$;
revoke execute on function public.operator_target_set(uuid, int, text) from public, anon;
grant execute on function public.operator_target_set(uuid, int, text) to authenticated;

create function public.operator_staff_assign(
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
  if p_role is null or p_role not in ('director', 'head_judge', 'judge', 'secretary') then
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
revoke execute on function public.operator_staff_assign(uuid, uuid, text, uuid, int[]) from public, anon;
grant execute on function public.operator_staff_assign(uuid, uuid, text, uuid, int[]) to authenticated;

create function public.operator_staff_revoke(p_assignment uuid)
returns void language plpgsql security definer set search_path = '' as $$
begin
  perform nysana_private.setup_require_operator();
  update public.staff_assignment
  set valid_to = greatest(now(), valid_from + interval '1 millisecond')
  where id = p_assignment and (valid_to is null or valid_to > now());
  if not found then
    perform nysana_private.setup_fail('not_found');
  end if;
end $$;
revoke execute on function public.operator_staff_revoke(uuid) from public, anon;
grant execute on function public.operator_staff_revoke(uuid) to authenticated;

create function public.operator_tournament_setup(p_tournament uuid, p_locale text default 'ru')
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v jsonb;
begin
  perform nysana_private.setup_require_operator();
  select jsonb_build_object(
    'tournament', jsonb_build_object(
      'id', t.id, 'slug', t.slug, 'name', t.name, 'starts_on', t.starts_on,
      'ends_on', t.ends_on, 'venue', t.venue, 'timezone', t.timezone,
      'visibility', t.visibility, 'status', t.status),
    'programs', coalesce((
      select jsonb_agg(jsonb_build_object(
        'competition_id', c.id, 'preset_key', d.key, 'preset_name', d.name,
        'category', cat.key,
        'started', nysana_private.setup_started(c.id),
        'entries', coalesce((
          select jsonb_agg(jsonb_build_object(
            'entry_id', e.id, 'person_id', p.id, 'nysana_no', p.nysana_no,
            'name', public.person_display_name(p.id, p_locale), 'country', p.country,
            'target_no', ta.target_no, 'position', ta.position)
            order by ta.target_no nulls last, ta.position, e.id)
          from public.entry e
          join public.entry_member m on m.entry_id = e.id
          join public.person p on p.id = m.person_id
          left join public.target_assignment ta
            on ta.entry_id = e.id and ta.stage_id = nysana_private.setup_qualification(c.id)
          where e.competition_id = c.id), '[]'::jsonb))
        order by d.key, cat.key)
      from public.competition c
      join public.tournament_discipline td on td.id = c.tournament_discipline_id
      join public.discipline d on d.id = td.discipline_id
      join public.category cat on cat.id = c.category_id
      where c.tournament_id = t.id), '[]'::jsonb),
    'staff', coalesce((
      select jsonb_agg(jsonb_build_object(
        'assignment_id', a.id, 'person_id', p.id, 'nysana_no', p.nysana_no,
        'name', public.person_display_name(p.id, p_locale), 'role', r.key,
        'competition_id', (select c.id from public.competition c
                           where c.tournament_id = t.id
                             and a.scope -> 'disciplines' @> jsonb_build_array(c.tournament_discipline_id)
                             and a.scope -> 'categories' @> jsonb_build_array(c.category_id)
                           limit 1),
        'targets', coalesce(a.scope -> 'targets', '[]'::jsonb))
        order by r.key, p.nysana_no)
      from public.staff_assignment a
      join public.role r on r.id = a.role_id
      join public.person p on p.id = a.person_id
      where a.tournament_id = t.id and (a.valid_to is null or a.valid_to > now())), '[]'::jsonb))
  into v
  from public.tournament t where t.id = p_tournament;
  if v is null then
    perform nysana_private.setup_fail('not_found');
  end if;
  return v;
end $$;
revoke execute on function public.operator_tournament_setup(uuid, text) from public, anon;
grant execute on function public.operator_tournament_setup(uuid, text) to authenticated;

insert into public.platform_setting (key, value) values ('schema_version', '"4.22"')
  on conflict (key) do update set value = excluded.value;
