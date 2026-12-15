begin;
\ir _support/helpers.psql
select plan(14);

-- Лига (T23 часть 2, 20261222001200): программа-лига, этап round_robin,
-- stage.started со всеми матчами кругового этапа.
do $$
declare v_op uuid;
begin
  perform tests.world('a');
  v_op := tests.new_user('operator');
  insert into public.platform_staff (user_id, role) values (v_op, 'operator');
  perform tests.put('op', v_op::text);
end $$;

create function pg_temp.league_params(p_ends int default 5, p_arrows int default 5)
returns jsonb language sql as $$
  select jsonb_build_object('stages', jsonb_build_array(jsonb_build_object(
    'format', 'league.round_robin@1',
    'params', jsonb_build_object(
      'match', jsonb_build_object('format', 'match.sets@1', 'params', jsonb_build_object(
        'ends', p_ends, 'arrows_per_end', p_arrows, 'arrow_values', jsonb_build_array(0, 1),
        'input', 'end_total', 'entry_mode', 'single')),
      'points', jsonb_build_object('win', 3, 'draw', 1, 'loss', 0)))))
$$;

do $$ begin perform tests.login(tests.val('op')::uuid); end $$;
set local role authenticated;
select lives_ok(format(
  'select tests.put(''lc'', public.operator_program_add(%L, ''zhamby_league'', null, %L, ''men_top'')::text)',
  tests.wid('t'), pg_temp.league_params()), 'operator adds a league programme');
select throws_ok(format(
  'select public.operator_program_add(%L, ''puta'', null, %L, ''men_a'')',
  tests.wid('t'), '{"stages": [{"format": "qualification.ends@1", "params": {}}]}'),
  '22023', 'bad_program', 'league categories are only for league formats');
reset role;

select is((select s.kind::text from public.stage s where s.competition_id = tests.val('lc')::uuid),
  'round_robin', 'the league stage is round_robin');
select is((select cat.name ->> 'ru' from public.competition c
           join public.category cat on cat.id = c.category_id where c.id = tests.val('lc')::uuid),
  'Мужчины — Высшая лига', 'category named by sex and league');

-- Четыре участника лиги.
do $$
declare v_p uuid; v_e uuid; i int;
begin
  for i in 1..4 loop
    insert into public.person (family_name, given_name) values ('L-' || i, 'x') returning id into v_p;
    insert into public.entry (tournament_id, competition_id, delegation_id, kind, bib)
    values (tests.wid('t'), tests.val('lc')::uuid, tests.wid('d1'), 'individual', 'L' || i)
    returning id into v_e;
    insert into public.entry_member (entry_id, tournament_id, person_id)
    values (v_e, tests.wid('t'), v_p);
    perform tests.put('le' || i, v_e::text);
  end loop;
  perform tests.put('ls', (select s.id from public.stage s
                           where s.competition_id = tests.val('lc')::uuid)::text);
end $$;

create function pg_temp.started(p_matches jsonb, p_extra jsonb default '{}') returns jsonb
language sql as $$
  select tests.ev('stage.started',
    jsonb_build_object('entries', jsonb_build_array(
      jsonb_build_object('entry_id', tests.val('le1')), jsonb_build_object('entry_id', tests.val('le2')),
      jsonb_build_object('entry_id', tests.val('le3')), jsonb_build_object('entry_id', tests.val('le4'))),
      'matches', p_matches) || p_extra,
    jsonb_build_object('stage_id', tests.val('ls')))
$$;
-- Круговой этап 4 участников: 3 тура по 2 пары.
create function pg_temp.rr(p_tours int default 3) returns jsonb
language sql as $$
  select jsonb_agg(jsonb_build_object('match_id', gen_random_uuid(), 'kind', 'main',
                                      'round', t, 'position', p))
  from generate_series(1, p_tours) t, generate_series(1, 2) p
$$;

do $$ begin perform tests.login(tests.wid('u_hj')); end $$;
set local role authenticated;
select is(tests.sub(pg_temp.started(pg_temp.rr(), '{"seeds": []}')),
  'rejected:snapshot_invalid', 'no seeds in a league');
select is(tests.sub(pg_temp.started(pg_temp.rr(2))),
  'rejected:snapshot_invalid', 'every pair of the round robin must have a match');
select is(tests.sub(pg_temp.started(pg_temp.rr(2) || jsonb_build_array(
    jsonb_build_object('match_id', gen_random_uuid(), 'kind', 'main', 'round', 4, 'position', 1),
    jsonb_build_object('match_id', gen_random_uuid(), 'kind', 'main', 'round', 4, 'position', 2)))),
  'rejected:snapshot_invalid', 'no tour beyond n-1');
select is(tests.sub(pg_temp.started(pg_temp.rr())), 'accepted', 'league stage starts');
reset role;

select is((select count(*)::int from public.match m where m.stage_id = tests.val('ls')::uuid), 6,
  'six matches created');
select is((select count(*)::int from public.stage_field f where f.stage_id = tests.val('ls')::uuid), 4,
  'four archers in the field');

-- Пульт и судья программы видят лигу (20261222001300).
do $$ begin
  perform tests.put('pj', tests.person_of(tests.wid('u_none'))::text);
  perform tests.login(tests.val('op')::uuid);
end $$;
set local role authenticated;
select is(public.console_competition(tests.val('lc')::uuid) -> 'league' ->> 'phase', 'scoring',
  'console: league is in scoring');
select is(jsonb_array_length(public.console_competition(tests.val('lc')::uuid) -> 'league' -> 'matches'), 6,
  'console: all league matches');
select lives_ok(format('select public.operator_staff_assign(%L, %L, ''judge'', %L)',
  tests.wid('t'), tests.val('pj'), tests.val('lc')), 'a league judge');
reset role;
do $$ begin perform tests.login(tests.wid('u_none')); end $$;
set local role authenticated;
select is((select jsonb_array_length(c -> 'league' -> 'entries')
           from jsonb_array_elements(public.judge_work() -> 0 -> 'competitions') c
           where c ->> 'competition_id' = tests.val('lc')), 4, 'judge: league archers');
reset role;

select * from finish();
rollback;
