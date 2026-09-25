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
  -- ревью раунда 1, #4: null или неразбираемая версия — тоже
  -- core_version_too_old, а не сырая 22P02 из string_to_array(...)::int[].
  begin
    if p_core_version is null or string_to_array(p_core_version, '.')::int[]
       < string_to_array(coalesce(t.settings ->> 'min_core_version', '0.0.0'), '.')::int[] then
      raise exception 'core_version_too_old' using errcode = 'P0001';
    end if;
  exception
    when invalid_text_representation then
      raise exception 'core_version_too_old' using errcode = 'P0001';
  end;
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

-- Кто может отозвать устройство: владелец, оператор платформы, или человек со
-- staff.manage/quarantine.resolve в турнире одной из ЖИВЫХ (не отозванных, не
-- истёкших) аренд устройства (§6.4, §6.6). Ревью раунда 1, #2: аренда,
-- которая уже истекла или отозвана, не даёт полномочий над устройством —
-- иначе персонал турнира, откуда устройство давно ушло, сохранял бы над ним
-- власть. coalesce(..., false): auth.uid() = null не должен превращать всё
-- выражение в null, который `if not …` пропустит как false.
create function nysana_private.can_revoke_device(p_device public.device) returns boolean
language sql stable security definer set search_path = '' as $$
  select coalesce(
    p_device.user_id = auth.uid()
    or nysana_private.is_platform_operator()
    or exists (
      select 1 from public.scoring_lease l
      where l.device_id = p_device.id
        and l.revoked_at is null and l.expires_at > now()
        and (nysana_private.has_perm(l.tournament_id, 'staff.manage')
             or nysana_private.has_perm(l.tournament_id, 'quarantine.resolve'))),
    false)
$$;
revoke execute on function nysana_private.can_revoke_device(public.device) from public;

