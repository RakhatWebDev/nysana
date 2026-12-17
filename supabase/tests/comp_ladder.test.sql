begin;
\ir _support/helpers.psql
select plan(10);

-- Финал лесенкой (20270105000100): формат финала у соревнования, размер
-- лесенки 3–8, ступени — матчи с кругом до 7; старый клиент формат не
-- сбрасывает; соревнование клуба отдаёт формат.
create temp table w (k text primary key, v uuid) on commit drop;
grant all on w to authenticated, anon;
insert into w values
  ('lead', tests.new_user('lead')), ('m', tests.new_user('m')),
  ('club', gen_random_uuid()), ('c1', gen_random_uuid()), ('c2', gen_random_uuid()),
  ('e1', gen_random_uuid()), ('e2', gen_random_uuid()), ('mt', gen_random_uuid());
create function pg_temp.w(p text) returns uuid language sql as $$ select v from w where k = p $$;

insert into public.club (id, name, city, join_code, created_by)
  values (pg_temp.w('club'), 'Жебе', 'Алматы', 'TEST35', pg_temp.w('lead'));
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
create function pg_temp.reasons(r jsonb) returns text[] language sql as $$
  select coalesce(array_agg(x ->> 'reason' order by x ->> 'reason'), '{}')
    from jsonb_array_elements(r -> 'rejected') x
$$;
create function pg_temp.comp(p_id text, p_format text, p_size int, p_status text, p_at text)
returns jsonb language sql as $$
  select jsonb_build_object('id', pg_temp.w(p_id), 'club_id', pg_temp.w('club'),
    'discipline_key', 'jamby', 'distance_m', 30, 'ends', 2, 'arrows', 5, 'scoring', 'hits',
    'bracket_size', p_size, 'bronze', false, 'status', p_status,
    'started_at', '2026-12-21T13:00:00Z',
    'finished_at', case when p_status = 'finished' then '2026-12-21T15:00:00Z' end,
    'client_updated_at', p_at)
  || case when p_format is null then '{}'::jsonb
          else jsonb_build_object('final_format', p_format) end
$$;

select is(pg_temp.reasons(pg_temp.push('lead', jsonb_build_object(
  'comps', jsonb_build_array(pg_temp.comp('c1', 'ladder', 5, 'bracket', '2026-12-21T13:00:00Z')),
  'comp_entries', jsonb_build_array(
    jsonb_build_object('id', pg_temp.w('e1'), 'comp_id', pg_temp.w('c1'),
      'member_user_id', pg_temp.w('lead'), 'display_name', 'Рахат', 'seed', 4,
      'client_updated_at', '2026-12-21T13:00:00Z'),
    jsonb_build_object('id', pg_temp.w('e2'), 'comp_id', pg_temp.w('c1'),
      'member_user_id', pg_temp.w('m'), 'display_name', 'Ерлан', 'seed', 5,
      'client_updated_at', '2026-12-21T13:00:00Z')),
  'comp_matches', jsonb_build_array(
    jsonb_build_object('id', pg_temp.w('mt'), 'comp_id', pg_temp.w('c1'), 'round', 6,
      'slot', 0, 'entry_a', pg_temp.w('e1'), 'entry_b', pg_temp.w('e2'),
      'ends_a', '[{"hits": 3}]'::jsonb, 'ends_b', '[{"hits": 2}]'::jsonb,
      'client_updated_at', '2026-12-21T13:00:00Z'))))),
  '{}'::text[], 'a ladder of 5 with a step in round 6 is accepted');
select is((select final_format from public.training_comp where id = pg_temp.w('c1')),
  'ladder', 'the format is stored');

-- Старый клиент формата не знает: лесенка остаётся лесенкой.
select is(pg_temp.reasons(pg_temp.push('lead', jsonb_build_object('comps', jsonb_build_array(
  pg_temp.comp('c1', null, 5, 'bracket', '2026-12-21T13:30:00Z'))))),
  '{}'::text[], 'a push without the format is accepted');
select is((select final_format from public.training_comp where id = pg_temp.w('c1')),
  'ladder', 'an old client does not reset the format');

-- Размеры.
select is(pg_temp.reasons(pg_temp.push('lead', jsonb_build_object('comps', jsonb_build_array(
  pg_temp.comp('c2', 'ladder', 9, 'qual', '2026-12-21T13:00:00Z'))))),
  '{training_invalid}'::text[], 'a ladder is at most 8');
select is(pg_temp.reasons(pg_temp.push('lead', jsonb_build_object('comps', jsonb_build_array(
  pg_temp.comp('c2', 'bracket', 5, 'qual', '2026-12-21T13:00:00Z'))))),
  '{training_invalid}'::text[], 'a bracket is still 4, 8 or 16');
select is(pg_temp.reasons(pg_temp.push('lead', jsonb_build_object('comps', jsonb_build_array(
  pg_temp.comp('c2', null, 8, 'qual', '2026-12-21T13:00:00Z'))))),
  '{}'::text[], 'without the format it is a bracket');
select is((select final_format from public.training_comp where id = pg_temp.w('c2')),
  'bracket', 'the default format is bracket');

-- Соревнование клуба отдаёт формат.
select is(pg_temp.reasons(pg_temp.push('lead', jsonb_build_object('comps', jsonb_build_array(
  pg_temp.comp('c1', 'ladder', 5, 'finished', '2026-12-21T15:00:00Z'))))),
  '{}'::text[], 'the ladder is finished');
select is((select public.club_competition(pg_temp.w('c1')) ->> 'final_format'
            from (select tests.login(pg_temp.w('m'))) x),
  'ladder', 'club_competition returns the format');

select * from finish();
