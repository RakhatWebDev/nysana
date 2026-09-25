### Task 8: `submit_events`, конвейер приёма, личность, повторы, размер и частота (шаги 1–7)

**Files:**
- Create: `supabase/migrations/20260924000800_ingest_pipeline.sql`
- Create: `supabase/tests/ingest_identity.test.sql`
- Modify: `supabase/tests/_support/helpers.psql`

**Interfaces:**
- Consumes: `event_log`, `platform_setting`, `ingest_rate`, `device`, `scoring_lease`, `tournament`, `has_perm_person`, `is_member`.
- Produces:
  - `public.submit_events(p_batch jsonb) returns jsonb` — массив ответов `{event_id, status, reason?, retry_after_ms?}` в порядке пачки. Конверт события: `event_id`, `tournament_id`, `stage_id?`, `device_id?`, `lease_id?`, `client_seq?`, `type`, `payload`, `source` (по умолчанию `device`), `author_user_id?` (только для `manual_import`), `on_behalf_of_person_id?`, `supersedes_event_id?`, `authority_ref?`, `client_recorded_at?`;
  - `nysana_private.submit_one(p jsonb) returns jsonb`;
  - `nysana_private.ingest(p_e public.event_log, p_role text) returns public.event_log` — конвейер;
  - тип `nysana_private.verdict as (reject text, quarantine text)`;
  - заглушки, которые заменят следующие задачи (**сигнатуры менять нельзя**):
    - `nysana_private.ingest_content(e public.event_log) returns text` — задача 9;
    - `nysana_private.ingest_resolve(e public.event_log) returns jsonb` — задача 10; контекст: ключи `stage_id`, `unit_id`, `side`, `level`, `unit_kind`, `unit_entry_id`, `match_id`, `unit_seq`, `entry_id`, `target_event_id`, `reject`;
    - `nysana_private.ingest_structure(e public.event_log, ctx jsonb) returns text` — задача 10;
    - `nysana_private.ingest_authorize(e public.event_log, ctx jsonb, p_lease public.scoring_lease) returns nysana_private.verdict` — задача 11;
    - `nysana_private.ingest_lock(e public.event_log, ctx jsonb) returns jsonb` — задача 12;
    - `nysana_private.ingest_conditions(e public.event_log, ctx jsonb) returns nysana_private.verdict` — задача 12;
    - `nysana_private.ingest_counters(e public.event_log, ctx jsonb) returns jsonb` — задача 12;
    - `nysana_private.ingest_apply(e public.event_log, ctx jsonb) returns void` — задача 12;
    - `nysana_private.ingest_after(e public.event_log) returns void` — задача 12;
  - `nysana_private.apply_ctx(e public.event_log, ctx jsonb) returns public.event_log`;
  - `nysana_private.event_hash(e public.event_log) returns bytea` — хеш конверта **без** `source` и `lease_id`: повтор из ручной выгрузки и с устройства совпадает (§6.8);
  - `nysana_private.set_result(p_status text, p_reason text, p_retry_ms int default null)`;
  - помощники: `tests.put(p_key text, p_value text)`, `tests.val(p_key text) returns text`, `tests.ev(p_type text, p_payload jsonb default '{}', p_extra jsonb default '{}', p_world text default 'a') returns jsonb`, `tests.submit(p_event jsonb) returns jsonb`, `tests.sub(p_event jsonb) returns text` (`'status'` или `'status:reason'`), `tests.device(p_user uuid, p_platform public.device_platform default 'android') returns uuid`, `tests.lease(p_user uuid, p_device uuid, p_scope jsonb default '{}', p_ttl interval default '8 hours', p_world text default 'a') returns uuid`.

- [ ] **Step 1: Помощники тестов**

В `supabase/tests/_support/helpers.psql` заменить строку

```sql
grant usage on schema tests to anon, authenticated;
```

на

```sql
grant usage on schema tests to anon, authenticated, nysana_import, nysana_worker;
```

и дописать в конец:

