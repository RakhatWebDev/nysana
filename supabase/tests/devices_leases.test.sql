begin;
\ir _support/helpers.psql
select plan(43);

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

-- устройство и начало работы (сессия токена существует: I4)
insert into auth.sessions (id, user_id) values ('11111111-1111-4111-8111-111111111111', tests.wid('u_j1'));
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
-- ревью раунда 1, #4: null или неразбираемая версия — тоже core_version_too_old
select throws_ok(format($f$select public.start_work(%L, %L, '{"targets": [1]}', %L)$f$,
    tests.wid('t'), tests.val('dev'), null), 'P0001', 'core_version_too_old',
  'a missing core version is treated as too old');
select throws_ok(format($f$select public.start_work(%L, %L, '{"targets": [1]}', '1.x.0')$f$,
    tests.wid('t'), tests.val('dev')), 'P0001', 'core_version_too_old',
  'an unparsable core version is treated as too old, not a raw error');
reset role;
update public.tournament set starts_on = current_date - 5, ends_on = current_date - 3
  where id = tests.wid('t');
set local role authenticated;
select throws_ok(format($f$select public.start_work(%L, %L, '{"targets": [1]}', '0.1.0')$f$,
    tests.wid('t'), tests.val('dev')), 'P0001', 'tournament_ended',
  'a tournament past its lease window refuses new leases');
reset role;
update public.tournament set starts_on = current_date, ends_on = current_date + 2
  where id = tests.wid('t');
do $$ begin perform tests.login(tests.wid('u_j2')); end $$;
set local role authenticated;
select throws_ok(format($f$select public.start_work(%L, %L, '{"targets": [2]}', '0.1.0')$f$,
    tests.wid('t'), tests.val('dev')), '42501', null, 'a device of another user');
reset role;

-- ревью раунда 1, #2: устаревшая (истёкшая) аренда не даёт персоналу турнира
-- прав над устройством — только владелец или оператор платформы
do $$
begin
  perform tests.put('d5', tests.device(tests.wid('u_j1'))::text);
  perform tests.put('lease5', tests.lease(tests.wid('u_j1'), tests.val('d5')::uuid,
    '{"targets": [1]}', '1 second')::text);
end $$;
do $$ begin perform tests.login(tests.wid('u_director')); end $$;
set local role authenticated;
select throws_ok(format($f$select public.revoke_device(%L)$f$, tests.val('d5')),
  '42501', null, 'device revoke authority ignores an already-expired lease');
reset role;

-- отзыв устройства директором: аренды и сессия (строка сессии создана выше)
do $$ begin perform tests.login(tests.wid('u_director')); end $$;
set local role authenticated;
do $$ begin perform public.revoke_device(tests.val('dev')::uuid); end $$;
reset role;
select ok((select revoked_at is not null from public.device where id = tests.val('dev')::uuid)
      and (select bool_and(revoked_at is not null) from public.scoring_lease where device_id = tests.val('dev')::uuid)
      and not exists (select 1 from auth.sessions where id = '11111111-1111-4111-8111-111111111111'),
  'revoking a device revokes its leases and ends its session');

-- ревью раунда 1, #2/#3: отзыв аренды — по её собственному турниру, не по
-- любой аренде того же устройства
do $$ begin perform tests.world('b'); end $$;
do $$ begin perform tests.login(tests.wid('u_j1')); end $$;
set local role authenticated;
do $$
begin
  perform tests.put('dev2', public.register_device('tablet-2', 'android')::text);
  perform tests.put('lease2', public.start_work(tests.wid('t'), tests.val('dev2')::uuid,
    '{"targets": [1]}', '0.1.0')::text);
end $$;
reset role;
do $$ begin perform tests.login(tests.wid('u_j2')); end $$;
set local role authenticated;
select throws_ok(format($f$select public.revoke_device(%L)$f$, tests.val('dev2')),
  '42501', null, 'a plain judge cannot revoke another user''s device');
select throws_ok(format($f$select public.revoke_lease(%L)$f$,
    tests.val('lease2')::jsonb ->> 'lease_id'), '42501', null,
  'a plain judge cannot revoke another user''s lease');
