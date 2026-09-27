### Task 21: Публичные снимки, согласие на публикацию, каналы Realtime

**Files:**
- Create: `supabase/migrations/20260924002100_public_realtime.sql`
- Create: `supabase/tests/public_realtime.test.sql`

**Interfaces:**
- Consumes: заглушка `after_broadcast` (задача 12); `realtime.send`, `realtime.topic()`, `realtime.messages`; `is_staff`.
- Produces:
  - `nysana_private.is_public_tournament(p_t uuid) returns boolean` (исполнение — `anon`, `authenticated`);
  - политики `public_read` (`anon`, `authenticated`) — строки публичных турниров в таблицах `category`, `competition`, `stage`, `match`, `delegation`, `entry`, `entry_member`, `live_timer`, `proj_standing`, `proj_match`, `proj_bracket_slot`, `proj_final_ranking`, `proj_team_standing`; `tournament` — `visibility = 'public'`; `person` для `anon` — только люди с `consent_status = 'granted'` и `results_publication` в `consent_scope`, заявленные в публичном турнире;
  - `anon` читает только колонки, которые нужны публичным представлениям (гранты колонок);
  - представления `public_tournament`, `public_stage`, `public_entry`, `public_standing`, `public_match`, `public_bracket_slot`, `public_final_ranking`, `public_team_standing`, `public_live_timer` (все `security_invoker = true`). Поле `public_entry.display`:
    - команда — `entry.name`;
    - согласие на публикацию результатов есть — `{family_name, given_name, latin_name}`;
    - иначе (в том числе `unknown` — до решения §10 п. 5b) — `{placeholder: true, bib}`: клиент показывает «Участник № bib»;
    - правило применяется в самом представлении и для `authenticated`;
  - каналы: `t:<id>:public` — чтение для `anon`/`authenticated` публичного турнира; `t:<id>:staff` — чтение для персонала турнира; публикации клиентов в оба канала нет (политик вставки нет);
  - `after_broadcast` — в `t:<tournament_id>:staff` сообщение `{kind: 'event', event_id, type, status, reason, stage_id, unit_id, side, device_id, seq}` для принятых и помещённых в карантин событий: только id и статусы, без значений (дополнение §8.2).

- [ ] **Step 1: Write the failing test**

`supabase/tests/public_realtime.test.sql`:

```sql
begin;
\ir _support/helpers.psql
select plan(16);

do $$
begin
  perform tests.world();
  perform tests.world('b');
  update public.tournament set visibility = 'private' where id = tests.wid('t', 'b');
  perform tests.force_start(tests.wid('s1'));
  update public.person set consent_status = 'granted', consent_scope = '{results_publication}'
    where id = tests.wid('p1');
  update public.person set consent_status = 'withdrawn' where id = tests.wid('p2');
  insert into public.proj_standing (stage_id, entry_id, tournament_id, rank, total, computed_at_seq, core_version)
  select tests.wid('s1'), tests.wid('e' || i), tests.wid('t'), i, 60 - i, 1, 'test' from generate_series(1, 4) i;
  insert into public.proj_standing (stage_id, entry_id, tournament_id, rank, total, computed_at_seq, core_version)
  values (tests.wid('s1', 'b'), tests.wid('e1', 'b'), tests.wid('t', 'b'), 1, 50, 1, 'test');
end $$;

-- события: таймер (публичный канал) и очки судьи (служебный канал)
do $$ begin perform tests.login(tests.wid('u_time')); end $$;
set local role authenticated;
do $$ begin perform tests.submit(tests.ev('timer.started', '{"phase": "end_1", "duration_s": 180}',
  jsonb_build_object('stage_id', tests.wid('s1')))); end $$;
reset role;
do $$ begin perform tests.login(tests.wid('u_j1')); end $$;
set local role authenticated;
do $$ begin perform tests.submit(tests.ev('score.entered', jsonb_build_object('subject',
  jsonb_build_object('subject', 'end', 'entry_id', tests.wid('e1'), 'end', 1),
  'value', '{"kind": "total", "total": 5}'::jsonb), jsonb_build_object('stage_id', tests.wid('s1')))); end $$;
reset role;

-- публичные снимки для anon
do $$ begin perform tests.logout(); end $$;
set local role anon;
select is(tests.count_as(format('select 1 from public.public_tournament where id = %L', tests.wid('t'))),
  1::bigint, 'anon sees a public tournament');
select is(tests.count_as(format('select 1 from public.public_tournament where id = %L', tests.wid('t', 'b'))),
  0::bigint, 'anon does not see a private tournament');
select is(tests.count_as(format('select 1 from public.public_standing where stage_id = %L', tests.wid('s1'))),
  4::bigint, 'anon reads standings of a public tournament');
select is(tests.count_as(format('select 1 from public.public_standing where stage_id = %L', tests.wid('s1', 'b'))),
  0::bigint, 'anon reads nothing of a private tournament');
select is((select display from public.public_entry where entry_id = tests.wid('e1')) ->> 'family_name',
  'A-1', 'consented athlete is shown by name');
select is((select display from public.public_entry where entry_id = tests.wid('e2')),
  '{"placeholder": true, "bib": "2"}'::jsonb, 'withdrawn consent shows only the bib');
select is((select display from public.public_entry where entry_id = tests.wid('e3')),
  '{"placeholder": true, "bib": "3"}'::jsonb, 'unknown consent shows only the bib');
select throws_ok('select birth_date from public.person limit 1', '42501', null, 'anon has no birth dates');
select is(tests.count_as('select 1 from public.person'), 1::bigint,
  'anon sees only people who consented to publication');
select throws_ok('select 1 from public.event_log limit 1', '42501', null, 'anon has no event log');
select is((select count(*)::int from public.public_live_timer where stage_id = tests.wid('s1')), 1,
  'anon reads the live timer');
reset role;

-- тот же принцип для вошедшего не-персонала
do $$ begin perform tests.login(tests.wid('u_none')); end $$;
set local role authenticated;
select is((select display from public.public_entry where entry_id = tests.wid('e2')),
  '{"placeholder": true, "bib": "2"}'::jsonb, 'consent applies to signed-in viewers too');
reset role;

-- каналы Realtime
do $$ begin perform tests.logout(); perform set_config('realtime.topic', 't:' || tests.wid('t') || ':public', true); end $$;
set local role anon;
select ok((select count(*) from realtime.messages) > 0, 'anon receives the public channel of a public tournament');
reset role;
do $$
begin
  perform tests.login(tests.wid('u_none'));
  perform set_config('realtime.topic', 't:' || tests.wid('t') || ':staff', true);
end $$;
set local role authenticated;
select is((select count(*)::int from realtime.messages), 0, 'non-staff cannot read the staff channel');
reset role;
do $$ begin perform tests.login(tests.wid('u_hj')); end $$;
set local role authenticated;
select ok((select count(*) > 0 and bool_and(not (payload ? 'value') and not (payload ? 'payload'))
           from realtime.messages),
  'staff channel carries ids and statuses only');
select throws_ok(format($f$insert into realtime.messages (topic, extension, payload, event, private)
    values ('t:%s:public', 'broadcast', '{}', 'x', true)$f$, tests.wid('t')),
  '42501', null, 'clients cannot publish to tournament channels');
reset role;

select * from finish();
rollback;
```

