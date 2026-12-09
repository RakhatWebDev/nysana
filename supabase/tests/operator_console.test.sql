begin;
\ir _support/helpers.psql
select plan(37);

-- Админка оператора (план этапа 1, задача 8): очередь заявок, поиск людей,
-- карточка, проверки слияния. Имена только синтетические (Тестов / Testov).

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

create function pg_temp.names(p_given text) returns jsonb
language sql immutable as $$
  select jsonb_build_object(
    'kk', jsonb_build_object('family_name', 'Тестов', 'given_name', p_given),
    'ru', jsonb_build_object('family_name', 'Тестов', 'given_name', p_given),
    'latin', jsonb_build_object('family_name', 'Testov', 'given_name', p_given || 'lat'))
$$;

do $$
declare v_op uuid;
begin
  v_op := tests.new_user('operator');
  insert into public.platform_staff (user_id, role) values (v_op, 'operator');
  perform tests.put('op', v_op::text);
  perform tests.put('stranger', tests.new_user('stranger')::text);
  perform tests.put('stranger_p', tests.person_of(tests.val('stranger')::uuid)::text);
  perform pg_temp.auth_user('coach');
  perform pg_temp.auth_user('claimer_a');
  perform pg_temp.auth_user('claimer_b');
end $$;

-- Тренер заводит двух подопечных, два человека просят их профили.
do $$ begin perform tests.login(pg_temp.id('coach')); end $$;
set local role authenticated;
do $$ begin
  perform tests.put('ward_a', public.create_managed_person(pg_temp.names('Альфа'),
    '1990-01-01', 'm', 'KZ', 'coach')::jsonb ->> 'person_id');
  perform tests.put('ward_b', public.create_managed_person(pg_temp.names('Бета'),
    '1991-02-02', 'f', 'KZ', 'coach')::jsonb ->> 'person_id');
end $$;
reset role;
do $$ begin perform tests.login(pg_temp.id('claimer_a')); end $$;
set local role authenticated;
do $$ begin perform tests.put('req_a', public.request_profile(pg_temp.id('ward_a'), ' это я ')::text); end $$;
reset role;
-- вторая заявка позже первой
update public.profile_request set created_at = created_at - interval '1 hour'
  where id = pg_temp.id('req_a');
do $$ begin perform tests.login(pg_temp.id('claimer_b')); end $$;
set local role authenticated;
do $$ begin perform tests.put('req_b', public.request_profile(pg_temp.id('ward_b'))::text); end $$;
reset role;

-- 1) Только оператор
do $$ begin perform tests.login(pg_temp.id('stranger')); end $$;
set local role authenticated;
select throws_ok('select public.operator_profile_requests()', '42501', 'not_authorized',
  'a non-operator cannot read the queue');
select throws_ok('select public.operator_pending_count()', '42501', 'not_authorized',
  'a non-operator cannot read the pending count');
select throws_ok('select public.operator_find_people(''Тестов'')', '42501', 'not_authorized',
  'a non-operator cannot search people');
select throws_ok(format('select public.operator_person(%L)', pg_temp.id('ward_a')),
  '42501', 'not_authorized', 'a non-operator cannot open a person card');
reset role;
select ok(not has_function_privilege('anon', 'public.operator_profile_requests(text, text, int)', 'execute')
          and not has_function_privilege('anon', 'public.operator_find_people(text, text, int)', 'execute')
          and not has_function_privilege('anon', 'public.operator_person(uuid, text)', 'execute')
          and not has_function_privilege('anon', 'public.operator_pending_count()', 'execute'),
  'anon has no execute on the operator functions');

-- 2) Очередь
do $$ begin perform tests.login(pg_temp.id('op')); end $$;
set local role authenticated;
select is(public.operator_pending_count(), 2, 'two requests are pending');
do $$ begin perform tests.put('queue', public.operator_profile_requests('pending', 'ru')::text); end $$;
select is((select jsonb_agg(e ->> 'id') from jsonb_array_elements(tests.val('queue')::jsonb) e),
  jsonb_build_array(tests.val('req_a'), tests.val('req_b')),
  'pending requests come oldest first');
select is(tests.val('queue')::jsonb -> 0 -> 'requested_by' ->> 'email', 'claimer_a@test.local',
  'the queue shows the requester''s email');
select is(tests.val('queue')::jsonb -> 0 ->> 'note', 'это я', 'the note is trimmed');
select is(tests.val('queue')::jsonb -> 0 -> 'person' ->> 'display_name', 'Тестов Альфа',
  'the person''s name is in the operator''s language');
select is(tests.val('queue')::jsonb -> 0 -> 'person' ->> 'nysana_no',
  (select public.nysana_no_text(nysana_no) from public.person where id = pg_temp.id('ward_a')),
  'the person''s Nysana ID is shown');
select is(tests.val('queue')::jsonb -> 0 -> 'person' ->> 'birth_year', '1990',
  'the operator sees the birth year');
