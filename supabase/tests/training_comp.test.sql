begin;
\ir _support/helpers.psql
select plan(13);

-- Клубное соревнование (20261220000100): строки training_comp* через
-- training_push/training_pull, только у ведущего клуба.
create temp table w (k text primary key, v uuid) on commit drop;
grant all on w to authenticated, anon;
insert into w values
  ('lead', tests.new_user('lead')), ('m', tests.new_user('m')),
  ('plain', tests.new_user('plain')), ('x', tests.new_user('x')),
  ('club', gen_random_uuid()), ('c1', gen_random_uuid()), ('c2', gen_random_uuid()),
  ('e1', gen_random_uuid()), ('e2', gen_random_uuid()), ('e3', gen_random_uuid()),
  ('e4', gen_random_uuid()), ('q1', gen_random_uuid()), ('q2', gen_random_uuid()),
  ('mt', gen_random_uuid()), ('c3', gen_random_uuid());
create function pg_temp.w(p text) returns uuid language sql as $$ select v from w where k = p $$;

-- Клуб: lead — глава и ведущий, m и plain — члены.
insert into public.club (id, name, city, join_code, created_by)
  values (pg_temp.w('club'), 'Жебе', 'Алматы', 'TEST22', pg_temp.w('lead'));
insert into public.club_member (club_id, user_id, roles, status) values
  (pg_temp.w('club'), pg_temp.w('lead'), '{head,leader}', 'active'),
  (pg_temp.w('club'), pg_temp.w('m'), '{}', 'active'),
  (pg_temp.w('club'), pg_temp.w('plain'), '{}', 'active');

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
create function pg_temp.comp(p_key text, p_at text default '2026-12-20T13:00:00Z') returns jsonb
language sql as $$
  select jsonb_build_object('id', pg_temp.w(p_key), 'club_id', pg_temp.w('club'),
    'discipline_key', 'jamby', 'distance_m', 30, 'ends', 5, 'arrows', 5,
    'scoring', 'hits', 'bracket_size', 4, 'bronze', true, 'status', 'qual',
    'started_at', '2026-12-20T13:00:00Z', 'client_updated_at', p_at)
$$;
create function pg_temp.entry(p_key text, p_comp text, p_member uuid, p_name text) returns jsonb
language sql as $$
  select jsonb_build_object('id', pg_temp.w(p_key), 'comp_id', pg_temp.w(p_comp),
    'member_user_id', p_member, 'display_name', p_name,
    'client_updated_at', '2026-12-20T13:00:00Z')
$$;
create function pg_temp.qend(p_key text, p_entry text, p_hits int) returns jsonb
language sql as $$
  select jsonb_build_object('id', pg_temp.w(p_key), 'entry_id', pg_temp.w(p_entry),
    'end_no', 1, 'arrows', 5, 'hits', p_hits, 'client_updated_at', '2026-12-20T13:05:00Z')
$$;

select is(pg_temp.reasons(pg_temp.push('lead', jsonb_build_object(
  'comps', jsonb_build_array(pg_temp.comp('c1')),
  'comp_entries', jsonb_build_array(
    pg_temp.entry('e1', 'c1', pg_temp.w('m'), 'Ерлан'),
    pg_temp.entry('e2', 'c1', null, 'Гость Арман')),
  'comp_ends', jsonb_build_array(pg_temp.qend('q1', 'e1', 4)),
  'comp_matches', jsonb_build_array(jsonb_build_object('id', pg_temp.w('mt'),
    'comp_id', pg_temp.w('c1'), 'round', 0, 'slot', 0, 'entry_a', pg_temp.w('e1'),
    'entry_b', pg_temp.w('e2'), 'ends_a', '[{"hits": 3}]'::jsonb, 'ends_b', '[{"hits": 2}]'::jsonb,
    'client_updated_at', '2026-12-20T14:00:00Z'))))),
  '{}'::text[], 'the leader pushes a competition with a member and a guest');

select is((select array_agg(guest order by display_name) from public.training_comp_entry
            where comp_id = pg_temp.w('c1')),
  '{t,f}'::boolean[], 'the guest is marked by the server');

select is(pg_temp.reasons(pg_temp.push('plain', jsonb_build_object(
  'comps', jsonb_build_array(pg_temp.comp('c2'))))),
  '{club_not_leader}'::text[], 'a plain member cannot run a competition');

select is(pg_temp.reasons(pg_temp.push('lead', jsonb_build_object(
  'comp_entries', jsonb_build_array(pg_temp.entry('e3', 'c1', pg_temp.w('x'), 'Чужой'))))),
  '{club_not_member}'::text[], 'a non-member cannot be entered as a member');

select is(pg_temp.reasons(pg_temp.push('lead', jsonb_build_object(
  'comp_ends', jsonb_build_array(pg_temp.qend('q2', 'e2', 6))))),
  '{training_invalid}'::text[], 'more hits than arrows is refused');

select is(pg_temp.reasons(pg_temp.push('lead', jsonb_build_object(
  'comp_ends', jsonb_build_array(jsonb_build_object('id', pg_temp.w('q2'),
    'entry_id', pg_temp.w('e2'), 'end_no', 1, 'arrows', 2, 'scores', '{1,0}',
    'client_updated_at', '2026-12-20T13:05:00Z'))))),
  '{training_invalid}'::text[], 'scores on a hits competition are refused');

select is(pg_temp.reasons(pg_temp.push('lead', jsonb_build_object(
  'comps', jsonb_build_array(pg_temp.comp('c1') || jsonb_build_object(
    'club_id', gen_random_uuid()))))),
  '{club_not_leader}'::text[], 'a competition cannot move to a club one does not lead');

-- Роль ведущего сняли (глава отдал главенство m и роль снял), пока вечер шёл.
update public.club_member set roles = '{}' where user_id = pg_temp.w('lead');
update public.club_member set roles = '{head}' where user_id = pg_temp.w('m');

select is(pg_temp.reasons(pg_temp.push('lead', jsonb_build_object(
  'comps', jsonb_build_array(pg_temp.comp('c1', '2026-12-20T15:00:00Z')),
  'comp_ends', jsonb_build_array(pg_temp.qend('q1', 'e1', 5))))),
  '{club_not_leader,club_not_leader}'::text[], 'after the role is taken, pushes are refused');

select is((select hits from public.training_comp_end where id = pg_temp.w('q1')), 4::smallint,
  'the refused end is not applied');

select is(pg_temp.reasons(pg_temp.push('lead', jsonb_build_object(
  'sessions', jsonb_build_array(jsonb_build_object('id', pg_temp.w('c3'),
    'started_at', '2026-12-20T16:00:00Z', 'client_updated_at', '2026-12-20T16:00:00Z'))))),
  '{}'::text[], 'other trainings still sync');

select is((select array_agg(distinct x ->> 'table' order by x ->> 'table')
             from jsonb_array_elements(pg_temp.pull('lead') -> 'rows') x
            where x ->> 'table' like 'comp%'),
  '{comp_ends,comp_entries,comp_matches,comps}'::text[], 'the owner pulls all four tables');

select is((select count(*)::int from jsonb_array_elements(pg_temp.pull('m') -> 'rows') x
            where x ->> 'table' like 'comp%'),
  0, 'a member does not pull the leader''s competition');

select is((select value from public.platform_setting where key = 'schema_version'),
  '"4.15"'::jsonb, 'schema 4.15');

select * from finish();
rollback;
