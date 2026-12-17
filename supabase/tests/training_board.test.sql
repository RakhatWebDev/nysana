begin;
\ir _support/helpers.psql
select plan(17);

-- Общая доска (20261226000100): доску ведёт любой член клуба, круги идут
-- блоками в копии, сетки у доски нет, в соревнованиях клуба её не видно.
create temp table w (k text primary key, v uuid) on commit drop;
grant all on w to authenticated, anon;
insert into w values
  ('lead', tests.new_user('lead')), ('m', tests.new_user('m')),
  ('x', tests.new_user('x')),
  ('club', gen_random_uuid()), ('b1', gen_random_uuid()), ('c2', gen_random_uuid()),
  ('e1', gen_random_uuid()), ('e2', gen_random_uuid()), ('e3', gen_random_uuid()),
  ('q1', gen_random_uuid()), ('q2', gen_random_uuid()), ('q3', gen_random_uuid()),
  ('q4', gen_random_uuid()), ('q5', gen_random_uuid()), ('mt', gen_random_uuid()),
  ('e4', gen_random_uuid()), ('e5', gen_random_uuid()), ('m2', gen_random_uuid());
create function pg_temp.w(p text) returns uuid language sql as $$ select v from w where k = p $$;

insert into public.club (id, name, city, join_code, created_by)
  values (pg_temp.w('club'), 'Жебе', 'Алматы', 'TEST34', pg_temp.w('lead'));
insert into public.club_member (club_id, user_id, roles, status) values
  (pg_temp.w('club'), pg_temp.w('lead'), '{head,leader}', 'active'),
  (pg_temp.w('club'), pg_temp.w('m'), '{}', 'active');

create function pg_temp.push(p_user text, p jsonb) returns jsonb language plpgsql as $$
declare r jsonb;
begin
  perform tests.login(pg_temp.w(p_user));
  set local role authenticated;
  r := public.training_push(p);
  reset role;
  return r;
end $$;
create function pg_temp.as_user(p_user text, p_sql text) returns jsonb language plpgsql as $$
declare r jsonb;
begin
  perform tests.login(pg_temp.w(p_user));
  set local role authenticated;
  execute 'select coalesce(jsonb_agg(to_jsonb(t)), ''[]'') from (' || p_sql || ') t' into r;
  reset role;
  return r;
exception when others then
  reset role;
  return jsonb_build_object('error', sqlerrm);
end $$;
create function pg_temp.reasons(r jsonb) returns text[] language sql as $$
  select coalesce(array_agg(x ->> 'reason' order by x ->> 'reason'), '{}')
    from jsonb_array_elements(r -> 'rejected') x
$$;
create function pg_temp.board(p_id text, p_kind text, p_status text, p_at text) returns jsonb
language sql as $$
  select jsonb_build_object('id', pg_temp.w(p_id), 'club_id', pg_temp.w('club'),
    'kind', p_kind, 'discipline_key', 'jamby', 'distance_m', 30, 'ends', 2, 'arrows', 5,
    'rounds', 2, 'scoring', 'hits',
    'bracket_size', case when p_kind = 'comp' then 4 end, 'status', p_status,
    'started_at', '2026-12-21T13:00:00Z',
    'finished_at', case when p_status = 'finished' then '2026-12-21T15:00:00Z' end,
    'client_updated_at', p_at)
$$;
create function pg_temp.entry(p_key text, p_member uuid, p_name text) returns jsonb
language sql as $$
  select jsonb_build_object('id', pg_temp.w(p_key), 'comp_id', pg_temp.w('b1'),
    'member_user_id', p_member, 'display_name', p_name,
    'client_updated_at', '2026-12-21T13:00:00Z')
$$;
create function pg_temp.bend(p_key text, p_entry text, p_round int, p_end int, p_hits int)
returns jsonb language sql as $$
  select jsonb_build_object('id', pg_temp.w(p_key), 'entry_id', pg_temp.w(p_entry),
    'round_no', p_round, 'end_no', p_end, 'arrows', 5, 'hits', p_hits,
    'client_updated_at', '2026-12-21T13:10:00Z')
