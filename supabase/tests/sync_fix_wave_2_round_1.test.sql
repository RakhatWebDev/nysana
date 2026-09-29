begin;
\ir _support/helpers.psql
select plan(9);

-- Ревью wave 2, пункт 1: устройство регистрируется в сессии s1, а на
-- каждом следующем входе клиент переиспользует его и берёт аренду уже в
-- сессии s2. Отзыв устройства должен завершить и s2 — иначе её живой
-- токен регистрирует новое устройство в обход отзыва (I4).
do $$
begin
  perform tests.world();
  update public.tournament set timezone = 'Asia/Almaty', starts_on = current_date,
    ends_on = current_date + 2 where id = tests.wid('t');
  perform tests.put('other', tests.device(tests.wid('u_j1'))::text);
end $$;
insert into auth.sessions (id, user_id) values
  ('31111111-1111-4111-8111-111111111111', tests.wid('u_j1')),
  ('32222222-2222-4222-8222-222222222222', tests.wid('u_j1'));

-- s1: первый вход, регистрация устройства.
do $$ begin perform tests.login(tests.wid('u_j1'), '31111111-1111-4111-8111-111111111111'); end $$;
set local role authenticated;
do $$ begin perform tests.put('dev', public.register_device('tablet-1', 'android',
  'AAECAwQFBgcICQoLDA0ODxAREhMUFRYXGBkaGxwdHh8=')::text); end $$;
reset role;

-- s2: следующий вход на том же устройстве — только аренда.
do $$ begin perform tests.login(tests.wid('u_j1'), '32222222-2222-4222-8222-222222222222'); end $$;
set local role authenticated;
do $$ begin perform public.start_work(tests.wid('t'), tests.val('dev')::uuid,
  '{"targets": [1]}', '0.1.0'); end $$;
reset role;

do $$ begin perform tests.login(tests.wid('u_director')); end $$;
set local role authenticated;
do $$ begin perform public.revoke_device(tests.val('dev')::uuid); end $$;
reset role;

select ok(not exists (select 1 from auth.sessions
                      where id = '31111111-1111-4111-8111-111111111111'),
  'revoking the device ends the session it was registered in');
select ok(not exists (select 1 from auth.sessions
                      where id = '32222222-2222-4222-8222-222222222222'),
  'revoking the device ends the later session it worked in');

do $$ begin perform tests.login(tests.wid('u_j1'), '32222222-2222-4222-8222-222222222222'); end $$;
set local role authenticated;
select throws_ok($$select public.register_device('tablet-2', 'android',
    'AAECAwQFBgcICQoLDA0ODxAREhMUFRYXGBkaGxwdHh8=')$$,
  '42501', 'not_authorized', 'the s2 token cannot register a new device');
select throws_ok(format($f$select public.start_work(%L, %L, '{"targets": [1]}', '0.1.0')$f$,
    tests.wid('t'), tests.val('other')), '42501', 'not_authorized',
  'the s2 token cannot start work on another device');
reset role;

set local role authenticated;
select throws_ok($$select * from public.device_session$$, '42501', null,
  'device_session is reachable only through the security-definer functions');
reset role;

-- Новые публичные функции: явные права, anon — нет.
select ok(has_function_privilege('authenticated',
  'public.device_signing_key(uuid, uuid)', 'execute'), 'authenticated may verify export keys');
select ok(not has_function_privilege('anon',
  'public.device_signing_key(uuid, uuid)', 'execute'), 'anon may not');
select ok(has_function_privilege('authenticated',
  'public.register_device(text, public.device_platform, text)', 'execute'),
  'authenticated may register a device with a signing key');
select ok(not has_function_privilege('anon',
  'public.register_device(text, public.device_platform, text)', 'execute'), 'anon may not');

select * from finish();
rollback;
