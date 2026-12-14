begin;
\ir _support/helpers.psql
select plan(14);

-- Матч один на один (20261215000100, волна 2 тренировок): блок kind =
-- 'match' с соперником, подходы с результатом соперника, разбор матча.
create temp table w (k text primary key, v uuid) on commit drop;
grant all on w to authenticated, anon;
insert into w values
  ('a', tests.new_user('a')), ('s1', gen_random_uuid()),
  ('m1', gen_random_uuid()), ('m2', gen_random_uuid()), ('m3', gen_random_uuid()),
  ('m4', gen_random_uuid()), ('b1', gen_random_uuid()),
  ('e1', gen_random_uuid()), ('e2', gen_random_uuid()), ('e3', gen_random_uuid()),
  ('e4', gen_random_uuid()), ('e5', gen_random_uuid());
create function pg_temp.w(p text) returns uuid language sql as $$ select v from w where k = p $$;
create function pg_temp.push(p jsonb) returns jsonb language plpgsql as $$
declare r jsonb;
begin
  perform tests.login(pg_temp.w('a'));
  set local role authenticated;
  r := public.training_push(p);
  reset role;
  return r;
end $$;
create function pg_temp.reasons(r jsonb) returns text[] language sql as $$
  select coalesce(array_agg(x ->> 'reason' order by x ->> 'reason'), '{}')
    from jsonb_array_elements(r -> 'rejected') x
$$;
create function pg_temp.block(p_key text, p_kind text, p_scoring text, p_extra jsonb)
returns jsonb language sql as $$
  select jsonb_build_object('id', pg_temp.w(p_key), 'session_id', pg_temp.w('s1'),
    'position', 1, 'kind', p_kind, 'discipline_key', 'jamby', 'distance_m', 30,
    'scoring', p_scoring, 'arrows_per_end', 5, 'planned_ends', 3,
    'client_updated_at', '2026-12-15T05:00:00Z') || p_extra
$$;
create function pg_temp.end_row(p_key text, p_block text, p_extra jsonb)
returns jsonb language sql as $$
  select jsonb_build_object('id', pg_temp.w(p_key), 'block_id', pg_temp.w(p_block),
    'position', 1, 'arrows', 5, 'client_updated_at', '2026-12-15T05:01:00Z') || p_extra
$$;

select is(pg_temp.reasons(pg_temp.push(jsonb_build_object(
  'sessions', jsonb_build_array(jsonb_build_object('id', pg_temp.w('s1'),
    'started_at', '2026-12-15T05:00:00Z', 'client_updated_at', '2026-12-15T05:00:00Z')),
  'blocks', jsonb_build_array(
    pg_temp.block('m1', 'match', 'hits', jsonb_build_object(
      'opponent_kind', 'person', 'opponent_name', 'Ерлан',
      'opponent_person_id', 'KZ-10004')),
    pg_temp.block('m2', 'match', 'zones', jsonb_build_object(
      'discipline_key', 'qalqan_tr', 'opponent_kind', 'virtual',
      'virtual_scenario', 'catch_up', 'virtual_level', 0.6, 'start_diff', -3)),
    pg_temp.block('b1', 'ends', 'hits', '{}'::jsonb)),
  'ends', jsonb_build_array(
    pg_temp.end_row('e1', 'm1', '{"hits": 4, "opponent_hits": 5}'),
    pg_temp.end_row('e2', 'm2', '{"scores": [2,1,0,1,1], "opponent_scores": [1,1,2,0,0]}'))))),
  '{}'::text[], 'a match with a person and a virtual match are accepted');

select is((select opponent_hits from public.training_end where id = pg_temp.w('e1')), 5::smallint,
  'the opponent''s hits are kept');
select is((select start_diff from public.training_block where id = pg_temp.w('m2')), -3::smallint,
  'the starting difference is kept');