reset role;
do $$ begin perform tests.login(tests.wid('u_director', 'b')); end $$;
set local role authenticated;
select throws_ok(format($f$select public.revoke_device(%L)$f$, tests.val('dev2')),
  '42501', null, 'staff of another tournament cannot revoke this device');
select throws_ok(format($f$select public.revoke_lease(%L)$f$,
    tests.val('lease2')::jsonb ->> 'lease_id'), '42501', null,
  'staff of another tournament cannot revoke this lease');
reset role;
do $$ begin perform tests.login(tests.wid('u_j1')); end $$;
set local role authenticated;
do $$ begin perform public.revoke_lease((tests.val('lease2')::jsonb ->> 'lease_id')::uuid); end $$;
reset role;
select ok((select revoked_at is not null from public.scoring_lease
           where id = (tests.val('lease2')::jsonb ->> 'lease_id')::uuid),
  'the lease owner can revoke their own lease');

do $$ begin perform tests.login(tests.wid('u_j1')); end $$;
set local role authenticated;
do $$
begin
  perform tests.put('dev4', public.register_device('tablet-4', 'android')::text);
  perform tests.put('lease4', public.start_work(tests.wid('t'), tests.val('dev4')::uuid,
    '{"targets": [1]}', '0.1.0')::text);
end $$;
reset role;
do $$ begin perform tests.login(tests.wid('u_hj')); end $$;
set local role authenticated;
do $$ begin perform public.revoke_lease((tests.val('lease4')::jsonb ->> 'lease_id')::uuid); end $$;
reset role;
select ok((select revoked_at is not null from public.scoring_lease
           where id = (tests.val('lease4')::jsonb ->> 'lease_id')::uuid),
  'staff of the lease''s own tournament can revoke it (quarantine.resolve)');

-- ревью раунда 2, #e: сильный тест на смешение турниров — у устройства ЕСТЬ
-- живая аренда в турнире b (не только "никакой связи"), поэтому старая
-- (по-устройству, а не по-аренде) проверка ошибочно разрешила бы отзыв через
-- полномочия b (см. probe3.sql, P3).
do $$
begin
  perform tests.put('d6', tests.device(tests.wid('u_j1'))::text);
  perform tests.put('lease6a', tests.lease(tests.wid('u_j1'), tests.val('d6')::uuid,
    '{"targets": [1]}')::text);
  perform tests.lease(tests.wid('u_j1'), tests.val('d6')::uuid, '{}', '8 hours', 'b');
end $$;
do $$ begin perform tests.login(tests.wid('u_director', 'b')); end $$;
set local role authenticated;
select throws_ok(format($f$select public.revoke_lease(%L)$f$, tests.val('lease6a')),
  '42501', null,
  'tournament b staff cannot revoke a tournament-a lease even from a device with a live lease in b too');
reset role;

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

-- Весь тест — одна открытая транзакция pgTAP: настоящий events_since (его
-- горизонт — pg_snapshot_xmin текущего снимка) не увидит ничего из неё же.
-- Для проверки самой видимости events_visible вызывается напрямую с
-- горизонтом искусственно за текущей транзакцией (как и раньше).
create function pg_temp.hz() returns xid8 language sql as $$
  select (pg_current_xact_id()::text::bigint + 1)::text::xid8
$$;
create function pg_temp.visible(p_user text) returns int language plpgsql as $$
declare n int;
begin
  perform tests.login(tests.wid(p_user));
  select count(*) into n from nysana_private.events_visible(tests.wid('t'), null, null,
    pg_temp.hz(), 1000) v
  where v.type = 'score.entered';
  return n;
end $$;
select is(pg_temp.visible('u_j1'), 1, 'judge 1 sees only target 1 scores');
select is(pg_temp.visible('u_hj'), 2, 'head judge sees all scores');
do $$ begin perform tests.login(tests.wid('u_j1')); end $$;
select is((select count(*)::int from public.events_since(tests.wid('t'))), 0,
  'events of an open transaction are above the horizon');

