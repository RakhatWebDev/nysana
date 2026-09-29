-- nysana:migration expand
-- Fix wave 2 подпроекта 4, I4 (rulings-i4-i5.md): отзыв устройства выводит
-- из работы экземпляр устройства, не человека. revoke_device удаляет сессию
-- Auth устройства, но JWT без состояния остаётся действительным до `exp`
-- (до часа): этим токеном отозванное устройство, досослав очередь, могло бы
-- само зарегистрировать новое устройство и взять аренду — без нового входа
-- с учётными данными, молча отменив отзыв. Теперь register_device и
-- start_work отклоняют (`not_authorized`, 42501) токен, чей `session_id`
-- уже удалён из auth.sessions. Настоящие токены Supabase всегда несут
-- `session_id`; без него (подменные токены тестов) проверка не действует.

-- Сессия токена запроса ещё существует (или токен её не называет).
create function nysana_private.jwt_session_alive() returns boolean
language sql stable security definer set search_path = '' as $$
  select case
    when nullif(auth.jwt() ->> 'session_id', '') is null then true
    else exists (select 1 from auth.sessions s
                 where s.id::text = auth.jwt() ->> 'session_id')
  end
$$;
revoke execute on function nysana_private.jwt_session_alive() from public;

create or replace function public.register_device(p_label text, p_platform public.device_platform)
returns uuid language plpgsql security definer set search_path = '' as $$
declare v uuid;
begin
  if not exists (select 1 from public.app_user u where u.id = auth.uid())
     or not nysana_private.jwt_session_alive() then
    raise exception 'not_authorized' using errcode = '42501';
  end if;
  insert into public.device (user_id, label, platform, session_id)
  values (auth.uid(), p_label, p_platform, nullif(auth.jwt() ->> 'session_id', '')::uuid)
  returning id into v;
  return v;
end $$;
revoke execute on function public.register_device(text, public.device_platform) from public, anon;

create or replace function public.start_work(p_tournament uuid, p_device uuid, p_scope jsonb,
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
     or t.id is null or not nysana_private.is_member(p_tournament, v_person, now(), now())
     or not nysana_private.jwt_session_alive() then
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
