-- nysana:migration expand
-- Устройства и аренда (§2.8, §6.4, §6.6; дополнение §7), events_since.

create function nysana_private.lease_expiry(p_tournament uuid, p_at timestamptz)
returns timestamptz language plpgsql stable security definer set search_path = '' as $$
declare
  t public.tournament;
  v_end time;
  v_grace interval;
  d date;
  v timestamptz;
begin
  select * into t from public.tournament where id = p_tournament;
  v_end := coalesce(t.settings ->> 'lease_day_end_local', '22:00')::time;
  v_grace := coalesce(t.settings ->> 'lease_grace', '2 hours')::interval;
  for d in select g::date from generate_series(t.starts_on, t.ends_on, interval '1 day') g loop
    v := ((d + v_end)::timestamp at time zone t.timezone) + v_grace;
    if v > p_at then
      return v;
    end if;
  end loop;
  return null;
end $$;
revoke execute on function nysana_private.lease_expiry(uuid, timestamptz) from public;

-- Запрошенная область внутри области назначения: каждое непустое измерение
-- назначения задано в запросе и содержит его значения; delegation_id совпадает
-- (дополнение §7).
create function nysana_private.scope_within(p_req jsonb, p_scope jsonb) returns boolean
language sql immutable set search_path = '' as $$
  select bool_and(
      coalesce(jsonb_array_length(nullif(p_scope -> k, 'null'::jsonb)), 0) = 0
      or (coalesce(jsonb_array_length(nullif(p_req -> k, 'null'::jsonb)), 0) > 0
          and (p_scope -> k) @> (p_req -> k)))
    and (coalesce(p_scope ->> 'delegation_id', '') = ''
         or p_req ->> 'delegation_id' = p_scope ->> 'delegation_id')
  from unnest(array['disciplines', 'categories', 'targets']) k
$$;
revoke execute on function nysana_private.scope_within(jsonb, jsonb) from public;

create function public.register_device(p_label text, p_platform public.device_platform)
returns uuid language plpgsql security definer set search_path = '' as $$
declare v uuid;
begin
  if not exists (select 1 from public.app_user u where u.id = auth.uid()) then
    raise exception 'not_authorized' using errcode = '42501';
  end if;
  insert into public.device (user_id, label, platform, session_id)
  values (auth.uid(), p_label, p_platform, nullif(auth.jwt() ->> 'session_id', '')::uuid)
  returning id into v;
  return v;
end $$;
revoke execute on function public.register_device(text, public.device_platform) from public, anon;

