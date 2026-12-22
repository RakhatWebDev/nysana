begin;
\ir _support/helpers.psql
select plan(157);

-- Nysana ID (спецификация платформы §3): номер, формы имени, управляемые
-- профили, согласие представителя, заявки на профиль, публичное
-- представление. Имена только синтетические (Тестов / Testov).

-- Учётка без профиля: строка auth.users, без person и app_user.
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

-- Формы kk и ru (и латиница, если задана) одного синтетического имени.
create function pg_temp.names(p_given text, p_latin_given text default null) returns jsonb
language sql immutable as $$
  select jsonb_build_object(
    'kk', jsonb_build_object('family_name', 'Тестов', 'given_name', p_given,
                             'patronymic', 'Тестұлы'),
    'ru', jsonb_build_object('family_name', 'Тестов', 'given_name', p_given,
                             'patronymic', 'Тестович'))
    || case when p_latin_given is null then '{}'::jsonb
            else jsonb_build_object('latin', jsonb_build_object(
                   'family_name', 'Testov', 'given_name', p_latin_given)) end
$$;

do $$
declare v_op uuid;
begin
  perform tests.world();
  v_op := tests.new_user('operator');
  insert into public.platform_staff (user_id, role) values (v_op, 'operator');
  perform tests.put('op', v_op::text);
  perform tests.put('stranger', tests.new_user('stranger')::text);
  perform pg_temp.auth_user('u1');
  perform pg_temp.auth_user('u2');
  perform pg_temp.auth_user('parent');
  perform pg_temp.auth_user('claimer');
  perform pg_temp.auth_user('claimer2');
  perform pg_temp.auth_user('claimer3');
  perform pg_temp.auth_user('claimer4');
end $$;

-- 1) Номер выдаёт сервер (§3.3, решение A)
select is((select start_value from pg_sequences
            where schemaname = 'nysana_private' and sequencename = 'nysana_no_seq'),
  10001::bigint, 'the Nysana ID sequence starts at 10001 (owner decision A)');
select col_not_null('public', 'person', 'nysana_no', 'person.nysana_no is not null');
select col_is_unique('public', 'person', array['nysana_no'], 'person.nysana_no is unique');
select is((select count(*)::int from public.person where nysana_no is null or nysana_no <= 10000),
  0, 'no person is left without a number and none is in the reserved league range');

do $$
declare v uuid;
begin
  insert into public.person (family_name, given_name, nysana_no)
  values ('Тестов', 'Қолмен', 42) returning id into v;
  perform tests.put('manual', v::text);
end $$;
select is((select nysana_no from public.person where id = pg_temp.id('manual')),
  currval('nysana_private.nysana_no_seq'),
  'a supplied nysana_no is ignored: the trigger draws it from the sequence');
select throws_ok(
  format('update public.person set nysana_no = nysana_no + 1 where id = %L', pg_temp.id('manual')),
  'P0001', 'nysana_no_immutable', 'nysana_no cannot be changed');
select is(public.nysana_no_text(42), 'KZ-0042', 'a small number is padded to four digits');
select is(public.nysana_no_text(10001), 'KZ-10001', 'a five-digit number is not truncated');
-- Построчные чистые помощники должны встраиваться: SET-клауза, security
-- definer, strict или volatility строже тела (immutable при stable concat_ws
-- или current_date) это запрещают (person_read/person_public ~50x медленнее).
select is((select array_agg(p.oid::regprocedure::text order by p.oid::regprocedure::text)
           from (values
             ('public.nysana_no_text(bigint)'::regprocedure, 'i'::"char"),
             ('nysana_private.is_minor_age(date)'::regprocedure, 's'),
             ('nysana_private.is_minor(boolean, date)'::regprocedure, 's'),
             ('nysana_private.name_published(public.consent_status, text[])'::regprocedure, 'i'),
             ('nysana_private.join_name(text, text, text, text)'::regprocedure, 's'),
             ('nysana_private.display_name(text, text, text, text, text, text, text, text, text)'::regprocedure, 's')
           ) e (f, volatility)
           join pg_proc p on p.oid = e.f
           where p.proconfig is not null or p.prosecdef or p.proisstrict
              or p.provolatile <> e.volatility),
  null, 'per-row helpers stay inlinable: expected volatility, no SET clause, not security definer, not strict');

-- 2) register_self
do $$ begin perform tests.login(pg_temp.id('u1')); end $$;
set local role authenticated;
select throws_ok($$ select public.register_self('{}', '1990-05-01', 'm', 'KZ') $$,
  'P0001', 'names_required', 'register_self needs a complete name form');
select throws_ok($$ select public.register_self(
    '{"ru": {"family_name": "Тестов", "given_name": "  "}}', '1990-05-01', 'm', 'KZ') $$,
  'P0001', 'names_required', 'a blank given name does not complete a form');
select throws_ok($$ select public.register_self(
    '{"de": {"family_name": "Testow", "given_name": "Test"}}', '1990-05-01', 'm', 'KZ') $$,
  '22023', 'names_invalid', 'an unknown name form is rejected');
select throws_ok($$ select public.register_self(
    '{"latin": {"family_name": "Testov", "given_name": "Test", "patronymic": "X"}}',
    '1990-05-01', 'm', 'KZ') $$,
  '22023', 'names_invalid', 'the latin form takes no patronymic');
select throws_ok($$ select public.register_self('{"ru": "Тестов"}', '1990-05-01', 'm', 'KZ') $$,
  '22023', 'names_invalid', 'a name form must be an object');
select throws_ok(format('select public.register_self(%L, %L, %L, %L)',
    pg_temp.names('Нысанбек'), current_date - 3650, 'm', 'KZ'),
  'P0001', 'minor_requires_guardian', 'a minor cannot self-register');
select throws_ok(format('select public.register_self(%L, null, %L, %L)',
    pg_temp.names('Нысанбек'), 'm', 'KZ'),
  'P0001', 'birth_date_required', 'self-registration needs a birth date');
