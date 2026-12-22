begin;
\ir _support/helpers.psql
select plan(4);

-- Турнирный день, шаг 3 (20270104000100): сколько подходов квалификации
-- отстрелял лучник.
do $$
declare v_u uuid; i int;
begin
  perform tests.world();
  for i in 1..3 loop
    insert into public.result_unit (stage_id, tournament_id, kind, entry_id, seq)
    values (tests.wid('s1'), tests.wid('t'), 'end', tests.wid('e1'), i) returning id into v_u;
    -- Третий подход ещё не посчитан.
    if i < 3 then
      insert into public.proj_unit_score (unit_id, side, tournament_id, arrows, total,
                                          computed_at_seq, core_version)
      values (v_u, 1, tests.wid('t'), '[1, 1, 0]', 2, 1, '0.1.0');
    end if;
  end loop;
end $$;

set local role anon;
select is((select ends_shot from public.qualification_progress(tests.wid('t'))
           where entry_id = tests.wid('e1')), 2, 'two ends counted, the third not yet');
select is((select count(*)::int from public.qualification_progress(tests.wid('t'))), 1,
  'nobody else has shot');
reset role;

update public.tournament set visibility = 'private' where id = tests.wid('t');
set local role anon;
select is((select count(*)::int from public.qualification_progress(tests.wid('t'))), 0,
  'a private tournament shows nothing');
reset role;

select is((select value from public.platform_setting where key = 'schema_version'),
  '"4.48"'::jsonb, 'schema 4.48');

select * from finish();
rollback;
