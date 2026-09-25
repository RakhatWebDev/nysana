begin;
\ir _support/helpers.psql
select plan(10);

-- G1 = tb:0,1 (e1,e2): первая жеребьёвка, повтор без полномочия, повтор с ним,
-- protocol того же G1 не задет.
-- G2 = tb:2,3 (e3,e4): жеребьёвка, аннулирование (score.voided уровня этапа,
-- с полномочием), новая жеребьёвка после аннулирования — снова как первая.
do $$
begin
  perform tests.world();
  perform tests.force_start(tests.wid('s1'));
  insert into public.proj_standing
    (stage_id, entry_id, tournament_id, rank, tie_group, computed_at_seq, core_version)
  values (tests.wid('s1'), tests.wid('e1'), tests.wid('t'), 1, 'tb:0,1', 0, 'test'),
         (tests.wid('s1'), tests.wid('e2'), tests.wid('t'), 1, 'tb:0,1', 0, 'test'),
         (tests.wid('s1'), tests.wid('e3'), tests.wid('t'), 3, 'tb:2,3', 0, 'test'),
         (tests.wid('s1'), tests.wid('e4'), tests.wid('t'), 3, 'tb:2,3', 0, 'test');
end $$;

do $$ begin perform tests.login(tests.wid('u_hj')); end $$;
set local role authenticated;

-- первая жеребьёвка G1 — как первая, без полномочия
select tests.put('d1', public.draw_lots(tests.wid('s1'), array['tb:0,1'])::text);
select is(tests.val('d1')::jsonb ->> 'status', 'accepted', 'first draw of group G is accepted');

-- повторная жеребьёвка G1 без authority_ref — отклонена
select tests.put('d1b', public.draw_lots(tests.wid('s1'), array['tb:0,1'])::text);
select is(tests.val('d1b')::jsonb ->> 'status', 'rejected',
  'a second draw of the same group via draw_lots is rejected');
select is(tests.val('d1b')::jsonb ->> 'reason', 'redraw_requires_authority',
  'the rejection reason is redraw_requires_authority');

-- повторная жеребьёвка G1 с authority_ref — принята (значение не проверяется
-- цепочкой полномочий, только его наличие — решение владельца дословно)
select tests.put('d1c',
  public.draw_lots(tests.wid('s1'), array['tb:0,1'], gen_random_uuid())::text);
select is(tests.val('d1c')::jsonb ->> 'status', 'accepted',
  'a redraw of G carrying a non-null authority_ref is accepted');

-- tie.resolved(protocol) той же уже разыгранной группы не задет проверкой
select is(tests.sub(tests.ev('tie.resolved', jsonb_build_object('groups', jsonb_build_array(
    jsonb_build_object('group_key', 'tb:0,1', 'members',
      jsonb_build_array(tests.wid('e1'), tests.wid('e2')),
      'order', jsonb_build_array(tests.wid('e2'), tests.wid('e1')), 'method', 'protocol',
      'reason_code', 'protocol_rule'))),
    jsonb_build_object('stage_id', tests.wid('s1')))),
  'accepted', 'a protocol-method tie.resolved of an already drawn G is unaffected');

-- G2: жеребьёвка, аннулирование с полномочием, новая жеребьёвка — как первая
select tests.put('d2', public.draw_lots(tests.wid('s1'), array['tb:2,3'])::text);
select is(tests.val('d2')::jsonb ->> 'status', 'accepted', 'first draw of group G2 is accepted');

reset role;
-- решение окончательной инстанции для authority_ok — вставлено напрямую
-- (nysana_private.admitted, тип из списка authority_ok), не через полный
-- разбор карантина: тестируем только само аннулирование жребия
select tests.put('auth', tests.raw_event('quarantine.resolved', tests.wid('s1'),
  '{"stage_id": null, "level": "tournament"}'::jsonb)::text);

set local role authenticated;
select is(tests.sub(tests.ev('score.voided', '{"reason_code": "redraw_correction"}',
    jsonb_build_object('stage_id', tests.wid('s1'),
      'supersedes_event_id', tests.val('d2')::jsonb ->> 'event_id',
      'authority_ref', tests.val('auth')))),
  'accepted', 'a stage-level score.voided of the G2 draw, with authority, is accepted');

select tests.put('d2b', public.draw_lots(tests.wid('s1'), array['tb:2,3'])::text);
select is(tests.val('d2b')::jsonb ->> 'status', 'accepted',
  'after the annulment, a new draw of G2 is accepted like a first one');

reset role;
select is((select count(*)::int from public.draw_ticket), 0,
  'draw_lots never leaves a ticket behind, accepted or rejected');

set local role authenticated;
select throws_ok(
  format('select public.events_since(%L, %L)', tests.wid('t'), '99999999999999999999999'),
  '22023', 'invalid_cursor', 'an out-of-range p_after_tx also raises 22023');

select * from finish();
rollback;