do $$ begin
  perform tests.put('r1', public.register_self(
    pg_temp.names('Нысанбек', 'Nysanbek'), '1990-05-01', 'm', 'KZ')::text);
  perform tests.put('p_u1', tests.val('r1')::jsonb ->> 'person_id');
end $$;
select throws_ok(format('select public.register_self(%L, %L, %L, %L, true)',
    pg_temp.names('Екінші'), '1991-01-01', 'm', 'KZ'),
  'P0001', 'already_registered', 'a second register_self is rejected');
select is((public.person_full(pg_temp.id('p_u1'))).birth_date, '1990-05-01'::date,
  'self reads own birth date via person_full');
select lives_ok(format('select public.update_person(%L, p_sex => %L)', pg_temp.id('p_u1'), 'm'),
  'self edits own profile');
select throws_ok(format('select public.update_person(%L, p_birth_date => %L)',
    pg_temp.id('p_u1'), current_date - 3000),
  'P0001', 'minor_requires_guardian', 'self cannot turn own profile into a child''s');
reset role;

select is(tests.val('r1')::jsonb - 'person_id' - 'nysana_no',
  jsonb_build_object('status', 'created', 'nysana_no_text',
    public.nysana_no_text((tests.val('r1')::jsonb ->> 'nysana_no')::bigint)),
  'register_self reports the new number and its text');
select is((select person_id from public.app_user where id = pg_temp.id('u1')), pg_temp.id('p_u1'),
  'register_self links the caller to the new person');
select is((select nysana_no from public.person where id = pg_temp.id('p_u1')),
  (tests.val('r1')::jsonb ->> 'nysana_no')::bigint, 'the reported number is the stored one');
select is((select jsonb_build_array(family_name, given_name, patronymic, latin_name, is_minor_profile)
           from public.person where id = pg_temp.id('p_u1')),
  '["Тестов", "Нысанбек", "Тестович", "Testov Nysanbek", false]'::jsonb,
  'base fields come from the ru form, latin_name from the latin form');
select is((select array_agg(locale order by locale) from public.person_name
            where person_id = pg_temp.id('p_u1')),
  array['kk', 'ru'], 'the kk and ru forms are stored');

do $$ begin perform tests.login(pg_temp.id('u2')); end $$;
set local role authenticated;
do $$ begin
  perform tests.put('r2', public.register_self(
    pg_temp.names('Нысанбек'), '1990-11-11', 'f', 'KZ')::text);
end $$;
reset role;
select is(tests.val('r2')::jsonb ->> 'status', 'candidates', 'a similar record returns candidates');
select is(tests.val('r2')::jsonb -> 'candidates',
  jsonb_build_array(jsonb_build_object(
    'person_id', pg_temp.id('p_u1'),
    'nysana_no_text', tests.val('r1')::jsonb ->> 'nysana_no_text',
    'display_name', 'Тестов Нысанбек Тестұлы', 'birth_year', 1990, 'country', 'KZ',
    'has_owner', true)),
  'a candidate carries only the number, display name, birth year, country and owner flag');
select ok((select person_id is null from public.app_user where id = pg_temp.id('u2'))
          and (select count(*) from public.person where given_name = 'Нысанбек') = 1,
  'the candidates path creates nothing');
do $$ begin perform tests.login(pg_temp.id('u2')); end $$;
set local role authenticated;
do $$ begin
  perform tests.put('r2', public.register_self(
    pg_temp.names('Нысанбек'), '1990-11-11', 'f', 'KZ', p_confirm_new => true)::text);
end $$;
reset role;
select is((select person_id from public.app_user where id = pg_temp.id('u2'))::text,
  tests.val('r2')::jsonb ->> 'person_id', 'p_confirm_new creates the person and links it');
select isnt(tests.val('r2')::jsonb ->> 'nysana_no', tests.val('r1')::jsonb ->> 'nysana_no',
  'two registrations get different numbers (true concurrency: server/db_it)');

do $$ begin perform tests.logout(); end $$;
set local role authenticated;
select throws_ok($$ select public.register_self(
    '{"ru": {"family_name": "Тестов", "given_name": "Аноним"}}', null, null, null) $$,
  '42501', 'not_authorized', 'register_self needs a signed-in user');
reset role;

-- 3) Поиск похожих
do $$ begin perform tests.login(pg_temp.id('stranger')); end $$;
set local role authenticated;
select is((select count(*)::int from public.find_person_candidates(
    '{"kk": {"family_name": " тестов", "given_name": "НЫСАНБЕК "}}')),
  2, 'candidates match trimmed names case-insensitively across forms');
select is((select array_agg(person_id::text order by person_id) from public.find_person_candidates(
    '{"latin": {"family_name": "TESTOV", "given_name": "nysanbek"}}')),
  array[tests.val('p_u1')], 'the latin form matches latin_name');
select is((select count(*)::int from public.find_person_candidates(
    '{"ru": {"family_name": "Тестов", "given_name": "Нысанбек"}}', 1991)),
  0, 'another birth year is not a candidate');
select is((select array_agg(person_id::text) from public.find_person_candidates(
    '{"ru": {"family_name": "Тестов", "given_name": "Нысанбек"}}', 1990)),
  array[tests.val('p_u1'), tests.val('r2')::jsonb ->> 'person_id'],
  'candidates of the same year come ordered by number');
select throws_ok($$ select * from public.find_person_candidates('{"ru": {"family_name": "Тестов"}}') $$,
  'P0001', 'names_required', 'a search needs a complete form');
reset role;

-- 4) Управляемые профили и согласие представителя
do $$ begin perform tests.login(pg_temp.id('parent')); end $$;
set local role authenticated;
select throws_ok(format('select public.create_managed_person(%L, %L, %L, %L, %L)',
    pg_temp.names('Балақай'), current_date - 3000, 'f', 'KZ', 'parent'),
  'P0001', 'guardian_consent_required', 'a child''s profile needs guardian consent');
