begin;
\ir _support/helpers.psql
select plan(16);

-- Тренер (20261228000200, T21): ученик открывает тренировки тренерам
-- клуба, тренер видит их (без заметок, пока ученик их не открыл) и даёт
-- задания. Всё через функции.
create temp table w (k text primary key, v uuid) on commit drop;
grant all on w to authenticated, anon;
insert into w values
  ('coach', tests.new_user('coach')), ('s', tests.new_user('s')),
  ('o', tests.new_user('o')), ('x', tests.new_user('x')),
  ('club', gen_random_uuid()), ('sess', gen_random_uuid()), ('blk', gen_random_uuid()),
  ('task', gen_random_uuid()), ('task2', gen_random_uuid());
create function pg_temp.w(p text) returns uuid language sql as $$ select v from w where k = p $$;

insert into public.club (id, name, city, join_code, created_by)
  values (pg_temp.w('club'), 'Жебе', 'Алматы', 'COACH2', pg_temp.w('coach'));
insert into public.club_member (club_id, user_id, roles, status) values
  (pg_temp.w('club'), pg_temp.w('coach'), '{head,coach}', 'active'),
  (pg_temp.w('club'), pg_temp.w('s'), '{}', 'active'),
  (pg_temp.w('club'), pg_temp.w('o'), '{}', 'active');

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
create function pg_temp.err(p_user text, p_sql text) returns text language sql as $$
  select pg_temp.as_user(p_user, p_sql) ->> 'error'
$$;
create function pg_temp.pulled_session(p_user text) returns jsonb language sql as $$
  select x -> 'row' from jsonb_array_elements(pg_temp.as_user(p_user, format(
    $q$select public.coach_student_pull(%L, %L, 0, 1000) as r$q$,
    pg_temp.w('club'), pg_temp.w('s'))) -> 'r' -> 'rows') x
   where x ->> 'table' = 'sessions'
$$;
create function pg_temp.task(p_id text, p_kind text, p_extra jsonb) returns jsonb language sql as $$
  select jsonb_build_object('id', pg_temp.w(p_id), 'club_id', pg_temp.w('club'),
    'student_id', pg_temp.w('s'), 'kind', p_kind,
    'starts_on', '2026-12-17', 'due_on', '2026-12-24') || p_extra
$$;

-- Тренировка ученика с заметкой.
select is(pg_temp.as_user('s', format($$select public.training_push(%L::jsonb) -> 'rejected' as r$$,
  jsonb_build_object(
    'sessions', jsonb_build_array(jsonb_build_object('id', pg_temp.w('sess'),
      'started_at', '2026-12-17T05:00:00Z', 'note', 'Болело плечо',
      'client_updated_at', '2026-12-17T05:00:00Z')),
    'blocks', jsonb_build_array(jsonb_build_object('id', pg_temp.w('blk'),
      'session_id', pg_temp.w('sess'), 'position', 1, 'kind', 'ends',
      'discipline_key', 'jamby', 'distance_m', 30, 'scoring', 'hits',
      'arrows_per_end', 5, 'planned_ends', 5,
      'client_updated_at', '2026-12-17T05:00:00Z'))))) -> 'r',
  '[]'::jsonb, 'the student records a training with a note');

-- 1. Пока не открыл — тренер не видит.
select is(pg_temp.err('coach', format($$select public.coach_student_pull(%L, %L) as r$$,
  pg_temp.w('club'), pg_temp.w('s'))), 'coach_not_shared', 'closed by default');

select is(pg_temp.err('s', format($$select public.coach_share_set(%L, true, false) as r$$,
  pg_temp.w('club'))), null, 'the student shows trainings to the coaches');
select is(pg_temp.as_user('s', $$select count(*)::int as n from public.my_coach_shares()$$) ->> 'n',
  '1', 'the student sees the share');

select is(pg_temp.as_user('coach', format($$select array_agg(user_id) as ids from public.coach_students(%L)$$,
  pg_temp.w('club'))) -> 'ids', jsonb_build_array(pg_temp.w('s')),
  'the coach lists only students who share');
select is(pg_temp.err('o', format($$select * from public.coach_students(%L)$$, pg_temp.w('club'))),
  'club_not_coach', 'a member without the coach role cannot list students');
select is(pg_temp.err('x', format($$select public.coach_student_pull(%L, %L) as r$$,
  pg_temp.w('club'), pg_temp.w('s'))), 'club_not_coach', 'an outsider cannot read');

-- 2. Без «и мои заметки» — без заметки; с ней — с заметкой.
select ok(pg_temp.pulled_session('coach') is not null
  and not (pg_temp.pulled_session('coach') ? 'note'), 'the coach sees the training without the note');
select pg_temp.as_user('s', format($$select public.coach_share_set(%L, true, true) as r$$, pg_temp.w('club')));
select is(pg_temp.pulled_session('coach') ->> 'note', 'Болело плечо', 'with notes opened the note shows');

-- 3. Задания.
select is(pg_temp.as_user('coach', format($$select public.coach_task_save(%L::jsonb) as id$$,
  pg_temp.task('task', 'volume', '{"arrows": 300, "comment": "Спокойно"}'))) ->> 'id',
  pg_temp.w('task')::text, 'the coach gives a volume task');
select is(pg_temp.err('coach', format($$select public.coach_task_save(%L::jsonb) as id$$,
  pg_temp.task('task2', 'result', '{"arrows": 60}'))), 'coach_task_invalid',
  'a result task needs a target and a percent');
select is(pg_temp.err('o', format($$select public.coach_task_save(%L::jsonb) as id$$,
  pg_temp.task('task2', 'free', '{"title": "Растяжка"}'))), 'club_not_coach',
  'a member without the coach role cannot give tasks');

select is(pg_temp.as_user('s', $$select array_agg(t ->> 'kind') as k from public.my_coach_tasks() t$$) -> 'k',
  '["volume"]'::jsonb, 'the student sees the task');
select pg_temp.as_user('s', format($$select public.coach_task_done(%L, true) as r$$, pg_temp.w('task')));
select ok((select done_at is not null from public.coach_task where id = pg_temp.w('task')),
  'the student marks it done');

-- 4. Ушёл из клуба — доступ закрыт.
update public.club_member set status = 'left' where club_id = pg_temp.w('club') and user_id = pg_temp.w('s');
select is(pg_temp.err('coach', format($$select public.coach_student_pull(%L, %L) as r$$,
  pg_temp.w('club'), pg_temp.w('s'))), 'coach_not_shared', 'leaving the club closes the access');

-- 5. Обезличивание удаляет задания.
update auth.users set deleted_at = now() where id = pg_temp.w('s');
select is((select count(*)::int from public.coach_task where student_id = pg_temp.w('s')), 0,
  'anonymization removes the tasks');

select * from finish();
rollback;