```sql
-- Значения между шагами теста — в GUC: их видит любая роль, в отличие от
-- временных таблиц postgres.
create function tests.put(p_key text, p_value text) returns text
language sql as $$ select set_config('tests.v_' || p_key, p_value, false) $$;

create function tests.val(p_key text) returns text
language sql stable as $$ select current_setting('tests.v_' || p_key) $$;

create function tests.ev(p_type text, p_payload jsonb default '{}',
                         p_extra jsonb default '{}', p_world text default 'a')
returns jsonb language sql as $$
  select jsonb_build_object(
    'event_id', gen_random_uuid(),
    'tournament_id', tests.wid('t', p_world),
    'type', p_type,
    'payload', p_payload,
    'source', 'device') || p_extra
$$;

create function tests.submit(p_event jsonb) returns jsonb
language sql as $$ select public.submit_events(jsonb_build_array(p_event)) -> 0 $$;

create function tests.sub(p_event jsonb) returns text
language sql as $$
  select r ->> 'status' || coalesce(':' || (r ->> 'reason'), '')
  from (select tests.submit(p_event) r) s
$$;

create function tests.device(p_user uuid, p_platform public.device_platform default 'android')
returns uuid language sql as $$
  insert into public.device (user_id, label, platform)
  values (p_user, 'tablet', p_platform) returning id
$$;

create function tests.lease(p_user uuid, p_device uuid, p_scope jsonb default '{}',
                            p_ttl interval default '8 hours', p_world text default 'a')
returns uuid language sql as $$
  insert into public.scoring_lease (tournament_id, person_id, device_id, scope, issued_at, expires_at)
  values (tests.wid('t', p_world), tests.person_of(p_user), p_device, p_scope,
          now() - interval '1 minute', now() - interval '1 minute' + p_ttl)
  returning id
$$;
```

- [ ] **Step 2: Write the failing test**

`supabase/tests/ingest_identity.test.sql`. Главное действующее лицо — хронометрист `u_time`: его область (дисциплина) покрывает события уровня этапа, а `timer.stopped` с пустым `payload` на существующем этапе проходит и все последующие шаги (задачи 9–17). Поэтому ожидания этого файла не меняются, когда заглушки заменяются настоящими шагами.

