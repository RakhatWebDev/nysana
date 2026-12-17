begin;
\ir _support/helpers.psql
select plan(21);

-- Турнирный день, шаг 2 (20270105000100): «Кто победит».
-- Сетка на 4: два полуфинала (круг 1), финал и бронза (круг 2).
create function pg_temp.call(p_user uuid, p_sql text) returns jsonb language plpgsql as $$
declare r jsonb;
begin
  if p_user is null then
    perform tests.logout();
    set local role anon;
  else
    perform tests.login(p_user);
    set local role authenticated;
  end if;
  execute 'select to_jsonb((' || p_sql || '))' into r;
  reset role;
  return coalesce(r, 'null'::jsonb);
exception when others then
  reset role;
  return jsonb_build_object('error', sqlerrm, 'state', sqlstate);
end $$;
create function pg_temp.pm(p_match uuid, p_e1 uuid, p_e2 uuid) returns void language sql as $$
  insert into public.proj_match (match_id, tournament_id, entry1, entry2, state, status,
                                 computed_at_seq, core_version)
  values (p_match, tests.wid('t'), p_e1, p_e2, '{}', 'pending', 1, '0.1.0')
$$;

do $$
begin
  perform tests.world();
  perform tests.force_start(tests.wid('s2'));
  perform pg_temp.pm(tests.match_id(tests.wid('s2'), 'main', 1, 1), tests.wid('e1'), tests.wid('e4'));
  perform pg_temp.pm(tests.match_id(tests.wid('s2'), 'main', 1, 2), tests.wid('e2'), tests.wid('e3'));
  perform pg_temp.pm(tests.match_id(tests.wid('s2'), 'main', 2, 1), null, null);
  perform tests.put('sf1', tests.match_id(tests.wid('s2'), 'main', 1, 1)::text);
  perform tests.put('sf2', tests.match_id(tests.wid('s2'), 'main', 1, 2)::text);
  perform tests.put('fin', tests.match_id(tests.wid('s2'), 'main', 2, 1)::text);
  perform tests.put('v1', tests.new_user('v1')::text);
  perform tests.put('v2', tests.new_user('v2')::text);
  perform tests.put('v3', tests.new_user('v3')::text);
  perform tests.put('op', tests.new_user('op')::text);
  insert into public.platform_staff (user_id, role) values (tests.val('op')::uuid, 'operator');
end $$;

-- Вход и псевдоним.
select is(pg_temp.call(null, format($$public.vote_match(%L, %L)$$, tests.val('sf1'), tests.wid('e1'))) ->> 'state',
  '42501', 'anon cannot vote');
select is(pg_temp.call(tests.val('v1')::uuid, format($$public.vote_match(%L, %L)$$, tests.val('sf1'), tests.wid('e1'))) ->> 'error',
  'alias_required', 'a voter picks an alias first');
select is(pg_temp.call(tests.val('v1')::uuid, $$public.set_predictor_alias('  Беркут ')$$) #>> '{}',
  'Беркут', 'alias set, trimmed');
select is(pg_temp.call(tests.val('v2')::uuid, $$public.set_predictor_alias('беркут')$$) ->> 'error',
  'alias_taken', 'aliases are unique regardless of case');
select is(pg_temp.call(tests.val('v2')::uuid, $$public.set_predictor_alias('x')$$) ->> 'error',
  'alias_invalid', 'too short');
select is(pg_temp.call(tests.val('v2')::uuid, $$public.set_predictor_alias('Сункар')$$) #>> '{}',
  'Сункар', 'another alias');
select is(pg_temp.call(tests.val('v3')::uuid, $$public.set_predictor_alias('Тұлпар')$$) #>> '{}',
  'Тұлпар', 'a third');

-- Голоса.
select is(pg_temp.call(tests.val('v1')::uuid, format($$public.vote_match(%L, %L)$$, tests.val('sf1'), tests.wid('e1'))) ->> 'error',
  null, 'v1 votes e1');
select is(pg_temp.call(tests.val('v1')::uuid, format($$public.vote_match(%L, %L)$$, tests.val('sf1'), tests.wid('e4'))) ->> 'error',
  null, 'and changes to e4');
