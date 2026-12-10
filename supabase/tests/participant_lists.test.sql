begin;
\ir _support/helpers.psql
select plan(48);

-- Списки участников из Excel → Nysana ID и QR (миграция
-- 20261210000200_participant_lists.sql). Имена только синтетические.

create function pg_temp.auth_user(p_key text) returns uuid
language plpgsql as $$
declare v uuid := gen_random_uuid();
begin
  insert into auth.users (id, email, aud, role)
  values (v, p_key || '@test.local', 'authenticated', 'authenticated');
  perform tests.put(p_key, v::text);
  return v;
end $$;

create function pg_temp.id(p_key text) returns uuid
language sql stable as $$ select tests.val(p_key)::uuid $$;

create function pg_temp.names(p_family text, p_given text) returns jsonb
language sql immutable as $$
  select jsonb_build_object('ru', jsonb_build_object('family_name', p_family, 'given_name', p_given))
$$;

do $$
declare v_op uuid;
begin
  v_op := tests.new_user('operator');
  insert into public.platform_staff (user_id, role) values (v_op, 'operator');
  perform tests.put('op', v_op::text);
  perform tests.put('stranger', tests.new_user('stranger')::text);
  perform pg_temp.auth_user('athlete');
  perform pg_temp.auth_user('athlete2');
  perform pg_temp.auth_user('parent');
  perform tests.put('list', gen_random_uuid()::text);
  -- в реестре уже есть «Тестов Арман» 1990 г. р. (например, из Атырау)
  insert into public.person (family_name, given_name, birth_date)
  values ('Тестов', 'Арман', '1990-05-05') returning id into v_op;
  perform tests.put('existing', v_op::text);
end $$;

-- 1) Только оператор
do $$ begin perform tests.login(pg_temp.id('stranger')); end $$;
set local role authenticated;
select throws_ok(format('select public.operator_import_participants(%L, ''x'', ''[]'')',
  pg_temp.id('list')), '42501', 'not_authorized', 'a non-operator cannot import');
select throws_ok('select public.operator_match_participants(''[]'')', '42501', 'not_authorized',
  'a non-operator cannot match');
select throws_ok('select public.operator_participant_lists()', '42501', 'not_authorized',
  'a non-operator cannot list');
select throws_ok(format('select public.operator_reissue_claim_code(%L)', pg_temp.id('existing')),
  '42501', 'not_authorized', 'a non-operator cannot reissue codes');
select throws_ok(format('select public.operator_record_consent(%L, true)', pg_temp.id('existing')),
  '42501', 'not_authorized', 'a non-operator cannot record consent');
reset role;
select ok(not has_function_privilege('anon', 'public.operator_import_participants(uuid, text, jsonb, text)', 'execute')
          and not has_function_privilege('anon', 'public.claim_profile_with_code(text, text)', 'execute')
          and not has_function_privilege('anon', 'public.claim_code_preview(text, text)', 'execute')
          and not has_table_privilege('authenticated', 'nysana_private.claim_code', 'select')
          and not has_table_privilege('authenticated', 'nysana_private.participant_list_row', 'select'),
  'anon has no execute; clients cannot read the private tables');

-- 2) Сверка с реестром
do $$ begin perform tests.login(pg_temp.id('op')); end $$;
set local role authenticated;
select is(
  (select jsonb_array_length(m) from public.operator_match_participants(jsonb_build_array(
     jsonb_build_object('row_no', 2, 'names', pg_temp.names('тестов ', 'АРМАН'), 'birth_year', 1990),
     jsonb_build_object('row_no', 3, 'names', pg_temp.names('Тестова', 'Дана'), 'birth_year', 2012)
   )) m), 1, 'only the row with a similar person comes back');
select is(
  (public.operator_match_participants(jsonb_build_array(
     jsonb_build_object('row_no', 2, 'names', pg_temp.names('Тестов', 'Арман'), 'birth_year', 1990)))
   -> 0 -> 'candidates' -> 0 ->> 'id')::uuid,
  pg_temp.id('existing'), 'the candidate is the existing person');