select throws_ok(format('select public.create_managed_person(%L, %L, %L, %L, %L, p_is_minor => true)',
    pg_temp.names('Балақай'), '2000-01-01', 'f', 'KZ', 'parent'),
  'P0001', 'guardian_consent_required', 'the minor flag needs guardian consent too');
select throws_ok(format('select public.create_managed_person(%L, %L, %L, %L, %L)',
    pg_temp.names('Ересек'), '1980-01-01', 'm', 'KZ', 'uncle'),
  '22023', 'relation_invalid', 'an unknown relation is rejected');
reset role;
select is((select count(*)::int from public.person where given_name = 'Балақай'), 0,
  'a rejected child''s profile leaves nothing behind');

do $$ begin perform tests.login(pg_temp.id('parent')); end $$;
set local role authenticated;
do $$ begin
  perform tests.put('rm', public.create_managed_person(pg_temp.names('Балақай'),
    current_date - 3000, 'f', 'KZ', 'parent', p_guardian_consent => true)::text);
  perform tests.put('ward', tests.val('rm')::jsonb ->> 'person_id');
  perform tests.put('adult', public.create_managed_person(pg_temp.names('Ересек'),
    '1980-01-01', 'm', 'KZ', 'coach')::jsonb ->> 'person_id');
  perform tests.put('adult2', public.create_managed_person(pg_temp.names('Үшінші'),
    '1985-01-01', 'm', 'KZ', 'organizer')::jsonb ->> 'person_id');
  perform tests.put('latin_only', public.create_managed_person(
    '{"latin": {"family_name": "Testova", "given_name": "Latyn"}}',
    '1970-01-01', 'f', 'DE', 'creator')::jsonb ->> 'person_id');
end $$;
reset role;
select is(tests.val('rm')::jsonb ->> 'status', 'created', 'with consent the child''s profile is created');
select is((select jsonb_build_array(is_minor_profile, guardian_consent_at is not null, guardian_consent_by)
           from public.person where id = pg_temp.id('ward')),
  jsonb_build_array(true, true, pg_temp.id('parent')),
  'the child''s profile records the guardian consent and who gave it');
select is((select jsonb_agg(jsonb_build_array(relation, ended_at)) from public.person_manager
            where person_id = pg_temp.id('ward') and user_id = pg_temp.id('parent')),
  '[["parent", null]]'::jsonb, 'the creator becomes the active manager');
select is((select person_id from public.app_user where id = pg_temp.id('parent')), null,
  'creating a managed profile does not link the creator');
select is((select jsonb_build_array(is_minor_profile, guardian_consent_at, guardian_consent_by)
           from public.person where id = pg_temp.id('adult')),
  '[false, null, null]'::jsonb, 'an adult managed profile is not a child''s');
select is((select jsonb_build_array(family_name, given_name, latin_name)
           from public.person where id = pg_temp.id('latin_only')),
  '["Testova", "Latyn", "Testova Latyn"]'::jsonb, 'a latin-only name fills the base fields');

do $$ begin perform tests.login(pg_temp.id('parent')); end $$;
set local role authenticated;
select lives_ok(format('select public.update_person(%L, p_country => %L)', pg_temp.id('ward'), 'KG'),
  'a manager edits the ward');
-- Дату рождения ребёнка меняет только оператор (F1''): отмеченный ребёнок
-- без даты не становится взрослым правкой управляющего.
do $$ begin
  perform tests.put('flag_child', public.create_managed_person(
    '{"ru": {"family_name": "Тестов", "given_name": "Белгі"}}', null, 'f', 'KZ', 'coach',
    p_is_minor => true, p_guardian_consent => true)::jsonb ->> 'person_id');
end $$;
select throws_ok(format('select public.update_person(%L, p_birth_date => %L)',
    pg_temp.id('flag_child'), '1990-01-01'),
  'P0001', 'minor_birth_date_locked',
  'a manager cannot un-minor a flagged child with an adult birth date');
select lives_ok(format('select public.update_person(%L, p_country => %L)',
    pg_temp.id('flag_child'), 'KG'),
  'a manager still edits a minor''s country');
select throws_ok(format('select public.update_person(%L, p_country => %L)', pg_temp.id('p_u1'), 'KG'),
  '42501', 'not_authorized', 'a manager does not edit a stranger');
select is((public.person_full(pg_temp.id('ward'))).birth_date, current_date - 3000,
  'a manager reads the ward''s birth date');
select throws_ok(format('select public.person_full(%L)', pg_temp.id('p_u1')),
  '42501', 'not_authorized', 'a manager does not read a stranger''s birth date');
select is(tests.count_as(format('select 1 from public.person where id = %L', pg_temp.id('ward'))),
  1::bigint, 'a manager sees the ward''s profile row');
select lives_ok(format('select public.update_person(%L, %L)', pg_temp.id('ward'),
    '{"ru": {"family_name": "Тестова", "given_name": "Балақай", "patronymic": "Тестовна"}}'),
  'a manager edits the ru form');
reset role;
select is((select country from public.person where id = pg_temp.id('ward')), 'KG',
  'the manager''s edit is stored');
select is((select jsonb_object_agg(locale, concat_ws(' ', family_name, given_name, patronymic))
           from public.person_name where person_id = pg_temp.id('ward')),
  '{"kk": "Тестов Балақай Тестұлы", "ru": "Тестова Балақай Тестовна"}'::jsonb,
  'editing the ru form leaves the kk form untouched');
select is((select concat_ws(' ', family_name, given_name, patronymic)
           from public.person where id = pg_temp.id('ward')),
  'Тестова Балақай Тестовна', 'base fields follow the ru form');

