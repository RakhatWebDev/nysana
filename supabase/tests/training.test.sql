begin;
\ir _support/helpers.psql
select plan(40);

-- Мир: два спортсмена (a, b). Всё пишется через training_push от их имени.
create temp table w (k text primary key, v uuid) on commit drop;
grant all on w to authenticated, anon;
insert into w values
  ('a', tests.new_user('a')), ('b', tests.new_user('b')),
  ('t1', gen_random_uuid()), ('s1', gen_random_uuid()), ('bc', gen_random_uuid()),
  ('bh', gen_random_uuid()), ('bz', gen_random_uuid()),
  ('e1', gen_random_uuid()), ('e2', gen_random_uuid()), ('e3', gen_random_uuid()),
  ('sb', gen_random_uuid());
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
create function pg_temp.pull(p_user text, p_after bigint default 0, p_limit int default 500)
returns jsonb language plpgsql as $$
declare r jsonb;
begin
  perform tests.login(pg_temp.w(p_user));
  set local role authenticated;
  r := public.training_pull(p_after, p_limit);
  reset role;
  return r;
end $$;
create function pg_temp.reasons(r jsonb) returns text[] language sql as $$
  select coalesce(array_agg(x ->> 'reason' order by x ->> 'reason'), '{}')
    from jsonb_array_elements(r -> 'rejected') x
$$;

-- 1. Пример Рахата: разминка «без счёта», Жамбы 30 м 5×5 (попадания),
-- блок с зонами; шаблон; цель месяца — одной пачкой, дети раньше родителей
-- в массиве не нужны: сервер сам применяет родителей первыми.
select is(pg_temp.reasons(pg_temp.push('a', jsonb_build_object(
  'ends', jsonb_build_array(
    jsonb_build_object('id', pg_temp.w('e1'), 'block_id', pg_temp.w('bh'), 'position', 1,
      'arrows', 5, 'hits', 4, 'client_updated_at', '2026-12-11T10:05:00Z'),
    jsonb_build_object('id', pg_temp.w('e2'), 'block_id', pg_temp.w('bz'), 'position', 1,
      'arrows', 3, 'scores', '[10, 9, 0]'::jsonb, 'client_updated_at', '2026-12-11T10:30:00Z')),
  'blocks', jsonb_build_array(
    jsonb_build_object('id', pg_temp.w('bc'), 'session_id', pg_temp.w('s1'), 'position', 1,
      'kind', 'count', 'purpose', 'warmup', 'arrow_count', 12, 'distance_m', 30,
      'client_updated_at', '2026-12-11T10:00:00Z'),
    jsonb_build_object('id', pg_temp.w('bh'), 'session_id', pg_temp.w('s1'), 'position', 2,
      'kind', 'ends', 'discipline_key', 'jamby', 'distance_m', 30, 'scoring', 'hits',
      'arrows_per_end', 5, 'planned_ends', 5, 'client_updated_at', '2026-12-11T10:01:00Z'),
    jsonb_build_object('id', pg_temp.w('bz'), 'session_id', pg_temp.w('s1'), 'position', 3,
      'kind', 'ends', 'discipline_label', 'Classic 1-10', 'distance_m', 70, 'scoring', 'zones',
      'arrows_per_end', 3, 'client_updated_at', '2026-12-11T10:20:00Z')),
  'sessions', jsonb_build_array(
    jsonb_build_object('id', pg_temp.w('s1'), 'started_at', '2026-12-11T10:00:00Z',
      'place', 'Алматы', 'template_id', pg_temp.w('t1'),
      'client_updated_at', '2026-12-11T10:00:00Z')),
  'templates', jsonb_build_array(
    jsonb_build_object('id', pg_temp.w('t1'), 'name', 'Жамбы 30 + Қалқан 50',
      'blocks', '[{"kind":"ends","discipline_key":"jamby","distance_m":30,"scoring":"hits","arrows_per_end":5,"planned_ends":5}]'::jsonb,
      'client_updated_at', '2026-12-11T09:00:00Z')),
  'goals', jsonb_build_array(
    jsonb_build_object('month', '2026-12-01', 'arrows', 3000,
      'client_updated_at', '2026-12-11T09:00:00Z'))))),
  '{}'::text[], 'a full session in one push is accepted');

select is((select owner_id from public.training_session where id = pg_temp.w('s1')),
  pg_temp.w('a'), 'the owner is the signed-in user');
select is((select scores from public.training_end where id = pg_temp.w('e2')),
  '{10,9,0}'::smallint[], 'zone points are kept per arrow');
select ok((select server_seq from public.training_end where id = pg_temp.w('e1'))
        > (select server_seq from public.training_block where id = pg_temp.w('bh')),
  'children get a later cursor than their parents');

