begin;
\ir _support/helpers.psql
select plan(17);

-- Копии клубного соревнования участникам (20261221000100): после
-- «Завершить» у каждого члена — тренировка с квалификацией и матчами.
create temp table w (k text primary key, v uuid) on commit drop;
grant all on w to authenticated, anon;
insert into w values
  ('lead', tests.new_user('lead')), ('m', tests.new_user('m')),
  ('x', tests.new_user('x')),
  ('club', gen_random_uuid()), ('c1', gen_random_uuid()),
  ('e1', gen_random_uuid()), ('e2', gen_random_uuid()), ('e3', gen_random_uuid()),
  ('q1', gen_random_uuid()), ('q2', gen_random_uuid()), ('q3', gen_random_uuid()),
  ('mt', gen_random_uuid());
create function pg_temp.w(p text) returns uuid language sql as $$ select v from w where k = p $$;

insert into public.club (id, name, city, join_code, created_by)
  values (pg_temp.w('club'), 'Жебе', 'Алматы', 'TEST33', pg_temp.w('lead'));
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
  execute 'select to_jsonb(t) from (' || p_sql || ') t' into r;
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
create function pg_temp.comp(p_status text, p_at text) returns jsonb language sql as $$
  select jsonb_build_object('id', pg_temp.w('c1'), 'club_id', pg_temp.w('club'),
    'discipline_key', 'jamby', 'distance_m', 30, 'ends', 1, 'arrows', 5,
    'scoring', 'hits', 'bracket_size', 4, 'bronze', false, 'status', p_status,
    'started_at', '2026-12-21T13:00:00Z',
    'finished_at', case when p_status = 'finished' then '2026-12-21T15:00:00Z' end,
    'results', case when p_status = 'finished' then jsonb_build_array(
      jsonb_build_object('entry_id', pg_temp.w('e2'), 'place', 1),
      jsonb_build_object('entry_id', pg_temp.w('e1'), 'place', 2),
      jsonb_build_object('entry_id', pg_temp.w('e3'), 'place', 3)) end,
    'client_updated_at', p_at)
$$;
create function pg_temp.entry(p_key text, p_member uuid, p_name text) returns jsonb
language sql as $$
  select jsonb_build_object('id', pg_temp.w(p_key), 'comp_id', pg_temp.w('c1'),
    'member_user_id', p_member, 'display_name', p_name,
    'client_updated_at', '2026-12-21T13:00:00Z')
$$;
create function pg_temp.qend(p_key text, p_entry text, p_hits int, p_at text) returns jsonb
language sql as $$
  select jsonb_build_object('id', pg_temp.w(p_key), 'entry_id', pg_temp.w(p_entry),
    'end_no', 1, 'arrows', 5, 'hits', p_hits, 'client_updated_at', p_at)
