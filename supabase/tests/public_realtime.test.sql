begin;
\ir _support/helpers.psql
select plan(23);

do $$
declare v_team uuid;
begin
  perform tests.world();
  perform tests.world('b');
  update public.tournament set visibility = 'private' where id = tests.wid('t', 'b');
  -- заявка команды: до force_start (заморозка после старта этапа блокирует
  -- новые заявки в соревновании). display должен вернуть entry.name как есть.
  insert into public.entry (tournament_id, competition_id, delegation_id, kind, name, bib)
  values (tests.wid('t'), tests.wid('comp'), tests.wid('d1'), 'team', '{"en": "Team X"}'::jsonb, 'T1')
  returning id into v_team;
  perform tests.put('team_entry', v_team::text);
end $$;

-- review round 1, #1/#2: у индивидуальной заявки не может быть своего имени
-- (проверяем до force_start ниже — после старта этапа заявки в этом
-- соревновании заморожены и любое обновление entry запрещено раньше, чем
-- сработает этот CHECK).
select throws_ok(
  format($f$update public.entry set name = '{"a": 1}'::jsonb where id = %L$f$, tests.wid('e1')),
  '23514', null, 'individual entries cannot carry a name');

do $$
begin
  perform tests.force_start(tests.wid('s1'));
  update public.person set consent_status = 'granted', consent_scope = '{results_publication}'
    where id = tests.wid('p1');
  update public.person set consent_status = 'withdrawn' where id = tests.wid('p2');
  insert into public.proj_standing (stage_id, entry_id, tournament_id, rank, total, computed_at_seq, core_version)
  select tests.wid('s1'), tests.wid('e' || i), tests.wid('t'), i, 60 - i, 1, 'test' from generate_series(1, 4) i;
  insert into public.proj_standing (stage_id, entry_id, tournament_id, rank, total, computed_at_seq, core_version)
  values (tests.wid('s1', 'b'), tests.wid('e1', 'b'), tests.wid('t', 'b'), 1, 50, 1, 'test');
end $$;

-- события: таймер (публичный канал) и очки судьи (служебный канал)
do $$ begin perform tests.login(tests.wid('u_time')); end $$;
set local role authenticated;
do $$ begin perform tests.submit(tests.ev('timer.started', '{"phase": "end_1", "duration_s": 180}',
  jsonb_build_object('stage_id', tests.wid('s1')))); end $$;
reset role;
do $$ begin perform tests.login(tests.wid('u_j1')); end $$;
set local role authenticated;
do $$ begin perform tests.submit(tests.ev('score.entered', jsonb_build_object('subject',
  jsonb_build_object('subject', 'end', 'entry_id', tests.wid('e1'), 'end', 1),
  'value', '{"kind": "total", "total": 5}'::jsonb), jsonb_build_object('stage_id', tests.wid('s1')))); end $$;
reset role;

-- то же событие таймера в приватном турнире (carry-over задачи 17: apply_timer
-- публикует в t:<tid>:public независимо от видимости; review round 1, #4 —
-- apply_timer теперь не публикует в этом случае вовсе, а не только скрыт RLS).
do $$ begin perform tests.login(tests.wid('u_time', 'b')); end $$;
set local role authenticated;
do $$ begin perform tests.submit(tests.ev('timer.started', '{"phase": "end_1", "duration_s": 180}',
  jsonb_build_object('stage_id', tests.wid('s1', 'b')), 'b')); end $$;
reset role;
select is(tests.count_as(format('select 1 from realtime.messages where topic = %L',
  't:' || tests.wid('t', 'b') || ':public')), 0::bigint,
  'apply_timer does not publish to the public topic of a non-public tournament');

-- публичные снимки для anon
do $$ begin perform tests.logout(); end $$;
set local role anon;
select is(tests.count_as(format('select 1 from public.public_tournament where id = %L', tests.wid('t'))),
  1::bigint, 'anon sees a public tournament');
select is(tests.count_as(format('select 1 from public.public_tournament where id = %L', tests.wid('t', 'b'))),
  0::bigint, 'anon does not see a private tournament');