do $$ begin perform tests.login(pg_temp.id('parent')); end $$;
set local role authenticated;
select lives_ok(format('select public.update_person(%L, %L)', pg_temp.id('ward'), '{"kk": null}'),
  'a form set to null is removed');
select throws_ok(format('select public.update_person(%L, %L)', pg_temp.id('ward'), '{"ru": null}'),
  'P0001', 'names_required', 'the last name form cannot be removed');
reset role;
select is((select array_agg(locale) from public.person_name where person_id = pg_temp.id('ward')),
  array['ru'], 'only the ru form remains');

-- Базовые поля без форм kk/ru: запись импорта сохраняет свои имена;
-- снятие последней формы kk/ru берёт латиницу из входа, иначе из latin_name.
do $$
declare v uuid;
begin
  insert into public.person (family_name, given_name, patronymic)
  values ('Тестов', 'Мұрағат', 'Тестович') returning id into v;
  perform tests.put('legacy', v::text);
end $$;
do $$ begin perform tests.login(pg_temp.id('parent')); end $$;
set local role authenticated;
do $$ begin
  perform tests.put('swap', public.create_managed_person(
    '{"ru": {"family_name": "Тестов", "given_name": "Ауыс", "patronymic": "Тестович"}}',
    '1975-01-01', 'm', 'KZ', 'creator')::jsonb ->> 'person_id');
  perform tests.put('split', public.create_managed_person(
    '{"ru": {"family_name": "Тестов", "given_name": "Бөлу"},
      "latin": {"family_name": "Testov", "given_name": "Bolu"}}',
    '1975-01-01', 'm', 'KZ', 'creator')::jsonb ->> 'person_id');
  perform public.update_person(pg_temp.id('swap'),
    '{"ru": null, "latin": {"family_name": "Van Testov", "given_name": "Auys"}}');
  perform public.update_person(pg_temp.id('split'), '{"ru": null}');
end $$;
reset role;
do $$ begin perform tests.login(pg_temp.id('op')); end $$;
set local role authenticated;
do $$ begin
  perform public.update_person(pg_temp.id('legacy'),
    '{"latin": {"family_name": "Testov", "given_name": "Muragat"}}');
end $$;
reset role;
select is((select jsonb_build_array(family_name, given_name, patronymic, latin_name)
           from public.person where id = pg_temp.id('legacy')),
  '["Тестов", "Мұрағат", "Тестович", "Testov Muragat"]'::jsonb,
  'a legacy record edited with a latin form only keeps its base names');
select is((select jsonb_build_array(family_name, given_name, patronymic, latin_name,
                                    (select count(*) from public.person_name n where n.person_id = p.id))
           from public.person p where p.id = pg_temp.id('swap')),
  '["Van Testov", "Auys", null, "Van Testov Auys", 0]'::jsonb,
  'removing the last ru form with a latin form takes the base from that structured form');
select is((select jsonb_build_array(family_name, given_name, latin_name)
           from public.person where id = pg_temp.id('split')),
  '["Testov", "Bolu", "Testov Bolu"]'::jsonb,
  'removing the last ru form without a latin form splits latin_name');

-- Базовые поля, выведенные из латиницы (регистрация одной латиницей),
-- следуют правке латиницы.
do $$ begin perform pg_temp.auth_user('u3'); perform tests.login(pg_temp.id('u3')); end $$;
set local role authenticated;
do $$ begin
  perform tests.put('p_u3', public.register_self(
    '{"latin": {"family_name": "Testova", "given_name": "Typo"}}', '1985-01-01', 'f', 'DE',
    true)::jsonb ->> 'person_id');
  perform public.update_person(pg_temp.id('p_u3'),
    '{"latin": {"family_name": "Testova", "given_name": "Tipa"}}');
end $$;
reset role;
select is((select jsonb_build_array(family_name, given_name, latin_name)
           from public.person where id = pg_temp.id('p_u3')),
  '["Testova", "Tipa", "Testova Tipa"]'::jsonb,
  'latin-derived base fields follow a latin edit');

-- Без формы latin в правке базовые поля не пересчитываются (двусловная
-- фамилия не режется), и латиница с отчеством — запись импорта.
do $$
declare v uuid;
begin
  insert into public.person (family_name, given_name, patronymic, latin_name)
  values ('Testov', 'Legacy', 'Testovich', 'Testov Legacy') returning id into v;
  perform tests.put('legacy_latin', v::text);
end $$;
do $$ begin perform tests.login(pg_temp.id('parent')); end $$;
set local role authenticated;
do $$ begin
  perform tests.put('two_word', public.create_managed_person(
    '{"latin": {"family_name": "Van Testov", "given_name": "Eki"}}',
    '1975-01-01', 'm', 'NL', 'creator')::jsonb ->> 'person_id');
  perform public.update_person(pg_temp.id('two_word'), '{"ru": null}');
end $$;
reset role;
do $$ begin perform tests.login(pg_temp.id('op')); end $$;
set local role authenticated;
do $$ begin
  perform public.update_person(pg_temp.id('legacy_latin'),
    '{"latin": {"family_name": "Testov", "given_name": "Legasi"}}');
end $$;
reset role;
select is((select jsonb_build_array(family_name, given_name, latin_name)
           from public.person where id = pg_temp.id('two_word')),
  '["Van Testov", "Eki", "Van Testov Eki"]'::jsonb,
  'an edit without a latin form keeps a two-word latin family name');
select is((select jsonb_build_array(family_name, given_name, patronymic, latin_name)
           from public.person where id = pg_temp.id('legacy_latin')),
  '["Testov", "Legacy", "Testovich", "Testov Legasi"]'::jsonb,
  'a latin-script legacy base with a patronymic keeps it on a latin edit');

-- Дата рождения ребёнка у взрослого профиля — только с согласием
-- представителя, и профиль становится детским.
do $$ begin perform tests.login(pg_temp.id('parent')); end $$;
set local role authenticated;
do $$ begin
  perform tests.put('grow', public.create_managed_person(
    '{"ru": {"family_name": "Тестов", "given_name": "Өсу"}}', '1980-01-01', 'm', 'KZ',
    'parent')::jsonb ->> 'person_id');
