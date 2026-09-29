begin;
\ir _support/helpers.psql
select plan(19);

-- Реестр для роли импорта (подпроект 5, задача 7): import_person_claim —
-- заявка → решение → очистка личных полей, только nysana_import и только в
-- своём турнире в режиме импорта.
do $$
declare v_imp uuid;
begin
  perform tests.world();
  perform tests.world('b');
  perform tests.world('c');
  perform tests.world('d');
  update public.tournament set import_owned = true,
    settings = settings || '{"import_mode": true}' where id = tests.wid('t');
  -- c: второй турнир импорта; d: импорт уже закрыт (import_mode выключен)
  update public.tournament set import_owned = true,
    settings = settings || '{"import_mode": true}' where id = tests.wid('t', 'c');
  update public.tournament set import_owned = true,
    settings = settings || '{"import_mode": false}' where id = tests.wid('t', 'd');
  v_imp := tests.new_user('importer');
  perform tests.put('imp', v_imp::text);
  perform tests.put('claim1', gen_random_uuid()::text);
  perform tests.put('person1', gen_random_uuid()::text);
  perform tests.put('claim2', gen_random_uuid()::text);
  perform tests.put('claim3', gen_random_uuid()::text);
  perform tests.login(v_imp);
end $$;

create function pg_temp.claim(p_claim text, p_action text, p_person uuid, p_world text default 'a')
returns uuid language sql as $$
  select public.import_person_claim(tests.val(p_claim)::uuid, tests.wid('t', p_world),
    tests.wid('d1', p_world), 'Code-F', '', 'm', 'Aurelia', p_action, p_person)
$$;

set local role nysana_import;
select is(pg_temp.claim('claim1', 'create', tests.val('person1')::uuid),
  tests.val('person1')::uuid, 'create returns the given person id');
select is(pg_temp.claim('claim1', 'create', tests.val('person1')::uuid),
  tests.val('person1')::uuid, 'the same decision again is a repeat, not a second person');
select throws_ok(
  format('select pg_temp.claim(%L, %L, %L::uuid)', 'claim1', 'link', tests.wid('p1')),
  'P0001', 'claim_already_resolved', 'another decision on a resolved claim is refused');
select is(pg_temp.claim('claim2', 'link', tests.wid('p1')::uuid), tests.wid('p1')::uuid,
  'link returns the existing person');
select throws_ok(
  format('select pg_temp.claim(%L, %L, %L::uuid)', 'claim3', 'link', gen_random_uuid()),
  '22023', 'unknown person', 'link needs an existing person');
select throws_ok(
  format('select pg_temp.claim(%L, %L, %L::uuid, %L)', 'claim3', 'create', gen_random_uuid(), 'b'),
  '42501', 'not_authorized', 'a tournament not in import mode (or not the importer''s) is refused');
select throws_ok(
  format('select pg_temp.claim(%L, %L, %L::uuid)', 'claim3', 'reject', gen_random_uuid()),
  '22023', null, 'reject is not an import decision');
select throws_ok(
  format('select pg_temp.claim(%L, %L, %L::uuid, %L)', 'claim3', 'create', gen_random_uuid(), 'd'),
  '42501', 'not_authorized', 'an import tournament whose import mode is off is refused');
select throws_ok(
  format('select pg_temp.claim(%L, %L, %L::uuid, %L)', 'claim1', 'create', tests.val('person1'), 'c'),
  '42501', 'not_authorized', 'a claim id of another tournament is not_authorized');
select throws_ok(
  format('select public.import_person_claim(%L, %L, %L, %L, %L, %L, %L, %L, %L)',
    tests.val('claim3'), tests.wid('t'), tests.wid('d1', 'c'), 'F', '', 'm', 'KZ', 'create',
    gen_random_uuid()),
  '23503', null, 'a delegation of another tournament is refused');
reset role;

select is((select count(*)::int from public.person where id = tests.val('person1')::uuid), 1,
  'one person created');
select is((select consent_status::text || ':' || consent_source::text
           from public.person where id = tests.val('person1')::uuid),
  'unknown:legacy', 'imported person: consent unknown, source legacy');
select is((select status::text || ':' || (purged_at is not null)::text || ':'
                  || coalesce(family_name, '-') || ':' || coalesce(country, '-')
           from public.person_claim where id = tests.val('claim1')::uuid),
  'created:true:-:-', 'the claim is resolved and its personal fields purged');
select is((select submitted_by::text || ':' || resolved_by::text
           from public.person_claim where id = tests.val('claim2')::uuid),
  tests.val('imp') || ':' || tests.val('imp'), 'the claim records the importing operator');
select is((select count(*)::int from public.person_claim where id = tests.val('claim3')::uuid), 0,
  'refused calls leave no claim');
select is((select tournament_id from public.person_claim where id = tests.val('claim1')::uuid),
  tests.wid('t'), 'the claim of another tournament is untouched');

-- только роль импорта
do $$ begin perform tests.login(tests.wid('u_director')); end $$;
set local role authenticated;
select throws_ok(
  format('select public.import_person_claim(%L, %L, %L, %L, %L, %L, %L, %L, %L)',
    gen_random_uuid(), tests.wid('t'), tests.wid('d1'), 'F', 'G', 'm', 'KZ', 'create', gen_random_uuid()),
  '42501', null, 'authenticated cannot call the import registry function');
reset role;
-- service_role не видит схему tests: запрос собираем заранее
select format('select public.import_person_claim(%L, %L, %L, %L, %L, %L, %L, %L, %L)',
    gen_random_uuid(), tests.wid('t'), tests.wid('d1'), 'F', 'G', 'm', 'KZ', 'create',
    gen_random_uuid()) as svc_call \gset
set local role service_role;
select throws_ok(:'svc_call', '42501', null, 'service_role cannot call it');
reset role;
set local role anon;
select throws_ok(
  format('select public.import_person_claim(%L, %L, %L, %L, %L, %L, %L, %L, %L)',
    gen_random_uuid(), tests.wid('t'), tests.wid('d1'), 'F', 'G', 'm', 'KZ', 'create', gen_random_uuid()),
  '42501', null, 'anon cannot call it either');
reset role;

select * from finish();
rollback;