select is(tests.count_as(format('select 1 from public.public_standing where stage_id = %L', tests.wid('s1'))),
  4::bigint, 'anon reads standings of a public tournament');
select is(tests.count_as(format('select 1 from public.public_standing where stage_id = %L', tests.wid('s1', 'b'))),
  0::bigint, 'anon reads nothing of a private tournament');
select is((select display from public.public_entry where entry_id = tests.wid('e1')) ->> 'family_name',
  'A-1', 'consented athlete is shown by name');
select is((select display from public.public_entry where entry_id = tests.wid('e2')),
  '{"placeholder": true, "bib": "2"}'::jsonb, 'withdrawn consent shows only the bib');
select is((select display from public.public_entry where entry_id = tests.wid('e3')),
  '{"placeholder": true, "bib": "3"}'::jsonb, 'unknown consent shows only the bib');
select is((select display from public.public_entry where entry_id = tests.val('team_entry')::uuid),
  '{"en": "Team X"}'::jsonb, 'team entry shows its name');
select throws_ok('select birth_date from public.person limit 1', '42501', null, 'anon has no birth dates');
select throws_ok('select 1 from public.person limit 1', '42501', null, 'anon has no access to person at all');
select throws_ok('select person_id from public.entry_member limit 1', '42501', null,
  'anon cannot read entry_member.person_id');
select throws_ok('select name from public.entry limit 1', '42501', null, 'anon cannot read entry.name');
select throws_ok('select 1 from public.event_log limit 1', '42501', null, 'anon has no event log');
select is((select count(*)::int from public.public_live_timer where stage_id = tests.wid('s1')), 1,
  'anon reads the live timer');
reset role;

-- тот же принцип для вошедшего не-персонала
do $$ begin perform tests.login(tests.wid('u_none')); end $$;
set local role authenticated;
select is((select display from public.public_entry where entry_id = tests.wid('e2')),
  '{"placeholder": true, "bib": "2"}'::jsonb, 'consent applies to signed-in viewers too');
reset role;

-- каналы Realtime
-- контрольная запись турнира B от имени postgres — показывает, что чужой
-- topic не читается даже сессией персонала турнира A (review round 1, #3).
do $$
begin
  insert into realtime.messages (topic, extension, payload, event, private)
  values ('t:' || tests.wid('t', 'b') || ':staff', 'broadcast', '{"kind": "probe"}'::jsonb, 'event', true);
end $$;

do $$ begin perform tests.logout(); perform set_config('realtime.topic', 't:' || tests.wid('t') || ':public', true); end $$;
set local role anon;
select ok((select count(*) from realtime.messages) > 0, 'anon receives the public channel of a public tournament');
reset role;
do $$ begin perform tests.logout(); perform set_config('realtime.topic', 't:' || tests.wid('t', 'b') || ':public', true); end $$;
set local role anon;
select is((select count(*)::int from realtime.messages), 0,
  'anon cannot read the public channel of a private tournament');
reset role;
do $$
begin
  perform tests.login(tests.wid('u_none'));
  perform set_config('realtime.topic', 't:' || tests.wid('t') || ':staff', true);
end $$;
set local role authenticated;
select is((select count(*)::int from realtime.messages), 0, 'non-staff cannot read the staff channel');
reset role;
do $$ begin perform tests.login(tests.wid('u_hj')); end $$;
set local role authenticated;
select ok((select count(*) > 0 and bool_and(not (payload ? 'value') and not (payload ? 'payload'))
           from realtime.messages),
  'staff channel carries ids and statuses only');
select is(tests.count_as(format('select 1 from realtime.messages where topic = %L',
  't:' || tests.wid('t', 'b') || ':staff')), 0::bigint,
  'A''s staff session topic does not leak B''s staff channel row');
select throws_ok(format($f$insert into realtime.messages (topic, extension, payload, event, private)
    values ('t:%s:public', 'broadcast', '{}', 'x', true)$f$, tests.wid('t')),
  '42501', null, 'clients cannot publish to tournament channels');
reset role;

select * from finish();
rollback;
