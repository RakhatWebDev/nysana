begin;
\ir _support/helpers.psql
select plan(15);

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
update public.tournament_discipline set params_validated_hash = repeat('c', 64) where id = tests.wid('td');
select is((select params_validated_hash from public.tournament_discipline where id = tests.wid('td')),
  repeat('c', 64), 'worker records parameter validation');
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
-- финальная волна: import_tournament_update теперь требует import_mode
-- в USING (не только import_owned), так что после выхода RLS уже не
-- выбирает строку для UPDATE — попытка включить обратно молча не меняет
-- ничего (до import_mode_one_way, живущего под ней, дело не доходит).
update public.tournament set settings = settings || '{"import_mode": true}' where id = tests.val('imp_t')::uuid;
select is((select settings ->> 'import_mode' from public.tournament where id = tests.val('imp_t')::uuid), 'false',
  'import cannot turn import_mode back on (§2.2: the exit is one-way)');
select throws_ok(format($f$insert into public.category (tournament_id, key, name, sex)
    values (%L, 'women2', '{"en": "Women"}', 'f')$f$, tests.val('imp_t')),
  '42501', null, 'config write stays refused after the reversal attempt');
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
