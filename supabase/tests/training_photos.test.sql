begin;
\ir _support/helpers.psql
select plan(16);

-- Фото мишени к подходу (T20, 20261222000500): training_end.photo, очередь
-- удаления файлов и правила хранилища training-photos.
create temp table w (k text primary key, v uuid) on commit drop;
grant all on w to authenticated, anon;
insert into w values
  ('a', tests.new_user('a')), ('s1', gen_random_uuid()), ('bo', gen_random_uuid()),
  ('e1', gen_random_uuid()), ('e2', gen_random_uuid()), ('e3', gen_random_uuid()),
  ('e4', gen_random_uuid()), ('e5', gen_random_uuid()),
  ('b', tests.new_user('b')), ('op', tests.new_user('op'));
insert into public.platform_staff (user_id, role) select v, 'operator' from w where k = 'op';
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
create function pg_temp.photo(p_key text, p_stamp text) returns text language sql as $$
  select pg_temp.w('a')::text || '/' || pg_temp.w(p_key)::text || '-' || p_stamp || '.jpg'
$$;
create function pg_temp.end_row(p_key text, p_photo text, p_at text, p_deleted boolean default false)
returns jsonb language sql as $$
  select jsonb_strip_nulls(jsonb_build_object('id', pg_temp.w(p_key),
    'block_id', pg_temp.w('bo'), 'position', 1, 'arrows', 5, 'hits', 3,
    'photo', p_photo, 'client_updated_at', p_at,
    'deleted_at', case when p_deleted then p_at end))
$$;
create function pg_temp.reasons(r jsonb) returns text[] language sql as $$
  select coalesce(array_agg(x ->> 'reason' order by x ->> 'reason'), '{}')
    from jsonb_array_elements(r -> 'rejected') x
$$;

create function pg_temp.queue() returns text[] language sql as $$
  select coalesce(array_agg(path order by path), '{}') from nysana_private.training_photo_purge
$$;

-- 1. Фото с путём в своей папке; чужая папка, чужой подход и не .jpg — отказ.
select is(pg_temp.reasons(pg_temp.push(jsonb_build_object(
  'sessions', jsonb_build_array(jsonb_build_object('id', pg_temp.w('s1'),
    'started_at', '2026-12-14T05:00:00Z', 'client_updated_at', '2026-12-14T05:00:00Z')),
  'blocks', jsonb_build_array(jsonb_build_object('id', pg_temp.w('bo'),
    'session_id', pg_temp.w('s1'), 'position', 1, 'kind', 'ends',
    'discipline_key', 'jamby', 'distance_m', 30, 'scoring', 'hits',
    'arrows_per_end', 5, 'planned_ends', 5, 'client_updated_at', '2026-12-14T05:00:00Z')),
  'ends', jsonb_build_array(
    pg_temp.end_row('e1', pg_temp.photo('e1', '1765690000000'), '2026-12-14T05:01:00Z'),
    pg_temp.end_row('e2', null, '2026-12-14T05:02:00Z'),
    pg_temp.end_row('e3', pg_temp.w('b')::text || '/' || pg_temp.w('e3')::text || '-1.jpg',
                    '2026-12-14T05:03:00Z'),
    pg_temp.end_row('e4', pg_temp.photo('e1', '2'), '2026-12-14T05:03:00Z'),
    pg_temp.end_row('e5', pg_temp.photo('e5', '3') || '.png', '2026-12-14T05:03:00Z'))))),
  array['training_invalid', 'training_invalid', 'training_invalid'],
  'only a path in the owner''s folder with the end''s id');
select is((select photo from public.training_end where id = pg_temp.w('e1')),
  pg_temp.photo('e1', '1765690000000'), 'the photo path is kept');
select is(pg_temp.queue(), '{}'::text[], 'nothing to delete yet');

-- 2. Переснял — старый файл в очередь; удалил подход — его файл в очередь.
select is(pg_temp.reasons(pg_temp.push(jsonb_build_object('ends', jsonb_build_array(
    pg_temp.end_row('e1', pg_temp.photo('e1', '1765690009999'), '2026-12-14T05:04:00Z'),
    pg_temp.end_row('e2', pg_temp.photo('e2', '5'), '2026-12-14T05:04:00Z'))))),
  '{}'::text[], 'a retake and a new photo');
select is(pg_temp.queue(), array[pg_temp.photo('e1', '1765690000000')],
  'the old file is queued');
select is(pg_temp.reasons(pg_temp.push(jsonb_build_object('ends', jsonb_build_array(
    pg_temp.end_row('e2', pg_temp.photo('e2', '5'), '2026-12-14T05:05:00Z', true))))),
  '{}'::text[], 'the end is deleted');
select is(pg_temp.queue(),
  (select array_agg(x order by x) from unnest(array[pg_temp.photo('e1', '1765690000000'),
                                                    pg_temp.photo('e2', '5')]) x),
  'a deleted end queues its file');

-- 3. Свой список и подтверждение.
create function pg_temp.as_user(p_key text, p_sql text) returns jsonb language plpgsql as $$
declare r jsonb;
begin
  perform tests.login(pg_temp.w(p_key));
  set local role authenticated;
  execute p_sql into r;
  reset role;
  return r;
end $$;
create function pg_temp.run(p_key text, p_sql text) returns void language plpgsql as $$
begin
  perform tests.login(pg_temp.w(p_key));
  set local role authenticated;
  execute p_sql;
  reset role;
end $$;
create function pg_temp.call(p_key text, p_sql text) returns text language sql as $$
  select format('select pg_temp.run(%L, %L)', p_key, p_sql)
$$;
select is(pg_temp.as_user('a',
  'select to_jsonb(array(select x from public.training_photo_purge_list() x order by x))'),
  to_jsonb(pg_temp.queue()), 'the owner lists his files');
select is(pg_temp.as_user('b', 'select to_jsonb(array(select public.training_photo_purge_list()))'),
  '[]'::jsonb, 'not someone else''s');
select lives_ok(pg_temp.call('a',
  format('select public.training_photo_purged(array[%L])', pg_temp.photo('e2', '5'))),
  'the owner confirms a deleted file');
select is(pg_temp.queue(), array[pg_temp.photo('e1', '1765690000000')], 'one left');

-- 4. Оператор: только файлы тех, кто войти не может.
select throws_ok(pg_temp.call('a', 'select public.operator_photo_purge_list()'),
  '42501', 'not_authorized', 'only the operator');
select is(pg_temp.as_user('op', 'select to_jsonb(array(select public.operator_photo_purge_list()))'),
  '[]'::jsonb, 'an active owner''s files are his own');
update auth.users set deleted_at = now() where id = pg_temp.w('a');
select is(pg_temp.as_user('op', 'select to_jsonb(array(select public.operator_photo_purge_list()))'),
  to_jsonb(array[pg_temp.photo('e1', '1765690000000')]), 'an anonymized owner''s files');
update auth.users set deleted_at = null where id = pg_temp.w('a');

-- 5. Хранилище: свою папку пишет, чужую — нет.
select lives_ok(pg_temp.call('a', format(
  'insert into storage.objects (bucket_id, name) values (%L, %L)',
  'training-photos', pg_temp.photo('e1', '7'))), 'own folder');
select throws_ok(pg_temp.call('b', format(
  'insert into storage.objects (bucket_id, name) values (%L, %L)',
  'training-photos', pg_temp.photo('e1', '8'))), '42501', null, 'not someone else''s folder');

select * from finish();
rollback;
