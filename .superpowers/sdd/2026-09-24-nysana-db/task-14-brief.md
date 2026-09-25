### Task 14: `stage.started` со сверкой посева, решения этапа

**Files:**
- Create: `supabase/migrations/20260924001400_ingest_stage_decisions.sql`
- Create: `supabase/tests/stage_decisions.test.sql`

**Interfaces:**
- Consumes: заглушки `cond_stage_decisions`, `apply_stage_decisions` (задача 12); `authority_ok`; `proj_standing.seed`; `stage_field`, `match`, `target_assignment`.
- Produces:
  - условия `stage.started` (дополнение §6.5):
    - этап уже начат → `stage_already_started`;
    - предыдущий этап программы (`seq - 1`) есть и не `certified`/`published` → `previous_stage_not_certified`;
    - `snapshot_invalid`, если:
      - в `entries` чужие для программы заявки;
      - заявки или места на мишенях повторяются;
      - у квалификации есть `seeds` или `matches`;
      - у сетки размер `seeds` — не степень двойки ≥ 2;
      - у сетки число основных матчей ≠ размер − 1;
      - у сетки раунд или позиция матча вне сетки, матчи повторяются, боёв за 3-е место больше одного;
      - посев не входит в `entries`;
      - `match_id` уже существует;
    - у сетки `seeds[i]` ≠ заявка с `proj_standing.seed = i + 1` сертифицированной квалификации, или у квалификации есть посев больше размера сетки → `seeds_mismatch`;
  - применение `stage.started`:
    - места из снимка → `target_assignment` этапа;
    - `entries` → `stage_field`;
    - `matches` → строки `match` с их `match_id`;
    - `started_at = effective_at`, у сетки `bracket_size = длина seeds`;
  - прочие решения этапа:
    - этап не `open` → `stage_not_open`;
    - `seed.swapped` и `bracket.override`: этап не сетка → `not_elimination_stage` (проверяется раньше `stage_not_open`); без `authority_ok` → карантин `authority_required`;
    - `target.reassigned`: место занято другой заявкой → `target_occupied`; применение переносит место в `target_assignment`;
    - `tie.resolved`, `entry.status_changed`, `match.legacy_result`: только `stage_not_open`. Их смысл сворачивает ядро в воркере.

- [ ] **Step 1: Write the failing test**

`supabase/tests/stage_decisions.test.sql`:

```sql
begin;
\ir _support/helpers.psql
select plan(20);

do $$
begin
  perform tests.world();
  perform tests.world('b');
  perform tests.put('auth', tests.raw_event('quarantine.resolved', tests.wid('s1'),
    '{"level": "tournament"}')::text);
end $$;

-- снимок старта: заявки и места из target_assignment этапа. security definer:
-- функция вызывается от authenticated, а читать таблицы должна как postgres.
create function pg_temp.start(p_stage text, p_extra jsonb default '{}') returns jsonb
language sql security definer as $$
  select tests.ev('stage.started',
    jsonb_build_object('entries', (
      select jsonb_agg(jsonb_build_object('entry_id', ta.entry_id,
        'target_no', ta.target_no, 'position', ta.position) order by ta.entry_id)
      from public.target_assignment ta where ta.stage_id = tests.wid(p_stage))) || p_extra,
    jsonb_build_object('stage_id', tests.wid(p_stage)))
$$;
create function pg_temp.bracket(p_seeds jsonb) returns jsonb
language sql as $$
  select jsonb_build_object('seeds', p_seeds, 'matches', jsonb_build_array(
    jsonb_build_object('match_id', gen_random_uuid(), 'kind', 'main', 'round', 1, 'position', 1),
    jsonb_build_object('match_id', gen_random_uuid(), 'kind', 'main', 'round', 1, 'position', 2),
    jsonb_build_object('match_id', gen_random_uuid(), 'kind', 'main', 'round', 2, 'position', 1),
    jsonb_build_object('match_id', gen_random_uuid(), 'kind', 'third', 'round', 2, 'position', 1)))
$$;
create function pg_temp.seeds(variadic p text[]) returns jsonb
language sql as $$
  select jsonb_agg(case when x = 'null' then null else to_jsonb(tests.wid(x)) end order by n)
  from unnest(p) with ordinality u (x, n)
$$;

do $$ begin perform tests.login(tests.wid('u_hj')); end $$;
set local role authenticated;

-- квалификация
select is(tests.sub(tests.ev('stage.started', jsonb_build_object('entries', jsonb_build_array(
    jsonb_build_object('entry_id', tests.wid('e1')), jsonb_build_object('entry_id', tests.wid('e1')))),
    jsonb_build_object('stage_id', tests.wid('s1')))),
  'rejected:snapshot_invalid', 'duplicate entries in the snapshot');
select is(tests.sub(tests.ev('stage.started', jsonb_build_object('entries', jsonb_build_array(
    jsonb_build_object('entry_id', tests.wid('e1', 'b')))),
    jsonb_build_object('stage_id', tests.wid('s1')))),
  'rejected:snapshot_invalid', 'an entry of another tournament in the snapshot');
select is(tests.sub(pg_temp.start('s1', pg_temp.bracket(pg_temp.seeds('e1', 'e2', 'e3', 'e4')))),
  'rejected:snapshot_invalid', 'a qualification carries no seeds or matches');
select is(tests.sub(pg_temp.start('s2', pg_temp.bracket(pg_temp.seeds('e1', 'e2', 'e3', 'e4')))),
  'rejected:previous_stage_not_certified', 'the bracket waits for a certified qualification');
select is(tests.sub(pg_temp.start('s1')), 'accepted', 'qualification starts');
select is(tests.sub(pg_temp.start('s1')), 'rejected:stage_already_started', 'a stage starts once');
reset role;
select is((select count(*)::int from public.stage_field where stage_id = tests.wid('s1')), 4,
  'the start snapshot becomes the stage field');
select ok((select started_at is not null and stage_event_no = 1 from public.stage where id = tests.wid('s1')),
  'start sets started_at and takes the stage counter');

-- сертифицированная квалификация и её посев (как записал бы воркер)
update public.stage set lifecycle = 'certified' where id = tests.wid('s1');
insert into public.proj_standing (stage_id, entry_id, tournament_id, rank, qualified, seed, computed_at_seq, core_version)
select tests.wid('s1'), tests.wid('e' || i), tests.wid('t'), i, true, i, 0, 'test' from generate_series(1, 4) i;

set local role authenticated;
select is(tests.sub(pg_temp.start('s2', pg_temp.bracket(pg_temp.seeds('e2', 'e1', 'e3', 'e4')))),
  'rejected:seeds_mismatch', 'swapped seeds do not match the certified qualification');
select is(tests.sub(pg_temp.start('s2', pg_temp.bracket(pg_temp.seeds('e1', 'e2', 'e3', 'null')))),
  'rejected:seeds_mismatch', 'a seeded entry cannot be dropped');
select is(tests.sub(pg_temp.start('s2', pg_temp.bracket(pg_temp.seeds('e1', 'e2', 'e3')))),
  'rejected:snapshot_invalid', 'bracket size must be a power of two');
select is(tests.sub(pg_temp.start('s2', pg_temp.bracket(pg_temp.seeds('e1', 'e2', 'e3', 'e4')))),
  'accepted', 'the bracket starts with the certified seeding');
reset role;
select is((select bracket_size from public.stage where id = tests.wid('s2')), 4, 'bracket size is fixed at start');
select is((select count(*)::int from public.match where stage_id = tests.wid('s2')), 4, 'matches are created from the snapshot');

-- решения этапа
set local role authenticated;
select is(tests.sub(tests.ev('entry.status_changed',
    jsonb_build_object('entry_id', tests.wid('e1'), 'status', 'dns', 'reason_code', 'no_show'),
    jsonb_build_object('stage_id', tests.wid('s1')))),
  'rejected:stage_not_open', 'no status changes on a certified stage');
select is(tests.sub(tests.ev('seed.swapped', '{"seed_a": 1, "seed_b": 2, "reason_code": "error"}',
    jsonb_build_object('stage_id', tests.wid('s2')))),
  'quarantined:authority_required', 'seed swap needs authority');
select is(tests.sub(tests.ev('bracket.override',
    jsonb_build_object('match_id', tests.match_id(tests.wid('s2'), 'main', 2, 1), 'side', 1,
      'entry_id', tests.wid('e1'), 'reason_code', 'error'),
    jsonb_build_object('stage_id', tests.wid('s2'), 'authority_ref', tests.val('auth')))),
  'accepted', 'override with authority is accepted');
reset role;

do $$ begin perform tests.login(tests.wid('u_sec')); end $$;
set local role authenticated;
select is(tests.sub(tests.ev('target.reassigned',
    jsonb_build_object('entry_id', tests.wid('e1'), 'target_no', 2, 'position', 'A'),
    jsonb_build_object('stage_id', tests.wid('s2')))),
  'rejected:target_occupied', 'cannot move onto an occupied place');
select is(tests.sub(tests.ev('target.reassigned',
    jsonb_build_object('entry_id', tests.wid('e1'), 'target_no', 7, 'position', 'A'),
    jsonb_build_object('stage_id', tests.wid('s2')))),
  'accepted', 'secretary moves an athlete after the start');
reset role;
select is((select target_no || position from public.target_assignment
           where entry_id = tests.wid('e1') and stage_id = tests.wid('s2')),
  '7A', 'the reassignment moves the place');

select * from finish();
rollback;
```