```sql
begin;
\ir _support/helpers.psql
select plan(29);

do $$
declare v_rate uuid;
begin
  perform tests.world();
  perform tests.world('b');
  perform tests.put('ev', tests.ev('timer.stopped', '{}',
    jsonb_build_object('stage_id', tests.wid('s1')))::text);
  perform tests.put('d1', tests.device(tests.wid('u_time'))::text);
  perform tests.put('d2', tests.device(tests.wid('u_j2'))::text);
  v_rate := tests.new_user('u_rate');
  perform tests.assign(tests.wid('t'), v_rate, 'timekeeper',
    jsonb_build_object('disciplines', jsonb_build_array(tests.wid('td'))));
  perform tests.put('u_rate', v_rate::text);
end $$;

do $$ begin perform tests.login(tests.wid('u_time')); end $$;
set local role authenticated;

select is(tests.sub(tests.val('ev')::jsonb), 'accepted', 'well-identified event is accepted');
select is(tests.sub(tests.val('ev')::jsonb), 'duplicate', 'exact resend is a duplicate');
select is(tests.sub(tests.val('ev')::jsonb || '{"payload": {"x": 1}}'), 'duplicate_mismatch',
  'same event_id with another payload is a mismatch');

-- Review Focus 2: повтор пачки, первая часть которой уже записана
select is(
  (select jsonb_agg(r ->> 'status') from jsonb_array_elements(public.submit_events(jsonb_build_array(
     tests.val('ev')::jsonb,
     tests.ev('timer.stopped', '{}', jsonb_build_object('stage_id', tests.wid('s1'))),
     tests.ev('timer.stopped', '{}', jsonb_build_object('stage_id', tests.wid('s1')))))) r),
  '["duplicate", "accepted", "accepted"]'::jsonb,
  'a resent batch keeps stored events and accepts the rest');

-- личность раньше содержимого; причины не раскрывают чужой турнир
select is(tests.sub(tests.ev('timer.stopped', '{}',
    jsonb_build_object('author_user_id', tests.wid('u_j1')))),
  'rejected:not_authorized', 'cannot write as another user');
select is(tests.sub(tests.ev('timer.stopped') || jsonb_build_object('tournament_id', gen_random_uuid())),
  'rejected:not_authorized', 'unknown tournament');
select is(
  tests.submit(tests.ev('no.such_type', '{"junk": true}',
    '{"event_id": "00000000-0000-7000-8000-000000000001"}', 'b')),
  tests.submit(tests.ev('timer.stopped') || '{"event_id": "00000000-0000-7000-8000-000000000001",
                                              "tournament_id": "00000000-0000-7000-8000-00000000abcd"}'),
  'foreign and non-existent tournaments get the same answer, even for a garbage payload');
select is(tests.sub(tests.ev('timer.stopped', '{}', '{"source": "legacy_import"}')),
  'rejected:legacy_source_mismatch', 'legacy source from a normal user');
select is(tests.sub(tests.ev('timer.stopped', '{}', '{"event_id": "nope"}')),
  'rejected:malformed_envelope', 'malformed envelope');
select is(tests.sub(tests.ev('timer.stopped', jsonb_build_object('x', repeat('a', 17000)))),
  'rejected:payload_too_large', 'payload over 16 KB');
reset role;

do $$ begin perform tests.login(tests.wid('u_hj')); end $$;
set local role authenticated;
select is(tests.sub(tests.ev('timer.stopped', '{}', jsonb_build_object('device_id', tests.val('d1')))),
  'rejected:not_authorized', 'device of another user');
reset role;

do $$ begin perform tests.login(tests.wid('u_none')); end $$;
set local role authenticated;
select is(tests.sub(tests.ev('no.such_type')), 'rejected:not_authorized',
  'a user without an assignment gets not_authorized before any content check');
reset role;

do $$
declare v uuid := gen_random_uuid();
begin
  insert into auth.users (id, email, aud, role)
  values (v, 'np-' || v || '@test.local', 'authenticated', 'authenticated');
  insert into public.app_user (id) values (v);
  perform tests.login(v);
end $$;
set local role authenticated;
select is(tests.sub(tests.ev('timer.stopped')), 'rejected:no_person', 'user without a person');
reset role;

select is((select count(*)::int from public.event_log
           where tournament_id in (tests.wid('t'), tests.wid('t', 'b'))),
  3, 'identity, size and malformed rejections leave no rows');

-- устройство и аренда
do $$
declare v_scope jsonb := jsonb_build_object('disciplines', jsonb_build_array(tests.wid('td')));
begin
  perform tests.put('lease_ok', tests.lease(tests.wid('u_time'), tests.val('d1')::uuid, v_scope)::text);
  perform tests.put('lease_other', tests.lease(tests.wid('u_j2'), tests.val('d2')::uuid,
    '{"targets": [2]}')::text);
  perform tests.put('lease_expired', tests.lease(tests.wid('u_time'), tests.val('d1')::uuid,
    v_scope, '30 seconds')::text);
  perform tests.login(tests.wid('u_time'));
end $$;
set local role authenticated;
select is(tests.sub(tests.ev('timer.stopped', '{}', jsonb_build_object('stage_id', tests.wid('s1'),
    'device_id', tests.val('d1'), 'lease_id', tests.val('lease_other')))),
  'rejected:not_authorized', 'lease of another person');
select is(tests.sub(tests.ev('timer.stopped', '{}', jsonb_build_object('stage_id', tests.wid('s1'),
    'device_id', tests.val('d1'), 'lease_id', tests.val('lease_expired'), 'client_seq', 1))),
  'quarantined:lease_expired', 'expired lease goes to quarantine');
select is(tests.sub(tests.ev('timer.stopped', '{}', jsonb_build_object('stage_id', tests.wid('s1'),
    'device_id', tests.val('d1'), 'lease_id', tests.val('lease_ok'), 'client_seq', 2,
    'client_recorded_at', now() - interval '1 day'))),
  'quarantined:client_time_out_of_lease', 'device clock before the lease was issued');
select is(tests.sub(tests.ev('timer.stopped', '{}', jsonb_build_object('stage_id', tests.wid('s1'),
    'device_id', tests.val('d1'), 'lease_id', tests.val('lease_ok'), 'client_seq', 2))),
  'duplicate_mismatch', 'the same (device_id, client_seq) with another event_id');
reset role;
update public.device set revoked_at = now() - interval '1 second' where id = tests.val('d1')::uuid;
set local role authenticated;
select is(tests.sub(tests.ev('timer.stopped', '{}', jsonb_build_object('stage_id', tests.wid('s1'),
    'device_id', tests.val('d1'), 'lease_id', tests.val('lease_ok'), 'client_seq', 3))),
  'quarantined:device_revoked', 'revoked device goes to quarantine');
reset role;

-- ручная выгрузка очереди (§6.8)
do $$ begin perform tests.login(tests.wid('u_hj')); end $$;
set local role authenticated;
select is(tests.sub(tests.ev('timer.stopped', '{}', jsonb_build_object('stage_id', tests.wid('s1'),
    'source', 'manual_import', 'author_user_id', tests.wid('u_time'),
    'device_id', tests.val('d1'), 'client_seq', 10))),
  'quarantined:manual_import', 'head judge uploads a judge queue into quarantine');
reset role;
do $$ begin perform tests.login(tests.wid('u_j2')); end $$;
set local role authenticated;
select is(tests.sub(tests.ev('timer.stopped', '{}', jsonb_build_object('stage_id', tests.wid('s1'),
    'source', 'manual_import', 'author_user_id', tests.wid('u_time'), 'client_seq', 11))),
  'rejected:not_authorized', 'manual upload needs quarantine.resolve');
reset role;

-- Review Focus 1: лимит частоты, затем следующее окно (свежий пользователь u_rate).
update public.platform_setting set value = '2' where key = 'ingest_rate_per_user';
do $$ begin perform tests.login(tests.val('u_rate')::uuid); end $$;
set local role authenticated;
do $$
begin
  perform tests.put('rate', public.submit_events(jsonb_build_array(
    tests.ev('timer.stopped', '{}', jsonb_build_object('stage_id', tests.wid('s1'))),
    tests.ev('timer.stopped', '{}', jsonb_build_object('stage_id', tests.wid('s1'))),
    tests.ev('timer.stopped', '{}', jsonb_build_object('stage_id', tests.wid('s1')))))::text);
end $$;
select is(
  (select jsonb_agg(x ->> 'status') from jsonb_array_elements(tests.val('rate')::jsonb) x),
  '["accepted", "accepted", "retry"]'::jsonb,
  'over the user limit the event gets retry');
select ok((tests.val('rate')::jsonb -> 2 ->> 'retry_after_ms')::int between 1 and 60000,
  'retry carries retry_after_ms');
reset role;
select is((select count(*)::int from public.event_log
           where event_id = (tests.val('rate')::jsonb -> 2 ->> 'event_id')::uuid),
  0, 'rate-limited event is not stored');
update public.ingest_rate set window_start = window_start - interval '1 minute';
set local role authenticated;
select is(tests.sub(tests.ev('timer.stopped', '{}', jsonb_build_object('stage_id', tests.wid('s1')))),
  'accepted', 'next window accepts again');
reset role;

-- импорт: stage.legacy_certified на начатом этапе импортного турнира
update public.tournament set import_owned = true,
  settings = settings || '{"import_mode": true}' where id = tests.wid('t', 'b');
do $$
begin
  perform tests.force_start(tests.wid('s1', 'b'));
  perform tests.login(tests.wid('u_hj', 'b'));
end $$;
set local role nysana_import;
select is(tests.sub(tests.ev('stage.legacy_certified', '{}', jsonb_build_object(
    'stage_id', tests.wid('s1', 'b'), 'source', 'legacy_import',
    'client_recorded_at', '2026-09-11T10:00:00Z'), 'b')),
  'accepted', 'import role writes legacy events into its import-mode tournament');
select is(tests.sub(tests.ev('stage.legacy_certified', '{}', jsonb_build_object(
    'stage_id', tests.wid('s1'), 'source', 'legacy_import',
    'client_recorded_at', '2026-09-11T10:00:00Z'))),
  'rejected:legacy_source_mismatch', 'import role outside import mode');
reset role;
select is((select effective_at from public.event_log
           where tournament_id = tests.wid('t', 'b') and source = 'legacy_import'),
  '2026-09-11T10:00:00Z'::timestamptz, 'legacy effective_at is client_recorded_at');

select throws_ok('select public.submit_events((select jsonb_agg(x) from generate_series(1, 101) x))',
  '22023', null, 'batch over 100 events is refused');

select * from finish();
rollback;
```

