begin;
\ir _support/helpers.psql
select plan(14);

-- Турнирный день, шаг 1 (20270103000100): program_formats и match_preview.
-- Два публичных турнира: a (прошлый) и b (текущий). Люди b1, b2 — дубли
-- людей a1, a2, слитые в них: личные встречи и трофеи ищутся по дереву.
do $$
declare v_m uuid; v_op uuid;
begin
  perform tests.world('a');
  perform tests.world('b');
  update public.tournament set settings = settings || '{"results_publication": "organizer"}',
                               starts_on = current_date - 100, ends_on = current_date - 98
    where id = tests.wid('t', 'a');
  update public.tournament set settings = settings || '{"results_publication": "organizer"}'
    where id = tests.wid('t', 'b');
  update public.person set merged_into = tests.wid('p1', 'a') where id = tests.wid('p1', 'b');
  update public.person set merged_into = tests.wid('p2', 'a') where id = tests.wid('p2', 'b');
  update public.tournament_discipline set params = '{"stages": [
      {"format": "qualification.ends@1", "params": {"ends": 7, "arrows_per_end": 9, "arrow_values": [0, 1]}},
      {"format": "bracket.single_elimination@1", "params": {"match": {"params":
        {"rounds": 3, "arrows_per_round": 9, "arrow_values": [0, 1]}}}}]}'
    where id = tests.wid('td', 'b');

  -- Прошлый турнир: a1 выиграл у a2 финал, a2 — серебро, a1 — золото.
  insert into public.match (stage_id, tournament_id, kind, round, position)
  values (tests.wid('s2', 'a'), tests.wid('t', 'a'), 'main', 1, 1) returning id into v_m;
  insert into public.proj_match (match_id, tournament_id, entry1, entry2, state, status,
                                 winner_entry, computed_at_seq, core_version)
  values (v_m, tests.wid('t', 'a'), tests.wid('e1', 'a'), tests.wid('e2', 'a'), '{}', 'decided',
          tests.wid('e1', 'a'), 1, '0.1.0');
  insert into public.proj_final_ranking (competition_id, entry_id, tournament_id, org_id, place,
                                         computed_at_seq, core_version)
  values (tests.wid('comp', 'a'), tests.wid('e1', 'a'), tests.wid('t', 'a'), tests.wid('org', 'a'), 1, 1, '0.1.0'),
         (tests.wid('comp', 'a'), tests.wid('e2', 'a'), tests.wid('t', 'a'), tests.wid('org', 'a'), 2, 1, '0.1.0');

  -- Текущий турнир: b1 — b2 ещё не начат; b3 — b4 тоже, имя b4 скрыто.
  insert into public.match (stage_id, tournament_id, kind, round, position)
  values (tests.wid('s2', 'b'), tests.wid('t', 'b'), 'main', 1, 1) returning id into v_m;
  insert into public.proj_match (match_id, tournament_id, entry1, entry2, state, status,
                                 computed_at_seq, core_version)
  values (v_m, tests.wid('t', 'b'), tests.wid('e1', 'b'), tests.wid('e2', 'b'), '{}', 'pending', 1, '0.1.0');
  perform tests.put('m12', v_m::text);
  insert into public.match (stage_id, tournament_id, kind, round, position)
  values (tests.wid('s2', 'b'), tests.wid('t', 'b'), 'main', 1, 2) returning id into v_m;
  insert into public.proj_match (match_id, tournament_id, entry1, entry2, state, status,
                                 computed_at_seq, core_version)
  values (v_m, tests.wid('t', 'b'), tests.wid('e3', 'b'), tests.wid('e4', 'b'), '{}', 'pending', 1, '0.1.0');
  perform tests.put('m34', v_m::text);
  v_op := tests.new_user('operator');
  insert into nysana_private.name_hide (person_id, hidden_by) values (tests.wid('p4', 'b'), v_op);
end $$;

set local role anon;
select is((select row(qual_ends, qual_arrows, match_rounds, match_arrows, arrow_max)::text
           from public.program_formats(tests.wid('t', 'b'))),
  '(7,9,3,9,1)', 'the format of a programme from the discipline params');
select is((select row(qual_ends, arrow_max)::text from public.program_formats(tests.wid('t', 'a'))),
  '(,)', 'no params, nulls');

select is((public.match_preview(tests.val('m12')::uuid) -> 'h2h' ->> 'played')::int, 1,
  'they met once before, found through the merge tree');
select is((public.match_preview(tests.val('m12')::uuid) -> 'h2h' ->> 'won1')::int, 1,
  'side 1 won it');
select is(public.match_preview(tests.val('m12')::uuid) -> 'h2h' -> 'last' ->> 'winner_side', '1',
  'the last meeting and its winner');
select is(jsonb_array_length(public.match_preview(tests.val('m12')::uuid) -> 'side1' -> 'trophies'), 1,
  'side 1 has the gold of the past tournament');
select is(public.match_preview(tests.val('m12')::uuid) -> 'side2' -> 'trophies' -> 0 ->> 'place', '2',
  'side 2 has the silver');
select is((public.match_preview(tests.val('m34')::uuid) -> 'h2h' ->> 'played')::int, 0,
  'a hidden name: no meetings');
select is(jsonb_array_length(public.match_preview(tests.val('m34')::uuid) -> 'side2' -> 'trophies'), 0,
  'a hidden name: no trophies');
select is(public.match_preview(gen_random_uuid()), null, 'unknown match');
reset role;

-- Трофеи текущего турнира на карточке не показываются.
insert into public.proj_final_ranking (competition_id, entry_id, tournament_id, org_id, place,
                                       computed_at_seq, core_version)
values (tests.wid('comp', 'b'), tests.wid('e1', 'b'), tests.wid('t', 'b'), tests.wid('org', 'b'), 3, 1, '0.1.0');
set local role anon;
select is(jsonb_array_length(public.match_preview(tests.val('m12')::uuid) -> 'side1' -> 'trophies'), 1,
  'this tournament''s medal is left out');
reset role;

-- Без основания организатора и без согласия имя скрыто: ничего.
update public.tournament set settings = settings - 'results_publication' where id = tests.wid('t', 'b');
set local role anon;
select is((public.match_preview(tests.val('m12')::uuid) -> 'h2h' ->> 'played')::int, 0,
  'names not published: no meetings');
reset role;

-- Непубличный турнир: ни формата, ни карточки.
update public.tournament set visibility = 'private' where id = tests.wid('t', 'b');
set local role anon;
select is((select count(*)::int from public.program_formats(tests.wid('t', 'b'))), 0,
  'a private tournament has no formats');
select is(public.match_preview(tests.val('m12')::uuid), null, 'nor a match card');
reset role;

select * from finish();
rollback;
