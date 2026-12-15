begin;
\ir _support/helpers.psql
select plan(12);

-- Ребёнку 18 (T19, 20261222000200): управляющий выпускает код, выросший
-- подопечный забирает профиль сам, управление заканчивается.
do $$
declare v_parent uuid; v_parent2 uuid; v_kid uuid; v_grown uuid; v_young uuid;
begin
  v_parent := tests.new_user('parent');
  v_parent2 := tests.new_user('parent2');
  insert into public.person (family_name, given_name, birth_date, is_minor_profile,
                             guardian_consent_at, guardian_consent_by)
    values ('Grown', 'G', current_date - interval '18 years 1 day', false, now(), v_parent)
    returning id into v_grown;
  insert into public.person (family_name, given_name, birth_date, is_minor_profile,
                             guardian_consent_at, guardian_consent_by)
    values ('Young', 'Y', current_date - interval '12 years', true, now(), v_parent)
    returning id into v_young;
  insert into public.person_manager (person_id, user_id, relation) values
    (v_grown, v_parent, 'parent'), (v_grown, v_parent2, 'parent'), (v_young, v_parent, 'parent');
  -- Новый пользователь без профиля — выросший ребёнок.
  v_kid := gen_random_uuid();
  insert into auth.users (id, email, aud, role)
    values (v_kid, 'kid-' || v_kid || '@test.local', 'authenticated', 'authenticated');
  insert into public.app_user (id) values (v_kid);
  perform tests.put('parent', v_parent::text);
  perform tests.put('parent2', v_parent2::text);
  perform tests.put('stranger', tests.new_user('stranger')::text);
  perform tests.put('kid', v_kid::text);
  perform tests.put('grown', v_grown::text);
  perform tests.put('young', v_young::text);
end $$;

select ok(not has_function_privilege('anon', 'public.manager_issue_handover_code(uuid)', 'execute'),
  'guests cannot issue');

do $$ begin perform tests.login(tests.val('stranger')::uuid); end $$;
set local role authenticated;
select throws_ok(format('select public.manager_issue_handover_code(%L)', tests.val('grown')),
  '42501', 'not_authorized', 'only a manager issues');
reset role;

do $$ begin perform tests.login(tests.val('parent')::uuid); end $$;
set local role authenticated;
select throws_ok(format('select public.manager_issue_handover_code(%L)', tests.val('young')),
  'P0001', 'minor_requires_guardian', 'not before 18');
select matches(public.manager_issue_handover_code(tests.val('grown')::uuid),
  '^[A-HJKMNP-Z2-9]{5}-[A-HJKMNP-Z2-9]{5}$', 'a code for an adult ward');
reset role;
do $$ begin perform tests.put('code1', (select code from nysana_private.claim_code
  where person_id = tests.val('grown')::uuid and revoked_at is null)); end $$;

do $$ begin perform tests.login(tests.val('parent2')::uuid); end $$;
set local role authenticated;
select lives_ok(format('select public.manager_issue_handover_code(%L)', tests.val('grown')),
  'the second parent can issue too');
reset role;
select ok((select revoked_at is not null from nysana_private.claim_code
           where code = tests.val('code1')), 'the new code revokes the old one');
select is((select count(*)::int from nysana_private.claim_code
           where person_id = tests.val('grown')::uuid and revoked_at is null and used_at is null),
  1, 'one live code');
do $$ begin perform tests.put('code2', (select code from nysana_private.claim_code
  where person_id = tests.val('grown')::uuid and revoked_at is null)); end $$;

-- Выросший забирает профиль.
do $$ begin perform tests.login(tests.val('kid')::uuid); end $$;
set local role authenticated;
select throws_ok(format('select public.claim_profile_with_code(%L)', tests.val('code1')),
  'P0001', 'claim_code_invalid', 'the old code no longer works');
select is(public.claim_profile_with_code(tests.val('code2')) ->> 'role', 'owner',
  'the grown-up takes the profile');
reset role;
select is((select person_id from public.app_user where id = tests.val('kid')::uuid),
  tests.val('grown')::uuid, 'the profile is theirs');
select is((select count(*)::int from public.person_manager
           where person_id = tests.val('grown')::uuid and ended_at is null),
  0, 'parents no longer manage it');

do $$ begin perform tests.login(tests.val('parent')::uuid); end $$;
set local role authenticated;
select throws_ok(format('select public.manager_issue_handover_code(%L)', tests.val('grown')),
  '42501', 'not_authorized', 'after the handover the parent cannot issue');
reset role;

select * from finish();
rollback;
