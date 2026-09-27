### Task 18: Устройства, аренда, отзыв, `events_since`

**Files:**
- Create: `supabase/migrations/20260924001800_devices_leases.sql`
- Create: `supabase/tests/devices_leases.test.sql`

**Interfaces:**
- Consumes: `device`, `scoring_lease`, `staff_assignment`, `is_member`, `scope_is_empty`, `scope_covers`, `covers_area`, `area_of`, `has_perm`, `is_platform_operator`, настройки `lease_day_end_local`, `lease_grace`, `min_core_version`.
- Produces:
  - `nysana_private.lease_expiry(p_tournament uuid, p_at timestamptz) returns timestamptz` (дополнение §7) — самый ранний момент «конец дня `d` + `lease_grace`» позже `p_at` для дней `starts_on..ends_on`; конец дня — `(d + lease_day_end_local)::timestamp at time zone timezone`; `null`, если турнир закончился;
  - `nysana_private.scope_within(p_req jsonb, p_scope jsonb) returns boolean` — запрошенная область внутри области назначения (каждое непустое измерение назначения задано в запросе и содержит его значения; `delegation_id` совпадает);
  - `public.register_device(p_label text, p_platform public.device_platform) returns uuid` — `session_id` из `auth.jwt() ->> 'session_id'`;
  - `public.start_work(p_tournament uuid, p_device uuid, p_scope jsonb, p_core_version text) returns jsonb` — `{lease_id, scope, issued_at, expires_at}`. Исключения:
    - `42501 not_authorized` — устройство не вызывающего или отозвано; вызывающий не член турнира;
    - `P0001 not_enabled_in_v1` — `platform = 'web'`;
    - `P0001 core_version_too_old`;
    - `P0001 scope_not_assigned`;
    - `P0001 tournament_ended`;
  - `public.revoke_lease(p_lease uuid)`, `public.revoke_device(p_device uuid)`:
    - кто может: владелец, оператор платформы или человек с `staff.manage` или `quarantine.resolve` в турнире аренды этого устройства;
    - отзыв устройства ставит `revoked_at`, отзывает все аренды устройства и удаляет строку `auth.sessions` с его `session_id`;
  - `nysana_private.covers_stage(p_tournament uuid, p_stage uuid) returns boolean` — у вызывающего есть назначение, покрывающее этап по дисциплине и категории; мишень и делегация не учитываются;
  - `nysana_private.events_visible(p_tournament uuid, p_after_tx xid8, p_after_seq bigint, p_horizon xid8, p_limit int)` и `public.events_since(p_tournament uuid, p_after_tx text default null, p_after_seq bigint default null, p_limit int default 1000)`:
    - отдают события, принятые сразу или из карантина, строго ниже горизонта, после курсора `(tx_id, seq)`;
    - видимость:
      - событие стороны — по области заявки стороны;
      - событие уровня матча — по области любой стороны матча;
      - событие уровня этапа — `covers_stage`;
      - события уровня турнира не отдаются;
    - `events_since` берёт горизонт `pg_snapshot_xmin(pg_current_snapshot())`, лимит — не больше 1000.

- [ ] **Step 1: Write the failing test**

`supabase/tests/devices_leases.test.sql`:

```sql
begin;
\ir _support/helpers.psql
select plan(18);

do $$ begin perform tests.world(); perform tests.force_start(tests.wid('s1')); end $$;

create function pg_temp.local(p_day int, p_time text, p_tz text default 'Asia/Almaty') returns timestamptz
language sql as $$ select ((current_date + p_day) + p_time::time)::timestamp at time zone p_tz $$;

-- срок аренды по дням турнира (22:00 + 2 ч, Asia/Almaty, три дня)
select is(nysana_private.lease_expiry(tests.wid('t'), pg_temp.local(0, '10:00')),
  pg_temp.local(0, '22:00') + interval '2 hours', 'daytime lease ends at day end plus grace');
select is(nysana_private.lease_expiry(tests.wid('t'), pg_temp.local(0, '23:00')),
  pg_temp.local(0, '22:00') + interval '2 hours', 'after day end, within grace — same deadline');
select is(nysana_private.lease_expiry(tests.wid('t'), pg_temp.local(1, '00:30')),
  pg_temp.local(1, '22:00') + interval '2 hours', 'after grace — the next competition day');
select is(nysana_private.lease_expiry(tests.wid('t'), pg_temp.local(3, '00:30')),
  null, 'no lease after the last day');
-- переход на летнее время: Europe/Berlin, 2027-03-28
update public.tournament set timezone = 'Europe/Berlin', starts_on = '2027-03-27', ends_on = '2027-03-29'
  where id = tests.wid('t');
select is(nysana_private.lease_expiry(tests.wid('t'), '2027-03-27T09:00:00Z'),
  '2027-03-27T23:00:00Z'::timestamptz, 'winter time: 22:00+01 + 2 h');
select is(nysana_private.lease_expiry(tests.wid('t'), '2027-03-28T09:00:00Z'),
  '2027-03-28T22:00:00Z'::timestamptz, 'summer time: 22:00+02 + 2 h');
update public.tournament set timezone = 'Asia/Almaty', starts_on = current_date, ends_on = current_date + 2
  where id = tests.wid('t');

-- устройство и начало работы
do $$ begin perform tests.login(tests.wid('u_j1'), '11111111-1111-4111-8111-111111111111'); end $$;
set local role authenticated;
do $$
begin
  perform tests.put('dev', public.register_device('tablet-1', 'android')::text);
  perform tests.put('web', public.register_device('laptop', 'web')::text);
end $$;
reset role;
select is((select session_id::text || ':' || platform from public.device where id = tests.val('dev')::uuid),
  '11111111-1111-4111-8111-111111111111:android', 'device keeps the auth session');
set local role authenticated;
do $$ begin perform tests.put('lease', public.start_work(tests.wid('t'), tests.val('dev')::uuid,
  '{"targets": [1]}', '0.1.0')::text); end $$;
reset role;
select is((tests.val('lease')::jsonb ->> 'expires_at')::timestamptz,
  nysana_private.lease_expiry(tests.wid('t'), now()), 'lease expiry is computed per lease');
select is((select scope from public.scoring_lease where id = (tests.val('lease')::jsonb ->> 'lease_id')::uuid),
  '{"targets": [1]}'::jsonb, 'lease scope is the requested scope');
set local role authenticated;
select throws_ok(format($f$select public.start_work(%L, %L, '{"targets": [2]}', '0.1.0')$f$,
    tests.wid('t'), tests.val('dev')), 'P0001', 'scope_not_assigned', 'a lease only inside the assignment');
select throws_ok(format($f$select public.start_work(%L, %L, '{}', '0.1.0')$f$,
    tests.wid('t'), tests.val('dev')), 'P0001', 'scope_not_assigned', 'a target judge cannot lease the whole tournament');
select throws_ok(format($f$select public.start_work(%L, %L, '{"targets": [1]}', '0.1.0')$f$,
    tests.wid('t'), tests.val('web')), 'P0001', 'not_enabled_in_v1', 'no web leases in v1');
select throws_ok(format($f$select public.start_work(%L, %L, '{"targets": [1]}', '0.0.9')$f$,
    tests.wid('t'), tests.val('dev')), 'P0001', 'core_version_too_old', 'old clients get no lease');
reset role;
do $$ begin perform tests.login(tests.wid('u_j2')); end $$;
set local role authenticated;
select throws_ok(format($f$select public.start_work(%L, %L, '{"targets": [2]}', '0.1.0')$f$,
    tests.wid('t'), tests.val('dev')), '42501', null, 'a device of another user');
reset role;

-- отзыв устройства директором: аренды и сессия
insert into auth.sessions (id, user_id) values ('11111111-1111-4111-8111-111111111111', tests.wid('u_j1'));
do $$ begin perform tests.login(tests.wid('u_director')); end $$;
set local role authenticated;
do $$ begin perform public.revoke_device(tests.val('dev')::uuid); end $$;
reset role;
select ok((select revoked_at is not null from public.device where id = tests.val('dev')::uuid)
      and (select bool_and(revoked_at is not null) from public.scoring_lease where device_id = tests.val('dev')::uuid)
      and not exists (select 1 from auth.sessions where id = '11111111-1111-4111-8111-111111111111'),
  'revoking a device revokes its leases and ends its session');

-- events_since: видимость по области
do $$ begin perform tests.login(tests.wid('u_j1')); end $$;
set local role authenticated;
do $$ begin perform tests.submit(tests.ev('score.entered', jsonb_build_object('subject',
  jsonb_build_object('subject', 'end', 'entry_id', tests.wid('e1'), 'end', 1),
  'value', '{"kind": "total", "total": 5}'::jsonb), jsonb_build_object('stage_id', tests.wid('s1')))); end $$;
reset role;
do $$ begin perform tests.login(tests.wid('u_j2')); end $$;
set local role authenticated;
do $$ begin perform tests.submit(tests.ev('score.entered', jsonb_build_object('subject',
  jsonb_build_object('subject', 'end', 'entry_id', tests.wid('e3'), 'end', 1),
  'value', '{"kind": "total", "total": 5}'::jsonb), jsonb_build_object('stage_id', tests.wid('s1')))); end $$;
reset role;

create function pg_temp.visible(p_user text) returns int language plpgsql as $$
declare n int;
begin
  perform tests.login(tests.wid(p_user));
  select count(*) into n from nysana_private.events_visible(tests.wid('t'), null, null,
    (pg_current_xact_id()::text::bigint + 1)::text::xid8, 1000) v
  where v.type = 'score.entered';
  return n;
end $$;
select is(pg_temp.visible('u_j1'), 1, 'judge 1 sees only target 1 scores');
select is(pg_temp.visible('u_hj'), 2, 'head judge sees all scores');
do $$ begin perform tests.login(tests.wid('u_j1')); end $$;
select is((select count(*)::int from public.events_since(tests.wid('t'))), 0,
  'events of an open transaction are above the horizon');

select * from finish();
rollback;
```