end $$;
select throws_ok(format('select public.update_person(%L, p_birth_date => %L)',
    pg_temp.id('grow'), current_date - 2000),
  'P0001', 'guardian_consent_required', 'a manager gives a child''s birth date only with consent');
do $$ begin
  perform public.update_person(pg_temp.id('grow'), p_birth_date => current_date - 2000,
    p_guardian_consent => true);
end $$;
reset role;
select is((select jsonb_build_array(is_minor_profile, guardian_consent_at is not null,
                                    guardian_consent_by, birth_date)
           from public.person where id = pg_temp.id('grow')),
  jsonb_build_array(true, true, pg_temp.id('parent'), current_date - 2000),
  'with consent the profile becomes a child''s and records who consented');

-- 5) Отображаемое имя
select is(public.person_display_name(pg_temp.id('p_u1'), 'kk'), 'Тестов Нысанбек Тестұлы',
  'kk display name uses the kk form');
select is(public.person_display_name(pg_temp.id('p_u1'), 'ru'), 'Тестов Нысанбек Тестович',
  'ru display name uses the ru form');
select is(public.person_display_name(pg_temp.id('p_u1'), 'en'), 'Testov Nysanbek',
  'en display name is the latin form');
select is(public.person_display_name(pg_temp.id('ward'), 'kk'), 'Тестова Балақай Тестовна',
  'a missing kk form falls back to the base fields');
select is(public.person_display_name(pg_temp.id('ward'), 'en'), 'Тестова Балақай Тестовна',
  'without a latin form en falls back to the base fields');
update public.person set name_order = 'given_family' where id = pg_temp.id('p_u1');
select is(public.person_display_name(pg_temp.id('p_u1'), 'ru'), 'Нысанбек Тестович Тестов',
  'given_family puts the given name first');
select is(public.person_display_name(gen_random_uuid(), 'ru'), null,
  'an unknown person has no display name');

-- 6) Видимость. В person_public — только согласие granted с
-- results_publication (§3.9, решение 5b); его ставим здесь вручную.
update public.person set consent_status = 'granted', consent_scope = '{results_publication}'
where id in (pg_temp.id('ward'), pg_temp.id('p_u1'));
-- Ребёнок по дате рождения без отметки (как запись импорта) и взрослый,
-- которому 18 исполнилось сегодня.
do $$
declare v uuid;
begin
  insert into public.person (family_name, given_name, birth_date, country,
                             consent_status, consent_scope, consent_source)
  values ('Тестов', 'Импортбала', current_date - 4000, 'KZ',
          'granted', '{results_publication}', 'legacy')
  returning id into v;
  perform tests.put('import_child', v::text);
  insert into public.person (family_name, given_name, birth_date, country)
  values ('Тестов', 'Кәмелет', (current_date - interval '18 years')::date, 'KZ')
  returning id into v;
  perform tests.put('just_adult', v::text);
  -- отмеченный детским, но по известной дате рождения ему 20 лет
  insert into public.person (family_name, given_name, birth_date, country, is_minor_profile,
                             guardian_consent_at, consent_status, consent_scope)
  values ('Тестов', 'Өскен', (current_date - interval '20 years')::date, 'KZ', true,
          now(), 'granted', '{results_publication}')
  returning id into v;
  perform tests.put('flagged_adult', v::text);
  -- ребёнок по дате без отметки, профиль забран своей учёткой
  insert into public.person (family_name, given_name, birth_date, sex, country)
  values ('Тестов', 'Бала', current_date - 4500, 'm', 'KZ') returning id into v;
  perform tests.put('kid_person', v::text);
  insert into public.app_user (id, person_id) values (pg_temp.auth_user('kid'), v);
end $$;
do $$ begin perform tests.login(pg_temp.id('stranger')); end $$;
set local role authenticated;
select is(tests.count_as(format('select 1 from public.person where id = %L', pg_temp.id('ward'))),
  0::bigint, 'a stranger does not see a child''s profile row');
select is(tests.count_as(format('select 1 from public.person where id = %L',
    pg_temp.id('import_child'))),
  0::bigint, 'a child by birth date is hidden without the minor flag');
select is(tests.count_as(format('select 1 from public.person where id = %L',
    pg_temp.id('just_adult'))),
  0::bigint, 'nor the row of a person who turned 18 today');
select is(tests.count_as(format('select 1 from public.person where id = %L',
    pg_temp.id('flagged_adult'))),
  0::bigint, 'nor a flagged profile with a birth date 18+ years ago');
select is((select jsonb_build_array(is_minor, country)
           from public.person_public where person_id = pg_temp.id('flagged_adult')),
  '[false, "KZ"]'::jsonb, 'a flagged profile with an adult birth date shows its country');
select is((select jsonb_agg(jsonb_build_array(birth_year, country))
           from public.find_person_candidates(
             '{"ru": {"family_name": "Тестов", "given_name": "Импортбала"}}')),
  '[[null, null]]'::jsonb, 'a child by birth date shows no birth year or country as a candidate');
select is((select jsonb_build_array(is_minor, country)
           from public.person_public where person_id = pg_temp.id('import_child')),
  '[true, null]'::jsonb, 'person_public treats a child by birth date as a minor');
select is(tests.count_as(format('select 1 from public.person_name where person_id = %L', pg_temp.id('ward'))),
  0::bigint, 'nor its name forms');
select is(tests.count_as(format('select 1 from public.person where id = %L', pg_temp.id('p_u1'))),
  0::bigint, 'an adult profile row is not readable by other users');
select is(tests.count_as(format('select 1 from public.person_name where person_id = %L', pg_temp.id('p_u1'))),
  0::bigint, 'nor its name forms');
