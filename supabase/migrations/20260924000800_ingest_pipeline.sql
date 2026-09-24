-- nysana:migration expand
-- Приём событий: RPC, конвейер, шаги 1–7 (дополнение §6.1–§6.2).
-- Шаги 8+ — заглушки, их заменяют миграции задач 9–12.

create type nysana_private.verdict as (reject text, quarantine text);

-- auth.uid() для nysana_import: у этой роли нет USAGE на схему auth, а
-- выдать его postgres не может (нет grant option).
create function nysana_private.current_uid() returns uuid
language sql stable security definer set search_path = '' as $$
  select auth.uid()
$$;
revoke execute on function nysana_private.current_uid() from public;
grant execute on function nysana_private.current_uid() to authenticated, nysana_import;

-- Ответ внешнего события. Внутренние события (вставка из триггера,
-- pg_trigger_depth() > 1) его не перезаписывают.
create function nysana_private.set_result(p_status text, p_reason text, p_retry_ms int default null)
returns void language plpgsql set search_path = '' as $$
begin
  if pg_trigger_depth() > 1 then
    return;
  end if;
  perform set_config('nysana.ingest_result',
    jsonb_strip_nulls(jsonb_build_object(
      'status', p_status, 'reason', p_reason, 'retry_after_ms', p_retry_ms))::text,
    true);
end $$;
revoke execute on function nysana_private.set_result(text, text, int) from public;