select is(pg_temp.call(tests.val('v2')::uuid, format($$public.vote_match(%L, %L)$$, tests.val('sf1'), tests.wid('e1'))) ->> 'error',
  null, 'v2 votes e1');
select is(pg_temp.call(tests.val('v3')::uuid, format($$public.vote_match(%L, %L)$$, tests.val('sf1'), tests.wid('e2'))) ->> 'error',
  'vote_invalid', 'only for one of the two');
select is(pg_temp.call(tests.val('v3')::uuid, format($$public.vote_match(%L, %L)$$, tests.val('fin'), tests.wid('e1'))) ->> 'error',
  'vote_closed', 'the final has no opponents yet');

select is(pg_temp.call(tests.val('v1')::uuid,
  format($$(select jsonb_build_object('v1', votes1, 'v2', votes2, 'my', my_entry, 'open', open, 'pts', points)
            from public.match_vote_tally(%L) where match_id = %L)$$, tests.wid('t'), tests.val('sf1'))),
  jsonb_build_object('v1', 1, 'v2', 1, 'my', tests.wid('e4'), 'open', true, 'pts', 2),
  'tally: one each, my vote, open, a semifinal gives 2');
select is(pg_temp.call(null,
  format($$(select count(*) from public.match_vote_tally(%L))$$, tests.wid('t'))),
  '2'::jsonb, 'anon sees the two open semifinals, not the final without opponents');

-- Настройка оператора: только финал — полуфиналы закрыты.
select is(pg_temp.call(tests.val('v1')::uuid, format($$public.operator_set_vote_from_round(%L, 1)$$, tests.wid('t'))) ->> 'state',
  '42501', 'only the operator sets the round');
select is(pg_temp.call(tests.val('op')::uuid, format($$public.operator_set_vote_from_round(%L, 1)$$, tests.wid('t'))) ->> 'error',
  null, 'operator: from the final');
select is(pg_temp.call(tests.val('v3')::uuid, format($$public.vote_match(%L, %L)$$, tests.val('sf2'), tests.wid('e2'))) ->> 'error',
  'vote_closed', 'semifinals closed by the setting');
select is(pg_temp.call(tests.val('op')::uuid,
  format($$(select from_round_from_end from public.operator_vote_settings() where tournament_id = %L)$$, tests.wid('t'))),
  '1'::jsonb, 'the operator reads the setting');
select pg_temp.call(tests.val('op')::uuid, format($$public.operator_set_vote_from_round(%L, null)$$, tests.wid('t')));

-- Первый подход закрывает голосование; итог — в таблице прогнозистов.
do $$
declare v_u uuid;
begin
  insert into public.result_unit (stage_id, tournament_id, kind, match_id, seq)
  values (tests.wid('s2'), tests.wid('t'), 'round', tests.val('sf1')::uuid, 1) returning id into v_u;
  insert into public.proj_unit_score (unit_id, side, tournament_id, arrows, total, computed_at_seq, core_version)
  values (v_u, 1, tests.wid('t'), '[1]', 1, 1, '0.1.0');
end $$;
select is(pg_temp.call(tests.val('v2')::uuid, format($$public.vote_match(%L, %L)$$, tests.val('sf1'), tests.wid('e4'))) ->> 'error',
  'vote_closed', 'a score closes the vote');
update public.proj_match set status = 'decided', winner_entry = tests.wid('e4')
 where match_id = tests.val('sf1')::uuid;
select is(pg_temp.call(tests.val('v1')::uuid,
  format($$(select jsonb_agg(jsonb_build_object('a', alias, 'r', rank, 'p', points, 'me', is_me) order by rank, alias)
            from public.predictor_table(%L))$$, tests.wid('t'))),
  '[{"a": "Беркут", "r": 1, "p": 2, "me": true}, {"a": "Сункар", "r": 2, "p": 0, "me": false}]'::jsonb,
  'predictors: the right guess scores 2, aliases only');

select is((select value from public.platform_setting where key = 'schema_version'),
  '"4.41"'::jsonb, 'schema 4.41');

select * from finish();
rollback;
