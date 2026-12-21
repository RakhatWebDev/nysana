begin;
\ir _support/helpers.psql
select plan(11);

do $$
begin
  perform tests.world();
  perform tests.world('b');
  update public.tournament set visibility = 'private' where id = tests.wid('t','b');
  insert into public.proj_final_ranking
    (competition_id, entry_id, tournament_id, org_id, place, computed_at_seq, core_version)
  select tests.wid('comp',w), tests.wid('e'||i,w), tests.wid('t',w),
         tests.wid('org',w), i, 1, 'test'
    from (values ('a',1),('a',2),('b',1)) v(w,i);
  insert into public.proj_standing
    (stage_id, entry_id, tournament_id, org_id, rank, total, computed_at_seq, core_version)
  values (tests.wid('s1'),tests.wid('e1'),tests.wid('t'),tests.wid('org'),1,42,1,'test');
  -- Privacy fixture: even if named publication would otherwise be allowed,
  -- a direct hide always wins in public_entry.display.
  insert into nysana_private.name_hide(person_id,hidden_by)
    values (tests.wid('p1'), tests.wid('u_none'));
  perform tests.login(tests.wid('u_none'));
end $$;

select ok(not has_function_privilege('anon','public.published_program_protocol(uuid,uuid)','EXECUTE'),
 'anon cannot invoke the export RPC');
set local role authenticated;
select is(public.published_program_protocol(tests.wid('t'),tests.wid('comp')),null::jsonb,
 'preliminary final ranking is not exportable');
reset role;

update public.stage set lifecycle = 'published' where id = tests.wid('s1');
update public.stage set lifecycle = 'certified' where id = tests.wid('s2');
set local role authenticated;
select is(public.published_program_protocol(tests.wid('t'),tests.wid('comp')),null::jsonb,
 'certified but unpublished elimination is not exportable');
reset role;
update public.stage set lifecycle = 'published'
 where id in (tests.wid('s2'), tests.wid('s1','b'), tests.wid('s2','b'));
set local role authenticated;
select is((public.published_program_protocol(tests.wid('t'),tests.wid('comp'))->>'schema_version')::int,1,
 'published programme exposes a versioned snapshot');
select is(jsonb_array_length(public.published_program_protocol(tests.wid('t'),tests.wid('comp'))->'final_rows'),2,
 'only the selected programme final ranking is exported');
select is((public.published_program_protocol(tests.wid('t'),tests.wid('comp'))#>>'{final_rows,0,place}')::int,1,
 'places are ordered, not recomputed');
select is((public.published_program_protocol(tests.wid('t'),tests.wid('comp'))#>>'{standings,0,total}')::int,42,
 'qualification points come from the projection');
select is(public.published_program_protocol(tests.wid('t'),tests.wid('comp'))#>'{final_rows,0,display,placeholder}','true'::jsonb,
 'hidden participant stays hidden');
select ok(not ((public.published_program_protocol(tests.wid('t'),tests.wid('comp'))#>'{final_rows,0}') ? 'entry_id'),
 'internal entry identifiers are omitted from rows');
select is(public.published_program_protocol(tests.wid('t','b'),tests.wid('comp','b')),null::jsonb,
 'private tournament not exportable despite published stages');
select is(public.published_program_protocol(tests.wid('t'),tests.wid('comp','b')),null::jsonb,
 'mismatched tournament and competition not exportable');
reset role;

select * from finish();
rollback;
