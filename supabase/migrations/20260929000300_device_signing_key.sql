-- nysana:migration expand
-- Fix wave 2 подпроекта 4, I5 (rulings-i4-i5.md): подпись событий
-- устройством. Запечатанный файл ручной выгрузки доказывает только «зашифровано
-- для федерации»: открытый ключ организации читает весь персонал, и любой
-- мог собрать файл с чужим author_user_id. Теперь у каждого устройства —
-- пара ключей Ed25519: закрытый остаётся на устройстве, открытый
-- регистрируется здесь; каждое событие подписано при постановке в очередь.
-- Подпись проверяет импорт (в SQL надёжной проверки Ed25519 нет): ключ и
-- владельца устройства он получает через device_signing_key.

-- Открытый ключ Ed25519: base64 ровно 32 байт. Пишется только при
-- регистрации (политики UPDATE на device у authenticated нет).
alter table public.device add column signing_public_key text
  check (signing_public_key ~ '^[A-Za-z0-9+/]{43}=$');

-- Регистрация устройства с ключом подписи. Прежняя сигнатура
-- register_device(text, device_platform) остаётся (её зовут pgTAP этой и
-- соседней ветки); устройство без ключа не даёт событий, которые пройдут
-- проверку импорта. Параметр без значения по умолчанию: вызов с двумя
-- именованными параметрами однозначно выбирает прежнюю функцию.
create function public.register_device(p_label text, p_platform public.device_platform,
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
  return v;
end $$;
revoke execute on function public.register_device(text, public.device_platform, text)
  from public, anon;

-- Владелец, ключ подписи и отзыв устройства — для проверки файла выгрузки
-- (§8). Только тому, кто разбирает карантин турнира (или оператору
-- платформы), и только для устройства, бравшего аренду в этом турнире:
-- чужие устройства и связь «устройство → человек» вне турнира не видны.
-- Отозванное устройство отдаётся с revoked = true: отзыв не делает
-- прежние подписи поддельными.
create function public.device_signing_key(p_tournament uuid, p_device uuid)
returns table (user_id uuid, signing_public_key text, revoked boolean)
language plpgsql stable security definer set search_path = '' as $$
begin
  if not coalesce(nysana_private.is_platform_operator()
                  or nysana_private.has_perm(p_tournament, 'quarantine.resolve'), false) then
    raise exception 'not_authorized' using errcode = '42501';
  end if;
  return query
    select d.user_id, d.signing_public_key, d.revoked_at is not null
    from public.device d
    where d.id = p_device
      and exists (select 1 from public.scoring_lease l
                  where l.device_id = d.id and l.tournament_id = p_tournament);
end $$;
revoke execute on function public.device_signing_key(uuid, uuid) from public, anon;
