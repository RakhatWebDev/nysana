### Task 13: Протесты, коллегия, окна протеста и `match.completed`

**Files:**
- Create: `supabase/migrations/20260924001300_ingest_protests.sql`
- Create: `supabase/tests/protests.test.sql`

**Interfaces:**
- Consumes:
  - заглушки задачи 12: `cond_protests`, `apply_protests`, `after_protests`, `recompute_unit_deadlines`, `recompute_match_deadlines`;
  - `refresh_unit`, `role_keys`, `protest_case`;
  - настройки турнира `settings.protest_board.roles` (массив ключей ролей) и `settings.protest_board.quorum` (`all` | `majority`);
  - `stage.protest_window = {duration_s, anchor}`.
- Produces:
  - `nysana_private.in_force(l public.event_log) returns boolean` — принято (сразу или из карантина) и не аннулировано действующим `score.voided`;
  - `nysana_private.match_completed_at(p_match uuid) returns timestamptz` — `effective_at` действующего `match.completed`: последнего по `unit_event_no` в единице уровня матча среди `in_force` (§2.5);
  - `recompute_unit_deadlines(p_unit)` — дедлайн единицы и всех её сторон от якоря этапа: `unit_submitted` — `result_unit.submitted_at`; `match_completed` — `match_completed_at`; `stage_completed` — `stage.scoring_closed_at`; плюс `duration_s`. Нет якоря или окна — `null`;
  - `recompute_match_deadlines(p_match)`, `nysana_private.recompute_stage_deadlines(p_stage uuid)`;
  - `nysana_private.protest_tally(e public.event_log)` — кворум `all` = все роли коллегии, `majority` = больше половины; подписи — от разных `person`; разные исходы → `protest_case.status = 'disagreement'`; кворум с одним исходом → `decided`, сторона → `confirmed`.

Условия (`cond_protests`):
- `stage.protest_window_changed`: этап начат, иначе `stage_not_started`;
- остальные типы группы: этап `open`, иначе `stage_not_open`;
- `protest.filed`:
  - `protest_id` уже есть → `protest_exists`;
  - без дедлайна стороны или `server_received_at >= protest_deadline` → `protest_window_not_open`, кроме внутренних событий (автопротест) и `legacy_import` (перенос исторических протестов);
- `protest.decision_signed` и `protest.legacy_decided`: протест не `open` → `protest_not_open`;
- `protest.decision_signed`, дополнительно:
  - ни одной роли автора нет в коллегии → `not_board_member`;
  - этот `person` уже подписал → `duplicate_signature`.

- [ ] **Step 1: Write the failing test**

`supabase/tests/protests.test.sql`:

```sql
begin;
\ir _support/helpers.psql
select plan(21);

do $$
begin
  perform tests.world();
  perform tests.world('b');
  update public.tournament
    set settings = jsonb_set(settings, '{protest_board,roles}', '["credentials_chair", "head_judge"]')
    where id = tests.wid('t');
  perform tests.force_start(tests.wid('s1'));
  perform tests.force_start(tests.wid('s2'));
  perform tests.put('m11', tests.match_id(tests.wid('s2'), 'main', 1, 1)::text);
  perform tests.put('p1', gen_random_uuid()::text);
  perform tests.put('p2', gen_random_uuid()::text);
end $$;

create function pg_temp.endev(p_type text, p_entry text, p_end int, p_world text default 'a',
                              p_extra jsonb default '{}') returns jsonb
language sql as $$
  select tests.ev(p_type,
    jsonb_build_object('subject', jsonb_build_object('subject', 'end',
      'entry_id', tests.wid(p_entry, p_world), 'end', p_end))
    || case when p_type = 'score.entered' then '{"value": {"kind": "total", "total": 7}}'::jsonb
            else '{}'::jsonb end,
    jsonb_build_object('stage_id', tests.wid('s1', p_world)) || p_extra, p_world)
$$;
create function pg_temp.protest(p_id text, p_entry text, p_end int, p_world text default 'a',
                                p_extra jsonb default '{}') returns jsonb
language sql as $$
  select tests.ev('protest.filed', jsonb_build_object('protest_id', tests.val(p_id),
      'subject', jsonb_build_object('subject', 'end', 'entry_id', tests.wid(p_entry, p_world), 'end', p_end)),
    jsonb_build_object('stage_id', tests.wid('s1', p_world)) || p_extra, p_world)
$$;
create function pg_temp.sign(p_id text, p_outcome text) returns jsonb
language sql as $$
  select tests.ev('protest.decision_signed',
    jsonb_build_object('protest_id', tests.val(p_id), 'outcome', p_outcome),
    jsonb_build_object('stage_id', tests.wid('s1')))
$$;
create function pg_temp.side(p_entry text, p_end int) returns public.result_unit_side
language sql as $$
  select s from public.result_unit_side s join public.result_unit u on u.id = s.unit_id
  where u.kind = 'end' and u.entry_id = tests.wid(p_entry) and u.seq = p_end
$$;
create function pg_temp.as_user(p_user text) returns void
language sql as $$ select tests.login(tests.wid(p_user)) $$;

-- судья отправляет подходы
do $$
begin
  perform pg_temp.as_user('u_j1');
end $$;
set local role authenticated;
do $$
begin
  perform tests.submit(pg_temp.endev('score.entered', 'e1', 1));
  perform tests.submit(pg_temp.endev('score.submitted', 'e1', 1));
  perform tests.submit(pg_temp.endev('score.entered', 'e2', 1));
  perform tests.submit(pg_temp.endev('score.submitted', 'e2', 1));
  perform tests.submit(pg_temp.endev('score.entered', 'e2', 2));
  perform tests.submit(pg_temp.endev('score.submitted', 'e2', 2));
  perform tests.submit(pg_temp.endev('score.entered', 'e1', 3));
end $$;
reset role;
select is((pg_temp.side('e1', 1)).protest_deadline - (pg_temp.side('e1', 1)).submitted_at,
  interval '30 minutes', 'unit_submitted anchor: deadline = submit + window');

-- подача протеста
do $$ begin perform pg_temp.as_user('u_tm1'); end $$;
set local role authenticated;
select is(tests.sub(pg_temp.protest('p1', 'e1', 1)), 'accepted', 'team manager files within the window');
select is(tests.sub(pg_temp.protest('p1', 'e2', 1)), 'rejected:protest_exists', 'protest ids are unique');
reset role;
-- Review Focus 4: секунда до и после дедлайна (now() в транзакции неизменен)
update public.result_unit_side s set protest_deadline = now() + interval '1 second'
  from public.result_unit u
  where u.id = s.unit_id and u.entry_id = tests.wid('e2') and u.seq = 1;
update public.result_unit_side s set protest_deadline = now() - interval '1 second'
  from public.result_unit u
  where u.id = s.unit_id and u.entry_id = tests.wid('e2') and u.seq = 2;
set local role authenticated;
select is(tests.sub(pg_temp.protest('p2', 'e2', 1)), 'accepted', 'a second before the deadline');
do $$ begin perform tests.put('p3', gen_random_uuid()::text); end $$;
select is(tests.sub(pg_temp.protest('p3', 'e2', 2)), 'rejected:protest_window_not_open',
  'a second after the deadline');
do $$ begin perform tests.put('p4', gen_random_uuid()::text); end $$;
select is(tests.sub(pg_temp.protest('p4', 'e1', 3)), 'rejected:protest_window_not_open',
  'no protest against an unsubmitted end');
reset role;

-- коллегия: роли credentials_chair + head_judge, кворум all
do $$ begin perform pg_temp.as_user('u_cred'); end $$;
set local role authenticated;
select is(tests.sub(pg_temp.sign('p1', 'upheld')), 'accepted', 'first board signature');
reset role;
select is((select status from public.protest_case where id = tests.val('p1')::uuid), 'open',
  'one of two signatures does not decide');
set local role authenticated;
select is(tests.sub(pg_temp.sign('p1', 'upheld')), 'rejected:duplicate_signature', 'one person signs once');
reset role;
do $$ begin perform pg_temp.as_user('u_csec'); end $$;
set local role authenticated;
select is(tests.sub(pg_temp.sign('p1', 'upheld')), 'rejected:not_board_member',
  'protest.sign outside the board roles');
reset role;
do $$ begin perform pg_temp.as_user('u_hj'); end $$;
set local role authenticated;
select is(tests.sub(pg_temp.sign('p1', 'upheld')), 'accepted', 'second board signature');
reset role;
select is((select status || ':' || outcome from public.protest_case where id = tests.val('p1')::uuid),
  'decided:upheld', 'quorum with one outcome decides the protest');
select is((pg_temp.side('e1', 1)).authority_state::text, 'confirmed', 'the decided side is confirmed');
do $$ begin perform pg_temp.as_user('u_cred'); end $$;
set local role authenticated;
select is(tests.sub(pg_temp.sign('p1', 'rejected')), 'rejected:protest_not_open', 'no signatures after the decision');
select is(tests.sub(pg_temp.sign('p2', 'upheld')), 'accepted', 'board signs the second protest');
reset role;
do $$ begin perform pg_temp.as_user('u_hj'); end $$;
set local role authenticated;
do $$ begin perform tests.submit(pg_temp.sign('p2', 'rejected')); end $$;
reset role;
select is((select status from public.protest_case where id = tests.val('p2')::uuid), 'disagreement',
  'different outcomes are a board disagreement');

-- окно протеста сетки: от действующего match.completed
do $$ begin perform pg_temp.as_user('u_j1'); end $$;
set local role authenticated;
do $$
declare v_side int; v_entry text;
begin
  foreach v_side in array array[1, 2] loop
    v_entry := case v_side when 1 then 'e1' else 'e4' end;
    perform tests.submit(tests.ev('score.entered', jsonb_build_object('subject', jsonb_build_object(
      'subject', 'round', 'match_id', tests.val('m11'), 'round', 1, 'side', v_side,
      'entry_id', tests.wid(v_entry)), 'value', '{"kind": "total", "total": 5}'::jsonb),
      jsonb_build_object('stage_id', tests.wid('s2'))));
    perform tests.submit(tests.ev('score.submitted', jsonb_build_object('subject', jsonb_build_object(
      'subject', 'round', 'match_id', tests.val('m11'), 'round', 1, 'side', v_side,
      'entry_id', tests.wid(v_entry))), jsonb_build_object('stage_id', tests.wid('s2'))));
  end loop;
  perform tests.put('done', (tests.submit(tests.ev('match.completed',
    jsonb_build_object('match_id', tests.val('m11')),
    jsonb_build_object('stage_id', tests.wid('s2')))) ->> 'event_id'));
end $$;
reset role;
select is((select array_agg(distinct s.protest_deadline) from public.result_unit_side s
           join public.result_unit u on u.id = s.unit_id where u.match_id = tests.val('m11')::uuid),
  array[now() + interval '30 minutes'], 'match_completed anchor: every side of the match gets the deadline');
set local role authenticated;
do $$
begin
  perform tests.submit(tests.ev('score.voided', '{"reason_code": "error"}',
    jsonb_build_object('stage_id', tests.wid('s2'), 'supersedes_event_id', tests.val('done'))));
end $$;
reset role;
select is((select count(*)::int from public.result_unit_side s join public.result_unit u on u.id = s.unit_id
           where u.match_id = tests.val('m11')::uuid and s.protest_deadline is not null),
  0, 'voiding the only match.completed closes the window again');

-- смена окна после старта пересчитывает дедлайны
do $$ begin perform pg_temp.as_user('u_hj'); end $$;
set local role authenticated;
do $$
begin
  perform tests.submit(tests.ev('stage.protest_window_changed',
    '{"duration_s": 600, "anchor": "unit_submitted"}', jsonb_build_object('stage_id', tests.wid('s1'))));
end $$;
reset role;
select is((pg_temp.side('e2', 2)).protest_deadline - (pg_temp.side('e2', 2)).submitted_at,
  interval '10 minutes', 'changed window recomputes existing deadlines');

-- Review Focus 4, импорт: дедлайн от времени старой системы — давно в прошлом;
-- исторический протест переносится мимо окна и решается legacy-решением
update public.tournament set import_owned = true,
  settings = settings || '{"import_mode": true}' where id = tests.wid('t', 'b');
do $$
begin
  perform tests.force_start(tests.wid('s1', 'b'));
  perform tests.put('pl', gen_random_uuid()::text);
  perform tests.login(tests.wid('u_hj', 'b'));
end $$;
set local role nysana_import;
do $$
declare v jsonb := '{"source": "legacy_import", "client_recorded_at": "2026-09-11T10:00:00Z"}';
begin
  perform tests.submit(pg_temp.endev('score.entered', 'e1', 1, 'b', v));
  perform tests.submit(pg_temp.endev('score.submitted', 'e1', 1, 'b', v));
  perform tests.submit(pg_temp.protest('pl', 'e1', 1, 'b', v));
  perform tests.submit(tests.ev('protest.legacy_decided',
    jsonb_build_object('protest_id', tests.val('pl'), 'outcome', 'rejected'),
    jsonb_build_object('stage_id', tests.wid('s1', 'b')) || v, 'b'));
end $$;
reset role;
select is((select s.protest_deadline from public.result_unit_side s join public.result_unit u on u.id = s.unit_id
           where u.entry_id = tests.wid('e1', 'b') and u.seq = 1),
  '2026-09-11T10:30:00Z'::timestamptz, 'imported deadline is counted from the old system time');
select is((select status || ':' || outcome from public.protest_case where id = tests.val('pl')::uuid),
  'decided:rejected', 'imported protest keeps its legacy decision');

select * from finish();
rollback;
```