-- 2. Права: видит только владелец.
select tests.logout();
set local role anon;
select throws_ok($$ select count(*) from public.training_session $$, '42501', null,
  'anon cannot read trainings');
reset role;
select tests.login(pg_temp.w('b'));
set local role authenticated;
select is((select count(*)::int from public.training_session), 0, 'another user sees no sessions');
select is((select count(*)::int from public.training_end), 0, 'another user sees no ends');
select is((select count(*)::int from public.training_month_goal), 0, 'another user sees no goals');
select throws_ok($$ insert into public.training_session (id, owner_id, started_at, client_updated_at, server_seq)
  values (gen_random_uuid(), auth.uid(), now(), now(), 1) $$, '42501', null,
  'no direct insert: writes go through training_push');
reset role;
select tests.login(pg_temp.w('a'));
set local role authenticated;
select is((select count(*)::int from public.training_block), 3, 'the owner reads his own blocks');
select throws_ok($$ update public.training_session set note = 'x' $$, '42501', null,
  'no direct update either');
select throws_ok($$ delete from public.training_session $$, '42501', null,
  'no direct delete either');
reset role;
select throws_ok($$ set local role anon; select public.training_pull(0, 10) $$, '42501', null,
  'anon cannot call training_pull');
reset role;

select is((pg_temp.pull('b') -> 'rows'), '[]'::jsonb, 'another user pulls nothing');
select is((select count(*)::int from pg_tables t
            where t.schemaname = 'public' and t.tablename like 'training\_%'
              -- The schema with the name: the planner may test rows of other
              -- schemas (nysana_private.training_photo_purge) before the filter.
              and (has_table_privilege('nysana_worker', format('%I.%I', t.schemaname, t.tablename), 'select')
                or has_table_privilege('nysana_import', format('%I.%I', t.schemaname, t.tablename), 'select'))),
  0, 'service roles (worker, import) do not read trainings');

-- 3. Чужая строка: b не может ни перезаписать, ни повиснуть на тренировке a.
select is(pg_temp.reasons(pg_temp.push('b', jsonb_build_object(
  'sessions', jsonb_build_array(jsonb_build_object('id', pg_temp.w('s1'),
    'started_at', '2026-12-11T10:00:00Z', 'note', 'hacked',
    'client_updated_at', '2030-01-01T00:00:00Z')),
  'blocks', jsonb_build_array(jsonb_build_object('id', gen_random_uuid(),
    'session_id', pg_temp.w('s1'), 'position', 9, 'kind', 'count', 'arrow_count', 1,
    'client_updated_at', '2030-01-01T00:00:00Z'))))),
  '{training_foreign_id,training_parent_missing}'::text[],
  'another user''s id is refused and cannot be used as a parent');
select is((select note from public.training_session where id = pg_temp.w('s1')), null,
  'the owner''s row is untouched');

-- 4. Последний по времени клиента выигрывает; повтор пачки безвреден.
select pg_temp.push('a', jsonb_build_object('sessions', jsonb_build_array(
  jsonb_build_object('id', pg_temp.w('s1'), 'started_at', '2026-12-11T10:00:00Z',
    'ended_at', '2026-12-11T12:00:00Z', 'mood', 'good', 'note', 'стрела 3 уходит влево',
    'client_updated_at', '2026-12-11T12:00:00Z'))));
select pg_temp.push('a', jsonb_build_object('sessions', jsonb_build_array(
  jsonb_build_object('id', pg_temp.w('s1'), 'started_at', '2026-12-11T10:00:00Z',
    'note', 'старая правка с другого телефона', 'client_updated_at', '2026-12-11T11:00:00Z'))));
select is((select note from public.training_session where id = pg_temp.w('s1')),
  'стрела 3 уходит влево', 'an older edit does not overwrite a newer one');
select is((select mood from public.training_session where id = pg_temp.w('s1')), 'good',
  'mood is kept');
select is(pg_temp.reasons(pg_temp.push('a', jsonb_build_object('ends', jsonb_build_array(
  jsonb_build_object('id', pg_temp.w('e1'), 'block_id', pg_temp.w('bh'), 'position', 1,
    'arrows', 5, 'hits', 4, 'client_updated_at', '2026-12-11T10:05:00Z'))))),
  '{}'::text[], 'pushing the same row again is accepted');
select is((select count(*)::int from public.training_end where owner_id = pg_temp.w('a')), 2,
  'and creates no duplicate');