$$;
create function pg_temp.copies(p_user text, p_table text) returns int language plpgsql as $$
declare n int;
begin
  execute format('select count(*)::int from public.%I where owner_id = $1
                   and origin_comp_id = $2 and deleted_at is null', p_table)
    into n using pg_temp.w(p_user), pg_temp.w('c1');
  return n;
end $$;

-- Вечер: ведущий (сам стреляет), член m и гость; финал lead — m.
select is(pg_temp.reasons(pg_temp.push('lead', jsonb_build_object(
  'comps', jsonb_build_array(pg_temp.comp('finished', '2026-12-21T15:00:00Z')),
  'comp_entries', jsonb_build_array(
    pg_temp.entry('e1', pg_temp.w('lead'), 'Рахат'),
    pg_temp.entry('e2', pg_temp.w('m'), 'Ерлан'),
    pg_temp.entry('e3', null, 'Гость')),
  'comp_ends', jsonb_build_array(
    pg_temp.qend('q1', 'e1', 4, '2026-12-21T13:10:00Z'),
    pg_temp.qend('q2', 'e2', 5, '2026-12-21T13:10:00Z'),
    pg_temp.qend('q3', 'e3', 1, '2026-12-21T13:10:00Z')),
  'comp_matches', jsonb_build_array(jsonb_build_object('id', pg_temp.w('mt'),
    'comp_id', pg_temp.w('c1'), 'round', 1, 'slot', 0,
    'entry_a', pg_temp.w('e1'), 'entry_b', pg_temp.w('e2'),
    'ends_a', '[{"hits": 3}, {"hits": 2}, {"hits": 2}]'::jsonb,
    'ends_b', '[{"hits": 3}, {"hits": 3}, {"hits": 2}]'::jsonb,
    'client_updated_at', '2026-12-21T14:00:00Z'))))),
  '{}'::text[], 'a finished competition is accepted');

select is(array[pg_temp.copies('m', 'training_session'), pg_temp.copies('m', 'training_block'),
                pg_temp.copies('m', 'training_end')],
  array[1, 2, 4], 'the member gets a training with the qualification and the final');
select is(pg_temp.copies('lead', 'training_session'), 1, 'the leader who shot gets one too');
select is((select count(*)::int from public.training_session where origin_comp_id = pg_temp.w('c1')),
  2, 'the guest gets nothing');

select is((select jsonb_build_object('name', b.opponent_name, 'kind', b.opponent_kind,
                   'kz', b.opponent_person_id is not null)
             from public.training_block b
            where b.owner_id = pg_temp.w('m') and b.kind = 'match'),
  '{"name": "Рахат", "kind": "person", "kz": true}'::jsonb, 'the opponent is named with an ID');
select is((select array_agg(e.hits::int || ':' || e.opponent_hits::int order by e.position)
             from public.training_end e join public.training_block b on b.id = e.block_id
            where b.owner_id = pg_temp.w('m') and b.kind = 'match'),
  '{3:3,3:2,2:2}'::text[], 'match ends are seen from the member''s side');

-- Повторная отправка — копий столько же; правка подхода — копия новая.
select is(pg_temp.reasons(pg_temp.push('lead', jsonb_build_object(
  'comps', jsonb_build_array(pg_temp.comp('finished', '2026-12-21T15:01:00Z')),
  'comp_ends', jsonb_build_array(pg_temp.qend('q2', 'e2', 3, '2026-12-21T15:01:00Z'))))),
  '{}'::text[], 'a re-push after the finish is accepted');
select is((select count(*)::int from public.training_session where origin_comp_id = pg_temp.w('c1')),
  2, 'no duplicate copies');
select is((select e.hits::int from public.training_end e join public.training_block b on b.id = e.block_id
            where b.owner_id = pg_temp.w('m') and b.kind = 'ends' and e.deleted_at is null),
  3, 'the copy follows the edit');

-- Копия только для чтения; «не учитывать в статистике» можно.
select is(pg_temp.reasons(pg_temp.push('m', jsonb_build_object('blocks', jsonb_build_array(
  (select to_jsonb(b) - 'owner_id' || jsonb_build_object('distance_m', 50,
          'client_updated_at', now() + interval '1 hour')
     from public.training_block b where b.owner_id = pg_temp.w('m') and b.kind = 'ends'))))),
  '{training_read_only}'::text[], 'the member cannot edit a copied block');
select is(pg_temp.reasons(pg_temp.push('m', jsonb_build_object('sessions', jsonb_build_array(
  (select to_jsonb(s) - 'owner_id' || jsonb_build_object('stats_hidden', true, 'place', 'чужое',
          'client_updated_at', now() + interval '1 hour')
     from public.training_session s where s.owner_id = pg_temp.w('m')))))),
  '{}'::text[], 'stats_hidden is accepted');
select is((select stats_hidden::text || ':' || place from public.training_session
            where owner_id = pg_temp.w('m')),
  'true:Жебе', 'only stats_hidden changes');

-- Члены клуба видят список и места; посторонний — нет.
select is(pg_temp.as_user('m', format($$select entrants, winner from public.club_competitions(%L)$$,
            pg_temp.w('club'))),
  '{"winner": "Ерлан", "entrants": 3}'::jsonb, 'a member sees the competition and its winner');
select is(pg_temp.as_user('x', format($$select public.club_competition(%L) as c$$, pg_temp.w('c1'))) ->> 'error',
  'club_not_found', 'a non-member does not');

-- Удаление соревнования удаляет копии.
select is(pg_temp.reasons(pg_temp.push('lead', jsonb_build_object('comps', jsonb_build_array(
  pg_temp.comp('finished', '2026-12-21T16:00:00Z')
    || jsonb_build_object('deleted_at', '2026-12-21T16:00:00Z'))))),
  '{}'::text[], 'the leader deletes the competition');
select is(pg_temp.copies('m', 'training_session'), 0, 'deleting the competition deletes the copies');

select is((select value from public.platform_setting where key = 'schema_version'),
  '"4.50"'::jsonb, 'schema 4.50');

select * from finish();
rollback;