select is(public.person_display_name(pg_temp.id('p_u1'), 'en'), 'Testov Nysanbek',
  'signed-in users may compute display names');
select throws_ok('select birth_date from public.person limit 1', '42501', null,
  'a stranger cannot read birth dates');
select throws_ok(format('select public.person_full(%L)', pg_temp.id('p_u1')),
  '42501', 'not_authorized', 'a stranger does not read full data');
select is((select jsonb_build_array(is_minor, country, display_name_ru)
           from public.person_public where person_id = pg_temp.id('ward')),
  '[true, null, "Тестова Балақай Тестовна"]'::jsonb,
  'a stranger sees the child in person_public with the name only');
select is(tests.count_as(format('select 1 from public.person_manager where person_id = %L',
    pg_temp.id('ward'))),
  0::bigint, 'a stranger does not see who manages a profile');
select is((select jsonb_agg(jsonb_build_array(birth_year, country, has_owner))
           from public.find_person_candidates(
             '{"ru": {"family_name": "Тестова", "given_name": "Балақай"}}', 1950)),
  '[[null, null, false]]'::jsonb,
  'a child''s candidate shows no birth year or country, whatever year is asked');
reset role;

do $$ begin perform tests.login(pg_temp.id('parent')); end $$;
set local role authenticated;
select is(tests.count_as(format('select 1 from public.person_manager where person_id = %L',
    pg_temp.id('ward'))),
  1::bigint, 'a manager sees own management record');
reset role;

-- Правило представителя срабатывает только на смене даты рождения,
-- превращающей взрослого в ребёнка; прочие правки детского профиля — нет.
do $$ begin perform tests.login(pg_temp.id('op')); end $$;
set local role authenticated;
select lives_ok(format('select public.update_person(%L, p_country => %L)',
    pg_temp.id('import_child'), 'KG'),
  'the operator edits an existing child''s country without a new consent');
select throws_ok(format('select public.update_person(%L, p_birth_date => %L)',
    pg_temp.id('just_adult'), current_date - 4000),
  'P0001', 'guardian_consent_required',
  'the operator gives an adult a child''s birth date only with guardian consent');
select lives_ok(format('select public.update_person(%L, p_birth_date => %L)',
    pg_temp.id('flag_child'), '1990-01-01'),
  'the operator changes a minor''s birth date');
reset role;
do $$ begin perform tests.login(pg_temp.id('kid')); end $$;
set local role authenticated;
select lives_ok(format('select public.update_person(%L, p_sex => %L, p_country => %L)',
    pg_temp.id('kid_person'), 'f', 'KG'),
  'an unflagged under-18 owner edits own sex and country');
select throws_ok(format('select public.update_person(%L, p_birth_date => %L)',
    pg_temp.id('kid_person'), '1990-01-01'),
  'P0001', 'minor_birth_date_locked',
  'the self-owner of a child by birth date cannot change the birth date');
reset role;
select is((select birth_date from public.person where id = pg_temp.id('flag_child')),
  '1990-01-01'::date, 'the operator''s birth date change is stored');
select is((select jsonb_build_array(sex, country, is_minor_profile)
           from public.person where id = pg_temp.id('kid_person')),
  '["f", "KG", false]'::jsonb, 'the owner''s edit is stored and does not flag the profile');

update public.person set is_minor_profile = true, guardian_consent_at = now()
where id = tests.wid('p1');
do $$ begin perform tests.login(tests.wid('u_sec')); end $$;
set local role authenticated;
select is(tests.count_as(format('select 1 from public.person where id = %L', tests.wid('p1'))),
  1::bigint, 'tournament staff see an entered child');
reset role;
do $$ begin perform tests.login(tests.wid('u_none')); end $$;
set local role authenticated;
select is(tests.count_as(format('select 1 from public.person where id = %L', tests.wid('p1'))),
  0::bigint, 'a user outside the tournament does not');
reset role;

select columns_are('public', 'person_public', array[
    'person_id', 'nysana_no', 'nysana_no_text', 'display_name_kk', 'display_name_ru',
    'display_name_en', 'country', 'is_minor'],
  'person_public exposes no birth date, sex or identifiers');
update public.person set consent_status = 'withdrawn', consent_scope = '{results_publication}'
where id = pg_temp.id('latin_only');
select is((select count(*)::int from public.person_public where person_id = pg_temp.id('latin_only')),
  0, 'withdrawn consent hides the person from person_public');

-- Публикация только по согласию (§3.9, решение 5b): запись импорта с
-- неизвестным согласием, согласие без results_publication, полное согласие.
do $$
declare v uuid;
begin
  insert into public.person (family_name, given_name, country, consent_source)
  values ('Тестов', 'Белгісіз', 'KZ', 'legacy') returning id into v;
  perform tests.put('pub_unknown', v::text);
  insert into public.person (family_name, given_name, country, consent_status, consent_scope)
  values ('Тестов', 'Фото', 'KZ', 'granted', '{photo}') returning id into v;
  perform tests.put('pub_photo', v::text);
  insert into public.person (family_name, given_name, country, consent_status, consent_scope)
  values ('Тестов', 'Жария', 'KZ', 'granted', '{results_publication,photo}') returning id into v;
  perform tests.put('pub_granted', v::text);
end $$;

-- Гость: без JWT, как у PostgREST без входа.
do $$ begin perform tests.logout(); end $$;
set local role anon;
select is((select jsonb_build_array(nysana_no_text, display_name_en, display_name_ru)
           from public.person_public where person_id = pg_temp.id('p_u1')),
  jsonb_build_array(tests.val('r1')::jsonb ->> 'nysana_no_text', 'Testov Nysanbek',
                    'Нысанбек Тестович Тестов'),
  'anon reads numbers and display names through person_public');
select is(tests.count_as(format('select 1 from public.person_public where person_id = %L',
    pg_temp.id('pub_unknown'))),
  0::bigint, 'anon does not see a legacy person whose consent is unknown');
