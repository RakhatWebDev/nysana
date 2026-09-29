-- nysana:migration expand
-- Движок синхронизации (подпроект 4, §7 дополнения
-- 2026-09-27-nysana-sync-design.md): сигналы служебного канала об аренде и
-- назначениях, исходный статус при повторе, время сервера в ответе приёма,
-- ключ выгрузки очереди у организации.

-- 1. Сигналы служебного канала. Только идентификаторы, без значений — как и
-- сообщения о событиях (nysana_private.after_broadcast). Канал — сигнал:
-- клиент перечитывает назначение и аренду сам.
create function nysana_private.broadcast_lease() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if old.revoked_at is null and new.revoked_at is not null then
    perform realtime.send(
      jsonb_build_object('kind', 'lease', 'lease_id', new.id, 'device_id', new.device_id,
        'person_id', new.person_id, 'revoked', true),
      'lease', 't:' || new.tournament_id || ':staff', true);
  end if;
  return null;
end $$;
revoke execute on function nysana_private.broadcast_lease() from public;
create trigger broadcast_lease after update of revoked_at on public.scoring_lease
  for each row execute function nysana_private.broadcast_lease();

create function nysana_private.broadcast_assignment() returns trigger
language plpgsql security definer set search_path = '' as $$
declare a public.staff_assignment := coalesce(new, old);
begin
  perform realtime.send(
    jsonb_build_object('kind', 'assignment', 'person_id', a.person_id),
    'assignment', 't:' || a.tournament_id || ':staff', true);
  return null;
end $$;
revoke execute on function nysana_private.broadcast_assignment() from public;
create trigger broadcast_assignment after insert or update or delete on public.staff_assignment
  for each row execute function nysana_private.broadcast_assignment();

-- 2–3. Исходный статус при повторе и время сервера. `duplicate` приём отдаёт
-- только тому же автору (шаг 5 конвейера), поэтому исходный статус здесь
-- ищется строго по author_user_id = auth.uid(): постороннему по-прежнему
-- приходит только duplicate_mismatch без подробностей.
create function nysana_private.own_event_status(p_event_id uuid) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_strip_nulls(jsonb_build_object(
    'original_status', l.ingest_status::text,
    'original_reason', l.ingest_reason,
    'quarantine_outcome', q.outcome))
  from public.event_log l
  left join public.quarantine_outcome q on q.event_id = l.event_id
  where l.event_id = p_event_id and l.author_user_id = auth.uid()
$$;
revoke execute on function nysana_private.own_event_status(uuid) from public;
grant execute on function nysana_private.own_event_status(uuid) to authenticated;

create or replace function public.submit_events(p_batch jsonb) returns jsonb
language plpgsql security invoker set search_path = '' as $$
declare
  v_out jsonb := '[]';
  v_item jsonb;
  v_res jsonb;
  -- Время транзакции, а не clock_timestamp(): два ответа одного вызова
  -- сравнимы между собой (ingest_identity, тест «одинаковый ответ»).
  v_now text := to_char(now() at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.US"Z"');
begin
  if jsonb_typeof(p_batch) is distinct from 'array' or jsonb_array_length(p_batch) > 100 then
    raise exception 'submit_events expects an array of at most 100 events'
      using errcode = '22023';
  end if;
  for v_item in select value from jsonb_array_elements(p_batch) loop
    v_res := nysana_private.submit_one(v_item);
    if v_res ->> 'status' = 'duplicate' then
      v_res := v_res || coalesce(
        nysana_private.own_event_status((v_res ->> 'event_id')::uuid), '{}');
    end if;
    v_out := v_out || jsonb_build_array(v_res || jsonb_build_object('server_now', v_now));
  end loop;
  return v_out;
end $$;
revoke execute on function public.submit_events(jsonb) from public, anon;
grant execute on function public.submit_events(jsonb) to authenticated, nysana_import;

-- 4. Ключ выгрузки очереди (решение владельца: один ключ на федерацию).
-- Открытый X25519, base64 из 32 байт. Меняет только администратор
-- организации (политика org_update); смена пишется в config_audit
-- существующим триггером audit на organization. Читают его сотрудники
-- турниров организации (политика org_read) — планшет судьи в том числе.
alter table public.organization add column export_public_key text
  check (export_public_key ~ '^[A-Za-z0-9+/]{43}=$');
grant update (export_public_key) on public.organization to authenticated;

insert into public.platform_setting (key, value) values ('schema_version', '"4.0"')
  on conflict (key) do update set value = excluded.value;