-- Хеш конверта для распознавания повторов. Без source и lease_id:
-- событие из ручной выгрузки и то же событие с устройства — повтор (§6.8).
-- client_recorded_at — текстом в UTC: хеш не зависит от TimeZone сессии.
create function nysana_private.event_hash(e public.event_log) returns bytea
language sql stable set search_path = '' as $$
  select extensions.digest(convert_to(jsonb_build_array(
    e.type, e.tournament_id, e.stage_id, e.device_id, e.client_seq,
    e.on_behalf_of_person_id, e.supersedes_event_id, e.authority_ref,
    to_char(e.client_recorded_at at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.US"Z"'),
    e.payload)::text, 'UTF8'), 'sha256')
$$;
revoke execute on function nysana_private.event_hash(public.event_log) from public;

create function nysana_private.apply_ctx(e public.event_log, ctx jsonb)
returns public.event_log language plpgsql immutable set search_path = '' as $$
begin
  if ctx ? 'stage_id' then e.stage_id := (ctx ->> 'stage_id')::uuid; end if;
  if ctx ? 'unit_id' then e.unit_id := (ctx ->> 'unit_id')::uuid; end if;
  if ctx ? 'side' then e.side := (ctx ->> 'side')::smallint; end if;
  if ctx ? 'level' then e.level := ctx ->> 'level'; end if;
  return e;
end $$;
revoke execute on function nysana_private.apply_ctx(public.event_log, jsonb) from public;

-- Шаг 1: окно в минуту на пользователя и на устройство (§6.1).
-- Окно считается от now() (начало транзакции): пачка — одно окно.
create function nysana_private.ingest_rate(p_device uuid, p_role text) returns int
language plpgsql security definer set search_path = '' as $$
declare
  v_uid uuid := auth.uid();
  v_window timestamptz := date_trunc('minute', now());
  v_limit int;
  v_n int;
  v_key text;
begin
  if p_role <> 'authenticated' or v_uid is null then
    return null;
  end if;
  foreach v_key in array array['u:' || v_uid,
      case when p_device is not null and exists (
        select 1 from public.device d where d.id = p_device and d.user_id = v_uid)
      then 'd:' || p_device end] loop
    continue when v_key is null;
    select (s.value #>> '{}')::int into v_limit from public.platform_setting s
    where s.key = case when v_key like 'u:%' then 'ingest_rate_per_user'
                       else 'ingest_rate_per_device' end;
    insert into public.ingest_rate as r (key, window_start, count)
    values (v_key, v_window, 1)
    on conflict (key, window_start) do update set count = r.count + 1
    returning r.count into v_n;
    if v_n = 1 then
      delete from public.ingest_rate
      where key = v_key and window_start < v_window - interval '1 hour';
    end if;
    if v_n > coalesce(v_limit, case when v_key like 'u:%' then 1200 else 600 end) then
      return greatest(1, ceil(extract(epoch from
        (v_window + interval '1 minute' - clock_timestamp())) * 1000))::int;
    end if;
  end loop;
  return null;
end $$;
revoke execute on function nysana_private.ingest_rate(uuid, text) from public;

-- Заглушки шагов 8–18 (заменяются задачами 9–12).
create function nysana_private.ingest_content(e public.event_log) returns text
language plpgsql stable security definer set search_path = '' as $$
begin return null; end $$;
revoke execute on function nysana_private.ingest_content(public.event_log) from public;

create function nysana_private.ingest_resolve(e public.event_log) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin return '{}'::jsonb; end $$;
revoke execute on function nysana_private.ingest_resolve(public.event_log) from public;

create function nysana_private.ingest_structure(e public.event_log, ctx jsonb) returns text
language plpgsql security definer set search_path = '' as $$
begin return null; end $$;
revoke execute on function nysana_private.ingest_structure(public.event_log, jsonb) from public;

create function nysana_private.ingest_authorize(
  e public.event_log, ctx jsonb, p_lease public.scoring_lease)
returns nysana_private.verdict
language plpgsql stable security definer set search_path = '' as $$
begin return (null, null)::nysana_private.verdict; end $$;
revoke execute on function nysana_private.ingest_authorize(public.event_log, jsonb, public.scoring_lease) from public;

create function nysana_private.ingest_lock(e public.event_log, ctx jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
begin return ctx; end $$;
revoke execute on function nysana_private.ingest_lock(public.event_log, jsonb) from public;

create function nysana_private.ingest_conditions(e public.event_log, ctx jsonb)
returns nysana_private.verdict
language plpgsql security definer set search_path = '' as $$
begin return (null, null)::nysana_private.verdict; end $$;
revoke execute on function nysana_private.ingest_conditions(public.event_log, jsonb) from public;

create function nysana_private.ingest_counters(e public.event_log, ctx jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
begin return '{}'::jsonb; end $$;
revoke execute on function nysana_private.ingest_counters(public.event_log, jsonb) from public;

create function nysana_private.ingest_apply(e public.event_log, ctx jsonb) returns void
language plpgsql security definer set search_path = '' as $$
begin return; end $$;
revoke execute on function nysana_private.ingest_apply(public.event_log, jsonb) from public;

create function nysana_private.ingest_after(e public.event_log) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if e.ingest_status <> 'rejected' then
    perform pg_notify('events', e.tournament_id::text);
  end if;
end $$;
revoke execute on function nysana_private.ingest_after(public.event_log) from public;

create function nysana_private.ingest_reject(e public.event_log, p_reason text)
returns public.event_log language plpgsql security definer set search_path = '' as $$
begin
  e.ingest_status := 'rejected';
  e.ingest_reason := p_reason;
  e.unit_event_no := null;
  e.stage_event_no := null;
  e.stage_event_no_seen := null;
  perform nysana_private.set_result('rejected', p_reason);
  return e;
end $$;
revoke execute on function nysana_private.ingest_reject(public.event_log, text) from public;

-- Конвейер (дополнение §6.2; решения плана 1, 9, 11).
create function nysana_private.ingest(p_e public.event_log, p_role text)
returns public.event_log language plpgsql security definer set search_path = '' as $$
declare
  e public.event_log := p_e;
  v_internal boolean := pg_trigger_depth() > 1;
  v_t public.tournament;
  v_lease public.scoring_lease;
  v_dup public.event_log;
  v_retry int;
  v_q text[] := '{}';
  v_reject text;
  v_ctx jsonb;
  v_verdict nysana_private.verdict;
  v_nums jsonb;
begin
  if pg_trigger_depth() < 1 then
    raise exception 'ingest is trigger-only' using errcode = '42501';
  end if;
  -- Серверные столбцы: что бы ни вставил клиент, их задаёт приём.
  e.seq := nextval('public.event_log_seq_seq');
  e.uploaded_by := null;
  e.unit_id := null;
  e.side := null;
  e.level := null;
  e.unit_event_no := null;
  e.stage_event_no := null;
  e.stage_event_no_seen := null;
  e.ingest_reason := null;
  e.server_received_at := now();
  e.tx_id := pg_current_xact_id();

  -- 1. частота
  if not v_internal then
    v_retry := nysana_private.ingest_rate(e.device_id, p_role);
    if v_retry is not null then
      perform nysana_private.set_result('retry', 'rate_limited', v_retry);
      return null;
    end if;
  end if;

  -- 2. размер
  if octet_length(e.payload::text) > 16384 then
    perform nysana_private.set_result('rejected', 'payload_too_large');
    return null;
  end if;

  -- 3. личность
  if e.source = 'manual_import' then
    e.uploaded_by := auth.uid();
  elsif e.author_user_id is distinct from auth.uid() then
    perform nysana_private.set_result('rejected', 'not_authorized');
    return null;
  end if;
  select u.person_id into e.author_person_id from public.app_user u where u.id = e.author_user_id;
  if e.author_person_id is null then
    perform nysana_private.set_result('rejected',
      case when e.source = 'manual_import' then 'not_authorized' else 'no_person' end);
    return null;
  end if;
  if (e.source = 'legacy_import') <> (p_role = 'nysana_import') then
    perform nysana_private.set_result('rejected', 'legacy_source_mismatch');
    return null;
  end if;
  select * into v_t from public.tournament t where t.id = e.tournament_id;
  if not found then
    perform nysana_private.set_result('rejected', 'not_authorized');
    return null;
  end if;
  e.org_id := v_t.org_id;
  if e.device_id is not null and not exists (
      select 1 from public.device d where d.id = e.device_id and d.user_id = e.author_user_id) then
    perform nysana_private.set_result('rejected', 'not_authorized');
    return null;
  end if;
  if e.lease_id is not null then
    select * into v_lease from public.scoring_lease l where l.id = e.lease_id;
    if not found or v_lease.person_id <> e.author_person_id
       or v_lease.device_id is distinct from e.device_id
       or v_lease.tournament_id <> e.tournament_id then
      perform nysana_private.set_result('rejected', 'not_authorized');
      return null;
    end if;
  end if;

  -- 4. членство в турнире
  if p_role = 'nysana_import' then
    if not (v_t.import_owned and coalesce((v_t.settings ->> 'import_mode')::boolean, false)) then
      perform nysana_private.set_result('rejected', 'legacy_source_mismatch');
      return null;
    end if;
  elsif e.source = 'manual_import' then
    if not nysana_private.has_perm_person(e.tournament_id,
        (select u.person_id from public.app_user u where u.id = e.uploaded_by),
        'quarantine.resolve', '{}', e.server_received_at)
       or not nysana_private.is_member(e.tournament_id, e.author_person_id,
         e.server_received_at, e.server_received_at) then
      perform nysana_private.set_result('rejected', 'not_authorized');
      return null;
    end if;
  elsif not v_internal and not nysana_private.is_member(e.tournament_id, e.author_person_id,
      e.server_received_at, coalesce(v_lease.issued_at, e.server_received_at)) then
    perform nysana_private.set_result('rejected', 'not_authorized');
    return null;
  end if;

  -- 5. повтор
  e.payload_hash := nysana_private.event_hash(e);
  select * into v_dup from public.event_log l where l.event_id = e.event_id;
  if found then
    perform nysana_private.set_result(
      case when v_dup.author_user_id = e.author_user_id
                and v_dup.payload_hash = e.payload_hash
           then 'duplicate' else 'duplicate_mismatch' end, null);
    return null;
  end if;
  if e.device_id is not null and e.client_seq is not null and exists (
      select 1 from public.event_log l
      where l.device_id = e.device_id and l.client_seq = e.client_seq) then
    perform nysana_private.set_result('duplicate_mismatch', null);
    return null;
  end if;

  -- дальше событие пишется в журнал
  e.effective_at := case when e.source = 'legacy_import'
                         then coalesce(e.client_recorded_at, e.server_received_at)
                         else e.server_received_at end;

  -- 6–7. кандидаты карантина (решение плана 1)
  if e.source = 'manual_import' then
    v_q := v_q || 'manual_import'::text;
  end if;
  if e.device_id is not null and exists (
      select 1 from public.device d
      where d.id = e.device_id and d.revoked_at is not null
        and d.revoked_at <= e.server_received_at) then
    v_q := v_q || 'device_revoked'::text;
  end if;
  if e.lease_id is not null and (
      (v_lease.revoked_at is not null and v_lease.revoked_at <= e.server_received_at)
      or v_lease.expires_at <= e.server_received_at) then
    v_q := v_q || 'lease_expired'::text;
  end if;

  -- 8–11. содержимое
  v_reject := nysana_private.ingest_content(e);
  if v_reject is not null then
    return nysana_private.ingest_reject(e, v_reject);
  end if;

  -- 12. сущности этого турнира
  v_ctx := nysana_private.ingest_resolve(e) || jsonb_build_object('internal', v_internal);
  e := nysana_private.apply_ctx(e, v_ctx);
  if v_ctx ? 'reject' then
    return nysana_private.ingest_reject(e, v_ctx ->> 'reject');
  end if;

  -- 13. структурные проверки §2.9
  v_reject := nysana_private.ingest_structure(e, v_ctx);
  if v_reject is not null then
    return nysana_private.ingest_reject(e, v_reject);
  end if;

  -- 14–15. аренда и права (решения плана 3, 9)
  if e.source <> 'manual_import' and not v_internal and p_role <> 'nysana_import' then
    v_verdict := nysana_private.ingest_authorize(e, v_ctx, v_lease);
    if v_verdict.reject is not null then
      return nysana_private.ingest_reject(e, v_verdict.reject);
    end if;
    if v_verdict.quarantine is not null then
      v_q := v_q || v_verdict.quarantine;
    end if;
  end if;

  -- 16. блокировки и дополнительные условия
  v_ctx := nysana_private.ingest_lock(e, v_ctx);
  e := nysana_private.apply_ctx(e, v_ctx);
  v_verdict := nysana_private.ingest_conditions(e, v_ctx);
  if v_verdict.reject is not null then
    return nysana_private.ingest_reject(e, v_verdict.reject);
  end if;
  if v_verdict.quarantine is not null then
    v_q := v_q || v_verdict.quarantine;
  end if;

  -- 17. часы устройства вне аренды
  if e.lease_id is not null and e.client_recorded_at is not null
     and (e.client_recorded_at < v_lease.issued_at
          or e.client_recorded_at > e.server_received_at) then
    v_q := v_q || 'client_time_out_of_lease'::text;
  end if;

  -- 18. счётчики и исход (решение плана 11)
  v_nums := nysana_private.ingest_counters(e, v_ctx);
  e.unit_event_no := (v_nums ->> 'unit_event_no')::int;
  e.stage_event_no := (v_nums ->> 'stage_event_no')::int;
  e.stage_event_no_seen := (v_nums ->> 'stage_event_no_seen')::int;
  if cardinality(v_q) > 0 then
    e.ingest_status := 'quarantined';
    select q into e.ingest_reason
    from unnest(array['manual_import', 'device_revoked', 'lease_expired',
                      'outside_assignment', 'authority_required',
                      'client_time_out_of_lease']) with ordinality o (q, n)
    where q = any (v_q)
    order by n limit 1;
  else
    e.ingest_status := 'accepted';
    e.ingest_reason := null;
    perform nysana_private.ingest_apply(e, v_ctx);
  end if;
  perform nysana_private.set_result(e.ingest_status::text, e.ingest_reason);
  return e;
end $$;
revoke execute on function nysana_private.ingest(public.event_log, text) from public;

-- invoker: current_user — реальная роль вставляющего (authenticated,
-- nysana_import, postgres у функций security definer).
create function nysana_private.event_log_bi() returns trigger
language plpgsql set search_path = '' as $$
begin
  return nysana_private.ingest(new, current_user::text);
end $$;
revoke execute on function nysana_private.event_log_bi() from public;
create trigger event_log_ingest before insert on public.event_log
  for each row execute function nysana_private.event_log_bi();

create function nysana_private.event_log_ai() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  perform nysana_private.ingest_after(new);
  return null;
end $$;
revoke execute on function nysana_private.event_log_ai() from public;
create trigger event_log_after after insert on public.event_log
  for each row execute function nysana_private.event_log_ai();

create function nysana_private.submit_one(p jsonb) returns jsonb
language plpgsql security invoker set search_path = '' as $$
declare
  v_event_id text := p ->> 'event_id';
  v public.event_log;
  v_res text;
  v_constraint text;
begin
  perform set_config('nysana.ingest_result', '', true);

  -- Разбор конверта: только его ошибки — malformed_envelope (не пишется).
  begin
    if jsonb_typeof(p) is distinct from 'object'
       or p ->> 'event_id' is null or p ->> 'tournament_id' is null
       or p ->> 'type' is null then
      return jsonb_build_object('event_id', v_event_id, 'status', 'rejected',
        'reason', 'malformed_envelope');
    end if;
    v.event_id := (p ->> 'event_id')::uuid;
    v.tournament_id := (p ->> 'tournament_id')::uuid;
    v.stage_id := (p ->> 'stage_id')::uuid;
    v.device_id := (p ->> 'device_id')::uuid;
    v.lease_id := (p ->> 'lease_id')::uuid;
    v.author_user_id := coalesce((p ->> 'author_user_id')::uuid, nysana_private.current_uid());
    v.on_behalf_of_person_id := (p ->> 'on_behalf_of_person_id')::uuid;
    v.source := coalesce(p ->> 'source', 'device')::public.event_source;
    v.client_seq := (p ->> 'client_seq')::bigint;
    v.type := p ->> 'type';
    v.payload := coalesce(p -> 'payload', 'null'::jsonb);
    v.supersedes_event_id := (p ->> 'supersedes_event_id')::uuid;
    v.authority_ref := (p ->> 'authority_ref')::uuid;
    v.client_recorded_at := (p ->> 'client_recorded_at')::timestamptz;
  exception
    when data_exception then
      return jsonb_build_object('event_id', v_event_id, 'status', 'rejected',
        'reason', 'malformed_envelope');
  end;

  -- Вставка: всё, кроме перечисленного, — ошибка сервера, не ответ.
  begin
    insert into public.event_log (
      event_id, tournament_id, org_id, stage_id, device_id, lease_id,
      author_user_id, author_person_id, on_behalf_of_person_id, source,
      client_seq, type, payload, payload_hash, supersedes_event_id,
      authority_ref, client_recorded_at, effective_at, ingest_status)
    values (
      v.event_id, v.tournament_id, null, v.stage_id, v.device_id, v.lease_id,
      v.author_user_id, null, v.on_behalf_of_person_id, v.source,
      v.client_seq, v.type, v.payload, '\x'::bytea, v.supersedes_event_id,
      v.authority_ref, v.client_recorded_at, now(), 'rejected');
  exception
    when lock_not_available then
      return jsonb_build_object('event_id', v_event_id, 'status', 'retry',
        'reason', 'lock_timeout', 'retry_after_ms', 500);
    when unique_violation then
      get stacked diagnostics v_constraint = constraint_name;
      if v_constraint in ('event_log_event_id_key', 'event_log_device_id_client_seq_key') then
        return jsonb_build_object('event_id', v_event_id, 'status', 'retry',
          'reason', 'concurrent_duplicate', 'retry_after_ms', 100);
      end if;
      raise;
    when insufficient_privilege then
      return jsonb_build_object('event_id', v_event_id, 'status', 'rejected',
        'reason', 'not_authorized');
  end;
  v_res := nullif(current_setting('nysana.ingest_result', true), '');
  if v_res is null then
    raise exception 'ingest produced no result for %', v_event_id;
  end if;
  return v_res::jsonb || jsonb_build_object('event_id', v_event_id);
end $$;
revoke execute on function nysana_private.submit_one(jsonb) from public;

create function public.submit_events(p_batch jsonb) returns jsonb
language plpgsql security invoker set search_path = '' as $$
declare
  v_out jsonb := '[]';
  v_item jsonb;
begin
  if jsonb_typeof(p_batch) is distinct from 'array' or jsonb_array_length(p_batch) > 100 then
    raise exception 'submit_events expects an array of at most 100 events'
      using errcode = '22023';
  end if;
  for v_item in select value from jsonb_array_elements(p_batch) loop
    v_out := v_out || jsonb_build_array(nysana_private.submit_one(v_item));
  end loop;
  return v_out;
end $$;

-- Проверки RLS на вставку (§2.8) через security definer: у клиента нет
-- чтения device / scoring_lease.
create function nysana_private.device_of(p_device uuid, p_user uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.device d where d.id = p_device and d.user_id = p_user)
$$;
revoke execute on function nysana_private.device_of(uuid, uuid) from public;
create function nysana_private.lease_of(p_lease uuid, p_person uuid, p_device uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.scoring_lease l
                 where l.id = p_lease and l.person_id = p_person
                   and l.device_id is not distinct from p_device)
$$;
revoke execute on function nysana_private.lease_of(uuid, uuid, uuid) from public;
create function nysana_private.import_tournament(p_tournament uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.tournament t
                 where t.id = p_tournament and t.import_owned
                   and coalesce((t.settings ->> 'import_mode')::boolean, false))
$$;
revoke execute on function nysana_private.import_tournament(uuid) from public;

create policy event_log_insert_staff on public.event_log for insert to authenticated
with check (
  source <> 'legacy_import'
  and ((source <> 'manual_import' and author_user_id = auth.uid())
       or (source = 'manual_import' and uploaded_by = auth.uid()))
  and (device_id is null or nysana_private.device_of(device_id, author_user_id))
  and (lease_id is null or nysana_private.lease_of(lease_id, author_person_id, device_id)));

create policy event_log_insert_import on public.event_log for insert to nysana_import
with check (
  source = 'legacy_import' and device_id is null and lease_id is null
  and author_user_id = nysana_private.current_uid()
  and nysana_private.import_tournament(tournament_id));

revoke execute on function public.submit_events(jsonb) from public, anon;
grant execute on function public.submit_events(jsonb) to authenticated, nysana_import;
grant execute on function nysana_private.submit_one(jsonb) to authenticated, nysana_import;
grant execute on function nysana_private.ingest(public.event_log, text) to authenticated, nysana_import;
grant execute on function nysana_private.device_of(uuid, uuid) to authenticated;
grant execute on function nysana_private.lease_of(uuid, uuid, uuid) to authenticated;
grant execute on function nysana_private.import_tournament(uuid) to nysana_import;
grant insert on public.event_log to authenticated, nysana_import;
grant usage on sequence public.event_log_seq_seq to authenticated, nysana_import;
