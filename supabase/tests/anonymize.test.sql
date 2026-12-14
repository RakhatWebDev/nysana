begin;
\ir _support/helpers.psql
select plan(27);

-- Обезличивание (задача T18, 20261222000100): одна функция оператора стирает
-- личные данные человека и его дубля, удаляет тренировки, клубы и вход;
-- результаты и чужие данные остаются.
do $$
declare
  v_op uuid; v_t uuid; v_o uuid; v_dup uuid; v_club uuid := gen_random_uuid();
  v_s uuid := gen_random_uuid(); v_os uuid := gen_random_uuid();
  v_comp uuid := gen_random_uuid(); v_kz text;
begin
  perform tests.world();
  update public.person set consent_status = 'granted', consent_scope = '{results_publication}',
         birth_date = '1990-05-01', country = 'KZ', latin_name = 'AIDOS'
   where id = tests.wid('p1');
  v_kz := public.nysana_no_text((select nysana_no from public.person where id = tests.wid('p1')));
  perform tests.put('kz', v_kz);
  v_op := tests.new_user('operator');
  insert into public.platform_staff (user_id, role) values (v_op, 'operator');
  perform tests.put('op', v_op::text);
  perform tests.put('stranger', tests.new_user('stranger')::text);

  -- Аккаунт человека p1 и его дубль.
  v_t := tests.new_user('target');
  update public.app_user set person_id = tests.wid('p1') where id = v_t;
  perform tests.put('target', v_t::text);
  insert into public.person (family_name, given_name, birth_date) values ('Dup', 'D', '1990-05-01')
    returning id into v_dup;
  update public.person set merged_into = tests.wid('p1') where id = v_dup;
  perform tests.put('dup', v_dup::text);
  insert into auth.identities (provider_id, user_id, identity_data, provider)
    values (v_t::text, v_t, jsonb_build_object('sub', v_t, 'email', 'aidos@example.com'), 'google');

  insert into public.person_name (person_id, locale, family_name, given_name)
    values (tests.wid('p1'), 'kk', 'Айдос', 'А');
  insert into public.person_identifier (person_id, kind, value)
    values (tests.wid('p1'), 'federation_id', 'F-1');
  insert into nysana_private.claim_code (code, person_id, issued_by)
    values ('ABCDEFGH23', tests.wid('p1'), v_op);
  insert into nysana_private.name_hide (person_id, hidden_by, note)
    values (tests.wid('p1'), v_op, 'просьба Айдоса');
  insert into public.profile_request (kind, person_id, requested_by, note)
    values ('claim_profile', tests.wid('p1'), v_t, 'Я Айдос, 1990');

  -- Его тренировки и клуб.
  insert into public.training_session (id, owner_id, started_at, client_updated_at, server_seq)
    values (v_s, v_t, now(), now(), 0);
  insert into public.training_block (id, owner_id, session_id, position, kind, arrow_count,
                                     client_updated_at, server_seq)
    values (gen_random_uuid(), v_t, v_s, 1, 'count', 30, now(), 0);
  insert into public.training_month_goal (owner_id, month, arrows, client_updated_at, server_seq)
    values (v_t, date_trunc('month', now())::date, 500, now(), 0);

  -- Клуб другого человека: соревнование, где p1 участвовал, и копия у другого.
  v_o := tests.new_user('other');
  perform tests.put('other', v_o::text);
  insert into public.club (id, name, city, join_code, created_by)
    values (v_club, 'Жебе', 'Алматы', 'TESTAB', v_o);
  insert into public.club_member (club_id, user_id, roles, status) values
    (v_club, v_o, '{head,leader}', 'active'), (v_club, v_t, '{}', 'active');
  insert into public.training_comp (id, owner_id, club_id, ends, arrows, scoring,
                                    bracket_size, started_at, client_updated_at, server_seq)
    values (v_comp, v_o, v_club, 1, 5, 'hits', 4, now(), now(), 0);
  insert into public.training_comp_entry (id, owner_id, comp_id, member_user_id, display_name,
                                          guest, client_updated_at, server_seq)
    values (gen_random_uuid(), v_o, v_comp, v_t, 'Айдос А.', false, now(), 0),
           (gen_random_uuid(), v_o, v_comp, v_o, 'Other', false, now(), 0);
  insert into public.training_session (id, owner_id, started_at, client_updated_at, server_seq)
    values (v_os, v_o, now(), now(), 0);
  insert into public.training_block (id, owner_id, session_id, position, kind, scoring,
                                     arrows_per_end, opponent_kind, opponent_name,
                                     opponent_person_id, client_updated_at, server_seq)
    values (gen_random_uuid(), v_o, v_os, 1, 'match', 'hits', 5, 'person', 'Айдос А.',
            v_kz, now() - interval '1 day', 0);
end $$;

-- Права и проверки.
do $$ begin perform tests.login(tests.val('stranger')::uuid); end $$;
set local role authenticated;
select throws_ok(
  format('select public.operator_anonymize_person(%L, %L, %L)', tests.wid('p1'), 'x', tests.val('kz')),
  '42501', 'not_authorized', 'a stranger cannot anonymize');
reset role;