$$;
create function pg_temp.copies(p_user text, p_table text) returns int language plpgsql as $$
declare n int;
begin
  execute format('select count(*)::int from public.%I where owner_id = $1
                   and origin_comp_id = $2 and deleted_at is null', p_table)
    into n using pg_temp.w(p_user), pg_temp.w('b1');
  return n;
end $$;

-- Простой член клуба ведёт доску: он, глава и гость, два круга.
select is(pg_temp.reasons(pg_temp.push('m', jsonb_build_object(
  'comps', jsonb_build_array(pg_temp.board('b1', 'board', 'finished', '2026-12-21T15:00:00Z')),
  'comp_entries', jsonb_build_array(
    pg_temp.entry('e1', pg_temp.w('lead'), 'Рахат'),
    pg_temp.entry('e2', pg_temp.w('m'), 'Ерлан'),
    pg_temp.entry('e3', null, 'Гость')),
  'comp_ends', jsonb_build_array(
    pg_temp.bend('q1', 'e1', 1, 1, 4), pg_temp.bend('q2', 'e1', 1, 2, 3),
    pg_temp.bend('q3', 'e1', 2, 1, 5),
    pg_temp.bend('q4', 'e2', 1, 1, 2),
    pg_temp.bend('q5', 'e3', 1, 1, 1))))),
  '{}'::text[], 'any member may run a board');

select is(array[pg_temp.copies('lead', 'training_session'),
                pg_temp.copies('lead', 'training_block'),
                pg_temp.copies('lead', 'training_end')],
  array[1, 2, 3], 'a round is a block in the copy');
select is((select array_agg(b.planned_ends::int order by b.position) from public.training_block b
            where b.owner_id = pg_temp.w('lead') and b.origin_comp_id = pg_temp.w('b1')),
  '{2,2}'::int[], 'ends per round in the copy');
select is((select origin_kind from public.training_session
            where owner_id = pg_temp.w('m') and origin_comp_id = pg_temp.w('b1')),
  'board', 'the copy is marked as a board');
select is((select count(*)::int from public.training_session
            where origin_comp_id = pg_temp.w('b1')),
  2, 'the guest gets nothing');

-- Чего доска не может.
select is(pg_temp.reasons(pg_temp.push('m', jsonb_build_object('comps', jsonb_build_array(
  pg_temp.board('b1', 'comp', 'finished', '2026-12-21T15:01:00Z'))))),
  '{training_invalid}'::text[], 'a board does not turn into a competition');
select is(pg_temp.reasons(pg_temp.push('m', jsonb_build_object('comps', jsonb_build_array(
  pg_temp.board('c2', 'comp', 'qual', '2026-12-21T15:01:00Z'))))),
  '{club_not_leader}'::text[], 'a plain member still cannot run a competition');
select is(pg_temp.reasons(pg_temp.push('x', jsonb_build_object('comps', jsonb_build_array(
  pg_temp.board('c2', 'board', 'qual', '2026-12-21T15:01:00Z'))))),
  '{club_not_member}'::text[], 'a non-member cannot run a board');
select is(pg_temp.reasons(pg_temp.push('m', jsonb_build_object('comp_matches', jsonb_build_array(
  jsonb_build_object('id', pg_temp.w('mt'), 'comp_id', pg_temp.w('b1'), 'round', 0, 'slot', 0,
    'entry_a', pg_temp.w('e1'), 'entry_b', pg_temp.w('e2'),
    'client_updated_at', '2026-12-21T15:01:00Z'))))),
  '{training_invalid}'::text[], 'a board has no bracket');

-- «Сыграть сетку» (20261229000100): соревнование из доски ведёт и простой
-- член клуба, вместе с матчами; метку доски не снять.
select is(pg_temp.reasons(pg_temp.push('m', jsonb_build_object(
  'comps', jsonb_build_array(pg_temp.board('c2', 'comp', 'bracket', '2026-12-21T15:02:00Z')
    || jsonb_build_object('origin_board_id', pg_temp.w('b1'))),
  'comp_entries', jsonb_build_array(
    jsonb_build_object('id', pg_temp.w('e4'), 'comp_id', pg_temp.w('c2'),
      'member_user_id', pg_temp.w('lead'), 'display_name', 'Рахат',
      'client_updated_at', '2026-12-21T15:02:00Z'),
    jsonb_build_object('id', pg_temp.w('e5'), 'comp_id', pg_temp.w('c2'),
      'member_user_id', pg_temp.w('m'), 'display_name', 'Ерлан',
      'client_updated_at', '2026-12-21T15:02:00Z')),
  'comp_matches', jsonb_build_array(
    jsonb_build_object('id', pg_temp.w('m2'), 'comp_id', pg_temp.w('c2'), 'round', 0,
      'slot', 0, 'entry_a', pg_temp.w('e4'), 'entry_b', pg_temp.w('e5'),
      'ends_a', '[{"hits": 3}]'::jsonb, 'ends_b', '[{"hits": 2}]'::jsonb,
      'client_updated_at', '2026-12-21T15:02:00Z'))))),
  '{}'::text[], 'a plain member plays a bracket from the board');
select is(pg_temp.reasons(pg_temp.push('m', jsonb_build_object('comps', jsonb_build_array(
  pg_temp.board('c2', 'comp', 'bracket', '2026-12-21T15:03:00Z'))))),
  '{}'::text[], 'a later push without the mark is accepted');
select is((select origin_board_id from public.training_comp where id = pg_temp.w('c2')),
  pg_temp.w('b1'), 'the board mark stays');
select is((select count(*)::int from public.training_comp_match where comp_id = pg_temp.w('c2')),
  1, 'the match is stored');

-- Членам клуба доски в соревнованиях клуба не видны.
select is(pg_temp.as_user('m', format($$select comp_id from public.club_competitions(%L)$$,
            pg_temp.w('club'))),
  '[]'::jsonb, 'boards are not club competitions');

-- Удаление доски удаляет копии.
select is(pg_temp.reasons(pg_temp.push('m', jsonb_build_object('comps', jsonb_build_array(
  pg_temp.board('b1', 'board', 'finished', '2026-12-21T16:00:00Z')
    || jsonb_build_object('deleted_at', '2026-12-21T16:00:00Z'))))),
  '{}'::text[], 'the member deletes the board');
select is(pg_temp.copies('lead', 'training_session'), 0, 'deleting the board deletes the copies');

select is((select value from public.platform_setting where key = 'schema_version'),
  '"4.35"'::jsonb, 'schema 4.35');

select * from finish();