-- Кто может отозвать аренду: её владелец, оператор платформы, или человек со
-- staff.manage/quarantine.resolve в ТУРНИРЕ ЭТОЙ АРЕНДЫ — не любой аренды
-- того же устройства (ревью раунда 1, #2): полномочия персонала турнира A не
-- должны распространяться на аренду в турнире B только потому, что обе взяты
-- с одного устройства.
create function nysana_private.can_revoke_lease(p_lease public.scoring_lease) returns boolean
language sql stable security definer set search_path = '' as $$
  select coalesce(
    exists (select 1 from public.app_user au
            where au.person_id = p_lease.person_id and au.id = auth.uid())
    or nysana_private.is_platform_operator()
    or nysana_private.has_perm(p_lease.tournament_id, 'staff.manage')
    or nysana_private.has_perm(p_lease.tournament_id, 'quarantine.resolve'),
    false)
$$;
revoke execute on function nysana_private.can_revoke_lease(public.scoring_lease) from public;

create function public.revoke_lease(p_lease uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare l public.scoring_lease;
begin
  select * into l from public.scoring_lease where id = p_lease;
  if l.id is null or not nysana_private.can_revoke_lease(l) then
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
  if d.id is null or not nysana_private.can_revoke_device(d) then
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

-- Есть ли у вызывающего вообще какое-то отношение к турниру: действующее
-- назначение (любое, не только с правами), администрирование организации
-- турнира, или оператор платформы. Ревью раунда 2, #3: без этой проверки
-- events_visible превращается в оракул активности турнира даже для того, у
-- кого там нет вообще никаких прав — маркер продвижения курсора выдавал бы
-- сам факт существования и темп событий постороннему.
create function nysana_private.can_read_tournament(p_tournament uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select coalesce(
    nysana_private.is_member(p_tournament,
      (select u.person_id from public.app_user u where u.id = auth.uid()), now(), now())
    or nysana_private.is_platform_operator()
    or exists (select 1 from public.tournament t where t.id = p_tournament
               and nysana_private.is_org_admin(t.org_id)),
    false)
$$;
revoke execute on function nysana_private.can_read_tournament(uuid) from public;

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
-- горизонта, после курсора (плановое правило 15).
--
-- Ревью раунда 1, #1 и раунда 2, #1/#a: событию, принятому из карантина,
-- курсор даётся по решающему событию (quarantine.resolved), а не по своей
-- исходной позиции — иначе клиент, чей курсор уже прошёл мимо исходной
-- транзакции (тогда она была невидима — событие ещё в карантине), никогда
-- не увидел бы его, даже после того как оно принято. Тот же приём — у
-- nysana_private.stage_fresh (задача 16, ~строки 624-631): join
-- quarantine_outcome -> решающее событие -> его (tx_id, seq).
--
-- Раунд 2, #a: несколько событий, принятых ОДНИМ quarantine.resolved,
-- получают ОДИНАКОВЫЙ эффективный (tx_id, seq) — курсор из пары перестаёт
-- быть уникальным, и страница, кончившаяся внутри такой группы, теряла бы
-- остаток группы (следующий вызов строго после той же пары исключил бы всю
-- группу разом). Курсор — тройка (eff_tx, eff_seq, own_seq), где own_seq —
-- собственный seq события (внутри группы разные, что и разбивает "ничью").
-- events_since получает параметр p_after_own_seq (null = «до всего» на этой
-- eff-позиции — начало страницы или начало группы).
--
-- Видимость (на той же выборке candidates, что ограничивает курсор):
-- - событие стороны (side не null, единица — часть матча) — область
--   известной серверу стороны через nysana_private.side_entry (задача 11,
--   с подстраховкой через proj_match), а не заявленной клиентом;
-- - событие уровня матча, а также бессторонние события единиц матча
--   (side is null, но единица — часть матча) — по области любой стороны
--   матча;
-- - единица вне матча (индивидуальный 'end') — по её собственной заявке
--   (result_unit.entry_id);
-- - событие уровня этапа — nysana_private.covers_stage;
-- - события уровня турнира не отдаются вовсе (явно level <> 'tournament' —
--   ревью раунда 1, #5; у них и так нет stage_id, обе проверки для ясности).
--
-- Раунд 2, #3: без всякого отношения к турниру (не участник с текущим
-- назначением, не админ организации, не оператор платформы) — candidates
-- пуст, а значит нет ни строк, ни маркера: иначе сам факт продвижения
-- курсора работал бы оракулом активности турнира для постороннего.
--
-- Ревью раунда 1, #6 и раунда 2, #b: курсор ограничивает работу по
-- ДОПУЩЕННЫМ кандидатам (candidates, лимит p_limit, в порядке той же
-- тройки); видимость дальше отбирает из них подмножество для конкретного
-- вызывающего (visible) — а не наоборот. Маркер — это ПОСЛЕДНЯЯ строка
-- candidates в их собственном порядке (order by … desc limit 1), а НЕ
-- независимые max(tx)/max(seq)/max(own_seq) по отдельности: у независимых
-- максимумов при параллельных фиксациях (старая транзакция получила seq
-- позже) итоговая "пара" может не соответствовать ни одной настоящей
-- строке и оказаться дальше настоящей последней видимой — тогда честное
-- следующее видимое событие между courser'ом и этим фантомом пропадает
-- навсегда. Маркер добавляется, только если тройка последнего кандидата
-- строго больше тройки последней видимой строки (иначе она уже несёт этот
-- курсор).
--
-- CASE-выражения не используются: у Supabase CLI-сплиттера бывают проблемы
-- с `case … end` внутри тела функции (см. предыдущие задачи).
create function nysana_private.events_visible(p_tournament uuid, p_after_tx xid8,
  p_after_seq bigint, p_horizon xid8, p_limit int, p_after_own_seq bigint default null)
returns table (event_id uuid, tx_id text, seq bigint, own_seq bigint, type text, stage_id uuid,
               unit_id uuid, side smallint, level text, author_person_id uuid,
               on_behalf_of_person_id uuid, source text, payload jsonb,
               supersedes_event_id uuid, effective_at timestamptz, unit_event_no int,
               stage_event_no int, stage_event_no_seen int)
language sql stable security definer set search_path = '' as $$
  with candidates as (
    select l.event_id, l.type, l.stage_id, l.unit_id, l.side, l.level,
           l.author_person_id, l.on_behalf_of_person_id, l.source, l.payload,
           l.supersedes_event_id, l.effective_at, l.unit_event_no, l.stage_event_no,
           l.stage_event_no_seen,
           coalesce(r.tx_id, l.tx_id) as cursor_tx,
           coalesce(r.seq, l.seq) as cursor_seq,
           l.seq as own_seq,
           u.match_id as unit_match_id, u.entry_id as unit_entry_id
    from public.event_log l
    left join public.quarantine_outcome q
      on q.event_id = l.event_id and q.outcome = 'accept'
    left join public.event_log r on r.event_id = q.resolution_event_id
    left join public.result_unit u on u.id = l.unit_id
    where l.tournament_id = p_tournament
      and l.stage_id is not null
      and l.level <> 'tournament'
      and nysana_private.admitted(l)
      and nysana_private.can_read_tournament(p_tournament)
      and coalesce(r.tx_id, l.tx_id) < p_horizon
      and (coalesce(r.tx_id, l.tx_id), coalesce(r.seq, l.seq), l.seq)
          > (coalesce(p_after_tx, '0'::xid8), coalesce(p_after_seq, 0), coalesce(p_after_own_seq, 0))
    order by cursor_tx, cursor_seq, own_seq
    limit p_limit
  ),
  visible as (
    select c.* from candidates c
    where
      (c.level = 'stage'
       and nysana_private.covers_stage(p_tournament, c.stage_id))
      or ((c.level = 'match' or c.side is null) and c.level <> 'stage'
          and c.unit_match_id is not null
          and exists (
            select 1 from public.result_unit u2
            join public.result_unit_side s2 on s2.unit_id = u2.id
            where u2.match_id = c.unit_match_id
              and nysana_private.covers_area(p_tournament,
                    nysana_private.area_of(c.stage_id, s2.entry_id))))
      or (c.level <> 'stage' and c.level <> 'match' and c.side is not null
          and c.unit_match_id is not null
          and nysana_private.covers_area(p_tournament,
                nysana_private.area_of(c.stage_id,
                  nysana_private.side_entry(c.unit_id, c.unit_match_id, c.side))))
      or (c.level <> 'stage' and c.level <> 'match' and c.unit_match_id is null
          and nysana_private.covers_area(p_tournament,
                nysana_private.area_of(c.stage_id, c.unit_entry_id)))
  ),
  cand_last as (
    select cursor_tx, cursor_seq, own_seq from candidates
    order by cursor_tx desc, cursor_seq desc, own_seq desc
    limit 1
  ),
  visible_last as (
    select cursor_tx, cursor_seq, own_seq from visible
    order by cursor_tx desc, cursor_seq desc, own_seq desc
    limit 1
  ),
  unioned as (
    select v.event_id as event_id, v.cursor_tx as tx_id_x, v.cursor_seq as seq,
           v.own_seq as own_seq, v.type as type, v.stage_id as stage_id, v.unit_id as unit_id,
           v.side as side, v.level as level, v.author_person_id as author_person_id,
           v.on_behalf_of_person_id as on_behalf_of_person_id, v.source::text as source,
           v.payload as payload, v.supersedes_event_id as supersedes_event_id,
           v.effective_at as effective_at, v.unit_event_no as unit_event_no,
           v.stage_event_no as stage_event_no, v.stage_event_no_seen as stage_event_no_seen
    from visible v
    union all
    select null::uuid, cl.cursor_tx, cl.cursor_seq, cl.own_seq, null::text, null::uuid,
           null::uuid, null::smallint, null::text, null::uuid, null::uuid, null::text, null::jsonb,
           null::uuid, null::timestamptz, null::int, null::int, null::int
    from cand_last cl
    left join visible_last vl on true
    where (cl.cursor_tx, cl.cursor_seq, cl.own_seq) >
          (coalesce(vl.cursor_tx, '0'::xid8), coalesce(vl.cursor_seq, 0), coalesce(vl.own_seq, 0))
  )
  select event_id, tx_id_x::text as tx_id, seq, own_seq, type, stage_id, unit_id, side, level,
         author_person_id, on_behalf_of_person_id, source, payload, supersedes_event_id,
         effective_at, unit_event_no, stage_event_no, stage_event_no_seen
  from unioned
  order by tx_id_x, seq, own_seq
$$;
revoke execute on function
  nysana_private.events_visible(uuid, xid8, bigint, xid8, int, bigint) from public;

-- Отрицательный лимит и неразбираемый курсор — 22023 (ревью раунда 1, #6;
-- раунда 2, #4); дальше — тот же events_visible с горизонтом на текущий
-- снимок и лимитом не выше 1000.
create function public.events_since(p_tournament uuid, p_after_tx text default null,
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
    when invalid_text_representation then
      raise exception 'invalid_cursor' using errcode = '22023';
  end;
  return query
    select * from nysana_private.events_visible(p_tournament, v_after_tx, p_after_seq,
      pg_snapshot_xmin(pg_current_snapshot()), least(coalesce(p_limit, 1000), 1000),
      p_after_own_seq);
end $$;
revoke execute on function public.events_since(uuid, text, bigint, int, bigint) from public, anon;

grant execute on function public.register_device(text, public.device_platform) to authenticated;
grant execute on function public.start_work(uuid, uuid, jsonb, text) to authenticated;
grant execute on function public.revoke_lease(uuid) to authenticated;
grant execute on function public.revoke_device(uuid) to authenticated;
grant execute on function public.events_since(uuid, text, bigint, int, bigint) to authenticated;
