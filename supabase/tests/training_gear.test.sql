begin;
\ir _support/helpers.psql
select plan(14);

-- «Мой лук» (20261230000100, T26): луки, наборы стрел, журнал настройки,
-- лук и набор у блока — через training_push/training_pull.
create temp table w (k text primary key, v uuid) on commit drop;
grant all on w to authenticated, anon;
insert into w values
  ('a', tests.new_user('a')), ('b', tests.new_user('b')),
  ('bow', gen_random_uuid()), ('set', gen_random_uuid()), ('chg', gen_random_uuid()),
  ('s1', gen_random_uuid()), ('b1', gen_random_uuid()),
  ('bbow', gen_random_uuid()), ('b2', gen_random_uuid()), ('s2', gen_random_uuid()),
  ('cs', gen_random_uuid()), ('cb', gen_random_uuid()), ('cb2', gen_random_uuid()),
  ('comp', gen_random_uuid()), ('bad', gen_random_uuid());
create function pg_temp.w(p text) returns uuid language sql as $$ select v from w where k = p $$;
create function pg_temp.push(p_user text, p jsonb) returns jsonb language plpgsql as $$
declare r jsonb;
begin
  perform tests.login(pg_temp.w(p_user));
  set local role authenticated;
  r := public.training_push(p);
  reset role;
  return r;
end $$;
create function pg_temp.pull(p_user text) returns jsonb language plpgsql as $$
declare r jsonb;
begin
  perform tests.login(pg_temp.w(p_user));
  set local role authenticated;
  r := public.training_pull(0, 1000);
  reset role;
  return r;
end $$;
create function pg_temp.reasons(r jsonb) returns text[] language sql as $$
  select coalesce(array_agg(x ->> 'reason' order by x ->> 'reason'), '{}')
    from jsonb_array_elements(r -> 'rejected') x
$$;
create function pg_temp.pulled(p_user text, p_table text) returns int language sql as $$
  select count(*)::int from jsonb_array_elements(pg_temp.pull(p_user) -> 'rows') x
   where x ->> 'table' = p_table
$$;
create function pg_temp.block(p_id text, p_session text, p_bow uuid, p_set uuid, p_at text)
returns jsonb language sql as $$
  select jsonb_build_object('id', pg_temp.w(p_id), 'session_id', pg_temp.w(p_session),
    'position', 1, 'kind', 'ends', 'discipline_key', 'jamby', 'distance_m', 30,
    'scoring', 'hits', 'arrows_per_end', 5, 'planned_ends', 5,
    'bow_id', p_bow, 'arrow_set_id', p_set, 'client_updated_at', p_at)
$$;

-- 1. Снаряжение и блок с ним в одной пачке.
select is(pg_temp.reasons(pg_temp.push('a', jsonb_build_object(
  'bows', jsonb_build_array(jsonb_build_object('id', pg_temp.w('bow'), 'name', 'Қара садақ',
    'bow_type', 'kazakh', 'draw_lbs', 35, 'draw_length_in', 28,
    'client_updated_at', '2026-12-17T05:00:00Z')),
  'arrow_sets', jsonb_build_array(jsonb_build_object('id', pg_temp.w('set'),
    'name', 'Бамбук 12', 'arrow_count', 12, 'material', 'bamboo',
    'client_updated_at', '2026-12-17T05:00:00Z')),
  'bow_changes', jsonb_build_array(jsonb_build_object('id', pg_temp.w('chg'),
    'bow_id', pg_temp.w('bow'), 'changed_on', '2026-12-16', 'param', 'brace_height',
    'value', '19 см', 'client_updated_at', '2026-12-17T05:00:00Z')),
  'sessions', jsonb_build_array(jsonb_build_object('id', pg_temp.w('s1'),
    'started_at', '2026-12-17T05:00:00Z', 'client_updated_at', '2026-12-17T05:00:00Z')),
  'blocks', jsonb_build_array(pg_temp.block('b1', 's1', pg_temp.w('bow'), pg_temp.w('set'),
    '2026-12-17T05:00:00Z'))))),
  '{}'::text[], 'a bow, an arrow set, a tuning change and a block using them are accepted');

select is((select array[bow_id, arrow_set_id] from public.training_block where id = pg_temp.w('b1')),
  array[pg_temp.w('bow'), pg_temp.w('set')], 'the block keeps its bow and set');

select is(pg_temp.reasons(pg_temp.push('a', jsonb_build_object('arrow_sets', jsonb_build_array(
    jsonb_build_object('id', pg_temp.w('bad'), 'name', 'Без стрел', 'arrow_count', 0,
      'client_updated_at', '2026-12-17T05:00:00Z'))))),
  '{training_invalid}'::text[], 'a set needs at least one arrow');

select is(pg_temp.reasons(pg_temp.push('a', jsonb_build_object('bows', jsonb_build_array(
    jsonb_build_object('id', gen_random_uuid(), 'name', 'Лук', 'bow_type', 'compound',
      'client_updated_at', '2026-12-17T05:00:00Z'))))),
  '{training_invalid}'::text[], 'an unknown bow type is refused');