-- ревью раунда 2, #c: без всякого отношения к турниру — пусто, ни данных, ни
-- маркера (иначе продвижение курсора работало бы оракулом активности
-- турнира для постороннего). Раунд 2, #e: турнир b теперь ДЕЙСТВИТЕЛЬНО
-- содержит событие (вставлено напрямую, с tx_id заведомо ниже горизонта —
-- независимо от того, что весь тест сам сидит в одной открытой транзакции;
-- см. probe4.sql), а не просто "пустой турнир", который был бы empty и без
-- всякой проверки прав.
do $$
declare org uuid; x bigint := pg_current_xact_id()::text::bigint;
begin
  select org_id into org from public.tournament where id = tests.wid('t', 'b');
  set local session_replication_role = replica;
  insert into public.event_log (seq, tx_id, event_id, tournament_id, org_id, stage_id, level,
      author_user_id, author_person_id, source, type, payload, payload_hash, effective_at,
      ingest_status)
  values (900101, (x - 5)::text::xid8, gen_random_uuid(), tests.wid('t', 'b'), org,
      tests.wid('s1', 'b'), 'stage', tests.wid('u_hj', 'b'),
      tests.person_of(tests.wid('u_hj', 'b')), 'device', 'probe.hidden_from_outsiders',
      '{}', '\x00', now(), 'accepted');
  set local session_replication_role = origin;
end $$;
do $$ begin perform tests.login(tests.wid('u_hj', 'b')); end $$;
select is((select count(*)::int from nysana_private.events_visible(tests.wid('t', 'b'), null, null,
    pg_temp.hz(), 1000)), 1, 'own staff of tournament b sees its own event');
do $$ begin perform tests.login(tests.wid('u_hj')); end $$;
select is((select count(*)::int from nysana_private.events_visible(tests.wid('t', 'b'), null, null,
    pg_temp.hz(), 1000)), 0, 'staff of a different tournament sees nothing there, not even a marker');
do $$ begin perform tests.login(tests.wid('u_none')); end $$;
select is((select count(*)::int from public.events_since(tests.wid('t', 'b'))), 0,
  'a non-member reading a tournament that has events sees empty (real horizon, commit-independent)');
select is((select count(*)::int from nysana_private.events_visible(gen_random_uuid(), null, null,
    pg_temp.hz(), 1000)), 0, 'a nonexistent tournament answers empty the same way');

set local role authenticated;
select throws_ok(format($f$select count(*) from public.events_since(%L, null, null, -1)$f$,
    tests.wid('t')), '22023', null, 'a negative limit is refused');
select throws_ok(format($f$select count(*) from public.events_since(%L, 'not-a-cursor')$f$,
    tests.wid('t')), '22023', null, 'a malformed cursor is refused, not a raw parse error');
reset role;

-- Курсор из трёх частей (eff_tx, eff_seq, own_seq): следующая страница берёт
-- всё это у последней полученной строки. 'advance' сохраняет их под
-- <key>_event/_tx/_seq/_own; 'after' — ключ предыдущего шага (null — с
-- самого начала). Возвращает ПОСЛЕДНЮЮ (по тому же порядку) из полученных
-- строк — не первую: иначе большой p_limit ловил бы не ту позицию.
create function pg_temp.advance(p_key text, p_user text, p_after text, p_limit int default 1)
returns void language plpgsql as $$
declare
  v record;
  at xid8;
  aseq bigint;
  aown bigint;
begin
  perform tests.login(tests.wid(p_user));
  if p_after is not null then
    at := nullif(tests.val(p_after || '_tx'), '')::xid8;
    aseq := nullif(tests.val(p_after || '_seq'), '')::bigint;
    aown := nullif(tests.val(p_after || '_own'), '')::bigint;
  end if;
  select r.event_id, r.tx_id, r.seq, r.own_seq into v
  from nysana_private.events_visible(tests.wid('t'), at, aseq, pg_temp.hz(), p_limit, aown) r
  order by r.tx_id::xid8 desc, r.seq desc, r.own_seq desc
  limit 1;
  perform tests.put(p_key || '_event', coalesce(v.event_id::text, ''));
  perform tests.put(p_key || '_tx', coalesce(v.tx_id, ''));
  perform tests.put(p_key || '_seq', coalesce(v.seq::text, ''));
  perform tests.put(p_key || '_own', coalesce(v.own_seq::text, ''));
