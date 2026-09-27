begin;
\ir _support/helpers.psql
select plan(18);

do $$ begin perform tests.world(); perform tests.force_start(tests.wid('s1')); end $$;

-- 1) organization: UPDATE держал полный набор колонок — организатор мог
-- переставить kind/country и стать federation своей же страны, открыв
-- себе person_full любого человека этой страны (ревью «важно» #1).
do $$
declare v_admin uuid;
begin
  v_admin := tests.new_user('u_orgadmin');
  insert into public.org_membership (org_id, user_id, role) values (tests.wid('org'), v_admin, 'admin');
  perform tests.put('org_admin', v_admin::text);
  perform tests.login(v_admin);
end $$;
set local role authenticated;
select throws_ok(format('update public.organization set kind = %L where id = %L', 'federation', tests.wid('org')),
  '42501', null, 'an org admin cannot promote their organization to federation');
select throws_ok(format('update public.organization set country = %L where id = %L', 'KZ', tests.wid('org')),
  '42501', null, 'an org admin cannot touch country either, even unchanged');
update public.organization set name = '{"en": "Renamed Org"}'::jsonb where id = tests.wid('org');
select is((select name from public.organization where id = tests.wid('org')), '{"en": "Renamed Org"}'::jsonb,
  'the granted columns (name) still update normally');
reset role;
select is((select kind from public.organization where id = tests.wid('org')), 'organizer'::public.org_kind,
  'the organization stays organizer after the rejected attempts');
do $$
declare v_target uuid;
begin
  insert into public.person (family_name, given_name, country) values ('Leak', 'Target', 'KZ') returning id into v_target;
  perform tests.put('leak_person', v_target::text);
end $$;
do $$ begin perform tests.login(tests.val('org_admin')::uuid); end $$;
set local role authenticated;
select throws_ok(format('select public.person_full(%L)', tests.val('leak_person')), '42501', null,
  'person_full stays closed: the org never actually became a federation');
reset role;

-- 2) org_read: подзапрос сравнивал t.org_id с id, которое внутри exists
-- резолвится в t.id (турнир), не в organization.id — персонал никогда не
-- видел организацию своего турнира (ревью минор).
do $$ begin perform tests.login(tests.wid('u_j1')); end $$;
set local role authenticated;
select is(tests.count_as(format('select 1 from public.organization where id = %L', tests.wid('org'))),
  1::bigint, 'staff of a tournament reads its organizer''s organization row');
reset role;
do $$ begin perform tests.login(tests.wid('u_none')); end $$;
set local role authenticated;
select is(tests.count_as(format('select 1 from public.organization where id = %L', tests.wid('org'))),
  0::bigint, 'an outsider still does not see the organization');
reset role;

-- 3) discipline: импорт мог вставлять дисциплины без org_id, подмешивая их
-- к платформенному (org_id null) каталогу.
do $$ begin perform tests.login(tests.wid('u_hj')); end $$;
set local role nysana_import;
select throws_ok(format($f$insert into public.discipline (org_id, key, name, format_key, format_version)
    values (null, %L, '{"en": "Leak"}', 'altyn_orda.puta', 1)$f$,
    'leak-' || left(gen_random_uuid()::text, 8)),
  '42501', null, 'import cannot insert a discipline without an org_id');
select lives_ok(format($f$insert into public.discipline (org_id, key, name, format_key, format_version)
    values (%L, %L, '{"en": "Owned"}', 'altyn_orda.puta', 1)$f$, tests.wid('org'),
    'owned-' || left(gen_random_uuid()::text, 8)),
  'import can still insert a discipline that names an org_id');
reset role;

-- 4) nysana_import: политика UPDATE на tournament проверяла только
-- import_owned (никогда не сбрасывается) — импорт мог продолжать писать
-- турнир и после выключения import_mode (ревью «важно» #2).
do $$ begin perform tests.login(tests.wid('u_hj')); end $$;
set local role nysana_import;
do $$
declare v_org uuid; v_t uuid;
begin
  insert into public.organization (kind, name, country) values ('organizer', '{"en": "Imp"}', 'KZ')
  returning id into v_org;
  insert into public.tournament (org_id, slug, name, starts_on, ends_on, timezone, status, settings)
  values (v_org, 'imp-exit-' || left(gen_random_uuid()::text, 8), '{"en": "Imp"}', '2026-09-11', '2026-09-15',
          'Asia/Atyrau', 'closed', '{"import_mode": true}')
  returning id into v_t;
  perform tests.put('imp2_t', v_t::text);
end $$;
update public.tournament set name = '{"en": "Imp renamed"}'::jsonb where id = tests.val('imp2_t')::uuid;
select is((select name from public.tournament where id = tests.val('imp2_t')::uuid), '{"en": "Imp renamed"}'::jsonb,
  'import writes its own tournament while import_mode is on');
update public.tournament set settings = settings || '{"import_mode": false}' where id = tests.val('imp2_t')::uuid;
select is((select settings ->> 'import_mode' from public.tournament where id = tests.val('imp2_t')::uuid), 'false',
  'the exit itself still succeeds (the old row was still in import_mode)');
update public.tournament set name = '{"en": "Should not stick"}'::jsonb where id = tests.val('imp2_t')::uuid;
select is((select name from public.tournament where id = tests.val('imp2_t')::uuid), '{"en": "Imp renamed"}'::jsonb,
  'after import_mode is off, updating the tournament changes nothing');
reset role;

-- 5) reapproval authority: rules.reapproval_signed accepted any signature of
-- a decided protest case, not only the deciding one — the same hole
-- certification.revoked already closed.
update public.tournament
  set settings = jsonb_set(settings, '{protest_board,roles}', '["credentials_chair", "head_judge"]')
  where id = tests.wid('t');