select is(tests.val('queue')::jsonb -> 0 -> 'managers',
  jsonb_build_array(jsonb_build_object(
    'user_id', pg_temp.id('coach'), 'email', 'coach@test.local', 'relation', 'coach',
    'created_at', (select created_at from public.person_manager
                   where person_id = pg_temp.id('ward_a')),
    'ended_at', null)),
  'the queue shows who manages the profile and how');
select is(tests.val('queue')::jsonb -> 0 -> 'requested_by' -> 'has_profile', 'false'::jsonb,
  'the requester has no profile yet');
select throws_ok('select public.operator_profile_requests(''open'')', '22023', 'status_invalid',
  'an unknown status is rejected');
select is(public.operator_profile_requests('approved'), '[]'::jsonb, 'nothing is approved yet');

-- 3) Одобрение и отказ — существующая resolve_profile_request
do $$ begin
  perform public.resolve_profile_request(pg_temp.id('req_a'), 'approve');
  perform public.resolve_profile_request(pg_temp.id('req_b'), 'reject', p_note => 'нет документов');
end $$;
select is(public.operator_pending_count(), 0, 'nothing is pending after both are resolved');
select is(public.operator_profile_requests('approved') -> 0 -> 'requested_by' -> 'has_profile',
  'true'::jsonb, 'after approval the requester has the profile');
select is(public.operator_profile_requests('approved') -> 0 ->> 'resolved_by_email',
  'operator-' || tests.val('op') || '@test.local', 'the resolver is shown');
select is(public.operator_profile_requests('approved') -> 0 -> 'managers' -> 0 ->> 'ended_at' is not null,
  true, 'the former manager is shown as ended');
select is(public.operator_profile_requests('rejected') -> 0 ->> 'resolution_note', 'нет документов',
  'a rejected request keeps the reason');
reset role;

-- 4) Поиск
do $$ begin perform tests.login(pg_temp.id('op')); end $$;
set local role authenticated;
select is((select jsonb_agg(e ->> 'id') from jsonb_array_elements(
    public.operator_find_people((select public.nysana_no_text(nysana_no) from public.person
                                 where id = pg_temp.id('ward_b')))) e),
  jsonb_build_array(tests.val('ward_b')), 'a KZ number finds exactly that person');
select is((select jsonb_agg(e ->> 'id') from jsonb_array_elements(
    public.operator_find_people((select nysana_no::text from public.person
                                 where id = pg_temp.id('ward_b')))) e),
  jsonb_build_array(tests.val('ward_b')), 'bare digits find the person too');
select is((select jsonb_agg(e ->> 'id') from jsonb_array_elements(
    public.operator_find_people('бета тестов')) e),
  jsonb_build_array(tests.val('ward_b')), 'every word must match, in any order and case');
select is((select jsonb_agg(e ->> 'id') from jsonb_array_elements(
    public.operator_find_people('TESTOV альфаLAT')) e),
  jsonb_build_array(tests.val('ward_a')), 'the Latin name is searched');
select is(public.operator_find_people('%%'), '[]'::jsonb, 'like wildcards are literal');
select is(public.operator_find_people('т'), '[]'::jsonb, 'a one-letter query returns nothing');

-- 5) Карточка
select is(public.operator_person(pg_temp.id('ward_a')) -> 'owner' ->> 'email', 'claimer_a@test.local',
  'the card shows the owner''s email');
select is(public.operator_person(pg_temp.id('ward_a')) ->> 'birth_date', '1990-01-01',
  'the card shows the birth date to the operator');
select is(jsonb_array_length(public.operator_person(pg_temp.id('ward_a')) -> 'requests'), 1,
  'the card lists the person''s requests');
select throws_ok(format('select public.operator_person(%L)', gen_random_uuid()),
  '22023', 'unknown_person', 'an unknown person is rejected');

-- 6) Слияние с проверками
select throws_ok(format('select public.merge_person(%L, %L)', pg_temp.id('ward_b'), pg_temp.id('ward_b')),
  '22023', 'merge_invalid', 'a person cannot be merged into themselves');
do $$ begin perform public.merge_person(pg_temp.id('ward_b'), pg_temp.id('ward_a')); end $$;
select is(public.operator_person(pg_temp.id('ward_a')) -> 'merged_from' -> 0 ->> 'id', tests.val('ward_b'),
  'the survivor''s card lists the merged duplicate');
select throws_ok(format('select public.merge_person(%L, %L)', pg_temp.id('ward_b'),
                        pg_temp.id('stranger_p')),
  'P0001', 'merge_source_merged', 'an already merged record is not merged again');
select throws_ok(format('select public.merge_person(%L, %L)', pg_temp.id('stranger_p'),
                        pg_temp.id('ward_b')),
  'P0001', 'merge_target_merged', 'nothing is merged into a merged record (no chains)');
do $$ begin perform public.unmerge_person(pg_temp.id('ward_b')); end $$;
select throws_ok(format('select public.unmerge_person(%L)', pg_temp.id('ward_b')),
  'P0001', 'not_merged', 'unmerging a record that is not merged is an error');
reset role;
select is((select merged_into from public.person where id = pg_temp.id('ward_b')), null,
  'unmerge restores the record');

select * from finish();
rollback;
