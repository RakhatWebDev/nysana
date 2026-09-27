### Task 22: Роли `nysana_worker` и `nysana_import`, fencing `proj_begin`, таймауты

**Files:**
- Create: `supabase/migrations/20260924002200_roles_worker.sql`
- Create: `supabase/tests/roles_worker.test.sql`

**Interfaces:**
- Consumes: роли задачи 5, `import_tournament` (задача 8), `worker_lease`.
- Produces:
  - `nysana_private.proj_begin(p_epoch bigint)` (исполнение — `nysana_worker`):
    - берёт `worker_lease FOR SHARE`;
    - эпоха не совпала → `P0001 stale_epoch`;
    - иначе отмечает транзакцию (`nysana.proj_tx`);
  - триггер `proj_guard` на `proj_*` и `worker_cursor`: запись от `nysana_worker` без `proj_begin` в этой же транзакции → `P0001 proj_begin_required` (§5.1);
  - права `nysana_worker`:
    - чтение всех таблиц `public`;
    - запись в `proj_*`, `worker_cursor`, `worker_lease`, `recompute_job`, `claim_candidates`;
    - изменение только `tournament_discipline.params_validated_hash` и `params_errors`;
    - `realtime.send`;
    - в `event_log` не пишет;
  - права `nysana_import` (§2.2):
    - вставка `organization`, `discipline` и `tournament` (у турнира `import_owned` ставит триггер);
    - изменение своих турниров (`import_owned`);
    - чтение, вставка и изменение `category`, `tournament_discipline`, `competition`, `stage`, `delegation`, `entry`, `entry_member`, `target_assignment` — только пока у турнира `import_mode = true` (`import_tournament`);
    - заявки на людей (`person_claim`) импорт проводит через процедуру реестра в подпроекте 5;
  - таймауты §9:
    - `authenticated` — `statement_timeout = 5s`, `idle_in_transaction_session_timeout = 10s`, `lock_timeout = 3s`;
    - `anon` — `statement_timeout = 5s`;
    - `nysana_worker` — `lock_timeout = 2s`.

- [ ] **Step 1: Write the failing test**

`supabase/tests/roles_worker.test.sql`:

```sql
begin;
\ir _support/helpers.psql
select plan(13);

do $$ begin perform tests.world(); perform tests.force_start(tests.wid('s1')); end $$;

-- воркер: fencing
set local role nysana_worker;
select throws_ok(format($f$insert into public.proj_standing (stage_id, entry_id, tournament_id, rank,
    computed_at_seq, core_version) values (%L, %L, %L, 1, 1, 'w')$f$,
    tests.wid('s1'), tests.wid('e1'), tests.wid('t')),
  'P0001', 'proj_begin_required', 'projections are written only after proj_begin');
select throws_ok('select nysana_private.proj_begin(7)', 'P0001', 'stale_epoch', 'a zombie epoch is refused');
select is((select epoch from public.worker_lease), 0::bigint, 'the worker reads its lease');
select lives_ok('select nysana_private.proj_begin(0)', 'current epoch begins a write');
select lives_ok(format($f$insert into public.proj_standing (stage_id, entry_id, tournament_id, rank,
    computed_at_seq, core_version) values (%L, %L, %L, 1, 1, 'w')$f$,
    tests.wid('s1'), tests.wid('e1'), tests.wid('t')),
  'worker writes projections after proj_begin');
select lives_ok(format('update public.tournament_discipline set params_validated_hash = %L where id = %L',
    repeat('c', 64), tests.wid('td')), 'worker records parameter validation');
select throws_ok(format($f$update public.tournament_discipline set params = '{}' where id = %L$f$, tests.wid('td')),
  '42501', null, 'worker does not change parameters');
select throws_ok(format($f$insert into public.event_log (event_id, tournament_id, org_id, author_user_id,
    author_person_id, source, type, payload, payload_hash, effective_at, ingest_status)
    values (gen_random_uuid(), %L, %L, %L, %L, 'device', 'timer.stopped', '{}', '\x00', now(), 'accepted')$f$,
    tests.wid('t'), tests.wid('org'), tests.wid('u_hj'), tests.person_of(tests.wid('u_hj'))),
  '42501', null, 'worker never writes the event log');
reset role;

-- импорт
do $$ begin perform tests.login(tests.wid('u_hj')); end $$;
set local role nysana_import;
do $$
declare v_org uuid; v_t uuid;
begin
  insert into public.organization (kind, name, country) values ('organizer', '{"en": "AO"}', 'KZ')
  returning id into v_org;
  insert into public.tournament (org_id, slug, name, starts_on, ends_on, timezone, status, settings)
  values (v_org, 'altyn-orda-2026', '{"en": "AO"}', '2026-09-11', '2026-09-15', 'Asia/Atyrau', 'closed',
          '{"import_mode": true}')
  returning id into v_t;
  perform tests.put('imp_t', v_t::text);
end $$;
select lives_ok(format($f$insert into public.category (tournament_id, key, name, sex)
    values (%L, 'men', '{"en": "Men"}', 'm')$f$, tests.val('imp_t')),
  'import writes the configuration of its tournament');
update public.tournament set settings = settings || '{"import_mode": false}' where id = tests.val('imp_t')::uuid;
select throws_ok(format($f$insert into public.category (tournament_id, key, name, sex)
    values (%L, 'women', '{"en": "Women"}', 'f')$f$, tests.val('imp_t')),
  '42501', null, 'after import mode is off the role loses write access');
select throws_ok(format($f$insert into public.category (tournament_id, key, name, sex)
    values (%L, 'x', '{"en": "X"}', 'x')$f$, tests.wid('t')),
  '42501', null, 'import never writes other tournaments');
reset role;
select is((select import_owned from public.tournament where id = tests.val('imp_t')::uuid), true,
  'a tournament created by the import role is import-owned');

-- таймауты
select ok(exists (select 1 from pg_db_role_setting s join pg_roles r on r.oid = s.setrole
                  where r.rolname = 'authenticated'
                    and s.setconfig @> array['statement_timeout=5s', 'lock_timeout=3s',
                                             'idle_in_transaction_session_timeout=10s']),
  'application role timeouts are set');

select * from finish();
rollback;
```

