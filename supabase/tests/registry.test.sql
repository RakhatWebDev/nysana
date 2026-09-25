begin;
\ir _support/helpers.psql
select plan(15);

do $$
declare v_op uuid;
begin
  perform tests.world();
  perform tests.world('b');
  update public.person set birth_date = '2001-02-03' where id = tests.wid('p1');
  v_op := tests.new_user('operator');
  insert into public.platform_staff (user_id, role) values (v_op, 'operator');
  perform tests.put('op', v_op::text);
end $$;

create function pg_temp.claim(p_delegation text, p_doc text default 'ZQ 98-7654X') returns text
language sql as $$
  select public.submit_person_claim(tests.wid('t'), tests.wid(p_delegation), 'F-code', 'G-code',
    null, 'LATIN', '2000-01-01', 'm', 'KZ', p_doc)::text
$$;

do $$ begin perform tests.login(tests.wid('u_tm1')); end $$;
set local role authenticated;
select throws_ok($$ select pg_temp.claim('d1') $$, 'P0001', 'doc_hash_key_missing',
  'without the key the number is not accepted');
reset role;
do $$ begin perform vault.create_secret('test-key', 'doc_hash_key'); end $$;
set local role authenticated;
do $$ begin perform tests.put('c1', pg_temp.claim('d1')); end $$;
select throws_ok($$ select pg_temp.claim('d2') $$, '42501', null,
  'a team manager files claims only for own delegation');
reset role;
select is((select doc_hash from public.person_claim where id = tests.val('c1')::uuid),
  encode(extensions.hmac('ZQ987654X', 'test-key', 'sha256'), 'hex'),
  'doc_hash is HMAC of the normalized number');
select ok(not exists (select 1 from public.person_claim c where c::text like '%ZQ%')
      and not exists (select 1 from public.config_audit a where a::text like '%ZQ%'),
  'the document number is stored nowhere in plain text');

-- разбор секретарём
do $$ begin perform tests.login(tests.wid('u_sec')); end $$;
set local role authenticated;
do $$ begin perform tests.put('p_new', public.resolve_person_claim(tests.val('c1')::uuid, 'create')::text); end $$;
select throws_ok(format('select public.resolve_person_claim(%L, %L)', tests.val('c1'), 'reject'),
  'P0001', 'claim_not_pending', 'a claim is resolved once');
reset role;
select is((select family_name || ':' || (select value from public.person_identifier
           where person_id = tests.val('p_new')::uuid and kind = 'doc_hash')
           from public.person where id = tests.val('p_new')::uuid),
  'F-code:' || encode(extensions.hmac('ZQ987654X', 'test-key', 'sha256'), 'hex'),
  'create makes a person with the doc_hash identifier');
select is((select jsonb_build_array(family_name, given_name, birth_date, status, purged_at is not null)
           from public.person_claim where id = tests.val('c1')::uuid),
  '[null, null, null, "created", true]'::jsonb, 'resolved claim keeps no personal fields');

do $$ begin perform tests.login(tests.wid('u_tm1')); end $$;
set local role authenticated;
do $$ begin perform tests.put('c2', pg_temp.claim('d1', null)); end $$;
reset role;
do $$ begin perform tests.login(tests.wid('u_sec')); end $$;
set local role authenticated;
do $$ begin perform public.resolve_person_claim(tests.val('c2')::uuid, 'link', tests.wid('p1')); end $$;
reset role;
select is((select status::text || ':' || resolved_person_id from public.person_claim where id = tests.val('c2')::uuid),
  'linked:' || tests.wid('p1'), 'link binds the claim to an existing person');

-- слияние — только оператор
do $$ begin perform tests.login(tests.wid('u_sec')); end $$;
set local role authenticated;
select throws_ok(format('select public.merge_person(%L, %L)', tests.val('p_new'), tests.wid('p1')),
  '42501', null, 'only the platform operator merges people');
reset role;
do $$ begin perform tests.login(tests.val('op')::uuid); end $$;
set local role authenticated;
do $$ begin perform public.merge_person(tests.val('p_new')::uuid, tests.wid('p1')); end $$;
reset role;
select is((select merged_into from public.person where id = tests.val('p_new')::uuid), tests.wid('p1'),
  'operator merges a duplicate');
set local role authenticated;
do $$ begin perform public.unmerge_person(tests.val('p_new')::uuid); end $$;
reset role;
select is((select merged_into from public.person where id = tests.val('p_new')::uuid), null,
  'operator unmerges');

-- полные данные
do $$ begin perform tests.login(tests.wid('u_sec')); end $$;
set local role authenticated;
select is((public.person_full(tests.wid('p1'))).birth_date, '2001-02-03'::date,
  'secretary of a tournament where the person is entered reads the birth date');
reset role;
do $$ begin perform tests.login(tests.wid('u_sec', 'b')); end $$;
set local role authenticated;
select throws_ok(format('select public.person_full(%L)', tests.wid('p1')), '42501', null,
  'secretary of another tournament does not read full data');
reset role;
do $$ begin perform tests.login(tests.wid('u_j1')); end $$;
set local role authenticated;
select throws_ok(format('select public.person_full(%L)', tests.wid('p1')), '42501', null,
  'a judge does not read full personal data');
reset role;
do $$
declare v_fed uuid; v_adm uuid;
begin
  v_fed := tests.new_org('federation');
  v_adm := tests.new_user('fed-admin');
  insert into public.org_membership (org_id, user_id, role) values (v_fed, v_adm, 'admin');
  update public.person set country = 'KZ' where id = tests.val('p_new')::uuid;
  perform tests.login(v_adm);
end $$;
set local role authenticated;
select is((public.person_full(tests.val('p_new')::uuid)).id, tests.val('p_new')::uuid,
  'admin of the person''s national federation reads full data');
reset role;

select * from finish();
rollback;