end $$;

-- ревью раунда 2, #a: несколько событий, принятых ОДНИМ quarantine.resolved,
-- получают одинаковый (eff_tx, eff_seq) — страница, кончившаяся внутри такой
-- группы, не должна терять остаток (own_seq разбивает эту "ничью").
do $$
begin
  perform tests.put('d7', tests.device(tests.wid('u_j1'))::text);
  perform tests.put('stale7', tests.lease(tests.wid('u_j1'), tests.val('d7')::uuid,
    '{"targets": [1]}', '30 seconds')::text);
end $$;
select pg_temp.advance('base', 'u_hj', null, 1000000);
do $$ begin perform tests.login(tests.wid('u_j1')); end $$;
set local role authenticated;
do $$
begin
  perform tests.put('g1', tests.submit(tests.ev('score.entered', jsonb_build_object('subject',
      jsonb_build_object('subject', 'end', 'entry_id', tests.wid('e1'), 'end', 2),
      'value', '{"kind": "total", "total": 6}'::jsonb),
    jsonb_build_object('stage_id', tests.wid('s1'), 'device_id', tests.val('d7'),
      'lease_id', tests.val('stale7')))) ->> 'event_id');
  perform tests.put('g2', tests.submit(tests.ev('score.entered', jsonb_build_object('subject',
      jsonb_build_object('subject', 'end', 'entry_id', tests.wid('e2'), 'end', 1),
      'value', '{"kind": "total", "total": 6}'::jsonb),
    jsonb_build_object('stage_id', tests.wid('s1'), 'device_id', tests.val('d7'),
      'lease_id', tests.val('stale7')))) ->> 'event_id');
end $$;
reset role;
select is((select count(*)::int from public.event_log where event_id in
    (tests.val('g1')::uuid, tests.val('g2')::uuid) and ingest_status = 'quarantined'),
  2, 'both events under the expired lease are quarantined, not accepted directly');
select is((select count(*)::int from nysana_private.events_visible(tests.wid('t'), null, null,
    pg_temp.hz(), 1000000) v where v.event_id in (tests.val('g1')::uuid, tests.val('g2')::uuid)),
  0, 'neither event of the pending group is visible before it is resolved');
do $$ begin perform tests.login(tests.wid('u_hj')); end $$;
set local role authenticated;
do $$ begin perform tests.submit(tests.ev('quarantine.resolved', jsonb_build_object('outcome',
  'accept', 'event_ids', jsonb_build_array(tests.val('g1'), tests.val('g2'))))); end $$;
reset role;
select pg_temp.advance('gp1', 'u_j1', 'base', 1);
select is(tests.val('gp1_event'), tests.val('g1'),
  'the first event accepted by the group resolution arrives first, paging from before the group');
select pg_temp.advance('gp2', 'u_j1', 'gp1', 1);
select is(tests.val('gp2_event'), tests.val('g2'),
  'the second event of the same resolution still arrives — not lost behind the shared cursor');
select pg_temp.advance('gp3', 'u_j1', 'gp2', 1);
select is(tests.val('gp3_event'), '', 'nothing more remains once both group members are consumed');