-- 5. Проверки формы подхода и блока; отказ одной строки не роняет пачку.
select is(pg_temp.reasons(pg_temp.push('a', jsonb_build_object('ends', jsonb_build_array(
  jsonb_build_object('id', gen_random_uuid(), 'block_id', pg_temp.w('bh'), 'position', 2,
    'arrows', 5, 'hits', 6, 'client_updated_at', now()),
  jsonb_build_object('id', gen_random_uuid(), 'block_id', pg_temp.w('bz'), 'position', 2,
    'arrows', 3, 'scores', '[10, 11, 1]'::jsonb, 'client_updated_at', now()),
  jsonb_build_object('id', gen_random_uuid(), 'block_id', pg_temp.w('bz'), 'position', 3,
    'arrows', 3, 'scores', '[10, 9]'::jsonb, 'client_updated_at', now()),
  jsonb_build_object('id', gen_random_uuid(), 'block_id', pg_temp.w('bh'), 'position', 4,
    'arrows', 5, 'scores', '[1,1,1,1,1]'::jsonb, 'client_updated_at', now()),
  jsonb_build_object('id', gen_random_uuid(), 'block_id', pg_temp.w('bc'), 'position', 1,
    'arrows', 5, 'hits', 5, 'client_updated_at', now()),
  jsonb_build_object('id', pg_temp.w('e3'), 'block_id', pg_temp.w('bh'), 'position', 2,
    'arrows', 5, 'hits', 5, 'client_updated_at', now()))))),
  '{training_end_on_count_block,training_end_scoring_mismatch,training_invalid,training_invalid,training_invalid}'::text[],
  'hits over arrows, zone over 10, wrong arrow count, wrong scoring, end on a count block are refused');
select is((select hits from public.training_end where id = pg_temp.w('e3')), 5::smallint,
  'the valid end of the same push is saved');
select is(pg_temp.reasons(pg_temp.push('a', jsonb_build_object('blocks', jsonb_build_array(
  jsonb_build_object('id', pg_temp.w('bh'), 'session_id', pg_temp.w('s1'), 'position', 2,
    'kind', 'ends', 'scoring', 'zones', 'arrows_per_end', 5,
    'client_updated_at', '2026-12-11T13:00:00Z'),
  jsonb_build_object('id', gen_random_uuid(), 'session_id', pg_temp.w('s1'), 'position', 4,
    'kind', 'count', 'arrow_count', 5, 'scoring', 'hits', 'client_updated_at', now()),
  jsonb_build_object('id', gen_random_uuid(), 'session_id', pg_temp.w('s1'), 'position', 5,
    'kind', 'ends', 'scoring', 'hits', 'client_updated_at', now()))))),
  '{training_block_kind_immutable,training_invalid,training_invalid}'::text[],
  'scoring cannot change; a count block has no scoring; an ends block needs arrows per end');
select is(pg_temp.reasons(pg_temp.push('a', jsonb_build_object('sessions', jsonb_build_array(
  jsonb_build_object('id', pg_temp.w('sb'), 'started_at', '2026-12-11T10:00:00Z',
    'ended_at', '2026-12-11T09:00:00Z', 'client_updated_at', now()),
  jsonb_build_object('id', gen_random_uuid(), 'started_at', '2026-12-11T10:00:00Z',
    'tournament_id', gen_random_uuid(), 'before_competition', true, 'client_updated_at', now()),
  jsonb_build_object('id', gen_random_uuid(), 'started_at', '2026-12-11T10:00:00Z',
    'competition_label', 'Чемпионат РК', 'client_updated_at', now()),
  jsonb_build_object('id', 'not-a-uuid', 'started_at', '2026-12-11T10:00:00Z',
    'client_updated_at', now()),
  jsonb_build_object('started_at', '2026-12-11T10:00:00Z', 'client_updated_at', now()))))),
  '{training_bad_row,training_invalid,training_invalid,training_invalid,training_parent_missing}'::text[],
  'end before start, unknown tournament, a label without the flag, bad id, missing id are refused');
select ok(pg_temp.reasons(pg_temp.push('a', jsonb_build_object('sessions', jsonb_build_array(
  jsonb_build_object('id', gen_random_uuid(), 'started_at', '2026-12-11T10:00:00Z',
    'before_competition', true, 'competition_label', 'Чемпионат РК', 'client_updated_at', now())))))
  = '{}', '«перед стартом» with a tournament outside the platform is accepted');

-- 6. Пачка целиком: формат и размер.
select throws_ok($$ select pg_temp.push('a', '{"sessions": {}}') $$, 'P0001',
  'training_bad_changes', 'a non-array section is refused');
select throws_ok($$ select pg_temp.push('a', jsonb_build_object('ends',
  (select jsonb_agg(jsonb_build_object('id', gen_random_uuid())) from generate_series(1, 501)))) $$,
  'P0001', 'training_batch_too_large', 'more than 500 rows in one push is refused');
select tests.logout();
select throws_ok($$ select public.training_push('{}') $$, 'P0001', 'not_authenticated',
  'training_push needs a signed-in user');

