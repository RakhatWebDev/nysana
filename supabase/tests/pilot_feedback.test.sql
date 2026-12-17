begin;
\ir _support/helpers.psql
select plan(25);

-- Обратная связь для пилота (20261222001400): сообщения о проблеме, падения,
-- анонимный счётчик экранов и раздел «Пилот» оператора.
create temp table w (k text primary key, v uuid) on commit drop;
grant all on w to authenticated, anon;
insert into w values
  ('a', tests.new_user('a')), ('op', tests.new_user('op')),
  ('i1', gen_random_uuid()), ('i2', gen_random_uuid()),
  ('r1', gen_random_uuid()), ('r2', gen_random_uuid()), ('r3', gen_random_uuid());
insert into public.platform_staff (user_id, role) select v, 'operator' from w where k = 'op';
create function pg_temp.w(p text) returns uuid language sql as $$ select v from w where k = p $$;

-- Маленький настоящий JPEG-заголовок и не картинка.
create function pg_temp.jpeg() returns text language sql as $$
  select encode('\xffd8ffe000104a464946'::bytea, 'base64') $$;

-- 1. Гость шлёт события: экраны — шаблоны маршрутов, события — snake_case;
-- кривые имена отбрасываются.
set local role anon;
select is(public.pilot_track(pg_temp.w('i1'), '0.1.0+1', 'android', jsonb_build_array(
  jsonb_build_object('kind', 'screen', 'name', '/training/s/:id', 'at', now()::text),
  jsonb_build_object('kind', 'screen', 'name', '/me'),
  jsonb_build_object('kind', 'event', 'name', 'training_finished'),
  jsonb_build_object('kind', 'event', 'name', 'Bad Name'),
  jsonb_build_object('kind', 'screen', 'name', 'no-slash'),
  jsonb_build_object('kind', 'other', 'name', '/x'))), 3, 'valid events stored');
select throws_ok(
  $$ select public.pilot_track(gen_random_uuid(), 'v 1', 'android', '[]') $$,
  '22023', 'pilot_invalid', 'version with a space is refused');
select throws_ok(
  $$ select public.pilot_track(gen_random_uuid(), '1', 'android',
       (select jsonb_agg(jsonb_build_object('kind', 'event', 'name', 'x'))
          from generate_series(1, 201))) $$,
  '22023', 'pilot_invalid', 'more than 200 events in one call');
reset role;

select is((select count(*) from nysana_private.pilot_event where install_id = pg_temp.w('i1')),
  3::bigint, 'three rows for the install');
select ok((select bool_and(at <= now() and at > now() - interval '8 days')
             from nysana_private.pilot_event), 'times are clamped');

-- 2. Время с телефона: из будущего — «сейчас», очень старое — 7 дней назад.
set local role anon;
select is(public.pilot_track(pg_temp.w('i2'), '1', 'web', jsonb_build_array(
  jsonb_build_object('kind', 'event', 'name', 'training_started', 'at', '2099-01-01T00:00:00Z'),
  jsonb_build_object('kind', 'event', 'name', 'training_started', 'at', '2000-01-01T00:00:00Z'),
  jsonb_build_object('kind', 'event', 'name', 'training_started', 'at', 'garbage'))),
  3, 'odd times still stored');
reset role;
select ok((select min(at) >= now() - interval '7 days' - interval '1 second'
             from nysana_private.pilot_event where install_id = pg_temp.w('i2')),
  'old time clamped to 7 days');

-- 3. Нет таблицы для клиентов: читать напрямую нельзя.
set local role authenticated;
select throws_ok($$ select * from nysana_private.pilot_event $$, '42501', null,
  'events are not readable directly');
reset role;

-- 4. Падения: группируются по типу и стеку без номеров колонок.
set local role anon;
select is(public.pilot_crash(pg_temp.w('i1'), '0.1.0+1', 'android', jsonb_build_array(
  jsonb_build_object('type', 'StateError', 'screen', '/training',
    'stack', E'#0 a (package:nysana/x.dart:10:5)\n#1 b (package:nysana/y.dart:2:1)'),
  jsonb_build_object('type', 'StateError', 'screen', '/me',
    'stack', E'#0 a (package:nysana/x.dart:12:7)\n#1 b (package:nysana/y.dart:3:1)'),
  jsonb_build_object('type', 'RangeError', 'stack', '#0 c (package:nysana/z.dart:1:1)'),
  jsonb_build_object('type', '', 'stack', 'x'))), 3, 'three crashes, empty type dropped');