-- Подход соперника — только у матча и в форме его счёта.
select is(pg_temp.reasons(pg_temp.push(jsonb_build_object('ends', jsonb_build_array(
    pg_temp.end_row('e3', 'b1', '{"hits": 3, "opponent_hits": 2}'))))),
  array['training_invalid'], 'an ordinary block has no opponent');
select is(pg_temp.reasons(pg_temp.push(jsonb_build_object('ends', jsonb_build_array(
    pg_temp.end_row('e4', 'm1', '{"hits": 3, "opponent_hits": 6}'))))),
  array['training_invalid'], 'the opponent cannot hit more arrows than shot');
select is(pg_temp.reasons(pg_temp.push(jsonb_build_object('ends', jsonb_build_array(
    pg_temp.end_row('e5', 'm1', '{"hits": 3}'))))),
  array['training_invalid'], 'a match end needs the opponent''s result');
select is(pg_temp.reasons(pg_temp.push(jsonb_build_object('ends', jsonb_build_array(
    pg_temp.end_row('e5', 'm1', '{"hits": 3, "opponent_scores": [1,1,0,0,0]}'))))),
  array['training_invalid'], 'the opponent''s result follows the block scoring');

-- Соперник блока.
select is(pg_temp.reasons(pg_temp.push(jsonb_build_object('blocks', jsonb_build_array(
    pg_temp.block('m3', 'match', 'hits', jsonb_build_object(
      'opponent_kind', 'person', 'virtual_scenario', 'pressure')))))),
  array['training_invalid'], 'a person has no scenario');
select is(pg_temp.reasons(pg_temp.push(jsonb_build_object('blocks', jsonb_build_array(
    pg_temp.block('m3', 'match', 'hits', '{}'::jsonb))))),
  array['training_invalid'], 'a match names its opponent kind');
select is(pg_temp.reasons(pg_temp.push(jsonb_build_object('blocks', jsonb_build_array(
    pg_temp.block('m4', 'ends', 'hits', '{"opponent_kind": "person"}'::jsonb))))),
  array['training_invalid'], 'an ordinary block has no opponent kind');

-- Итог и разбор.
select is(pg_temp.reasons(pg_temp.push(jsonb_build_object('blocks', jsonb_build_array(
    pg_temp.block('m1', 'match', 'hits', jsonb_build_object(
      'opponent_kind', 'person', 'opponent_name', 'Ерлан', 'shootoff_winner', 'me',
      'reflection_tags', jsonb_build_array('trailing', 'target_panic'),
      'routine_helped', 'yes', 'reflection_note', 'Дрожали руки',
      'client_updated_at', '2026-12-15T05:10:00Z')))))),
  '{}'::text[], 'the shoot-off winner and the reflection are accepted');
select is(pg_temp.reasons(pg_temp.push(jsonb_build_object('blocks', jsonb_build_array(
    pg_temp.block('m1', 'match', 'hits', jsonb_build_object(
      'opponent_kind', 'person', 'reflection_tags', jsonb_build_array('bored'),
      'client_updated_at', '2026-12-15T05:11:00Z')))))),
  array['training_invalid'], 'only known reflection tags');
select is(pg_temp.reasons(pg_temp.push(jsonb_build_object('blocks', jsonb_build_array(
    pg_temp.block('m1', 'ends', 'hits', jsonb_build_object(
      'client_updated_at', '2026-12-15T05:12:00Z')))))),
  array['training_block_kind_immutable'], 'a match stays a match');

-- Получение отдаёт колонки матча.
create function pg_temp.pull() returns jsonb language plpgsql as $$
declare r jsonb;
begin
  perform tests.login(pg_temp.w('a'));
  set local role authenticated;
  r := public.training_pull(0, 500);
  reset role;
  return r;
end $$;
select is((select x -> 'row' ->> 'shootoff_winner'
             from jsonb_array_elements(pg_temp.pull() -> 'rows') x
            where x ->> 'table' = 'blocks' and x -> 'row' ->> 'id' = pg_temp.w('m1')::text),
  'me', 'training_pull returns the match columns');

select * from finish();
rollback;
