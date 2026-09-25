begin;
\ir _support/helpers.psql
select plan(21);

do $$
begin
  perform tests.world();
  perform tests.world('b');
  perform tests.put('auth', tests.raw_event('quarantine.resolved', tests.wid('s1'),
    '{"level": "tournament"}')::text);
end $$;

-- снимок старта: заявки и места из target_assignment этапа. security definer:
-- функция вызывается от authenticated, а читать таблицы должна как postgres.
create function pg_temp.start(p_stage text, p_extra jsonb default '{}') returns jsonb
language sql security definer as $$
  select tests.ev('stage.started',
    jsonb_build_object('entries', (
      select jsonb_agg(jsonb_build_object('entry_id', ta.entry_id,
        'target_no', ta.target_no, 'position', ta.position) order by ta.entry_id)
      from public.target_assignment ta where ta.stage_id = tests.wid(p_stage))) || p_extra,
    jsonb_build_object('stage_id', tests.wid(p_stage)))
$$;
create function pg_temp.bracket(p_seeds jsonb) returns jsonb
language sql as $$
  select jsonb_build_object('seeds', p_seeds, 'matches', jsonb_build_array(
    jsonb_build_object('match_id', gen_random_uuid(), 'kind', 'main', 'round', 1, 'position', 1),
    jsonb_build_object('match_id', gen_random_uuid(), 'kind', 'main', 'round', 1, 'position', 2),
    jsonb_build_object('match_id', gen_random_uuid(), 'kind', 'main', 'round', 2, 'position', 1),
    jsonb_build_object('match_id', gen_random_uuid(), 'kind', 'third', 'round', 2, 'position', 1)))
$$;
create function pg_temp.seeds(variadic p text[]) returns jsonb
language sql as $$
  select jsonb_agg(case when x = 'null' then null else to_jsonb(tests.wid(x)) end order by n)
  from unnest(p) with ordinality u (x, n)
$$;

do $$ begin perform tests.login(tests.wid('u_hj')); end $$;
set local role authenticated;

-- квалификация
select is(tests.sub(tests.ev('stage.started', jsonb_build_object('entries', jsonb_build_array(
    jsonb_build_object('entry_id', tests.wid('e1')), jsonb_build_object('entry_id', tests.wid('e1')))),
    jsonb_build_object('stage_id', tests.wid('s1')))),
  'rejected:snapshot_invalid', 'duplicate entries in the snapshot');
select is(tests.sub(tests.ev('stage.started', jsonb_build_object('entries', jsonb_build_array(
    jsonb_build_object('entry_id', tests.wid('e1', 'b')))),
    jsonb_build_object('stage_id', tests.wid('s1')))),
  'rejected:snapshot_invalid', 'an entry of another tournament in the snapshot');
select is(tests.sub(pg_temp.start('s1', pg_temp.bracket(pg_temp.seeds('e1', 'e2', 'e3', 'e4')))),
  'rejected:snapshot_invalid', 'a qualification carries no seeds or matches');
select is(tests.sub(pg_temp.start('s2', pg_temp.bracket(pg_temp.seeds('e1', 'e2', 'e3', 'e4')))),
  'rejected:previous_stage_not_certified', 'the bracket waits for a certified qualification');
select is(tests.sub(pg_temp.start('s1')), 'accepted', 'qualification starts');
select is(tests.sub(pg_temp.start('s1')), 'rejected:stage_already_started', 'a stage starts once');
reset role;
select is((select count(*)::int from public.stage_field where stage_id = tests.wid('s1')), 4,
  'the start snapshot becomes the stage field');
select ok((select started_at is not null and stage_event_no = 1 from public.stage where id = tests.wid('s1')),
  'start sets started_at and takes the stage counter');

-- сертифицированная квалификация и её посев (как записал бы воркер)
update public.stage set lifecycle = 'certified' where id = tests.wid('s1');
insert into public.proj_standing (stage_id, entry_id, tournament_id, rank, qualified, seed, computed_at_seq, core_version)
select tests.wid('s1'), tests.wid('e' || i), tests.wid('t'), i, true, i, 0, 'test' from generate_series(1, 4) i;

set local role authenticated;
select is(tests.sub(pg_temp.start('s2', pg_temp.bracket(pg_temp.seeds('e2', 'e1', 'e3', 'e4')))),
  'rejected:seeds_mismatch', 'swapped seeds do not match the certified qualification');
select is(tests.sub(pg_temp.start('s2', pg_temp.bracket(pg_temp.seeds('e1', 'e2', 'e3', 'null')))),
  'rejected:seeds_mismatch', 'a seeded entry cannot be dropped');
select is(tests.sub(pg_temp.start('s2', pg_temp.bracket(pg_temp.seeds('e1', 'e2', 'e3')))),
  'rejected:snapshot_invalid', 'bracket size must be a power of two');
select is(tests.sub(pg_temp.start('s2', (
    select jsonb_set(b, '{matches,1,match_id}', b #> '{matches,0,match_id}')
    from pg_temp.bracket(pg_temp.seeds('e1', 'e2', 'e3', 'e4')) b))),
  'rejected:snapshot_invalid', 'a match id is not repeated in the snapshot');
select is(tests.sub(pg_temp.start('s2', pg_temp.bracket(pg_temp.seeds('e1', 'e2', 'e3', 'e4')))),
  'accepted', 'the bracket starts with the certified seeding');
reset role;
select is((select bracket_size from public.stage where id = tests.wid('s2')), 4, 'bracket size is fixed at start');
select is((select count(*)::int from public.match where stage_id = tests.wid('s2')), 4, 'matches are created from the snapshot');
do $$ begin
  perform tests.put('final', tests.match_id(tests.wid('s2'), 'main', 2, 1)::text);
end $$;

-- решения этапа
set local role authenticated;
select is(tests.sub(tests.ev('entry.status_changed',
    jsonb_build_object('entry_id', tests.wid('e1'), 'status', 'dns', 'reason_code', 'no_show'),
    jsonb_build_object('stage_id', tests.wid('s1')))),
  'rejected:stage_not_open', 'no status changes on a certified stage');
select is(tests.sub(tests.ev('seed.swapped', '{"seed_a": 1, "seed_b": 2, "reason_code": "error"}',
    jsonb_build_object('stage_id', tests.wid('s2')))),
  'quarantined:authority_required', 'seed swap needs authority');
select is(tests.sub(tests.ev('bracket.override',
    jsonb_build_object('match_id', tests.val('final'), 'side', 1,
      'entry_id', tests.wid('e1'), 'reason_code', 'error'),
    jsonb_build_object('stage_id', tests.wid('s2'), 'authority_ref', tests.val('auth')))),
  'accepted', 'override with authority is accepted');
reset role;

do $$ begin perform tests.login(tests.wid('u_sec')); end $$;
set local role authenticated;
select is(tests.sub(tests.ev('target.reassigned',
    jsonb_build_object('entry_id', tests.wid('e1'), 'target_no', 2, 'position', 'A'),
    jsonb_build_object('stage_id', tests.wid('s2')))),
  'rejected:target_occupied', 'cannot move onto an occupied place');
select is(tests.sub(tests.ev('target.reassigned',
    jsonb_build_object('entry_id', tests.wid('e1'), 'target_no', 7, 'position', 'A'),
    jsonb_build_object('stage_id', tests.wid('s2')))),
  'accepted', 'secretary moves an athlete after the start');
reset role;
select is((select target_no || position from public.target_assignment
           where entry_id = tests.wid('e1') and stage_id = tests.wid('s2')),
  '7A', 'the reassignment moves the place');

select * from finish();
rollback;