select is(tests.count_as(format('select 1 from public.person_public where person_id = %L',
    pg_temp.id('pub_photo'))),
  0::bigint, 'anon does not see a person whose consent lacks results_publication');
select is((select jsonb_build_array(display_name_ru, country)
           from public.person_public where person_id = pg_temp.id('pub_granted')),
  '["Тестов Жария", "KZ"]'::jsonb,
  'anon sees a person whose consent is granted with results_publication');
select throws_ok(format('select public.person_display_name(%L, %L)', pg_temp.id('p_u1'), 'en'),
  '42501', 'permission denied for function person_display_name',
  'anon cannot execute person_display_name');
select throws_ok($$ select public.register_self('{}', null, null, null) $$,
  '42501', 'permission denied for function register_self',
  'anon is refused register_self by privilege, not by its own check');
select throws_ok('select 1 from public.person limit 1', '42501', null, 'anon cannot read person');
select throws_ok(format('select 1 from public.%I limit 1', t), '42501', null, 'anon cannot read ' || t)
from unnest(array['person_name', 'person_manager', 'profile_request']) t;
reset role;

select is(has_function_privilege('anon', f, 'execute'), false, 'anon has no execute on ' || f)
from unnest(array[
  'public.register_self(jsonb, date, text, text, boolean)',
  'public.create_managed_person(jsonb, date, text, text, text, boolean, boolean, boolean)',
  'public.request_profile(uuid, text)',
  'public.resolve_profile_request(uuid, text, boolean, text)',
  'public.find_person_candidates(jsonb, integer)',
  'public.update_person(uuid, jsonb, date, text, text, boolean)',
  'public.person_display_name(uuid, text)']) f;
select is(has_function_privilege('authenticated', f, 'execute'), true,
  'authenticated may execute ' || f)
from unnest(array[
  'public.register_self(jsonb, date, text, text, boolean)',
  'public.create_managed_person(jsonb, date, text, text, text, boolean, boolean, boolean)',
  'public.request_profile(uuid, text)',
  'public.resolve_profile_request(uuid, text, boolean, text)',
  'public.find_person_candidates(jsonb, integer)',
  'public.update_person(uuid, jsonb, date, text, text, boolean)',
  'public.person_display_name(uuid, text)']) f;

-- 7) Заявки на профиль — разбирает только оператор
do $$ begin perform tests.login(pg_temp.id('claimer')); end $$;
set local role authenticated;
select throws_ok(format('select public.request_profile(%L)', pg_temp.id('p_u1')),
  'P0001', 'profile_owned', 'a profile with an owner cannot be requested');
select throws_ok(format('select public.request_profile(%L)', gen_random_uuid()),
  '22023', 'unknown_person', 'an unknown person cannot be requested');
do $$ begin
  perform tests.put('q1', public.request_profile(pg_temp.id('ward'), 'это мой профиль')::text);
end $$;
select throws_ok(format('select public.request_profile(%L)', pg_temp.id('ward')),
  'P0001', 'request_pending', 'one pending request per person and requester');
select is(tests.count_as('select 1 from public.profile_request'), 1::bigint,
  'the requester sees own request');
select throws_ok(format('select public.resolve_profile_request(%L, %L)', tests.val('q1'), 'approve'),
  '42501', 'not_authorized', 'the requester cannot resolve own request');
reset role;

do $$ begin perform tests.login(pg_temp.id('stranger')); end $$;
set local role authenticated;
select throws_ok(format('select public.request_profile(%L)', pg_temp.id('ward')),
  'P0001', 'already_registered', 'a user with a profile cannot request another');
select is(tests.count_as('select 1 from public.profile_request'), 0::bigint,
  'a stranger does not see other people''s requests');
reset role;

do $$ begin perform tests.login(pg_temp.id('parent')); end $$;
set local role authenticated;
select throws_ok(format('select public.resolve_profile_request(%L, %L)', tests.val('q1'), 'approve'),
  '42501', 'not_authorized', 'a manager cannot resolve a request');
reset role;

do $$ begin perform tests.login(pg_temp.id('op')); end $$;
set local role authenticated;
select throws_ok(format('select public.resolve_profile_request(%L, %L)', tests.val('q1'), 'accept'),
  '22023', 'action_invalid', 'an unknown action is rejected');
select lives_ok(format('select public.resolve_profile_request(%L, %L, p_note => %L)',
    tests.val('q1'), 'approve', 'проверено'),
  'the operator approves a claim');
select throws_ok(format('select public.resolve_profile_request(%L, %L)', tests.val('q1'), 'reject'),
  'P0001', 'request_not_pending', 'a request is resolved once');
select is(tests.count_as(format('select 1 from public.profile_request where id = %L', tests.val('q1'))),
  1::bigint, 'the operator sees the request queue');
reset role;
select is((select person_id from public.app_user where id = pg_temp.id('claimer')), pg_temp.id('ward'),
  'approval links the requester to the profile');
select is((select count(*)::int from public.person_manager
            where person_id = pg_temp.id('ward') and ended_at is null),
  0, 'approval ends the managers by default');
select is((select jsonb_build_array(status, resolved_by, resolved_at is not null, resolution_note)
           from public.profile_request where id = tests.val('q1')::uuid),
  jsonb_build_array('approved', pg_temp.id('op'), true, 'проверено'),
  'the resolution records who, when and why');

do $$ begin perform tests.login(pg_temp.id('parent')); end $$;
set local role authenticated;
select is(tests.count_as(format('select 1 from public.person where id = %L', pg_temp.id('ward'))),
  0::bigint, 'an ended manager no longer sees the child''s profile');
select throws_ok(format('select public.update_person(%L, p_country => %L)', pg_temp.id('ward'), 'KZ'),
  '42501', 'not_authorized', 'nor edits it');