- [ ] **Step 2: Run test to verify it fails**

Run: `npx supabase db reset && npx supabase test db supabase/tests/roles_worker.test.sql`
Expected: FAIL — `function nysana_private.proj_begin(integer) does not exist` / `permission denied`.

- [ ] **Step 3: Миграция**

`supabase/migrations/20260924002200_roles_worker.sql`:

```sql
-- nysana:migration expand
-- Роль воркера (§5.1) с fencing, роль импорта (§2.2), таймауты (§9).

create function nysana_private.proj_begin(p_epoch bigint) returns void
language plpgsql security definer set search_path = '' as $$
declare v bigint;
begin
  select l.epoch into v from public.worker_lease l where l.singleton for share;
  if v is distinct from p_epoch then
    raise exception 'stale_epoch' using errcode = 'P0001';
  end if;
  perform set_config('nysana.proj_tx', pg_current_xact_id()::text, true);
end $$;
revoke execute on function nysana_private.proj_begin(bigint) from public;
grant execute on function nysana_private.proj_begin(bigint) to nysana_worker;

-- invoker: current_user — роль пишущего
create function nysana_private.proj_guard() returns trigger
language plpgsql set search_path = '' as $$
begin
  if current_user = 'nysana_worker'
     and coalesce(current_setting('nysana.proj_tx', true), '') <> pg_current_xact_id()::text then
    raise exception 'proj_begin_required' using errcode = 'P0001';
  end if;
  return coalesce(new, old);
end $$;

do $$
declare t text;
begin
  foreach t in array array[
    'proj_stage_status', 'proj_unit_score', 'proj_standing', 'proj_match', 'proj_bracket_slot',
    'proj_final_ranking', 'proj_team_standing', 'proj_protest', 'worker_cursor'
  ] loop
    execute format('create trigger proj_guard before insert or update or delete on public.%I
                    for each row execute function nysana_private.proj_guard()', t);
  end loop;
  -- воркер читает всё
  for t in select c.relname from pg_class c join pg_namespace n on n.oid = c.relnamespace
           where n.nspname = 'public' and c.relkind = 'r' loop
    execute format('grant select on public.%I to nysana_worker', t);
    execute format('create policy worker_read on public.%I for select to nysana_worker using (true)', t);
  end loop;
  -- и пишет только своё
  foreach t in array array[
    'proj_stage_status', 'proj_unit_score', 'proj_standing', 'proj_match', 'proj_bracket_slot',
    'proj_final_ranking', 'proj_team_standing', 'proj_protest', 'worker_cursor', 'worker_lease',
    'recompute_job', 'claim_candidates'
  ] loop
    execute format('grant insert, update, delete on public.%I to nysana_worker', t);
    execute format('create policy worker_write on public.%I for all to nysana_worker
                    using (true) with check (true)', t);
  end loop;
end $$;
grant update (params_validated_hash, params_errors) on public.tournament_discipline to nysana_worker;
create policy worker_validate on public.tournament_discipline for update to nysana_worker
  using (true) with check (true);
grant usage on schema realtime to nysana_worker;
grant execute on function realtime.send(jsonb, text, text, boolean) to nysana_worker;

-- импорт
grant execute on function nysana_private.uuid_v7() to nysana_import;
grant select, insert on public.organization, public.discipline to nysana_import;
grant select, insert, update on public.tournament to nysana_import;
create policy import_org on public.organization for all to nysana_import using (true) with check (true);
create policy import_discipline on public.discipline for all to nysana_import using (true) with check (true);
create policy import_tournament_insert on public.tournament for insert to nysana_import
  with check (true);
create policy import_tournament_own on public.tournament for select to nysana_import
  using (import_owned);
create policy import_tournament_update on public.tournament for update to nysana_import
  using (import_owned) with check (import_owned);
do $$
declare t text;
begin
  foreach t in array array[
    'category', 'tournament_discipline', 'competition', 'stage', 'delegation', 'entry',
    'entry_member', 'target_assignment'
  ] loop
    execute format('grant select, insert, update on public.%I to nysana_import', t);
    execute format('create policy import_config on public.%I for all to nysana_import
                    using (nysana_private.import_tournament(tournament_id))
                    with check (nysana_private.import_tournament(tournament_id))', t);
  end loop;
end $$;

-- таймауты (§9)
alter role authenticated set statement_timeout = '5s';
alter role authenticated set idle_in_transaction_session_timeout = '10s';
alter role authenticated set lock_timeout = '3s';
alter role anon set statement_timeout = '5s';
alter role nysana_worker set lock_timeout = '2s';
```

- [ ] **Step 4: Run all tests**

Run: `npx supabase db reset && npx supabase test db`
Expected: `Result: PASS`.

- [ ] **Step 5: Commit**

```bash
git add supabase
git commit -m "feat(db): worker role with epoch fencing, import role limited to import mode, role timeouts

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---