reset role;

-- 5. Сообщение о проблеме: от вошедшего, со снимком; повтор того же id не
-- дублирует; не картинка — отказ.
select tests.login(pg_temp.w('a'));
set local role authenticated;
select lives_ok($$ select public.pilot_report(pg_temp.w('r1'), pg_temp.w('i1'),
  '  Не сохраняется серия  ', '/training/s/:id', '0.1.0+1', 'android', 'Pixel 7', pg_temp.jpeg()) $$,
  'report with a screenshot');
select lives_ok($$ select public.pilot_report(pg_temp.w('r1'), pg_temp.w('i1'),
  'Не сохраняется серия', '/training/s/:id', '0.1.0+1', 'android', 'Pixel 7', pg_temp.jpeg()) $$,
  'the same report again is a no-op');
select throws_ok($$ select public.pilot_report(gen_random_uuid(), pg_temp.w('i1'),
  'x', null, '1', 'android', null, encode('hello'::bytea, 'base64')) $$,
  '22023', 'pilot_invalid', 'a screenshot that is not an image');
select throws_ok($$ select public.pilot_report(gen_random_uuid(), pg_temp.w('i1'),
  '   ', null, '1', 'android', null) $$, '22023', 'pilot_invalid', 'empty text');
select throws_ok($$ select public.operator_pilot_reports() $$, '42501', 'not_authorized',
  'an archer cannot read reports');
reset role;
set local role anon;
select tests.logout();
select lives_ok($$ select public.pilot_report(pg_temp.w('r2'), pg_temp.w('i2'),
  'Гость: не открывается турнир', '/tournaments/:slug', '1', 'web', null) $$,
  'a guest may report too');
reset role;
select is((select count(*) from nysana_private.pilot_report), 2::bigint, 'two reports');
select is((select text from nysana_private.pilot_report where id = pg_temp.w('r1')),
  'Не сохраняется серия', 'text trimmed');

-- 6. Оператор: список, снимок, «разобрано», падения и неделя.
select tests.login(pg_temp.w('op'));
set local role authenticated;
select is((select jsonb_array_length(public.operator_pilot_reports())), 2, 'two open reports');
select ok((select r ->> 'nysana_no' like 'KZ-%' from jsonb_array_elements(public.operator_pilot_reports()) r
            where r ->> 'id' = pg_temp.w('r1')::text), 'report shows the Nysana number');
select is(public.operator_pilot_report_shot(pg_temp.w('r1')), pg_temp.jpeg(), 'screenshot back');
select lives_ok($$ select public.operator_pilot_resolve(pg_temp.w('r2'), true) $$, 'resolve');
select is(public.operator_pilot_open_count(), 1, 'one open left');
select is((select jsonb_agg(g -> 'count' order by g ->> 'error_type')
             from jsonb_array_elements(public.operator_pilot_errors()) g),
  '[1, 2]'::jsonb, 'crashes grouped by type and frames');
select is((select (w0 ->> 'active')::int * 10 + (w0 ->> 'trained')::int
             from jsonb_array_elements(public.operator_pilot_weekly()) w0
            where (w0 ->> 'week')::date = date_trunc('week', now() at time zone 'Asia/Almaty')::date),
  21, 'this week: two installs active, one trained');
reset role;

-- 7. Обезличивание удаляет сообщения человека вместе со снимком.
insert into nysana_private.anonymization_log (person_id, nysana_no, reason, operator_id)
select tests.person_of(pg_temp.w('a')),
       (select nysana_no from public.person where id = tests.person_of(pg_temp.w('a'))),
       'test', pg_temp.w('op');
select is((select count(*) from nysana_private.pilot_report_shot), 0::bigint,
  'anonymization removes the report and its screenshot');

select * from finish();
rollback;