reset role;
do $$ begin perform tests.login(pg_temp.id('claimer')); end $$;
set local role authenticated;
select is((public.person_full(pg_temp.id('ward'))).birth_date, current_date - 3000,
  'the new owner reads the full profile');
reset role;

do $$ begin perform tests.login(pg_temp.id('claimer2')); end $$;
set local role authenticated;
do $$ begin perform tests.put('q2', public.request_profile(pg_temp.id('adult'))::text); end $$;
reset role;
do $$ begin perform tests.login(pg_temp.id('op')); end $$;
set local role authenticated;
do $$ begin
  perform public.resolve_profile_request(tests.val('q2')::uuid, 'approve', p_end_managers => false);
end $$;
reset role;
select is((select count(*)::int from public.person_manager
            where person_id = pg_temp.id('adult') and ended_at is null),
  1, 'p_end_managers = false keeps the managers');

do $$ begin perform tests.login(pg_temp.id('claimer3')); end $$;
set local role authenticated;
do $$ begin perform tests.put('q3', public.request_profile(pg_temp.id('adult2'))::text); end $$;
reset role;
do $$ begin perform tests.login(pg_temp.id('claimer4')); end $$;
set local role authenticated;
do $$ begin perform tests.put('q4', public.request_profile(pg_temp.id('adult2'))::text); end $$;
reset role;
do $$ begin perform tests.login(pg_temp.id('op')); end $$;
set local role authenticated;
do $$ begin perform public.resolve_profile_request(tests.val('q3')::uuid, 'approve'); end $$;
select throws_ok(format('select public.resolve_profile_request(%L, %L)', tests.val('q4'), 'approve'),
  'P0001', 'profile_conflict', 'a profile is handed over only once');
select lives_ok(format('select public.resolve_profile_request(%L, %L)', tests.val('q4'), 'reject'),
  'the operator rejects the competing request');
reset role;
select is((select jsonb_build_array(u.person_id, q.status) from public.app_user u, public.profile_request q
           where u.id = pg_temp.id('claimer4') and q.id = tests.val('q4')::uuid),
  '[null, "rejected"]'::jsonb, 'a rejected request links nothing');

-- 8) Слияние сохраняет номер целевой записи
do $$
declare a uuid; b uuid;
begin
  insert into public.person (family_name, given_name, consent_status, consent_scope)
  values ('Тестов', 'Дубль', 'granted', '{results_publication}') returning id into a;
  insert into public.person (family_name, given_name, consent_status, consent_scope)
  values ('Тестов', 'Негізгі', 'granted', '{results_publication}') returning id into b;
  perform tests.put('dup', a::text);
  perform tests.put('main', b::text);
  perform tests.put('main_no', (select nysana_no from public.person where id = b)::text);
end $$;
do $$ begin perform tests.login(pg_temp.id('op')); end $$;
set local role authenticated;
do $$ begin perform public.merge_person(pg_temp.id('dup'), pg_temp.id('main')); end $$;
reset role;
select is((select nysana_no from public.person where id = pg_temp.id('main')),
  tests.val('main_no')::bigint, 'merge_person keeps the target''s number');
select is((select array_agg(person_id) from public.person_public
            where person_id in (pg_temp.id('dup'), pg_temp.id('main'))),
  array[pg_temp.id('main')], 'the merged duplicate leaves person_public');
do $$ begin perform tests.login(pg_temp.id('claimer4')); end $$;
set local role authenticated;
select throws_ok(format('select public.request_profile(%L)', pg_temp.id('dup')),
  '22023', 'unknown_person', 'a merged record cannot be requested');
select is((select count(*)::int from public.find_person_candidates(
    '{"ru": {"family_name": "Тестов", "given_name": "Дубль"}}')),
  0, 'a merged record is not a candidate');
reset role;

-- Занятость профиля идёт по слияниям: учётка связана со слитой записью X,
-- выживший Y занят так же.
do $$
declare x uuid; y uuid; v_owner uuid;
begin
  insert into public.person (family_name, given_name) values ('Тестов', 'Қосылған')
  returning id into x;
  insert into public.person (family_name, given_name) values ('Тестов', 'Тірі')
  returning id into y;
  v_owner := pg_temp.auth_user('owner_x');
  insert into public.app_user (id, person_id) values (v_owner, x);
  perform tests.put('x', x::text);
  perform tests.put('y', y::text);
  perform pg_temp.auth_user('claimer5');
end $$;
do $$ begin perform tests.login(pg_temp.id('claimer5')); end $$;
set local role authenticated;
do $$ begin perform tests.put('q5', public.request_profile(pg_temp.id('y'))::text); end $$;
reset role;
do $$ begin perform tests.login(pg_temp.id('op')); end $$;
set local role authenticated;
do $$ begin perform public.merge_person(pg_temp.id('x'), pg_temp.id('y')); end $$;
select throws_ok(format('select public.resolve_profile_request(%L, %L)', tests.val('q5'), 'approve'),
  'P0001', 'profile_conflict', 'a survivor of an owned record cannot be handed over');
reset role;
do $$ begin perform tests.login(pg_temp.id('claimer4')); end $$;
set local role authenticated;
select throws_ok(format('select public.request_profile(%L)', pg_temp.id('y')),
  'P0001', 'profile_owned', 'an owned record merged into a survivor makes the survivor unclaimable');
select is((select jsonb_agg(has_owner) from public.find_person_candidates(
    '{"ru": {"family_name": "Тестов", "given_name": "Тірі"}}')),
  '[true]'::jsonb, 'has_owner follows merges');
reset role;

-- 9) Первый номер пустого реестра. ALTER SEQUENCE транзакционна и
-- откатывается вместе с тестом; проверка последняя, чтобы рестарт не
-- задел людей, созданных выше.
alter sequence nysana_private.nysana_no_seq restart;
select is(nextval('nysana_private.nysana_no_seq'), 10001::bigint,
  'on an empty registry the first number issued is 10001');

select * from finish();
rollback;
