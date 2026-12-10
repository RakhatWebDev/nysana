begin;
\ir _support/helpers.psql
select plan(18);

-- Согласие на публичную страницу (20261209000100_profile_publication.sql):
-- включает сам человек, его управляющий или оператор; посторонний — нет.
-- Имена только синтетические (Тестов / Testov).

create function pg_temp.auth_user(p_key text) returns uuid
language plpgsql as $$
declare v uuid := gen_random_uuid();
begin
  insert into auth.users (id, email, aud, role)
  values (v, p_key || '-' || v || '@test.local', 'authenticated', 'authenticated');
  perform tests.put(p_key, v::text);
  return v;
end $$;

create function pg_temp.id(p_key text) returns uuid
language sql stable as $$ select tests.val(p_key)::uuid $$;

create function pg_temp.published(p_key text) returns boolean
language sql stable as $$
  select exists (select 1 from public.person_public where person_id = pg_temp.id(p_key))
$$;

do $$
declare v_op uuid;
begin
  v_op := tests.new_user('operator');
  insert into public.platform_staff (user_id, role) values (v_op, 'operator');
  perform tests.put('op', v_op::text);
  perform tests.put('stranger', tests.new_user('stranger')::text);
  perform pg_temp.auth_user('self');
  perform pg_temp.auth_user('parent');
end $$;

-- Свой профиль и ребёнок, которого заводит родитель.
do $$ begin perform tests.login(pg_temp.id('self')); end $$;
set local role authenticated;
select lives_ok($$ select public.register_self(
    '{"ru": {"family_name": "Тестов", "given_name": "Публикбек"}}', '1990-05-01', 'm', 'KZ', true) $$,
  'a person registers');
reset role;
select tests.put('p_self', (select person_id::text from public.app_user where id = pg_temp.id('self')));

do $$ begin perform tests.login(pg_temp.id('parent')); end $$;
set local role authenticated;
select lives_ok($$ select public.create_managed_person(
    '{"ru": {"family_name": "Тестов", "given_name": "Публикбала"}}', current_date - 3000,
    'f', 'KZ', 'parent', false, true, true) $$,
  'a parent creates a child''s profile');
reset role;
select tests.put('p_kid', (select person_id::text from public.person_manager
                            where user_id = pg_temp.id('parent')));

select ok(not pg_temp.published('p_self'), 'a new profile is not public');

-- Гость и посторонний не включают.
do $$ begin perform tests.logout(); end $$;
set local role anon;
select throws_ok(format('select public.set_publication_consent(%L, true)', pg_temp.id('p_self')),
  '42501', null, 'a guest cannot call it');
reset role;

do $$ begin perform tests.login(pg_temp.id('stranger')); end $$;
set local role authenticated;
select throws_ok(format('select public.set_publication_consent(%L, true)', pg_temp.id('p_self')),
  '42501', 'not_authorized', 'a stranger cannot publish someone else');
reset role;

-- Сам человек.
do $$ begin perform tests.login(pg_temp.id('self')); end $$;
set local role authenticated;
select throws_ok(format('select public.set_publication_consent(%L, null)', pg_temp.id('p_self')),
  '22023', 'consent_invalid', 'null is not a choice');
select lives_ok(format('select public.set_publication_consent(%L, true)', pg_temp.id('p_self')),
  'the person publishes their own page');
select lives_ok(format('select public.set_publication_consent(%L, true)', pg_temp.id('p_self')),
  'publishing again is harmless');
reset role;
select is((select jsonb_build_array(consent_status, consent_scope, consent_source,
                                    consent_recorded_by = pg_temp.id('self'), consent_at is not null)
           from public.person where id = pg_temp.id('p_self')),
  '["granted", ["results_publication"], "app", true, true]'::jsonb,
  'granted once, recorded from the app by the person');
select ok(pg_temp.published('p_self'), 'the page is in person_public');

-- Выключение: другие пункты согласия остаются в силе.
update public.person set consent_scope = '{results_publication,photo}'
where id = pg_temp.id('p_self');
do $$ begin perform tests.login(pg_temp.id('self')); end $$;
set local role authenticated;
select lives_ok(format('select public.set_publication_consent(%L, false)', pg_temp.id('p_self')),
  'the person hides their page');
reset role;
select is((select jsonb_build_array(consent_status, consent_scope)
           from public.person where id = pg_temp.id('p_self')),
  '["granted", ["photo"]]'::jsonb, 'hiding keeps consent to the other items');
select ok(not pg_temp.published('p_self'), 'the page leaves person_public');

do $$ begin perform tests.login(pg_temp.id('self')); end $$;
set local role authenticated;
select lives_ok(format('select public.set_publication_consent(%L, true)', pg_temp.id('p_self')),
  'published again');
reset role;
update public.person set consent_scope = '{results_publication}' where id = pg_temp.id('p_self');
do $$ begin perform tests.login(pg_temp.id('self')); end $$;
set local role authenticated;
select lives_ok(format('select public.set_publication_consent(%L, false)', pg_temp.id('p_self')),
  'hidden with nothing else consented');
reset role;
select is((select consent_status::text from public.person where id = pg_temp.id('p_self')),
  'withdrawn', 'with no item left the consent is withdrawn');

-- Родитель публикует ребёнка: в person_public — без страны.
do $$ begin perform tests.login(pg_temp.id('parent')); end $$;
set local role authenticated;
select lives_ok(format('select public.set_publication_consent(%L, true)', pg_temp.id('p_kid')),
  'the parent publishes the child''s page');
reset role;
select is((select jsonb_build_array(is_minor, country, display_name_ru)
           from public.person_public where person_id = pg_temp.id('p_kid')),
  '[true, null, "Тестов Публикбала"]'::jsonb,
  'a child''s public page has the name and no country');

select * from finish();
rollback;