- [ ] **Step 2: Run test to verify it fails**

Run: `npx supabase db reset && npx supabase test db supabase/tests/public_realtime.test.sql`
Expected: FAIL — `relation "public.public_tournament" does not exist`.

- [ ] **Step 3: Миграция**

`supabase/migrations/20260924002100_public_realtime.sql`:

```sql
-- nysana:migration expand
-- Публичные снимки (§3.8), согласие (§3.9), каналы Realtime (§3.8,
-- дополнение §8.2).

create function nysana_private.is_public_tournament(p_t uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select coalesce((select t.visibility = 'public' from public.tournament t where t.id = p_t), false)
$$;
create function nysana_private.person_publishable(p_person uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.person p
    join public.entry_member m on m.person_id = p.id
    where p.id = p_person and p.consent_status = 'granted'
      and 'results_publication' = any (p.consent_scope)
      and nysana_private.is_public_tournament(m.tournament_id))
$$;
grant execute on function nysana_private.is_public_tournament(uuid) to anon, authenticated;
grant execute on function nysana_private.person_publishable(uuid) to anon;

-- Колонки для anon
grant select (id, org_id, slug, name, starts_on, ends_on, venue, timezone, visibility, status)
  on public.tournament to anon;
grant select (id, tournament_id, key, name, sex, age_class) on public.category to anon;
grant select (id, tournament_id, tournament_discipline_id, category_id, kind) on public.competition to anon;
grant select (id, competition_id, tournament_id, kind, seq, lifecycle, started_at) on public.stage to anon;
grant select (id, stage_id, tournament_id, kind, round, position) on public.match to anon;
grant select (id, tournament_id, name, country) on public.delegation to anon;
grant select (id, tournament_id, competition_id, delegation_id, kind, name, bib, status) on public.entry to anon;
grant select (entry_id, tournament_id, person_id, role, seq) on public.entry_member to anon;
grant select (id, family_name, given_name, latin_name, name_order, consent_status, consent_scope)
  on public.person to anon;
grant select on public.live_timer, public.proj_standing, public.proj_match,
  public.proj_bracket_slot, public.proj_final_ranking, public.proj_team_standing to anon;

create policy public_read on public.tournament for select to anon, authenticated
  using (visibility = 'public');
do $$
declare t text;
begin
  foreach t in array array[
    'category', 'competition', 'stage', 'match', 'delegation', 'entry', 'entry_member',
    'live_timer', 'proj_standing', 'proj_match', 'proj_bracket_slot',
    'proj_final_ranking', 'proj_team_standing'
  ] loop
    execute format('create policy public_read on public.%I for select to anon, authenticated
                    using (nysana_private.is_public_tournament(tournament_id))', t);
  end loop;
end $$;
create policy public_read on public.person for select to anon
  using (nysana_private.person_publishable(id));

create view public.public_tournament with (security_invoker = true) as
  select t.id, t.slug, t.name, t.starts_on, t.ends_on, t.venue, t.timezone, t.status
  from public.tournament t
  where t.visibility = 'public';

create view public.public_stage with (security_invoker = true) as
  select s.id, s.tournament_id, s.competition_id, s.kind, s.seq, s.lifecycle, s.started_at
  from public.stage s
  where nysana_private.is_public_tournament(s.tournament_id);

create view public.public_entry with (security_invoker = true) as
  select e.id as entry_id, e.tournament_id, e.competition_id, e.bib, e.status,
         d.name as delegation_name, d.country,
         case
           when e.kind = 'team' then e.name
           when p.consent_status = 'granted' and 'results_publication' = any (p.consent_scope)
             then jsonb_build_object('family_name', p.family_name, 'given_name', p.given_name,
                                     'latin_name', p.latin_name)
           else jsonb_build_object('placeholder', true, 'bib', e.bib)
         end as display
  from public.entry e
  join public.delegation d on d.id = e.delegation_id
  left join public.entry_member m on m.entry_id = e.id and e.kind = 'individual'
  left join public.person p on p.id = m.person_id
  where nysana_private.is_public_tournament(e.tournament_id);

create view public.public_standing with (security_invoker = true) as
  select ps.stage_id, ps.entry_id, ps.tournament_id, ps.rank, ps.total, ps.tiebreak,
         ps.tie_group, ps.qualified, ps.seed, ps.computed_at_seq
  from public.proj_standing ps
  where nysana_private.is_public_tournament(ps.tournament_id);

create view public.public_match with (security_invoker = true) as
  select pm.match_id, pm.tournament_id, pm.entry1, pm.entry2, pm.state, pm.status,
         pm.winner_entry, pm.live, pm.computed_at_seq
  from public.proj_match pm
  where nysana_private.is_public_tournament(pm.tournament_id);

create view public.public_bracket_slot with (security_invoker = true) as
  select b.stage_id, b.kind, b.round, b.position, b.tournament_id, b.entry_id, b.source,
         b.conflict, b.computed_at_seq
  from public.proj_bracket_slot b
  where nysana_private.is_public_tournament(b.tournament_id);

create view public.public_final_ranking with (security_invoker = true) as
  select f.competition_id, f.entry_id, f.tournament_id, f.place, f.computed_at_seq
  from public.proj_final_ranking f
  where nysana_private.is_public_tournament(f.tournament_id);

create view public.public_team_standing with (security_invoker = true) as
  select ts.stage_id, ts.group_key, ts.tournament_id, ts.rank, ts.points, ts.breakdown,
         ts.computed_at_seq
  from public.proj_team_standing ts
  where nysana_private.is_public_tournament(ts.tournament_id);

create view public.public_live_timer with (security_invoker = true) as
  select lt.stage_id, lt.tournament_id, lt.state, lt.updated_at
  from public.live_timer lt
  where nysana_private.is_public_tournament(lt.tournament_id);

grant select on public.public_tournament, public.public_stage, public.public_entry,
  public.public_standing, public.public_match, public.public_bracket_slot,
  public.public_final_ranking, public.public_team_standing, public.public_live_timer
  to anon, authenticated;

-- Каналы Realtime: приватные, доступ — политиками на realtime.messages.
grant select on realtime.messages to anon, authenticated;
create policy nysana_public_channel on realtime.messages for select to anon, authenticated
using (
  realtime.topic() ~ '^t:[0-9a-f-]{36}:public$'
  and nysana_private.is_public_tournament(split_part(realtime.topic(), ':', 2)::uuid));
create policy nysana_staff_channel on realtime.messages for select to authenticated
using (
  realtime.topic() ~ '^t:[0-9a-f-]{36}:staff$'
  and nysana_private.is_staff(split_part(realtime.topic(), ':', 2)::uuid));

create or replace function nysana_private.after_broadcast(e public.event_log) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform realtime.send(
    jsonb_build_object('kind', 'event', 'event_id', e.event_id, 'type', e.type,
      'status', e.ingest_status, 'reason', e.ingest_reason, 'stage_id', e.stage_id,
      'unit_id', e.unit_id, 'side', e.side, 'device_id', e.device_id, 'seq', e.seq),
    'event', 't:' || e.tournament_id || ':staff', true);
end $$;
```

- [ ] **Step 4: Run all tests**

Run: `npx supabase db reset && npx supabase test db`
Expected: `Result: PASS`, в том числе `rls.test.sql`: его список закрытых для `anon` таблиц не пересекается с открытыми здесь.

- [ ] **Step 5: Commit**

```bash
git add supabase
git commit -m "feat(db): public snapshots with consent, public reads, realtime channel policies

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---