- [ ] **Step 2: Run test to verify it fails**

Run: `npx supabase db reset && npx supabase test db supabase/tests/stage_decisions.test.sql`
Expected: FAIL — заглушки ничего не проверяют, `stage_field` пуст.

- [ ] **Step 3: Миграция**

`supabase/migrations/20260924001400_ingest_stage_decisions.sql`:

```sql
-- nysana:migration expand
-- stage.started (снимок, сетка, сверка посева — дополнение §6.5) и решения этапа.

create function nysana_private.bracket_snapshot_ok(e public.event_log) returns boolean
language plpgsql stable security definer set search_path = '' as $$
declare
  v_size int := jsonb_array_length(coalesce(e.payload -> 'seeds', '[]'));
  v_rounds int := 0;
  v_matches jsonb := coalesce(e.payload -> 'matches', '[]');
begin
  if v_size < 2 or (v_size & (v_size - 1)) <> 0 then
    return false;
  end if;
  while (1 << v_rounds) < v_size loop
    v_rounds := v_rounds + 1;
  end loop;
  if (select count(*) from jsonb_array_elements(v_matches) m where m ->> 'kind' = 'main') <> v_size - 1
     or (select count(*) from jsonb_array_elements(v_matches) m where m ->> 'kind' = 'third') > 1 then
    return false;
  end if;
  if exists (
      select 1 from jsonb_array_elements(v_matches) m
      where (m ->> 'round')::int > v_rounds
         or (m ->> 'position')::int > (v_size >> (m ->> 'round')::int)
         or (m ->> 'kind' = 'third' and ((m ->> 'round')::int <> v_rounds or (m ->> 'position')::int <> 1))) then
    return false;
  end if;
  if exists (
      select 1 from jsonb_array_elements(v_matches) m
      group by m ->> 'kind', m ->> 'round', m ->> 'position' having count(*) > 1) then
    return false;
  end if;
  if exists (select 1 from public.match mm
             where mm.id in (select (m ->> 'match_id')::uuid from jsonb_array_elements(v_matches) m)) then
    return false;
  end if;
  if exists (
      select 1 from jsonb_array_elements_text(e.payload -> 'seeds') sd
      where sd is not null and sd not in (
        select x ->> 'entry_id' from jsonb_array_elements(e.payload -> 'entries') x)) then
    return false;
  end if;
  return true;
end $$;

create or replace function nysana_private.cond_stage_decisions(e public.event_log, ctx jsonb)
returns nysana_private.verdict language plpgsql security definer set search_path = '' as $$
declare
  s public.stage;
  v_prev public.stage;
  v_seeds jsonb;
  v_size int;
begin
  select * into s from public.stage where id = e.stage_id;
  if e.type = 'stage.started' then
    if s.started_at is not null then
      return ('stage_already_started', null)::nysana_private.verdict;
    end if;
    select * into v_prev from public.stage p
    where p.competition_id = s.competition_id and p.seq = s.seq - 1
    for share;
    if found and v_prev.lifecycle not in ('certified', 'published') then
      return ('previous_stage_not_certified', null)::nysana_private.verdict;
    end if;
    if exists (
        select 1 from jsonb_array_elements(e.payload -> 'entries') x
        where not exists (select 1 from public.entry en
                          where en.id = (x ->> 'entry_id')::uuid
                            and en.competition_id = s.competition_id))
       or (select count(*) from jsonb_array_elements(e.payload -> 'entries'))
          <> (select count(distinct x ->> 'entry_id') from jsonb_array_elements(e.payload -> 'entries') x)
       or exists (
        select 1 from jsonb_array_elements(e.payload -> 'entries') x
        where x ? 'target_no'
        group by x ->> 'target_no', x ->> 'position' having count(*) > 1) then
      return ('snapshot_invalid', null)::nysana_private.verdict;
    end if;
    if s.kind = 'elimination' then
      if not nysana_private.bracket_snapshot_ok(e) then
        return ('snapshot_invalid', null)::nysana_private.verdict;
      end if;
      v_seeds := e.payload -> 'seeds';
      v_size := jsonb_array_length(v_seeds);
      if v_prev.id is not null and (
          exists (
            select 1 from generate_series(1, v_size) i
            where (v_seeds ->> (i - 1)) is distinct from (
              select ps.entry_id::text from public.proj_standing ps
              where ps.stage_id = v_prev.id and ps.seed = i))
          or exists (select 1 from public.proj_standing ps
                     where ps.stage_id = v_prev.id and ps.seed > v_size)) then
        return ('seeds_mismatch', null)::nysana_private.verdict;
      end if;
    elsif e.payload ? 'seeds' or e.payload ? 'matches' then
      return ('snapshot_invalid', null)::nysana_private.verdict;
    end if;
    return (null, null)::nysana_private.verdict;
  end if;
  if e.type in ('seed.swapped', 'bracket.override') and s.kind <> 'elimination' then
    return ('not_elimination_stage', null)::nysana_private.verdict;
  end if;
  if s.lifecycle <> 'open' then
    return ('stage_not_open', null)::nysana_private.verdict;
  end if;
  if e.type in ('seed.swapped', 'bracket.override') and not nysana_private.authority_ok(e) then
    return (null, 'authority_required')::nysana_private.verdict;
  end if;
  if e.type = 'target.reassigned' and exists (
      select 1 from public.target_assignment ta
      where ta.stage_id = s.id and ta.target_no = (e.payload ->> 'target_no')::int
        and ta.position = e.payload ->> 'position'
        and ta.entry_id <> (e.payload ->> 'entry_id')::uuid) then
    return ('target_occupied', null)::nysana_private.verdict;
  end if;
  return (null, null)::nysana_private.verdict;
end $$;

create or replace function nysana_private.apply_stage_decisions(e public.event_log, ctx jsonb)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if e.type = 'stage.started' then
    insert into public.target_assignment (entry_id, stage_id, tournament_id, target_no, position)
    select (x ->> 'entry_id')::uuid, e.stage_id, e.tournament_id, (x ->> 'target_no')::int, x ->> 'position'
    from jsonb_array_elements(e.payload -> 'entries') x
    where x ? 'target_no' and x ? 'position'
    on conflict (entry_id, stage_id)
      do update set target_no = excluded.target_no, position = excluded.position;
    insert into public.stage_field (stage_id, entry_id, tournament_id)
    select e.stage_id, (x ->> 'entry_id')::uuid, e.tournament_id
    from jsonb_array_elements(e.payload -> 'entries') x;
    insert into public.match (id, stage_id, tournament_id, kind, round, position)
    select (m ->> 'match_id')::uuid, e.stage_id, e.tournament_id, m ->> 'kind',
           (m ->> 'round')::int, (m ->> 'position')::int
    from jsonb_array_elements(coalesce(e.payload -> 'matches', '[]')) m;
    update public.stage
    set started_at = e.effective_at,
        bracket_size = case when kind = 'elimination'
                            then jsonb_array_length(e.payload -> 'seeds') end
    where id = e.stage_id;
  elsif e.type = 'target.reassigned' then
    insert into public.target_assignment (entry_id, stage_id, tournament_id, target_no, position)
    values ((e.payload ->> 'entry_id')::uuid, e.stage_id, e.tournament_id,
            (e.payload ->> 'target_no')::int, e.payload ->> 'position')
    on conflict (entry_id, stage_id)
      do update set target_no = excluded.target_no, position = excluded.position;
  end if;
end $$;
```

- [ ] **Step 4: Run all tests**

Run: `npx supabase db reset && npx supabase test db`
Expected: `Result: PASS`.

- [ ] **Step 5: Commit**

```bash
git add supabase
git commit -m "feat(db): stage start snapshot with certified-seeding check, stage decisions

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---
