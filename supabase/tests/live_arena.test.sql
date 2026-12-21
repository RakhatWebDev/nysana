begin;
\ir _support/helpers.psql
select plan(15);

do $$
begin
  perform tests.world();
  perform tests.world('b');
  update public.tournament set visibility = 'private' where id = tests.wid('t','b');
  insert into public.broadcast_state (tournament_id, org_id, program)
    values (tests.wid('t'),tests.wid('org'),'{"existing_config": true}'),
           (tests.wid('t','b'),tests.wid('org','b'),'{"arena_video_url":"https://youtu.be/abcdefghijk"}');
  perform tests.login(tests.wid('u_director'));
end $$;

select ok(not has_function_privilege('anon','public.arena_video_save(uuid,text)','EXECUTE'),
  'guest cannot configure public link');
set local role authenticated;
select is(public.arena_video_settings(tests.wid('t'))->>'url', null::text,
  'existing unrelated broadcast configuration is not exposed');
select is(public.arena_video_save(tests.wid('t'),'https://youtu.be/abcdefghijk')->>'url',
  'https://www.youtube.com/watch?v=abcdefghijk', 'director can set a canonical link');
select throws_ok(format('select public.arena_video_save(%L,%L)',tests.wid('t'),
  'https://www.youtube.com.evil.test/watch?v=abcdefghijk'),
  '22023','invalid_video_url','reject deceptive host');
select throws_ok(format('select public.arena_video_save(%L,%L)',tests.wid('t'),
  'https://www.youtube.com/watch?v=abcdefghijk&secret=x'),
  '22023','invalid_video_url','reject extra parameters');
select throws_ok(format('select public.arena_video_save(%L,%L)',tests.wid('t','b'),
  'https://youtu.be/abcdefghijk'),'42501','not_authorized','reject cross-tournament mutation');
reset role;
select is((select program->>'existing_config' from public.broadcast_state
  where tournament_id=tests.wid('t')), 'true', 'other broadcast configuration preserved');
set local role anon;
select is(public.arena_video(tests.wid('t')),'https://www.youtube.com/watch?v=abcdefghijk',
  'guest sees current public tournament link');
select is(public.arena_video(tests.wid('t','b')),null::text,'guest cannot read a private link');
reset role;
update public.tournament set status='closed' where id=tests.wid('t');
set local role anon;
select is(public.arena_video(tests.wid('t')),null::text,'closed event link is withheld');
reset role;
update public.tournament set status='running' where id=tests.wid('t');
select tests.login(tests.wid('u_none'));
set local role authenticated;
select throws_ok(format('select public.arena_video_settings(%L)',tests.wid('t')),
  '42501','not_authorized','viewer cannot read management settings');
select throws_ok(format('select public.arena_video_save(%L,null)',tests.wid('t')),
  '42501','not_authorized','viewer cannot remove the link');
reset role;
select tests.login(tests.wid('u_director'));
set local role authenticated;
select is(public.arena_video_save(tests.wid('t'),null)->>'url',null::text,
  'director can remove the link');
reset role;
set local role anon;
select is(public.arena_video(tests.wid('t')),null::text,'removed link disappears for guest');
reset role;
update public.broadcast_state set program = program ||
  '{"arena_video_url":"javascript:alert(1)"}'::jsonb where tournament_id=tests.wid('t');
set local role anon;
select is(public.arena_video(tests.wid('t')),null::text,'invalid value stored by other code fails closed');
reset role;

select * from finish();
rollback;
