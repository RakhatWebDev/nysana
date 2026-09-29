-- nysana:migration expand
-- Fix wave 2, раунд правок 1, пункт 1 (I4): device.session_id пишется только
-- при register_device, а клиент переиспользует устройство на каждом
-- следующем входе. Отзыв удалял лишь сессию регистрации: сессия s2, в
-- которой устройство работало потом, оставалась жива, и её токен проходил
-- проверку jwt_session_alive — регистрировал новое устройство в обход
-- отзыва. Теперь каждая сессия, в которой устройство регистрировалось или
-- брало аренду, записывается в device_session, и revoke_device завершает
-- их все.

create table public.device_session (
  device_id uuid not null references public.device (id),
  session_id uuid not null,
  primary key (device_id, session_id)
);
-- Только через функции security definer: политик для клиентов нет.
alter table public.device_session enable row level security;
revoke all on public.device_session from public, anon, authenticated;
-- Воркер читает все таблицы public (20260924002200_roles_worker.sql).
grant select on public.device_session to nysana_worker;
create policy worker_read on public.device_session for select to nysana_worker using (true);

insert into public.device_session (device_id, session_id)
  select id, session_id from public.device where session_id is not null
  on conflict do nothing;

-- Сессия токена запроса — в список сессий устройства (если токен её несёт).
create function nysana_private.note_device_session(p_device uuid) returns void
language sql security definer set search_path = '' as $$
  insert into public.device_session (device_id, session_id)
  select p_device, (auth.jwt() ->> 'session_id')::uuid
  where nullif(auth.jwt() ->> 'session_id', '') is not null
  on conflict do nothing
$$;
revoke execute on function nysana_private.note_device_session(uuid) from public;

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
  perform nysana_private.note_device_session(v);
  return v;
end $$;
revoke execute on function public.register_device(text, public.device_platform) from public, anon;
grant execute on function public.register_device(text, public.device_platform) to authenticated;

create or replace function public.register_device(p_label text, p_platform public.device_platform,
                                                  p_signing_key text)
returns uuid language plpgsql security definer set search_path = '' as $$
declare v uuid;
begin
  if not exists (select 1 from public.app_user u where u.id = auth.uid())
     or not nysana_private.jwt_session_alive() then
    raise exception 'not_authorized' using errcode = '42501';
  end if;
  if p_signing_key is null then
    raise exception 'signing_key_required' using errcode = '22023';
  end if;
  insert into public.device (user_id, label, platform, session_id, signing_public_key)
  values (auth.uid(), p_label, p_platform, nullif(auth.jwt() ->> 'session_id', '')::uuid,
          p_signing_key)
  returning id into v;
  perform nysana_private.note_device_session(v);
  return v;
end $$;
revoke execute on function public.register_device(text, public.device_platform, text)
  from public, anon;
grant execute on function public.register_device(text, public.device_platform, text)
  to authenticated;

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
  perform nysana_private.note_device_session(p_device);
  insert into public.scoring_lease (tournament_id, person_id, device_id, scope, issued_at, expires_at)
  values (p_tournament, v_person, p_device, coalesce(p_scope, '{}'), now(), v_expires)
  returning * into l;
  return jsonb_build_object('lease_id', l.id, 'scope', l.scope,
                            'issued_at', l.issued_at, 'expires_at', l.expires_at);
end $$;
revoke execute on function public.start_work(uuid, uuid, jsonb, text) from public, anon;
grant execute on function public.start_work(uuid, uuid, jsonb, text) to authenticated;

-- Отзыв устройства ставит revoked_at, отзывает все его аренды и завершает
-- все сессии, в которых оно регистрировалось или брало аренду (§6.4, §6.6).
create or replace function public.revoke_device(p_device uuid) returns void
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
  delete from auth.sessions s
  where s.id = d.session_id
     or s.id in (select ds.session_id from public.device_session ds where ds.device_id = d.id);
end $$;
revoke execute on function public.revoke_device(uuid) from public, anon;
grant execute on function public.revoke_device(uuid) to authenticated;