create function public.start_work(p_tournament uuid, p_device uuid, p_scope jsonb,
                                  p_core_version text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  d public.device;
  t public.tournament;
  v_person uuid;
  v_expires timestamptz;
  l public.scoring_lease;
begin
  select u.person_id into v_person from public.app_user u where u.id = auth.uid();
  select * into d from public.device where id = p_device;
  select * into t from public.tournament where id = p_tournament;
  if v_person is null or d.id is null or d.user_id <> auth.uid() or d.revoked_at is not null
     or t.id is null or not nysana_private.is_member(p_tournament, v_person, now(), now()) then
    raise exception 'not_authorized' using errcode = '42501';
  end if;
  if d.platform = 'web' then
    raise exception 'not_enabled_in_v1' using errcode = 'P0001';
  end if;
  if string_to_array(p_core_version, '.')::int[]
     < string_to_array(coalesce(t.settings ->> 'min_core_version', '0.0.0'), '.')::int[] then
    raise exception 'core_version_too_old' using errcode = 'P0001';
  end if;
  if not exists (
      select 1 from public.staff_assignment a
      join public.role r on r.id = a.role_id
      where a.tournament_id = p_tournament and a.person_id = v_person
        and a.valid_from <= now() and (a.valid_to is null or now() < a.valid_to)
        and not (r.scope_required and nysana_private.scope_is_empty(a.scope))
        and nysana_private.scope_within(coalesce(p_scope, '{}'), a.scope)) then
    raise exception 'scope_not_assigned' using errcode = 'P0001';
  end if;
  v_expires := nysana_private.lease_expiry(p_tournament, now());
  if v_expires is null then
    raise exception 'tournament_ended' using errcode = 'P0001';
  end if;
  insert into public.scoring_lease (tournament_id, person_id, device_id, scope, issued_at, expires_at)
  values (p_tournament, v_person, p_device, coalesce(p_scope, '{}'), now(), v_expires)
  returning * into l;
  return jsonb_build_object('lease_id', l.id, 'scope', l.scope,
                            'issued_at', l.issued_at, 'expires_at', l.expires_at);
end $$;
revoke execute on function public.start_work(uuid, uuid, jsonb, text) from public, anon;

-- Кто может отозвать устройство/аренду: владелец, оператор платформы, или
-- человек со staff.manage/quarantine.resolve в турнире одной из аренд устройства
-- (§6.4, §6.6).
create function nysana_private.can_revoke(p_owner uuid, p_device uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select p_owner = auth.uid()
      or nysana_private.is_platform_operator()
      or exists (select 1 from public.scoring_lease l
                 where l.device_id = p_device
                   and (nysana_private.has_perm(l.tournament_id, 'staff.manage')
                        or nysana_private.has_perm(l.tournament_id, 'quarantine.resolve')))
$$;
revoke execute on function nysana_private.can_revoke(uuid, uuid) from public;

create function public.revoke_lease(p_lease uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare l public.scoring_lease; d public.device;
begin
  select * into l from public.scoring_lease where id = p_lease;
  select * into d from public.device where id = l.device_id;
  if l.id is null or not nysana_private.can_revoke(d.user_id, d.id) then
    raise exception 'not_authorized' using errcode = '42501';
  end if;
  update public.scoring_lease set revoked_at = now(), revoked_by = auth.uid()
  where id = p_lease and revoked_at is null;
end $$;
revoke execute on function public.revoke_lease(uuid) from public, anon;

-- Отзыв устройства ставит revoked_at, отзывает все его аренды и удаляет его
-- сессию (§6.4, §6.6).
create function public.revoke_device(p_device uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare d public.device;
begin
  select * into d from public.device where id = p_device;
  if d.id is null or not nysana_private.can_revoke(d.user_id, d.id) then
    raise exception 'not_authorized' using errcode = '42501';
  end if;
  update public.device set revoked_at = now(), revoked_by = auth.uid()
  where id = d.id and revoked_at is null;
  update public.scoring_lease set revoked_at = now(), revoked_by = auth.uid()
  where device_id = d.id and revoked_at is null;
  if d.session_id is not null then
    delete from auth.sessions where id = d.session_id;
  end if;
end $$;
revoke execute on function public.revoke_device(uuid) from public, anon;

-- У вызывающего есть назначение, покрывающее этап по дисциплине и категории;
-- мишень и делегация не учитываются (плановое правило 15).
create function nysana_private.covers_stage(p_tournament uuid, p_stage uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.staff_assignment a
    join public.role r on r.id = a.role_id
    where a.tournament_id = p_tournament
      and a.person_id = (select u.person_id from public.app_user u where u.id = auth.uid())
      and a.valid_from <= now() and (a.valid_to is null or now() < a.valid_to)
      and not (r.scope_required and nysana_private.scope_is_empty(a.scope))
      and nysana_private.scope_covers(a.scope - 'targets' - 'delegation_id',
                                      nysana_private.area_of(p_stage, null)))
$$;
revoke execute on function nysana_private.covers_stage(uuid, uuid) from public;

-- events_since: события, принятые сразу или из карантина, строго ниже
-- горизонта, после курсора (tx_id, seq) (плановое правило 15).
-- Видимость: событие стороны — по области заявки стороны, известной
-- серверу (не заявленной клиентом, задача 11); событие уровня матча — по
-- области любой стороны матча; событие уровня этапа — covers_stage; события
-- уровня турнира не отдаются (у них нет stage_id).
-- CASE-выражение в условии видимости переписано через OR/AND: у Supabase
-- CLI-сплиттера бывают проблемы с `case … end` внутри тела функции.
create function nysana_private.events_visible(p_tournament uuid, p_after_tx xid8,
  p_after_seq bigint, p_horizon xid8, p_limit int)
returns table (event_id uuid, tx_id text, seq bigint, type text, stage_id uuid, unit_id uuid,
               side smallint, level text, author_person_id uuid, on_behalf_of_person_id uuid,
               source text, payload jsonb, supersedes_event_id uuid, effective_at timestamptz,
               unit_event_no int, stage_event_no int, stage_event_no_seen int)
language sql stable security definer set search_path = '' as $$
  select l.event_id, l.tx_id::text, l.seq, l.type, l.stage_id, l.unit_id, l.side, l.level,
         l.author_person_id, l.on_behalf_of_person_id, l.source::text, l.payload,
         l.supersedes_event_id, l.effective_at, l.unit_event_no, l.stage_event_no,
         l.stage_event_no_seen
  from public.event_log l
  left join public.result_unit u on u.id = l.unit_id
  left join public.result_unit_side sd on sd.unit_id = l.unit_id and sd.side = l.side
  where l.tournament_id = p_tournament
    and l.stage_id is not null
    and l.tx_id < p_horizon
    and (l.tx_id, l.seq) > (coalesce(p_after_tx, '0'::xid8), coalesce(p_after_seq, 0))
    and nysana_private.admitted(l)
    and (
      (l.level = 'stage' and nysana_private.covers_stage(p_tournament, l.stage_id))
      or (l.level = 'match' and exists (
        select 1 from public.result_unit u2
        join public.result_unit_side s2 on s2.unit_id = u2.id
        where u2.match_id = u.match_id
          and nysana_private.covers_area(p_tournament, nysana_private.area_of(l.stage_id, s2.entry_id))))
      or (l.level not in ('stage', 'match') and nysana_private.covers_area(p_tournament,
             nysana_private.area_of(l.stage_id, coalesce(sd.entry_id, u.entry_id)))))
  order by l.tx_id, l.seq
  limit p_limit
$$;
revoke execute on function
  nysana_private.events_visible(uuid, xid8, bigint, xid8, int) from public;

create function public.events_since(p_tournament uuid, p_after_tx text default null,
  p_after_seq bigint default null, p_limit int default 1000)
returns table (event_id uuid, tx_id text, seq bigint, type text, stage_id uuid, unit_id uuid,
               side smallint, level text, author_person_id uuid, on_behalf_of_person_id uuid,
               source text, payload jsonb, supersedes_event_id uuid, effective_at timestamptz,
               unit_event_no int, stage_event_no int, stage_event_no_seen int)
language sql stable security definer set search_path = '' as $$
  select * from nysana_private.events_visible(p_tournament, p_after_tx::xid8, p_after_seq,
    pg_snapshot_xmin(pg_current_snapshot()), least(coalesce(p_limit, 1000), 1000))
$$;
revoke execute on function public.events_since(uuid, text, bigint, int) from public, anon;

grant execute on function public.register_device(text, public.device_platform) to authenticated;
grant execute on function public.start_work(uuid, uuid, jsonb, text) to authenticated;
grant execute on function public.revoke_lease(uuid) to authenticated;
grant execute on function public.revoke_device(uuid) to authenticated;
grant execute on function public.events_since(uuid, text, bigint, int) to authenticated;