-- ревью раунда 2, #b: маркер — последняя строка кандидатов в их собственном
-- порядке, а не независимые max(tx)/max(seq)/max(own_seq): при параллельных
-- фиксациях (старая транзакция получила более поздний seq) независимые
-- максимумы могут не соответствовать никакой настоящей строке и оказаться
-- дальше настоящего следующего видимого события — тогда оно теряется
-- навсегда (см. probe3.sql, P4).
do $$
declare org uuid; x bigint := pg_current_xact_id()::text::bigint; ua uuid; ub uuid;
begin
  select org_id into org from public.tournament where id = tests.wid('t');
  insert into public.result_unit (stage_id, tournament_id, org_id, kind, entry_id, seq)
    values (tests.wid('s1'), tests.wid('t'), org, 'end', tests.wid('e3'), 9) returning id into ua;
  insert into public.result_unit (stage_id, tournament_id, org_id, kind, entry_id, seq)
    values (tests.wid('s1'), tests.wid('t'), org, 'end', tests.wid('e1'), 9) returning id into ub;
  set local session_replication_role = replica;
  insert into public.event_log (seq, tx_id, event_id, tournament_id, org_id, stage_id, unit_id,
      side, level, author_user_id, author_person_id, source, type, payload, payload_hash,
      effective_at, ingest_status) values
    (900010, (x - 2)::text::xid8, 'cccccccc-0000-4000-8000-000000000001', tests.wid('t'), org,
     tests.wid('s1'), ua, 1, 'unit', tests.wid('u_hj'), tests.person_of(tests.wid('u_hj')),
     'device', 'probe.inv_a', '{}', '\x00', now(), 'accepted'),
    (900001, (x - 1)::text::xid8, 'cccccccc-0000-4000-8000-000000000002', tests.wid('t'), org,
     tests.wid('s1'), ua, 1, 'unit', tests.wid('u_hj'), tests.person_of(tests.wid('u_hj')),
     'device', 'probe.inv_b', '{}', '\x00', now(), 'accepted'),
    (900002, (x - 1)::text::xid8, 'cccccccc-0000-4000-8000-000000000003', tests.wid('t'), org,
     tests.wid('s1'), ub, 1, 'unit', tests.wid('u_hj'), tests.person_of(tests.wid('u_hj')),
     'device', 'probe.visible', '{}', '\x00', now(), 'accepted');
  set local session_replication_role = origin;
  perform tests.put('cc_tx', (x - 3)::text);
  perform tests.put('cc_seq', '');
  perform tests.put('cc_own', '');
end $$;
select pg_temp.advance('cc1', 'u_j1', 'cc', 2);
select is(tests.val('cc1_event'), '',
  'a page whose two out-of-order candidates are both invisible still returns a marker, not a phantom skip');
select pg_temp.advance('cc2', 'u_j1', 'cc1', 1);
select is(tests.val('cc2_event'), 'cccccccc-0000-4000-8000-000000000003',
  'the genuinely visible event past the out-of-order pair is not skipped');

-- база для следующей проверки: одним броском (как u_hj, кто видит всё) —
-- сразу после всего, что уже случилось, включая три синтетические строки
-- выше (у них нарочно маленький tx_id, так что они сортируются раньше
-- обычных событий этого теста).
select pg_temp.advance('base2', 'u_hj', null, 1000000);

-- ревью раунда 2, #d: явный ORDER BY на выходе — без него порядок строк не
-- гарантирован.
do $$ begin perform tests.login(tests.wid('u_j1')); end $$;
set local role authenticated;
do $$
begin
  perform tests.put('w1', tests.submit(tests.ev('score.entered', jsonb_build_object('subject',
      jsonb_build_object('subject', 'end', 'entry_id', tests.wid('e1'), 'end', 7),
      'value', '{"kind": "total", "total": 5}'::jsonb),
    jsonb_build_object('stage_id', tests.wid('s1')))) ->> 'event_id');
  perform tests.put('w2', tests.submit(tests.ev('score.entered', jsonb_build_object('subject',
      jsonb_build_object('subject', 'end', 'entry_id', tests.wid('e2'), 'end', 2),
      'value', '{"kind": "total", "total": 5}'::jsonb),
    jsonb_build_object('stage_id', tests.wid('s1')))) ->> 'event_id');
end $$;
reset role;
do $$
declare ids uuid[];
begin
  perform tests.login(tests.wid('u_j1'));
  select array_agg(event_id) into ids from nysana_private.events_visible(tests.wid('t'),
    tests.val('base2_tx')::xid8, tests.val('base2_seq')::bigint, pg_temp.hz(), 1000,
    tests.val('base2_own')::bigint);
  perform tests.put('worder', ids::text);
end $$;
select is(tests.val('worder'),
  array[tests.val('w1')::uuid, tests.val('w2')::uuid]::text,
  'events_visible returns rows in cursor order on its own, not by caller luck');

select * from finish();
rollback;