-- 2. Чужое снаряжение назвать нельзя.
select is(pg_temp.reasons(pg_temp.push('b', jsonb_build_object(
  'sessions', jsonb_build_array(jsonb_build_object('id', pg_temp.w('s2'),
    'started_at', '2026-12-17T05:00:00Z', 'client_updated_at', '2026-12-17T05:00:00Z')),
  'blocks', jsonb_build_array(pg_temp.block('b2', 's2', pg_temp.w('bow'), null,
    '2026-12-17T05:00:00Z'))))),
  '{training_parent_missing}'::text[], 'another account''s bow cannot be put on a block');

select is(pg_temp.reasons(pg_temp.push('b', jsonb_build_object('bow_changes', jsonb_build_array(
    jsonb_build_object('id', gen_random_uuid(), 'bow_id', pg_temp.w('bow'),
      'changed_on', '2026-12-16', 'param', 'string',
      'client_updated_at', '2026-12-17T05:00:00Z'))))),
  '{training_parent_missing}'::text[], 'another account''s bow cannot be tuned');

select is(pg_temp.reasons(pg_temp.push('b', jsonb_build_object('bows', jsonb_build_array(
    jsonb_build_object('id', pg_temp.w('bow'), 'name', 'Мой', 'client_updated_at',
      '2026-12-17T06:00:00Z'))))),
  '{training_foreign_id}'::text[], 'another account''s bow cannot be overwritten');

-- 3. Чтение.
select is(array[pg_temp.pulled('a', 'bows'), pg_temp.pulled('a', 'arrow_sets'),
                pg_temp.pulled('a', 'bow_changes')],
  array[1, 1, 1], 'training_pull gives them back under bows, arrow_sets, bow_changes');
select is(array[pg_temp.pulled('b', 'bows'), pg_temp.pulled('b', 'arrow_sets')],
  array[0, 0], 'another account does not see them');

-- 4. Копия клубного соревнования: участник ставит только своё снаряжение.
insert into public.training_session (id, owner_id, started_at, origin_comp_id, client_updated_at,
                                     server_seq)
  values (pg_temp.w('cs'), pg_temp.w('a'), '2026-12-16T10:00:00Z', pg_temp.w('comp'),
          '2026-12-16T12:00:00Z', 0);
insert into public.training_block (id, owner_id, session_id, position, kind, purpose,
    discipline_key, distance_m, scoring, arrows_per_end, planned_ends, origin_comp_id,
    client_updated_at, server_seq)
  values (pg_temp.w('cb'), pg_temp.w('a'), pg_temp.w('cs'), 1, 'ends', 'work', 'jamby', 30,
          'hits', 5, 5, pg_temp.w('comp'), '2026-12-16T12:00:00Z', 0);

create function pg_temp.copy_block(p_extra jsonb) returns jsonb language sql as $$
  select to_jsonb(b) - 'owner_id' - 'server_seq' - 'server_updated_at'
         || jsonb_build_object('bow_id', pg_temp.w('bow'), 'arrow_set_id', pg_temp.w('set'),
                               'client_updated_at', '2026-12-17T07:00:00Z') || p_extra
    from public.training_block b where b.id = pg_temp.w('cb')
$$;
select is(pg_temp.reasons(pg_temp.push('a', jsonb_build_object('blocks', jsonb_build_array(
    pg_temp.copy_block('{"distance_m": 70}'))))),
  '{training_read_only}'::text[], 'the copy''s block refuses any other change');
select is(pg_temp.reasons(pg_temp.push('a', jsonb_build_object('blocks', jsonb_build_array(
    pg_temp.copy_block('{}'))))),
  '{}'::text[], 'the copy''s block takes a bow and set');
select is((select array[bow_id::text, arrow_set_id::text, distance_m::text]
             from public.training_block where id = pg_temp.w('cb')),
  array[pg_temp.w('bow')::text, pg_temp.w('set')::text, '30.0'],
  'only the gear changed, the rest of the copy stays');
select is(pg_temp.reasons(pg_temp.push('a', jsonb_build_object('blocks', jsonb_build_array(
    pg_temp.block('cb2', 'cs', null, null, '2026-12-17T07:00:00Z'))))),
  '{training_read_only}'::text[], 'a new block still cannot be added to the copy');

-- 5. Обезличивание (мягкое удаление входа) уносит снаряжение.
delete from public.training_block where owner_id = pg_temp.w('a');
update auth.users set deleted_at = now() where id = pg_temp.w('a');
select is((select count(*)::int from public.training_bow where owner_id = pg_temp.w('a'))
        + (select count(*)::int from public.training_arrow_set where owner_id = pg_temp.w('a'))
        + (select count(*)::int from public.training_bow_change where owner_id = pg_temp.w('a')),
  0, 'gear is removed when the sign-in is soft-deleted');

select * from finish();
rollback;
