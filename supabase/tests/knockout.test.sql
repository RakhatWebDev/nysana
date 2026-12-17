begin;
\ir _support/helpers.psql
select plan(12);

-- Жамбы на выбывание (20270106000100): ведёт любой член клуба, дистанция
-- растёт после круга, где кто-то попал; круг, где промахнулись все, —
-- на той же дистанции; копии со скрытой статистикой, блок на дистанцию.
create temp table w (k text primary key, v uuid) on commit drop;
grant all on w to authenticated, anon;
insert into w values
  ('lead', tests.new_user('lead')), ('m', tests.new_user('m')), ('m2', tests.new_user('m2')),
  ('club', gen_random_uuid()), ('k1', gen_random_uuid()), ('k2', gen_random_uuid()),
  ('e1', gen_random_uuid()), ('e2', gen_random_uuid()), ('e3', gen_random_uuid()),
  ('mt', gen_random_uuid());
create function pg_temp.w(p text) returns uuid language sql as $$ select v from w where k = p $$;

insert into public.club (id, name, city, join_code, created_by)
  values (pg_temp.w('club'), 'Жебе', 'Алматы', 'TEST36', pg_temp.w('lead'));
insert into public.club_member (club_id, user_id, roles, status) values
  (pg_temp.w('club'), pg_temp.w('lead'), '{head,leader}', 'active'),
  (pg_temp.w('club'), pg_temp.w('m'), '{}', 'active'),
  (pg_temp.w('club'), pg_temp.w('m2'), '{}', 'active');

create function pg_temp.push(p_user text, p jsonb) returns jsonb language plpgsql as $$
declare r jsonb;
begin
  perform tests.login(pg_temp.w(p_user));
  set local role authenticated;
  r := public.training_push(p);
  reset role;
  return r;
end $$;
create function pg_temp.reasons(r jsonb) returns text[] language sql as $$
  select coalesce(array_agg(x ->> 'reason' order by x ->> 'reason'), '{}')
    from jsonb_array_elements(r -> 'rejected') x
$$;
create function pg_temp.ko(p_id text, p_status text, p_at text) returns jsonb
language sql as $$
  select jsonb_build_object('id', pg_temp.w(p_id), 'club_id', pg_temp.w('club'),
    'kind', 'knockout', 'discipline_key', 'jamby', 'distance_m', 30, 'distance_step_m', 10,
    'ends', 1, 'arrows', 1, 'scoring', 'hits', 'status', p_status,
    'started_at', '2026-12-21T13:00:00Z',
    'finished_at', case when p_status = 'finished' then '2026-12-21T15:00:00Z' end,
    'results', case when p_status = 'finished' then jsonb_build_array(
      jsonb_build_object('entry_id', pg_temp.w('e2'), 'place', 1, 'reached_m', 40)) end,
    'client_updated_at', p_at)
$$;
create function pg_temp.entry(p_key text, p_member uuid, p_name text) returns jsonb
language sql as $$
  select jsonb_build_object('id', pg_temp.w(p_key), 'comp_id', pg_temp.w('k1'),
    'member_user_id', p_member, 'display_name', p_name,
    'client_updated_at', '2026-12-21T13:00:00Z')
$$;
create function pg_temp.shot(p_entry text, p_round int, p_hits int) returns jsonb
language sql as $$
  select jsonb_build_object('id', gen_random_uuid(), 'entry_id', pg_temp.w(p_entry),
    'end_no', p_round, 'arrows', 1, 'hits', p_hits,
    'client_updated_at', '2026-12-21T13:10:00Z')
$$;