update public.tournament_discipline set params_validated_hash = repeat('a', 64) where id = tests.wid('td');
do $$ begin perform tests.login(tests.wid('u_td')); end $$;
set local role authenticated;
select is(tests.sub(tests.ev('rules.approve',
    jsonb_build_object('tournament_discipline_id', tests.wid('td'), 'rules_hash', repeat('a', 64)))),
  'accepted', 'rules are approved for the discipline');
reset role;
do $$ begin perform tests.login(tests.wid('u_j1')); end $$;
set local role authenticated;
do $$
begin
  perform tests.submit(tests.ev('score.entered', jsonb_build_object('subject',
    jsonb_build_object('subject', 'end', 'entry_id', tests.wid('e1'), 'end', 1),
    'value', '{"kind": "total", "total": 7}'::jsonb), jsonb_build_object('stage_id', tests.wid('s1'))));
  perform tests.submit(tests.ev('score.submitted', jsonb_build_object('subject',
    jsonb_build_object('subject', 'end', 'entry_id', tests.wid('e1'), 'end', 1)),
    jsonb_build_object('stage_id', tests.wid('s1'))));
end $$;
reset role;
do $$ begin perform tests.put('rp', gen_random_uuid()::text); perform tests.login(tests.wid('u_tm1')); end $$;
set local role authenticated;
select is(tests.sub(tests.ev('protest.filed', jsonb_build_object('protest_id', tests.val('rp'),
    'subject', jsonb_build_object('subject', 'end', 'entry_id', tests.wid('e1'), 'end', 1)),
    jsonb_build_object('stage_id', tests.wid('s1')))),
  'accepted', 'a protest is filed against the confirmed end');
reset role;
do $$ begin perform tests.login(tests.wid('u_cred')); end $$;
set local role authenticated;
do $$
begin
  perform tests.put('sig1', (tests.submit(tests.ev('protest.decision_signed',
    jsonb_build_object('protest_id', tests.val('rp'), 'outcome', 'upheld'),
    jsonb_build_object('stage_id', tests.wid('s1')))) ->> 'event_id'));
end $$;
reset role;
do $$ begin perform tests.login(tests.wid('u_hj')); end $$;
set local role authenticated;
do $$
begin
  perform tests.put('sig2', (tests.submit(tests.ev('protest.decision_signed',
    jsonb_build_object('protest_id', tests.val('rp'), 'outcome', 'upheld'),
    jsonb_build_object('stage_id', tests.wid('s1')))) ->> 'event_id'));
end $$;
reset role;
select is((select status || ':' || outcome from public.protest_case where id = tests.val('rp')::uuid),
  'decided:upheld', 'the board decides on the second signature');
select isnt(tests.val('sig1'), tests.val('sig2'), 'the two signatures are different events');
update public.stage set lifecycle = 'certified' where id = tests.wid('s1');
do $$ begin perform tests.login(tests.wid('u_td')); end $$;
set local role authenticated;
select is(tests.sub(tests.ev('rules.reapproval_signed', jsonb_build_object(
    'tournament_discipline_id', tests.wid('td'), 'from_version', 1, 'to_version', 2, 'reason_code', 'bug'),
    jsonb_build_object('authority_ref', tests.val('sig1')))),
  'rejected:authority_required',
  'a non-deciding signature of a decided protest does not authorize reapproval of a certified stage');
reset role;
do $$ begin perform tests.login(tests.wid('u_hj')); end $$;
set local role authenticated;
select is(tests.sub(tests.ev('rules.reapproval_signed', jsonb_build_object(
    'tournament_discipline_id', tests.wid('td'), 'from_version', 1, 'to_version', 2, 'reason_code', 'bug'),
    jsonb_build_object('authority_ref', tests.val('sig2')))),
  'accepted', 'the deciding signature does authorize it');
reset role;

select * from finish();
rollback;