do $$ begin perform tests.login(tests.val('op')::uuid); end $$;
set local role authenticated;
select throws_ok(
  format('select public.operator_anonymize_person(%L, %L, %L)', tests.wid('p1'), 'WhatsApp', 'KZ-0000'),
  '22023', 'anonymize_confirm', 'the typed number must match');
select throws_ok(
  format('select public.operator_anonymize_person(%L, %L, %L)', tests.wid('p1'), '  ', tests.val('kz')),
  '22023', 'anonymize_invalid', 'a reason is required');
select throws_ok(
  format('select public.operator_anonymize_person(%L, %L, %L)', tests.val('dup'), 'x', tests.val('kz')),
  '22023', 'merge_source_merged', 'only the root of a merge tree');
select throws_ok(
  format('select public.operator_anonymize_person(%L, %L, public.nysana_no_text(
            (select nysana_no from public.person where id = %L)))',
         tests.person_of(tests.val('op')::uuid), 'x', tests.person_of(tests.val('op')::uuid)),
  '22023', 'anonymize_staff', 'staff cannot be anonymized');
select lives_ok(
  format('select public.operator_anonymize_person(%L, %L, %L)',
         tests.wid('p1'), ' обращение WhatsApp 14.12 ', lower(tests.val('kz'))),
  'the operator anonymizes with the typed number (any case)');
select throws_ok(
  format('select public.operator_anonymize_person(%L, %L, %L)', tests.wid('p1'), 'x', tests.val('kz')),
  '22023', 'merge_anonymized', 'twice is refused');
select is(public.operator_person(tests.wid('p1')) -> 'anonymization' ->> 'reason',
  'обращение WhatsApp 14.12', 'the card shows the journal entry');
select is(public.operator_person(tests.val('dup')::uuid) -> 'anonymization' ->> 'reason',
  'обращение WhatsApp 14.12', 'the duplicate''s card shows the root''s entry');
reset role;

-- Человек и дубль.
select is((select array[family_name, given_name, coalesce(latin_name, '∅'), coalesce(country, '∅'),
                        coalesce(birth_date::text, '∅'), consent_status::text]
           from public.person where id = tests.wid('p1')),
  array['—', '—', '∅', '∅', '∅', 'withdrawn'], 'the person''s data is wiped');
select ok((select anonymized_at is not null and birth_date is null and family_name = '—'
           from public.person where id = tests.val('dup')::uuid), 'the duplicate is wiped too');
select is((select count(*)::int from public.person_name where person_id = tests.wid('p1'))
        + (select count(*)::int from public.person_identifier where person_id = tests.wid('p1'))
        + (select count(*)::int from nysana_private.claim_code where person_id = tests.wid('p1'))
        + (select count(*)::int from nysana_private.name_hide where person_id = tests.wid('p1')),
  0, 'names, identifiers, QR codes and the hide mark are gone');
select is((select note from public.profile_request where person_id = tests.wid('p1')),
  null, 'request notes are cleared');
select is((select reason from nysana_private.anonymization_log where person_id = tests.wid('p1')),
  'обращение WhatsApp 14.12', 'the journal has the entry');
select throws_ok(
  format('delete from nysana_private.anonymization_log where person_id = %L', tests.wid('p1')),
  'P0001', null, 'the journal is append-only');

-- Тренировки, клуб, вход.
select is((select count(*)::int from public.training_session where owner_id = tests.val('target')::uuid)
        + (select count(*)::int from public.training_block where owner_id = tests.val('target')::uuid)
        + (select count(*)::int from public.training_month_goal where owner_id = tests.val('target')::uuid),
  0, 'trainings are deleted');
select is((select count(*)::int from public.club_member where user_id = tests.val('target')::uuid),
  0, 'club membership is deleted');
select is((select display_name from public.training_comp_entry
           where member_user_id = tests.val('target')::uuid),
  '—', 'the row in someone else''s club competition stays, without the name');
select is((select display_name from public.training_comp_entry
           where member_user_id = tests.val('other')::uuid),
  'Other', 'other people''s rows are untouched');
select is((select opponent_name from public.training_block
           where owner_id = tests.val('other')::uuid and kind = 'match'),
  '—', 'his name as an opponent in other people''s copies is gone');
select is((select person_id from public.app_user where id = tests.val('target')::uuid),
  null, 'the account is unlinked');
select ok((select email is null and deleted_at is not null and banned_until = 'infinity'
           from auth.users where id = tests.val('target')::uuid), 'the login is wiped and banned');
select is((select count(*)::int from auth.identities where user_id = tests.val('target')::uuid),
  0, 'Google sign-in is removed');

-- Публично.
set local role anon;
select is((select display from public.public_entry where entry_id = tests.wid('e1')),
  '{"placeholder": true, "bib": "1"}'::jsonb, 'results show a placeholder');
select is((select count(*)::int from public.public_entry where tournament_id = tests.wid('t')),
  4, 'results stay');
reset role;
select is((select count(*)::int from nysana_private.person_public_source
           where person_id = tests.wid('p1')),
  0, 'no personal page');
select ok((select anonymized_at is null from public.person where id = tests.wid('p2')),
  'other people are untouched');

select * from finish();
rollback;