-- Простой член клуба ведёт выбывание: трое, круги 30 м (все попали),
-- 40 м (все мимо — повтор), 40 м (Ерлан мимо), 50 м (Рахат мимо).
select is(pg_temp.reasons(pg_temp.push('m', jsonb_build_object(
  'comps', jsonb_build_array(pg_temp.ko('k1', 'finished', '2026-12-21T15:00:00Z')),
  'comp_entries', jsonb_build_array(
    pg_temp.entry('e1', pg_temp.w('lead'), 'Рахат'),
    pg_temp.entry('e2', pg_temp.w('m'), 'Ерлан'),
    pg_temp.entry('e3', null, 'Гость')),
  'comp_ends', jsonb_build_array(
    pg_temp.shot('e1', 1, 1), pg_temp.shot('e2', 1, 1), pg_temp.shot('e3', 1, 1),
    pg_temp.shot('e1', 2, 0), pg_temp.shot('e2', 2, 0), pg_temp.shot('e3', 2, 0),
    pg_temp.shot('e1', 3, 1), pg_temp.shot('e2', 3, 0), pg_temp.shot('e3', 3, 1),
    pg_temp.shot('e1', 4, 0), pg_temp.shot('e3', 4, 1))))),
  '{}'::text[], 'any member may run a knockout');

select is((select array_agg(distance_m::int order by round_no)
             from nysana_private.knockout_rounds(pg_temp.w('k1'))),
  '{30,40,40,50}'::int[], 'a round all missed repeats the distance');

select is((select array[count(*) filter (where s.stats_hidden), count(*)]::int[]
             from public.training_session s
            where s.origin_comp_id = pg_temp.w('k1') and s.deleted_at is null),
  '{2,2}'::int[], 'two members get a copy with hidden stats, the guest none');
select is((select origin_kind from public.training_session
            where owner_id = pg_temp.w('lead') and origin_comp_id = pg_temp.w('k1')),
  'knockout', 'the copy is marked as a knockout');
select is((select array_agg(b.distance_m::int || ':' || b.planned_ends order by b.position)
             from public.training_block b
            where b.owner_id = pg_temp.w('lead') and b.origin_comp_id = pg_temp.w('k1')
              and b.deleted_at is null),
  '{30:1,40:2,50:1}'::text[], 'a block per distance');
select is((select count(*)::int from public.training_end t
            where t.owner_id = pg_temp.w('m') and t.origin_comp_id = pg_temp.w('k1')
              and t.deleted_at is null),
  3, 'every round of the member is an end');

-- Чего у выбывания нет.
select is(pg_temp.reasons(pg_temp.push('m', jsonb_build_object('comp_matches', jsonb_build_array(
  jsonb_build_object('id', pg_temp.w('mt'), 'comp_id', pg_temp.w('k1'), 'round', 0, 'slot', 0,
    'entry_a', pg_temp.w('e1'), 'entry_b', pg_temp.w('e2'),
    'client_updated_at', '2026-12-21T15:01:00Z'))))),
  '{training_invalid}'::text[], 'a knockout has no matches');
select is(pg_temp.reasons(pg_temp.push('m', jsonb_build_object('comps', jsonb_build_array(
  pg_temp.ko('k2', 'qual', '2026-12-21T15:01:00Z') - 'distance_step_m')))),
  '{training_invalid}'::text[], 'a knockout needs a step');
select is(pg_temp.reasons(pg_temp.push('m', jsonb_build_object('comps', jsonb_build_array(
  pg_temp.ko('k2', 'qual', '2026-12-21T15:01:00Z') || '{"status": "bracket"}')))),
  '{training_invalid}'::text[], 'a knockout has no bracket status');

-- В списке соревнований клуба — с видом; одно соревнование — с шагом.
select is((select kind from public.club_competitions(pg_temp.w('club'))
             cross join (select tests.login(pg_temp.w('m2'))) x
            where comp_id = pg_temp.w('k1')),
  'knockout', 'the knockout is listed with its kind');
select is((select (public.club_competition(pg_temp.w('k1')) ->> 'distance_step_m')::numeric::int
             from (select tests.login(pg_temp.w('m2'))) x),
  10, 'club_competition returns the step');

select is((select value from public.platform_setting where key = 'schema_version'),
  '"4.43"'::jsonb, 'schema 4.43');

select * from finish();
