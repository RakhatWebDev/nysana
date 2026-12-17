begin;
\ir _support/helpers.psql
select plan(9);

-- Медиа-помощник, шаг 1 (20270108000100): время подходов для списка
-- моментов. Журнал пишем в обход приёма (tests.raw_event).
do $$
declare v_op uuid; v_m uuid; v_r1 uuid; v_r2 uuid; v_so uuid; v_end uuid;
begin
  perform tests.world('a');
  v_op := tests.new_user('operator');
  insert into public.platform_staff (user_id, role) values (v_op, 'operator');
  perform tests.put('op', v_op::text);

  insert into public.match (stage_id, tournament_id, kind, round, position)
  values (tests.wid('s2'), tests.wid('t'), 'main', 1, 1) returning id into v_m;
  perform tests.put('m', v_m::text);
  insert into public.result_unit (stage_id, tournament_id, kind, match_id, seq)
  values (tests.wid('s2'), tests.wid('t'), 'round', v_m, 1) returning id into v_r1;
  insert into public.result_unit (stage_id, tournament_id, kind, match_id, seq)
  values (tests.wid('s2'), tests.wid('t'), 'round', v_m, 2) returning id into v_r2;
  insert into public.result_unit (stage_id, tournament_id, kind, match_id, seq)
  values (tests.wid('s2'), tests.wid('t'), 'shootoff', v_m, 1) returning id into v_so;
  insert into public.result_unit (stage_id, tournament_id, kind, entry_id, seq)
  values (tests.wid('s1'), tests.wid('t'), 'end', tests.wid('e1'), 1) returning id into v_end;

  -- Asia/Almaty: UTC+5. Раунд 1 — две записи, раунд 2 — одна и отклонённая
  -- позже, перестрелка — одна; аннулирование не считается.
  perform tests.raw_event('score.entered', tests.wid('s2'), jsonb_build_object(
    'unit_id', v_r1, 'level', 'unit', 'effective_at', '2027-01-28T09:10:00Z'));
  perform tests.raw_event('score.entered', tests.wid('s2'), jsonb_build_object(
    'unit_id', v_r1, 'level', 'unit', 'effective_at', '2027-01-28T09:12:30Z'));
  perform tests.raw_event('score.entered', tests.wid('s2'), jsonb_build_object(
    'unit_id', v_r2, 'level', 'unit', 'effective_at', '2027-01-28T09:15:00Z'));
  perform tests.raw_event('score.entered', tests.wid('s2'), jsonb_build_object(
    'unit_id', v_r2, 'level', 'unit', 'effective_at', '2027-01-28T09:40:00Z',
    'ingest_status', 'rejected'));
  perform tests.raw_event('score.voided', tests.wid('s2'), jsonb_build_object(
    'unit_id', v_r2, 'level', 'unit', 'effective_at', '2027-01-28T09:41:00Z'));
  perform tests.raw_event('score.entered', tests.wid('s2'), jsonb_build_object(
    'unit_id', v_so, 'level', 'unit', 'effective_at', '2027-01-28T09:18:00Z'));
  perform tests.raw_event('score.entered', tests.wid('s1'), jsonb_build_object(
    'unit_id', v_end, 'level', 'unit', 'effective_at', '2027-01-28T05:00:00Z'));
end $$;

-- Не оператор — отказ.
do $$ begin perform tests.login(tests.wid('u_none')); end $$;
set local role authenticated;
select throws_ok(format('select public.operator_media_feed(%L)', tests.wid('t')),
  '42501', 'not_authorized', 'only the operator');
reset role;

do $$ begin perform tests.login(tests.val('op')::uuid); end $$;
set local role authenticated;
select tests.put('feed', public.operator_media_feed(tests.wid('t'))::text);
reset role;

select is(tests.val('feed')::jsonb ->> 'timezone', 'Asia/Almaty', 'the timezone');
select is(jsonb_array_length(tests.val('feed')::jsonb -> 'units'), 3,
  'two rounds and a shoot-off');
select is((select u from jsonb_array_elements(tests.val('feed')::jsonb -> 'units') u
           where u ->> 'kind' = 'round' and (u ->> 'seq')::int = 1),
  jsonb_build_object('match_id', tests.val('m'), 'kind', 'round', 'seq', 1,
    'first_at', '2027-01-28T14:10:00', 'last_at', '2027-01-28T14:12:30'),
  'round 1: first and last entry in local time');
select is((select u ->> 'last_at' from jsonb_array_elements(tests.val('feed')::jsonb -> 'units') u
           where u ->> 'kind' = 'round' and (u ->> 'seq')::int = 2),
  '2027-01-28T14:15:00', 'rejected and voided events do not count');
select is((select u ->> 'last_at' from jsonb_array_elements(tests.val('feed')::jsonb -> 'units') u
           where u ->> 'kind' = 'shootoff'),
  '2027-01-28T14:18:00', 'the shoot-off');
select is(tests.val('feed')::jsonb -> 'qualification',
  jsonb_build_array(jsonb_build_object('entry_id', tests.wid('e1'), 'ends', 1,
    'last_at', '2027-01-28T10:00:00')),
  'qualification: the last end of each archer');
select is(tests.val('feed')::jsonb -> 'records', '[]'::jsonb, 'no records here');

select is((select value from public.platform_setting where key = 'schema_version'),
  '"4.43"'::jsonb, 'schema 4.43');

select * from finish();
rollback;
