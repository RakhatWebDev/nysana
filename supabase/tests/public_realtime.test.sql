begin;
\ir _support/helpers.psql
select plan(17);

do $$
begin
  perform tests.world();
  perform tests.world('b');
  update public.tournament set visibility = 'private' where id = tests.wid('t', 'b');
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
-- публикует в t:<tid>:public независимо от видимости — политика ниже должна
-- сделать это сообщение нечитаемым вне персонала).
do $$ begin perform tests.login(tests.wid('u_time', 'b')); end $$;
set local role authenticated;
do $$ begin perform tests.submit(tests.ev('timer.started', '{"phase": "end_1", "duration_s": 180}',
  jsonb_build_object('stage_id', tests.wid('s1', 'b')), 'b')); end $$;
reset role;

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
select throws_ok('select birth_date from public.person limit 1', '42501', null, 'anon has no birth dates');
select is(tests.count_as('select 1 from public.person'), 1::bigint,
  'anon sees only people who consented to publication');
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
select throws_ok(format($f$insert into realtime.messages (topic, extension, payload, event, private)
    values ('t:%s:public', 'broadcast', '{}', 'x', true)$f$, tests.wid('t')),
  '42501', null, 'clients cannot publish to tournament channels');
reset role;

select * from finish();
rollback;