select is(
  (public.operator_match_participants(jsonb_build_array(
     jsonb_build_object('row_no', 2, 'names', pg_temp.names('Тестов', 'Арман'), 'birth_year', 1990)))
   #>> '{0,candidates,0,year_match}')::boolean, true, 'same birth year is marked');
select is(
  (public.operator_match_participants(jsonb_build_array(
     jsonb_build_object('row_no', 2, 'names', pg_temp.names('Тестов', 'Арман'), 'birth_year', 1991)))
   #>> '{0,candidates,0,year_match}')::boolean, false, 'another birth year is not');
select throws_ok('select public.operator_match_participants(''[{"row_no": 4, "names": {"ru": {"family_name": "Тестов"}}}]'')',
  '22023', 'row_names_invalid', 'half a name is refused');

-- 3) Загрузка
select lives_ok(format($q$
  select tests.put('import', public.operator_import_participants(%L, ' Чемпионат РК 2027 ', jsonb_build_array(
    jsonb_build_object('row_no', 2, 'action', 'link', 'person_id', %L,
                       'birth_year', 1990, 'region', 'Атырау', 'team', 'Атырау-1', 'consent', true),
    jsonb_build_object('row_no', 3, 'action', 'create', 'names', pg_temp.names('Тестова', 'Дана'),
                       'birth_year', extract(year from current_date)::int - 12, 'sex', 'f',
                       'region', 'Алматы', 'consent', false),
    jsonb_build_object('row_no', 4, 'action', 'create', 'names', pg_temp.names('Тестов', 'Ерлан'),
                       'birth_date', '1995-01-02', 'sex', 'm', 'region', 'Алматы'),
    jsonb_build_object('row_no', 5, 'action', 'create', 'names', pg_temp.names('Тестов', 'Болат'),
                       'birth_year', 1988, 'sex', 'm')
  ))::text)$q$, pg_temp.id('list'), pg_temp.id('existing')), 'the operator imports a list');
reset role;
select is(tests.val('import')::jsonb ->> 'title', 'Чемпионат РК 2027', 'title is trimmed');
select is(jsonb_array_length(tests.val('import')::jsonb -> 'rows'), 4, 'four rows');
select is((select count(*)::int from public.person where family_name like 'Тест%'), 4,
  'three new people, the linked one reused');
select is(tests.val('import')::jsonb #>> '{rows,0,outcome}', 'linked', 'row 2 linked');
select is(tests.val('import')::jsonb #>> '{rows,0,consent}', 'granted', 'paper consent granted');
select is((select consent_source::text from public.person where id = pg_temp.id('existing')),
  'paper_form', 'consent source is the paper form');
select is(tests.val('import')::jsonb #>> '{rows,1,consent}', 'refused', 'paper consent refused');
select is(tests.val('import')::jsonb #>> '{rows,2,consent}', 'unknown', 'no consent column, unknown');
select ok((tests.val('import')::jsonb #>> '{rows,1,person,is_minor}')::boolean,
  'a child by birth year only is a child profile');
select is((select birth_date from public.person
           where id = (tests.val('import')::jsonb #>> '{rows,1,person,id}')::uuid), null::date,
  'birth year only: no invented birth date');
select is((tests.val('import')::jsonb #>> '{rows,3,birth_year}')::int, 1988,
  'the list keeps the birth year');
select ok(not (tests.val('import')::jsonb #>> '{rows,3,person,is_minor}')::boolean,
  'an adult by year is not a child');
select ok((select bool_and(r ->> 'claim_code' ~ '^[A-HJKMNP-Z2-9]{5}-[A-HJKMNP-Z2-9]{5}$')
           from jsonb_array_elements(tests.val('import')::jsonb -> 'rows') r),
  'every free profile has a claim code');
select is((select country from public.person
           where id = (tests.val('import')::jsonb #>> '{rows,2,person,id}')::uuid), 'KZ',
  'country defaults to KZ');

do $$ begin perform tests.login(pg_temp.id('op')); end $$;
set local role authenticated;
select throws_ok(format('select public.operator_import_participants(%L, ''again'', ''[{"row_no": 2, "action": "link"}]'')',
  pg_temp.id('list')), 'P0001', 'list_exists', 'the same list id twice is refused');
select throws_ok(format('select public.operator_import_participants(%L, ''bad'', %L)', gen_random_uuid(),
  jsonb_build_array(
    jsonb_build_object('row_no', 2, 'action', 'create', 'names', pg_temp.names('Тестов', 'Новый')),
    jsonb_build_object('row_no', 7, 'action', 'link', 'person_id', gen_random_uuid()))),
  '22023', 'row_person_invalid', 'a link to nobody fails the whole list');
select throws_ok(format('select public.operator_import_participants(%L, ''dup'', %L)', gen_random_uuid(),
  jsonb_build_array(
    jsonb_build_object('row_no', 2, 'action', 'link', 'person_id', pg_temp.id('existing')),
    jsonb_build_object('row_no', 3, 'action', 'link', 'person_id', pg_temp.id('existing')))),
  'P0001', 'row_duplicate', 'one person twice in a list is refused');
reset role;
select is((select count(*)::int from public.person where given_name = 'Новый'), 0,
  'a failed list writes nobody');
select is(jsonb_array_length((select public.operator_participant_lists() from (select tests.login(pg_temp.id('op'))) x)),
  1, 'one list is stored');

-- 4) Получение профиля по коду
do $$ begin
  perform tests.put('code_adult', tests.val('import')::jsonb #>> '{rows,2,claim_code}');
  perform tests.put('adult', tests.val('import')::jsonb #>> '{rows,2,person,id}');
  perform tests.put('code_child', tests.val('import')::jsonb #>> '{rows,1,claim_code}');
  perform tests.put('child', tests.val('import')::jsonb #>> '{rows,1,person,id}');
end $$;
do $$ begin perform tests.login(pg_temp.id('athlete')); end $$;
set local role authenticated;
select is(public.claim_code_preview(lower(replace(tests.val('code_adult'), '-', ' '))) ->> 'status',
  'available', 'preview: case, spaces and dashes do not matter');
select is(public.claim_code_preview(tests.val('code_adult'), 'ru') ->> 'display_name',
  'Тестов Ерлан', 'preview shows the name to the code holder');
select throws_ok('select public.claim_code_preview(''ABCDEFGHJK'')', 'P0001', 'claim_code_invalid',
  'an unknown code');
select throws_ok(format('select public.claim_profile_with_code(%L, ''parent'')', tests.val('code_adult')),
  'P0001', 'adult_claims_self', 'an adult profile is not taken as a ward');
select throws_ok(format('select public.claim_profile_with_code(%L)', tests.val('code_child')),
  'P0001', 'minor_requires_guardian', 'a child profile is not taken as one''s own');
select is(public.claim_profile_with_code(tests.val('code_adult')) ->> 'role', 'owner',
  'the athlete takes the profile');
select is(public.claim_code_preview(tests.val('code_adult')) ->> 'status', 'mine',
  'the used code reads as mine');
reset role;
select is((select person_id from public.app_user where id = pg_temp.id('athlete')),
  pg_temp.id('adult'), 'the account is linked to the person');
do $$ begin perform tests.login(pg_temp.id('athlete2')); end $$;
set local role authenticated;
select throws_ok(format('select public.claim_profile_with_code(%L)', tests.val('code_adult')),
  'P0001', 'claim_code_used', 'a code works once');
reset role;
do $$ begin perform tests.login(pg_temp.id('parent')); end $$;
set local role authenticated;
select is(public.claim_profile_with_code(tests.val('code_child'), 'parent') ->> 'role', 'manager',
  'a parent takes the child profile as a ward');
reset role;
select is((select relation from public.person_manager
           where person_id = pg_temp.id('child') and user_id = pg_temp.id('parent') and ended_at is null),
  'parent', 'the parent manages the child');

-- 5) Новый код, согласие после аккредитации, слияние
do $$ begin perform tests.login(pg_temp.id('op')); end $$;
set local role authenticated;
select throws_ok(format('select public.operator_reissue_claim_code(%L)', pg_temp.id('adult')),
  'P0001', 'profile_owned', 'a taken profile needs no code');
select ok(public.operator_reissue_claim_code(pg_temp.id('child')) is not null,
  'the second parent gets a new code');
select lives_ok(format('select public.operator_record_consent(%L, true)', pg_temp.id('child')),
  'consent from accreditation is recorded');
select is((select r ->> 'consent' from jsonb_array_elements(
             public.operator_participant_list(pg_temp.id('list')) -> 'rows') r
           where (r ->> 'row_no')::int = 3), 'granted', 'the list shows the new consent');
-- Болат оказался дублем существующего Армана: код Болата ведёт к выжившему
select lives_ok(format('select public.merge_person(%L, %L)',
  (tests.val('import')::jsonb #>> '{rows,3,person,id}'), pg_temp.id('existing')),
  'the operator merges a duplicate');
reset role;
do $$ begin perform tests.login(pg_temp.id('athlete2')); end $$;
set local role authenticated;
select is((public.claim_profile_with_code(tests.val('import')::jsonb #>> '{rows,3,claim_code}') ->> 'person_id')::uuid,
  pg_temp.id('existing'), 'a code of a merged duplicate takes the survivor');
reset role;

select * from finish();
rollback;