(`match.completed` принимается от имени `u_j1`: обе стороны матча в этом мире на мишени 1.)

- [ ] **Step 2: Run test to verify it fails**

Run: `npx supabase db reset && npx supabase test db supabase/tests/protests.test.sql`
Expected: FAIL — дедлайны `null`, `protest_case` не создаётся.

- [ ] **Step 3: Миграция**

`supabase/migrations/20260924001300_ingest_protests.sql`:

```sql
-- nysana:migration expand
-- Протесты и коллегия (§2.5), окна протеста и действующее match.completed.

create function nysana_private.in_force(l public.event_log) returns boolean
language sql stable security definer set search_path = '' as $$
  select (l.ingest_status = 'accepted' or exists (
            select 1 from public.quarantine_outcome q
            where q.event_id = l.event_id and q.outcome = 'accept'))
    and not exists (
      select 1 from public.event_log v
      where v.supersedes_event_id = l.event_id and v.type = 'score.voided'
        and (v.ingest_status = 'accepted' or exists (
               select 1 from public.quarantine_outcome q
               where q.event_id = v.event_id and q.outcome = 'accept')))
$$;

create function nysana_private.match_completed_at(p_match uuid) returns timestamptz
language sql stable security definer set search_path = '' as $$
  select l.effective_at
  from public.event_log l
  join public.result_unit u on u.id = l.unit_id
  where u.match_id = p_match and u.kind = 'match' and l.type = 'match.completed'
    and nysana_private.in_force(l)
  order by l.unit_event_no desc
  limit 1
$$;

create or replace function nysana_private.recompute_unit_deadlines(p_unit uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare
  u public.result_unit;
  s public.stage;
  v_at timestamptz;
  v_deadline timestamptz;
begin
  select * into u from public.result_unit where id = p_unit;
  select * into s from public.stage where id = u.stage_id;
  if s.protest_window is not null then
    v_at := case s.protest_window ->> 'anchor'
      when 'unit_submitted' then u.submitted_at
      when 'match_completed' then nysana_private.match_completed_at(u.match_id)
      when 'stage_completed' then s.scoring_closed_at
    end;
    v_deadline := v_at + make_interval(secs => (s.protest_window ->> 'duration_s')::int);
  end if;
  update public.result_unit set protest_deadline = v_deadline
  where id = p_unit and protest_deadline is distinct from v_deadline;
  update public.result_unit_side set protest_deadline = v_deadline
  where unit_id = p_unit and protest_deadline is distinct from v_deadline;
end $$;

create or replace function nysana_private.recompute_match_deadlines(p_match uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare v uuid;
begin
  for v in select u.id from public.result_unit u where u.match_id = p_match order by u.id loop
    perform nysana_private.recompute_unit_deadlines(v);
  end loop;
end $$;

create function nysana_private.recompute_stage_deadlines(p_stage uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare v uuid;
begin
  for v in select u.id from public.result_unit u where u.stage_id = p_stage order by u.id loop
    perform nysana_private.recompute_unit_deadlines(v);
  end loop;
end $$;

create function nysana_private.protest_tally(e public.event_log) returns void
language plpgsql security definer set search_path = '' as $$
declare
  c public.protest_case;
  v_board text[];
  v_quorum text;
  v_people int;
  v_outcomes int;
  v_need int;
begin
  select * into c from public.protest_case where id = (e.payload ->> 'protest_id')::uuid;
  select array(select jsonb_array_elements_text(t.settings #> '{protest_board,roles}')),
         coalesce(t.settings #>> '{protest_board,quorum}', 'all')
  into v_board, v_quorum
  from public.tournament t where t.id = e.tournament_id;
  with sig as (
    select l.author_person_id as p, l.payload ->> 'outcome' as o
    from public.event_log l
    where l.type = 'protest.decision_signed' and l.ingest_status = 'accepted'
      and l.payload ->> 'protest_id' = e.payload ->> 'protest_id'
    union all
    select e.author_person_id, e.payload ->> 'outcome'
  )
  select count(distinct p), count(distinct o) into v_people, v_outcomes from sig;
  v_need := case when v_quorum = 'majority' then cardinality(v_board) / 2 + 1
                 else cardinality(v_board) end;
  if v_outcomes > 1 then
    update public.protest_case set status = 'disagreement' where id = c.id;
  elsif v_people >= v_need then
    update public.protest_case
    set status = 'decided', outcome = e.payload ->> 'outcome', decided_event_id = e.event_id
    where id = c.id;
    update public.result_unit_side set authority_state = 'confirmed'
    where unit_id = c.unit_id and side = c.side;
    perform nysana_private.refresh_unit(c.unit_id, e.effective_at);
  end if;
end $$;

create or replace function nysana_private.cond_protests(e public.event_log, ctx jsonb)
returns nysana_private.verdict language plpgsql security definer set search_path = '' as $$
declare
  s public.stage;
  c public.protest_case;
  v_deadline timestamptz;
  v_board text[];
begin
  select * into s from public.stage where id = e.stage_id;
  if e.type = 'stage.protest_window_changed' then
    if s.started_at is null then
      return ('stage_not_started', null)::nysana_private.verdict;
    end if;
    return (null, null)::nysana_private.verdict;
  end if;
  if s.lifecycle <> 'open' then
    return ('stage_not_open', null)::nysana_private.verdict;
  end if;
  if e.type = 'protest.filed' then
    if exists (select 1 from public.protest_case pc where pc.id = (e.payload ->> 'protest_id')::uuid) then
      return ('protest_exists', null)::nysana_private.verdict;
    end if;
    if not coalesce((ctx ->> 'internal')::boolean, false) and e.source <> 'legacy_import' then
      select sd.protest_deadline into v_deadline from public.result_unit_side sd
      where sd.unit_id = e.unit_id and sd.side = e.side;
      if v_deadline is null or e.server_received_at >= v_deadline then
        return ('protest_window_not_open', null)::nysana_private.verdict;
      end if;
    end if;
  elsif e.type in ('protest.decision_signed', 'protest.legacy_decided') then
    select * into c from public.protest_case where id = (ctx ->> 'protest_id')::uuid;
    if c.status <> 'open' then
      return ('protest_not_open', null)::nysana_private.verdict;
    end if;
    if e.type = 'protest.decision_signed' then
      select array(select jsonb_array_elements_text(t.settings #> '{protest_board,roles}'))
      into v_board from public.tournament t where t.id = e.tournament_id;
      if not (nysana_private.role_keys(e.tournament_id, e.author_person_id, e.server_received_at)
              && v_board) then
        return ('not_board_member', null)::nysana_private.verdict;
      end if;
      if exists (select 1 from public.event_log l
                 where l.type = 'protest.decision_signed' and l.ingest_status = 'accepted'
                   and l.payload ->> 'protest_id' = e.payload ->> 'protest_id'
                   and l.author_person_id = e.author_person_id) then
        return ('duplicate_signature', null)::nysana_private.verdict;
      end if;
    end if;
  end if;
  return (null, null)::nysana_private.verdict;
end $$;

create or replace function nysana_private.apply_protests(e public.event_log, ctx jsonb) returns void
language plpgsql security definer set search_path = '' as $$
declare c public.protest_case;
begin
  if e.type = 'protest.filed' then
    insert into public.protest_case (id, tournament_id, org_id, stage_id, unit_id, side, filed_event_id)
    values ((e.payload ->> 'protest_id')::uuid, e.tournament_id, e.org_id, e.stage_id,
            e.unit_id, e.side, e.event_id);
  elsif e.type = 'protest.decision_signed' then
    perform nysana_private.protest_tally(e);
  elsif e.type = 'protest.legacy_decided' then
    update public.protest_case
    set status = 'decided', outcome = e.payload ->> 'outcome', decided_event_id = e.event_id
    where id = (ctx ->> 'protest_id')::uuid
    returning * into c;
    update public.result_unit_side set authority_state = 'confirmed'
    where unit_id = c.unit_id and side = c.side;
    perform nysana_private.refresh_unit(c.unit_id, e.effective_at);
  elsif e.type = 'stage.protest_window_changed' then
    update public.stage
    set protest_window = jsonb_build_object(
      'duration_s', (e.payload ->> 'duration_s')::int, 'anchor', e.payload ->> 'anchor')
    where id = e.stage_id;
    perform nysana_private.recompute_stage_deadlines(e.stage_id);
  end if;
end $$;

-- Строка события уже в журнале: действующее match.completed считается с ним.
create or replace function nysana_private.after_protests(e public.event_log) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if e.type = 'match.completed'
     or (e.type = 'score.voided' and e.level = 'match' and exists (
           select 1 from public.event_log t
           where t.event_id = e.supersedes_event_id and t.type = 'match.completed')) then
    perform nysana_private.recompute_match_deadlines(
      (select u.match_id from public.result_unit u where u.id = e.unit_id));
  end if;
end $$;
```

- [ ] **Step 4: Run all tests**

Run: `npx supabase db reset && npx supabase test db`
Expected: `Result: PASS`.

- [ ] **Step 5: Commit**

```bash
git add supabase
git commit -m "feat(db): protests, board quorum, protest windows and the match.completed in force

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---
