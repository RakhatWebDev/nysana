begin;
\ir _support/helpers.psql
select plan(17);

-- I4 (rulings-i4-i5.md): отзыв устройства удаляет его сессию Auth, но JWT
-- без состояния живёт до `exp`. Этим же токеном нельзя ни
-- зарегистрировать новое устройство, ни взять аренду: новое устройство —
-- только после нового входа с учётными данными (новой сессии).
do $$
begin
  perform tests.world();
  update public.tournament set timezone = 'Asia/Almaty', starts_on = current_date,
    ends_on = current_date + 2 where id = tests.wid('t');
  perform tests.put('other', tests.device(tests.wid('u_j1'))::text);
end $$;
insert into auth.sessions (id, user_id)
  values ('21111111-1111-4111-8111-111111111111', tests.wid('u_j1'));

do $$ begin perform tests.login(tests.wid('u_j1'), '21111111-1111-4111-8111-111111111111'); end $$;
set local role authenticated;
do $$
begin
  perform tests.put('dev', public.register_device('tablet-1', 'android')::text);
  perform public.start_work(tests.wid('t'), tests.val('dev')::uuid, '{"targets": [1]}', '0.1.0');
end $$;
reset role;

do $$ begin perform tests.login(tests.wid('u_director')); end $$;
set local role authenticated;
do $$ begin perform public.revoke_device(tests.val('dev')::uuid); end $$;
reset role;
select ok(not exists (select 1 from auth.sessions
                      where id = '21111111-1111-4111-8111-111111111111'),
  'sanity: revoking the device ended its session');

-- Тот же токен (тот же session_id) после отзыва.
do $$ begin perform tests.login(tests.wid('u_j1'), '21111111-1111-4111-8111-111111111111'); end $$;
set local role authenticated;
select throws_ok($$select public.register_device('tablet-2', 'android')$$,
  '42501', 'not_authorized',
  'the token of a deleted session cannot register a new device');
select throws_ok(format($f$select public.start_work(%L, %L, '{"targets": [1]}', '0.1.0')$f$,
    tests.wid('t'), tests.val('other')), '42501', 'not_authorized',
  'the token of a deleted session cannot start work, even on another device');
reset role;

-- Новый вход с учётными данными — новая сессия.
insert into auth.sessions (id, user_id)
  values ('22222222-2222-4222-8222-222222222222', tests.wid('u_j1'));
do $$ begin perform tests.login(tests.wid('u_j1'), '22222222-2222-4222-8222-222222222222'); end $$;
set local role authenticated;
select lives_ok($$select tests.put('dev3', public.register_device('tablet-3', 'android')::text)$$,
  'a fresh session registers a new device');
select lives_ok(format($f$select public.start_work(%L, %L, '{"targets": [1]}', '0.1.0')$f$,
    tests.wid('t'), tests.val('dev3')),
  'and starts work on it');
reset role;
select is((select session_id from public.device where id = tests.val('dev3')::uuid),
  '22222222-2222-4222-8222-222222222222'::uuid, 'the new device keeps the new session');

-- Токен без session_id (подменные токены тестов) не проверяется.
do $$ begin perform tests.login(tests.wid('u_j1')); end $$;
set local role authenticated;
select lives_ok($$select public.register_device('tablet-4', 'android')$$,
  'a token without a session_id claim is not checked');
reset role;

-- I5 (rulings-i4-i5.md): у устройства — открытый ключ подписи Ed25519;
-- проверяющий файл выгрузки получает его и владельца устройства только с
-- правом разбора карантина в турнире (или как оператор платформы).
do $$ begin perform tests.login(tests.wid('u_j1')); end $$;
set local role authenticated;
select lives_ok($$select tests.put('sdev', public.register_device('tablet-5', 'android',
    'AAECAwQFBgcICQoLDA0ODxAREhMUFRYXGBkaGxwdHh8=')::text)$$,
  'a device registers with its signing key');
select throws_ok($$select public.register_device('tablet-6', 'android', 'not-a-key')$$,
  '23514', null, 'a signing key must be base64 of 32 bytes');
select throws_ok($$select public.register_device('tablet-7', 'android',
    'AAECAwQFBgcICQoLDA0ODxAREhMUFRYXGBkaGxwdHh8fHw==')$$,
  '23514', null, 'a signing key of another length is refused');
select throws_ok($$select public.register_device('tablet-8', 'android', null)$$,
  '22023', 'signing_key_required', 'the signing key overload needs a key');
do $$ begin perform public.start_work(tests.wid('t'), tests.val('sdev')::uuid,
  '{"targets": [1]}', '0.1.0'); end $$;
reset role;
select is((select signing_public_key from public.device where id = tests.val('sdev')::uuid),
  'AAECAwQFBgcICQoLDA0ODxAREhMUFRYXGBkaGxwdHh8=', 'the key is stored with the device');

do $$ begin perform tests.login(tests.wid('u_hj')); end $$;
set local role authenticated;
select results_eq(
  format($f$select user_id, signing_public_key, revoked
            from public.device_signing_key(%L, %L)$f$, tests.wid('t'), tests.val('sdev')),
  format($f$values (%L::uuid, 'AAECAwQFBgcICQoLDA0ODxAREhMUFRYXGBkaGxwdHh8='::text, false)$f$,
    tests.wid('u_j1')),
  'the head judge gets the owner and key of a device that worked in the tournament');
select is_empty(
  format($f$select * from public.device_signing_key(%L, %L)$f$, tests.wid('t'), tests.val('other')::uuid),
  'a device with no lease in the tournament is not disclosed');
reset role;

do $$ begin perform tests.login(tests.wid('u_j2')); end $$;
set local role authenticated;
select throws_ok(format($f$select * from public.device_signing_key(%L, %L)$f$,
    tests.wid('t'), tests.val('sdev')), '42501', 'not_authorized',
  'a judge without quarantine.resolve gets nothing');
reset role;
set local role anon;
select throws_ok(format($f$select * from public.device_signing_key(%L, %L)$f$,
    tests.wid('t'), tests.val('sdev')), '42501', null, 'anon cannot call it');
reset role;

-- Отзыв не делает прежние подписи поддельными: ключ отдаётся с признаком.
do $$ begin perform tests.login(tests.wid('u_director')); end $$;
set local role authenticated;
do $$ begin perform public.revoke_device(tests.val('sdev')::uuid); end $$;
reset role;
do $$ begin perform tests.login(tests.wid('u_hj')); end $$;
set local role authenticated;
select is(
  (select revoked from public.device_signing_key(tests.wid('t'), tests.val('sdev')::uuid)),
  true, 'a revoked device still has its key, marked revoked');
reset role;

select * from finish();
rollback;
