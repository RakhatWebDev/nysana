begin;
\ir _support/helpers.psql
select plan(20);

-- «Уроки» (20270105000100): видео-ссылки на казахском и русском, пишет
-- оператор, читают все.
create temp table w (k text primary key, v uuid) on commit drop;
grant all on w to authenticated, anon;
insert into w values ('a', tests.new_user('a')), ('op', tests.new_user('op'));
insert into public.platform_staff (user_id, role) select v, 'operator' from w where k = 'op';
create function pg_temp.w(p text) returns uuid language sql as $$ select v from w where k = p $$;
create temp table ids (k text primary key, v bigint) on commit drop;
grant all on ids to authenticated, anon;
create function pg_temp.id(p text) returns bigint language sql as $$ select v from ids where k = p $$;

-- 1. Лучник не пишет и не видит список оператора.
select tests.login(pg_temp.w('a'));
set local role authenticated;
select throws_ok($$ select public.operator_lesson_save(null, 'beginner', 'Садақ', null,
  null, null, 'https://youtu.be/abc', null, 5, true) $$, '42501', 'not_authorized',
  'an archer cannot add a lesson');
select throws_ok($$ select public.operator_lessons() $$, '42501', 'not_authorized',
  'an archer cannot list drafts');
select throws_ok($$ select * from nysana_private.lesson $$, '42501', null,
  'the table is not readable directly');
reset role;

-- 2. Оператор добавляет уроки.
select tests.login(pg_temp.w('op'));
set local role authenticated;
insert into ids values
  ('l1', public.operator_lesson_save(null, 'beginner', 'Алғашқы садақ', 'Первый лук',
     'Қалай таңдау керек', '  ', 'https://www.youtube.com/watch?v=abc', 'https://youtu.be/def', 7, true)),
  ('l2', public.operator_lesson_save(null, 'beginner', null, 'Как надеть тетиву',
     null, null, null, 'https://www.instagram.com/reel/xyz/', null, true)),
  ('l3', public.operator_lesson_save(null, 'technique', 'Сақина ұстау', null,
     null, null, 'https://www.tiktok.com/@nysana/video/1', null, 3, false)),
  ('l0', public.operator_lesson_save(null, 'gear', 'Жебе', 'Стрелы',
     null, null, 'https://m.youtube.com/watch?v=q', null, null, true));
select is((select count(*) from ids), 4::bigint, 'four lessons saved');

select throws_ok($$ select public.operator_lesson_save(null, 'beginner', 'X', null,
  null, null, 'http://youtu.be/abc', null, null, true) $$, '22023', 'lesson_url', 'http refused');
select throws_ok($$ select public.operator_lesson_save(null, 'beginner', 'X', null,
  null, null, 'https://evil.example/youtube.com/x', null, null, true) $$, '22023', 'lesson_url',
  'another host refused');
select throws_ok($$ select public.operator_lesson_save(null, 'beginner', 'X', null,
  null, null, 'https://user@youtube.com/x', null, null, true) $$, '22023', 'lesson_url',
  'userinfo refused');
select throws_ok($$ select public.operator_lesson_save(null, 'beginner', 'X', null,
  null, null, null, '  ', null, true) $$, '22023', 'lesson_url', 'no link at all');
select throws_ok($$ select public.operator_lesson_save(null, 'beginner', ' ', '', null, null,
  'https://youtu.be/a', null, null, true) $$, '22023', 'lesson_invalid', 'no title');
select throws_ok($$ select public.operator_lesson_save(null, 'dance', 'X', null, null, null,
  'https://youtu.be/a', null, null, true) $$, '22023', 'lesson_invalid', 'unknown topic');
reset role;

-- 3. Гость видит только опубликованные, темы по порядку; пустое описание — нет.
set local role anon;
select tests.logout();
select is((select jsonb_agg(x -> 'id' order by o) from jsonb_array_elements(public.lessons())
             with ordinality t(x, o)),
  jsonb_build_array(pg_temp.id('l1'), pg_temp.id('l2'), pg_temp.id('l0')),
  'published lessons: beginner first, then gear; the hidden one is not there');
select ok(not (public.lessons() -> 0 ? 'description_ru'), 'blank description is dropped');
select ok(not (public.lessons() -> 0 ? 'published'), 'the public list has no draft flag');
reset role;

-- 4. Порядок внутри темы, правка, удаление.
select tests.login(pg_temp.w('op'));
set local role authenticated;
select lives_ok($$ select public.operator_lesson_move(pg_temp.id('l2'), true) $$, 'move up');
select is((select jsonb_agg(x -> 'id' order by o) from jsonb_array_elements(public.lessons())
             with ordinality t(x, o) where x ->> 'topic' = 'beginner'),
  jsonb_build_array(pg_temp.id('l2'), pg_temp.id('l1')), 'the bowstring lesson is first now');
select lives_ok($$ select public.operator_lesson_move(pg_temp.id('l2'), true) $$,
  'moving the first one up does nothing');
select is(public.operator_lesson_save(pg_temp.id('l3'), 'technique', 'Сақина ұстау', 'Хват кольцом',
  null, null, 'https://www.tiktok.com/@nysana/video/1', null, 3, true), pg_temp.id('l3'),
  'edit keeps the id');
select is(jsonb_array_length(public.lessons()), 4, 'published after the edit');
select is((select (x ->> 'opens_30d')::int from jsonb_array_elements(public.operator_lessons()) x
            where (x ->> 'id')::bigint = pg_temp.id('l3')), 0, 'operator sees the open counter');
select lives_ok($$ select public.operator_lesson_delete(pg_temp.id('l0')) $$, 'delete');
reset role;

select * from finish();
rollback;