- [ ] **Step 3: Run test to verify it fails**

Run: `npx supabase db reset && npx supabase test db supabase/tests/ingest_identity.test.sql`
Expected: FAIL — `function public.submit_events(jsonb) does not exist`.

- [ ] **Step 4: Миграция**

`supabase/migrations/20260924000800_ingest_pipeline.sql`:

```sql
-- nysana:migration expand
-- Приём событий: RPC, конвейер, шаги 1–7 (дополнение §6.1–§6.2).
-- Шаги 8+ — заглушки, их заменяют миграции задач 9–12.

create type nysana_private.verdict as (reject text, quarantine text);

create function nysana_private.set_result(p_status text, p_reason text, p_retry_ms int default null)
returns void language sql set search_path = '' as $$
  select set_config('nysana.ingest_result',
    jsonb_strip_nulls(jsonb_build_object(
      'status', p_status, 'reason', p_reason, 'retry_after_ms', p_retry_ms))::text,
    true);
$$;

-- Хеш конверта для распознавания повторов. Без source и lease_id:
-- событие из ручной выгрузки и то же событие с устройства — повтор (§6.8).
create function nysana_private.event_hash(e public.event_log) returns bytea
language sql stable set search_path = '' as $$
  select extensions.digest(convert_to(jsonb_build_array(
    e.type, e.tournament_id, e.stage_id, e.device_id, e.client_seq,
    e.on_behalf_of_person_id, e.supersedes_event_id, e.authority_ref,
    e.client_recorded_at, e.payload)::text, 'UTF8'), 'sha256')
$$;

create function nysana_private.apply_ctx(e public.event_log, ctx jsonb)
returns public.event_log language plpgsql immutable set search_path = '' as $$
begin
  if ctx ? 'stage_id' then e.stage_id := (ctx ->> 'stage_id')::uuid; end if;
  if ctx ? 'unit_id' then e.unit_id := (ctx ->> 'unit_id')::uuid; end if;
  if ctx ? 'side' then e.side := (ctx ->> 'side')::smallint; end if;
  if ctx ? 'level' then e.level := ctx ->> 'level'; end if;
  return e;
end $$;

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
    if v_n > coalesce(v_limit, 600) then
      return greatest(1, ceil(extract(epoch from
        (v_window + interval '1 minute' - clock_timestamp())) * 1000))::int;
    end if;
  end loop;
  return null;
end $$;

-- Заглушки шагов 8–18 (заменяются задачами 9–12).
create function nysana_private.ingest_content(e public.event_log) returns text
language plpgsql stable security definer set search_path = '' as $$
begin return null; end $$;

create function nysana_private.ingest_resolve(e public.event_log) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin return '{}'::jsonb; end $$;

create function nysana_private.ingest_structure(e public.event_log, ctx jsonb) returns text
language plpgsql security definer set search_path = '' as $$
begin return null; end $$;

create function nysana_private.ingest_authorize(
  e public.event_log, ctx jsonb, p_lease public.scoring_lease)
returns nysana_private.verdict
language plpgsql stable security definer set search_path = '' as $$
begin return (null, null)::nysana_private.verdict; end $$;

create function nysana_private.ingest_lock(e public.event_log, ctx jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
begin return ctx; end $$;

create function nysana_private.ingest_conditions(e public.event_log, ctx jsonb)
returns nysana_private.verdict
language plpgsql security definer set search_path = '' as $$
begin return (null, null)::nysana_private.verdict; end $$;

create function nysana_private.ingest_counters(e public.event_log, ctx jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
begin return '{}'::jsonb; end $$;

create function nysana_private.ingest_apply(e public.event_log, ctx jsonb) returns void
language plpgsql security definer set search_path = '' as $$
begin return; end $$;

create function nysana_private.ingest_after(e public.event_log) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if e.ingest_status <> 'rejected' then
    perform pg_notify('events', e.tournament_id::text);
  end if;
end $$;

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
        'quarantine.resolve', '{}', e.server_received_at) then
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
    v_q := v_q || 'manual_import';
  end if;
  if e.device_id is not null and exists (
      select 1 from public.device d
      where d.id = e.device_id and d.revoked_at is not null
        and d.revoked_at <= e.server_received_at) then
    v_q := v_q || 'device_revoked';
  end if;
  if e.lease_id is not null and (
      (v_lease.revoked_at is not null and v_lease.revoked_at <= e.server_received_at)
      or v_lease.expires_at <= e.server_received_at) then
    v_q := v_q || 'lease_expired';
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
    v_q := v_q || 'client_time_out_of_lease';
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

-- invoker: current_user — реальная роль вставляющего (authenticated,
-- nysana_import, postgres у функций security definer).
create function nysana_private.event_log_bi() returns trigger
language plpgsql set search_path = '' as $$
begin
  return nysana_private.ingest(new, current_user::text);
end $$;
create trigger event_log_ingest before insert on public.event_log
  for each row execute function nysana_private.event_log_bi();

create function nysana_private.event_log_ai() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  perform nysana_private.ingest_after(new);
  return null;
end $$;
create trigger event_log_after after insert on public.event_log
  for each row execute function nysana_private.event_log_ai();

create function nysana_private.submit_one(p jsonb) returns jsonb
language plpgsql security invoker set search_path = '' as $$
declare
  v_event_id text := p ->> 'event_id';
  v_res text;
begin
  perform set_config('nysana.ingest_result', '', true);
  begin
    insert into public.event_log (
      event_id, tournament_id, org_id, stage_id, device_id, lease_id,
      author_user_id, author_person_id, on_behalf_of_person_id, source,
      client_seq, type, payload, payload_hash, supersedes_event_id,
      authority_ref, client_recorded_at, effective_at, ingest_status)
    values (
      (p ->> 'event_id')::uuid,
      (p ->> 'tournament_id')::uuid,
      null,
      (p ->> 'stage_id')::uuid,
      (p ->> 'device_id')::uuid,
      (p ->> 'lease_id')::uuid,
      coalesce((p ->> 'author_user_id')::uuid, auth.uid()),
      null,
      (p ->> 'on_behalf_of_person_id')::uuid,
      coalesce(p ->> 'source', 'device')::public.event_source,
      (p ->> 'client_seq')::bigint,
      p ->> 'type',
      coalesce(p -> 'payload', 'null'::jsonb),
      '\x'::bytea,
      (p ->> 'supersedes_event_id')::uuid,
      (p ->> 'authority_ref')::uuid,
      (p ->> 'client_recorded_at')::timestamptz,
      now(),
      'rejected');
  exception
    when lock_not_available then
      return jsonb_build_object('event_id', v_event_id, 'status', 'retry',
        'reason', 'lock_timeout', 'retry_after_ms', 500);
    when unique_violation then
      return jsonb_build_object('event_id', v_event_id, 'status', 'retry',
        'reason', 'concurrent_duplicate', 'retry_after_ms', 100);
    when insufficient_privilege then
      return jsonb_build_object('event_id', v_event_id, 'status', 'rejected',
        'reason', 'not_authorized');
    when invalid_text_representation or invalid_datetime_format
         or datetime_field_overflow or not_null_violation
         or numeric_value_out_of_range then
      return jsonb_build_object('event_id', v_event_id, 'status', 'rejected',
        'reason', 'malformed_envelope');
  end;
  v_res := nullif(current_setting('nysana.ingest_result', true), '');
  if v_res is null then
    raise exception 'ingest produced no result for %', v_event_id;
  end if;
  return v_res::jsonb || jsonb_build_object('event_id', v_event_id);
end $$;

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
create function nysana_private.lease_of(p_lease uuid, p_person uuid, p_device uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.scoring_lease l
                 where l.id = p_lease and l.person_id = p_person
                   and l.device_id is not distinct from p_device)
$$;
create function nysana_private.import_tournament(p_tournament uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.tournament t
                 where t.id = p_tournament and t.import_owned
                   and coalesce((t.settings ->> 'import_mode')::boolean, false))
$$;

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
  and author_user_id = auth.uid()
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
```

- [ ] **Step 5: Run test to verify it passes**

Run: `npx supabase db reset && npx supabase test db`
Expected: `Result: PASS`.

- [ ] **Step 6: Commit**

```bash
git add supabase
git commit -m "feat(db): submit_events and ingest pipeline: identity first, size and rate limits, duplicates

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---
