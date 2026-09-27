begin;
\ir _support/helpers.psql
select plan(17);

do $$
begin
  perform tests.world();
  perform tests.world('b');
  -- 257 заявок для группы больше предела 256 (до старта этапа)
  insert into public.entry (tournament_id, competition_id, delegation_id, kind, bib)
  select e.tournament_id, e.competition_id, e.delegation_id, 'individual', 'big' || i
  from public.entry e, generate_series(1, 257) i
  where e.id = tests.wid('e1');
  perform tests.force_start(tests.wid('s1'));
  insert into public.proj_standing (stage_id, entry_id, tournament_id, rank, tie_group, computed_at_seq, core_version)
  values (tests.wid('s1'), tests.wid('e1'), tests.wid('t'), 1, 'tb:0,1', 0, 'test'),
         (tests.wid('s1'), tests.wid('e2'), tests.wid('t'), 1, 'tb:0,1', 0, 'test');
  insert into public.proj_standing (stage_id, entry_id, tournament_id, rank, tie_group, computed_at_seq, core_version)
  select tests.wid('s1'), e.id, tests.wid('t'), 3, 'tb:2,258', 0, 'test'
  from public.entry e where e.tournament_id = tests.wid('t') and e.bib like 'big%';
end $$;

-- таймер
do $$ begin perform tests.login(tests.wid('u_time')); end $$;
set local role authenticated;
select is(tests.sub(tests.ev('timer.started', '{"phase": "end_1", "duration_s": 180}',
    jsonb_build_object('stage_id', tests.wid('s1')))), 'accepted', 'timekeeper starts the timer');
reset role;
select is((select state ->> 'status' || ':' || (state ->> 'phase') from public.live_timer where stage_id = tests.wid('s1')),
  'running:end_1', 'the trigger mirrors the timer into live_timer');
select is((select count(*)::int from realtime.messages
           where topic = 't:' || tests.wid('t') || ':public' and event = 'timer'),
  1, 'the timer is broadcast to the public channel without the worker');
set local role authenticated;
do $$ begin perform tests.submit(tests.ev('timer.paused', '{"remaining_ms": 42000}',
  jsonb_build_object('stage_id', tests.wid('s1')))); end $$;
reset role;
select is((select state ->> 'status' || ':' || (state ->> 'remaining_ms') || ':' || (state ->> 'phase')
           from public.live_timer where stage_id = tests.wid('s1')),
  'paused:42000:end_1', 'pause keeps the phase');

-- жребий
do $$ begin perform tests.login(tests.wid('u_hj')); end $$;
set local role authenticated;
select is(public.draw_lots(tests.wid('s1'), array['tb:0,1']) ->> 'status', 'accepted',
  'head judge draws lots on the server');
reset role;
select is((select author_user_id from public.event_log
           where type = 'tie.resolved' and ingest_status = 'accepted'),
  tests.wid('u_hj'), 'the drawn event is authored by the caller');
select is((select g ->> 'method' from public.event_log l, jsonb_array_elements(l.payload -> 'groups') g
           where l.type = 'tie.resolved' and l.ingest_status = 'accepted'),
  'draw', 'the drawn order is stored as tie.resolved(draw)');
select ok((select (select array_agg(x order by x) from jsonb_array_elements_text(g -> 'order') x)
                  = (select array_agg(x order by x)
                     from unnest(array[tests.wid('e1')::text, tests.wid('e2')::text]) x)
                  and length(g ->> 'draw_entropy') = 8
           from public.event_log l, jsonb_array_elements(l.payload -> 'groups') g
           where l.type = 'tie.resolved' and l.ingest_status = 'accepted'),
  'order is a permutation of the group and the entropy is recorded');
select is((select count(*)::int from public.draw_ticket), 0, 'the draw ticket is consumed');

set local role authenticated;
select is(tests.sub(tests.ev('tie.resolved', jsonb_build_object('groups', jsonb_build_array(jsonb_build_object(
    'group_key', 'tb:0,1', 'members', jsonb_build_array(tests.wid('e1'), tests.wid('e2')),
    'order', jsonb_build_array(tests.wid('e2'), tests.wid('e1')), 'method', 'draw',
    'reason_code', 'draw', 'draw_entropy', 'abcd'))),
    jsonb_build_object('stage_id', tests.wid('s1')))),
  'rejected:draw_outside_draw_lots', 'a client cannot submit a draw');
do $$ begin perform set_config('nysana.draw_ticket', gen_random_uuid()::text, true); end $$;
select is(tests.sub(tests.ev('tie.resolved', jsonb_build_object('groups', jsonb_build_array(jsonb_build_object(
    'group_key', 'tb:0,1', 'members', jsonb_build_array(tests.wid('e1'), tests.wid('e2')),
    'order', jsonb_build_array(tests.wid('e2'), tests.wid('e1')), 'method', 'draw',
    'reason_code', 'draw', 'draw_entropy', 'abcd'))),
    jsonb_build_object('stage_id', tests.wid('s1')))),
  'rejected:draw_outside_draw_lots', 'a forged ticket in the session does not help');

select throws_ok(format('select public.draw_lots(%L, null)', tests.wid('s1')),
  '22023', 'group keys required', 'group keys are required');
select throws_ok(format('select public.draw_lots(%L, array[''tb:0,1'', ''tb:0,1''])', tests.wid('s1')),
  '22023', 'group keys must be distinct and not null', 'duplicate group keys are rejected');
select throws_ok(format('select public.draw_lots(%L, array[''tb:2,258''])', tests.wid('s1')),
  '22023', 'tie group too large', 'a group over 256 members is rejected');
select throws_ok(format('select public.draw_lots(%L, array[''tb:0,1''])', tests.wid('s1', 'b')),
  '42501', 'not_authorized', 'a foreign stage is refused');
select throws_ok(format('select public.draw_lots(%L, array[''tb:0,1''])', gen_random_uuid()),
  '42501', 'not_authorized', 'a missing stage is refused the same way');
reset role;

do $$ begin perform tests.login(tests.wid('u_j1')); end $$;
set local role authenticated;
select throws_ok(format('select public.draw_lots(%L, array[''tb:0,1''])', tests.wid('s1')),
  '42501', null, 'draw_lots needs tie.resolve');
reset role;

select * from finish();
rollback;
