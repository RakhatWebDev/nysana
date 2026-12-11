begin;
\ir _support/helpers.psql
select plan(8);

-- Мир: p1 согласен (granted + results_publication), p2 отозвал (withdrawn),
-- p3 и p4 — согласия нет (unknown), как у импортированных людей. Второй
-- турнир (b) без признака — для проверки, что признак действует только на
-- свой турнир.
do $$
begin
  perform tests.world();
  perform tests.world('b');
  update public.person set consent_status = 'granted', consent_scope = '{results_publication}'
    where id = tests.wid('p1');
  update public.person set consent_status = 'withdrawn' where id = tests.wid('p2');
end $$;

select is((select display from public.public_entry where entry_id = tests.wid('e3')),
  '{"placeholder": true, "bib": "3"}'::jsonb, 'without the flag: unknown consent shows only the bib');

update public.tournament
   set settings = jsonb_set(settings, '{results_publication}', '"organizer"')
 where id = tests.wid('t');

set local role anon;
select is((select display ->> 'family_name' from public.public_entry where entry_id = tests.wid('e1')),
  'A-1', 'organizer basis: a consenting athlete is shown by name');
select is((select display ->> 'family_name' from public.public_entry where entry_id = tests.wid('e3')),
  'A-3', 'organizer basis: unknown consent is shown by name');
select is((select display from public.public_entry where entry_id = tests.wid('e2')),
  '{"placeholder": true, "bib": "2"}'::jsonb, 'organizer basis: withdrawn consent stays hidden');
select is((select display from public.public_entry where entry_id = tests.wid('e3', 'b')),
  '{"placeholder": true, "bib": "3"}'::jsonb, 'the flag of one tournament does not open another');
select is((select count(*)::int from public.person_public where person_id = tests.wid('p3')),
  0, 'the personal page still needs the person''s own consent');
reset role;

-- скрыть по просьбе: отозванное согласие и анонимизация
update public.person set consent_status = 'withdrawn' where id = tests.wid('p3');
update public.person set anonymized_at = now() where id = tests.wid('p4');
set local role anon;
select is((select display from public.public_entry where entry_id = tests.wid('e3')),
  '{"placeholder": true, "bib": "3"}'::jsonb, 'hidden on request (withdrawn)');
select is((select display from public.public_entry where entry_id = tests.wid('e4')),
  '{"placeholder": true, "bib": "4"}'::jsonb, 'an anonymized person stays hidden');
reset role;

select * from finish();
rollback;