(`events_visible` вызывается от `postgres` с `auth.uid()` из `tests.login`: функция `security definer`, видимость считает по вызывающему.)

- [ ] **Step 2: Run test to verify it fails**

Run: `npx supabase db reset && npx supabase test db supabase/tests/devices_leases.test.sql`
Expected: FAIL — `function nysana_private.lease_expiry(uuid, timestamp with time zone) does not exist`.

- [ ] **Step 3: Миграция**

`supabase/migrations/20260924001800_devices_leases.sql`:

```sql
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

create function nysana_private.can_revoke(p_owner uuid, p_device uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select p_owner = auth.uid()
      or nysana_private.is_platform_operator()
      or exists (select 1 from public.scoring_lease l
                 where l.device_id = p_device
                   and (nysana_private.has_perm(l.tournament_id, 'staff.manage')
                        or nysana_private.has_perm(l.tournament_id, 'quarantine.resolve')))
$$;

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
    and (l.ingest_status = 'accepted' or exists (
          select 1 from public.quarantine_outcome q
          where q.event_id = l.event_id and q.outcome = 'accept'))
    and case
      when l.level = 'stage' then nysana_private.covers_stage(p_tournament, l.stage_id)
      when l.level = 'match' then exists (
        select 1 from public.result_unit u2
        join public.result_unit_side s2 on s2.unit_id = u2.id
        where u2.match_id = u.match_id
          and nysana_private.covers_area(p_tournament, nysana_private.area_of(l.stage_id, s2.entry_id)))
      else nysana_private.covers_area(p_tournament,
             nysana_private.area_of(l.stage_id, coalesce(sd.entry_id, u.entry_id)))
    end
  order by l.tx_id, l.seq
  limit p_limit
$$;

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

revoke execute on function public.register_device(text, public.device_platform) from public, anon;
revoke execute on function public.start_work(uuid, uuid, jsonb, text) from public, anon;
revoke execute on function public.revoke_lease(uuid) from public, anon;
revoke execute on function public.revoke_device(uuid) from public, anon;
revoke execute on function public.events_since(uuid, text, bigint, int) from public, anon;
grant execute on function public.register_device(text, public.device_platform) to authenticated;
grant execute on function public.start_work(uuid, uuid, jsonb, text) to authenticated;
grant execute on function public.revoke_lease(uuid) to authenticated;
grant execute on function public.revoke_device(uuid) to authenticated;
grant execute on function public.events_since(uuid, text, bigint, int) to authenticated;
```

- [ ] **Step 4: Run all tests**

Run: `npx supabase db reset && npx supabase test db`
Expected: `Result: PASS`.

- [ ] **Step 5: Commit**

```bash
git add supabase
git commit -m "feat(db): device registration, per-day leases, device revocation and events_since

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---