-- 7. Удаление: пометка, которая видна в pull и необратима. Время — от now():
-- e3 записан выше с now(), и фиксированный час после него переставал бы быть
-- «новее» с середины дня.
select pg_temp.push('a', jsonb_build_object('ends', jsonb_build_array(
  jsonb_build_object('id', pg_temp.w('e3'), 'block_id', pg_temp.w('bh'), 'position', 2,
    'arrows', 5, 'hits', 5, 'deleted_at', now() + interval '1 hour',
    'client_updated_at', now() + interval '1 hour'))));
select pg_temp.push('a', jsonb_build_object('ends', jsonb_build_array(
  jsonb_build_object('id', pg_temp.w('e3'), 'block_id', pg_temp.w('bh'), 'position', 2,
    'arrows', 5, 'hits', 3, 'client_updated_at', now() + interval '2 hours'))));
select isnt((select deleted_at from public.training_end where id = pg_temp.w('e3')), null,
  'a deleted end stays deleted even after a newer edit');
-- цель месяца — исключение: её снимают и ставят снова
select pg_temp.push('a', jsonb_build_object('goals', jsonb_build_array(
  jsonb_build_object('month', '2026-12-01', 'arrows', 3000, 'deleted_at', now(),
    'client_updated_at', '2026-12-11T16:00:00Z'))));
select pg_temp.push('a', jsonb_build_object('goals', jsonb_build_array(
  jsonb_build_object('month', '2026-12-01', 'arrows', 2500,
    'client_updated_at', '2026-12-11T17:00:00Z'))));
select is((select (arrows, deleted_at is null) from public.training_month_goal
            where owner_id = pg_temp.w('a')), (2500, true),
  'a monthly goal can be removed and set again');
select is(pg_temp.reasons(pg_temp.push('a', jsonb_build_object('goals', jsonb_build_array(
  jsonb_build_object('month', '2026-12-15', 'arrows', 100, 'client_updated_at', now()),
  jsonb_build_object('month', '2027-01-01', 'arrows', 0, 'client_updated_at', now()))))),
  '{training_invalid,training_invalid}'::text[], 'a goal is for a whole month and above zero');

-- 8. Получение по курсору: всё по порядку, страницами, без пропусков.
select is((select count(*)::int from jsonb_array_elements(pg_temp.pull('a') -> 'rows')),
  (select (select count(*) from public.training_template where owner_id = pg_temp.w('a'))
        + (select count(*) from public.training_session where owner_id = pg_temp.w('a'))
        + (select count(*) from public.training_block where owner_id = pg_temp.w('a'))
        + (select count(*) from public.training_end where owner_id = pg_temp.w('a'))
        + (select count(*) from public.training_month_goal where owner_id = pg_temp.w('a')))::int,
  'a pull from zero returns every row of the owner once');
select ok(not (pg_temp.pull('a') -> 'rows' -> 0 -> 'row') ? 'owner_id',
  'pulled rows do not carry owner_id');
select ok((pg_temp.pull('a') -> 'rows') @> jsonb_build_array(jsonb_build_object('table', 'ends',
  'row', jsonb_build_object('id', pg_temp.w('e3')))) and
  (select r -> 'row' ->> 'deleted_at' from jsonb_array_elements(pg_temp.pull('a') -> 'rows') r
    where r -> 'row' ->> 'id' = pg_temp.w('e3')::text) is not null,
  'a deleted row comes back with its mark');
create temp table pages on commit drop as
with recursive p(n, cursor, more, rows) as (
  select 1, (r ->> 'cursor')::bigint, (r ->> 'more')::boolean, r -> 'rows'
    from (select pg_temp.pull('a', 0, 3) r) x
  union all
  select n + 1, (r ->> 'cursor')::bigint, (r ->> 'more')::boolean, r -> 'rows'
    from p, lateral (select pg_temp.pull('a', p.cursor, 3) r) x
   where p.more and n < 50
) select * from p;
select is((select count(*)::int from pages, jsonb_array_elements(rows)),
  (select count(*)::int from jsonb_array_elements(pg_temp.pull('a') -> 'rows')),
  'pages of 3 add up to the whole');
select is((select bool_or(more) filter (where n = (select max(n) from pages)) from pages), false,
  'the last page says there is no more');
select is((pg_temp.pull('a', (select max(cursor) from pages)) -> 'rows'), '[]'::jsonb,
  'nothing after the last cursor');
select throws_ok($$ select pg_temp.pull('a', 0, 0) $$, 'P0001', 'training_bad_limit',
  'the page size is bounded');

-- 9. Аккаунт удалён — его тренировки уходят вместе с ним.
delete from auth.users where id = pg_temp.w('a');
select is((select count(*)::int from public.training_session s
            where s.id = pg_temp.w('s1')), 0, 'deleting the account deletes its trainings');

select * from finish();
rollback;
