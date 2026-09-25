### Task 17: Таймер (`live_timer`, Realtime) и жребий `draw_lots`

**Files:**
- Create: `supabase/migrations/20260924001700_timer_draw.sql`
- Create: `supabase/tests/timer_draw.test.sql`

**Interfaces:**
- Consumes: заглушки `cond_timer`, `apply_timer` (задача 12); `submit_one`, `draw_ticket`, `proj_standing.tie_group`, `has_perm`, `area_of`; `realtime.send(payload jsonb, event text, topic text, private boolean)`.
- Produces:
  - `apply_timer`:
    - состояние в `live_timer` сливается с предыдущим: `timer.started` → `{status: running, phase, duration_s, started_at}`, `timer.paused` → `{status: paused, remaining_ms}`, `timer.stopped` → `{status: stopped}`; `updated_at = effective_at`;
    - в той же транзакции — `realtime.send({kind: 'timer', stage_id, state}, 'timer', 't:<tournament_id>:public', true)`. Канал приватный; доступ по RLS даёт задача 20;
  - `public.draw_lots(p_stage uuid, p_group_keys text[]) returns jsonb` — ответ как у `submit_events` для одного события:
    - `security definer`, право вызывающего `tie.resolve` на область этапа, иначе исключение `42501`;
    - состав группы — заявки `proj_standing` с этим `tie_group`; если их меньше двух — исключение `22023`;
    - по 2 случайных байта на участника (`gen_random_bytes`); порядок — по 16-битному ключу, при равенстве — по `entry_id`;
    - `draw_entropy` — hex всех байтов;
    - пишет `tie.resolved(method: draw)` через `submit_one` с билетом в `draw_ticket` (решение плана 10), затем удаляет билет.

- [ ] **Step 1: Write the failing test**

`supabase/tests/timer_draw.test.sql`:

```sql
begin;
\ir _support/helpers.psql
select plan(11);

do $$
begin
  perform tests.world();
  perform tests.force_start(tests.wid('s1'));
  insert into public.proj_standing (stage_id, entry_id, tournament_id, rank, tie_group, computed_at_seq, core_version)
  values (tests.wid('s1'), tests.wid('e1'), tests.wid('t'), 1, 'tb:0,1', 0, 'test'),
         (tests.wid('s1'), tests.wid('e2'), tests.wid('t'), 1, 'tb:0,1', 0, 'test');
end $$;

-- таймер
do $$ begin perform tests.login(tests.wid('u_time')); end $$;
set local role authenticated;
select is(tests.sub(tests.ev('timer.started', '{"phase": "end_1", "duration_s": 180}',
    jsonb_build_object('stage_id', tests.wid('s1')))), 'accepted', 'timekeeper starts the timer');
reset role;
select is((select state ->> 'status' || ':' || (state ->> 'phase') from public.live_timer where stage_id = tests.wid('s1')),
  'running:end_1', 'the trigger mirrors the timer into live_timer');
select is((select count(*)::int from realtime.messages
           where topic = 't:' || tests.wid('t') || ':public' and event = 'timer'),
  1, 'the timer is broadcast to the public channel without the worker');
set local role authenticated;
do $$ begin perform tests.submit(tests.ev('timer.paused', '{"remaining_ms": 42000}',
  jsonb_build_object('stage_id', tests.wid('s1')))); end $$;
reset role;
select is((select state ->> 'status' || ':' || (state ->> 'remaining_ms') || ':' || (state ->> 'phase')
           from public.live_timer where stage_id = tests.wid('s1')),
  'paused:42000:end_1', 'pause keeps the phase');

-- жребий
do $$ begin perform tests.login(tests.wid('u_hj')); end $$;
set local role authenticated;
select is(public.draw_lots(tests.wid('s1'), array['tb:0,1']) ->> 'status', 'accepted',
  'head judge draws lots on the server');
reset role;
select is((select g ->> 'method' from public.event_log l, jsonb_array_elements(l.payload -> 'groups') g
           where l.type = 'tie.resolved' and l.ingest_status = 'accepted'),
  'draw', 'the drawn order is stored as tie.resolved(draw)');
select ok((select (select array_agg(x order by x) from jsonb_array_elements_text(g -> 'order') x)
                  = (select array_agg(x order by x)
                     from unnest(array[tests.wid('e1')::text, tests.wid('e2')::text]) x)
                  and length(g ->> 'draw_entropy') = 8
           from public.event_log l, jsonb_array_elements(l.payload -> 'groups') g
           where l.type = 'tie.resolved' and l.ingest_status = 'accepted'),
  'order is a permutation of the group and the entropy is recorded');
select is((select count(*)::int from public.draw_ticket), 0, 'the draw ticket is consumed');

set local role authenticated;
select is(tests.sub(tests.ev('tie.resolved', jsonb_build_object('groups', jsonb_build_array(jsonb_build_object(
    'group_key', 'tb:0,1', 'members', jsonb_build_array(tests.wid('e1'), tests.wid('e2')),
    'order', jsonb_build_array(tests.wid('e2'), tests.wid('e1')), 'method', 'draw',
    'reason_code', 'draw', 'draw_entropy', 'abcd'))),
    jsonb_build_object('stage_id', tests.wid('s1')))),
  'rejected:draw_outside_draw_lots', 'a client cannot submit a draw');
do $$ begin perform set_config('nysana.draw_ticket', gen_random_uuid()::text, true); end $$;
select is(tests.sub(tests.ev('tie.resolved', jsonb_build_object('groups', jsonb_build_array(jsonb_build_object(
    'group_key', 'tb:0,1', 'members', jsonb_build_array(tests.wid('e1'), tests.wid('e2')),
    'order', jsonb_build_array(tests.wid('e2'), tests.wid('e1')), 'method', 'draw',
    'reason_code', 'draw', 'draw_entropy', 'abcd'))),
    jsonb_build_object('stage_id', tests.wid('s1')))),
  'rejected:draw_outside_draw_lots', 'a forged ticket in the session does not help');
reset role;

do $$ begin perform tests.login(tests.wid('u_j1')); end $$;
set local role authenticated;
select throws_ok(format('select public.draw_lots(%L, array[''tb:0,1''])', tests.wid('s1')),
  '42501', null, 'draw_lots needs tie.resolve');
reset role;

select * from finish();
rollback;
```

- [ ] **Step 2: Run test to verify it fails**

Run: `npx supabase db reset && npx supabase test db supabase/tests/timer_draw.test.sql`
Expected: FAIL — `live_timer` пуст, `function public.draw_lots(uuid, text[]) does not exist`.

- [ ] **Step 3: Миграция**

`supabase/migrations/20260924001700_timer_draw.sql`:

```sql
-- nysana:migration expand
-- Таймер: зеркало live_timer и трансляция без воркера (§3.6).
-- Жребий только на сервере (§4.3; решение плана 10).

create or replace function nysana_private.apply_timer(e public.event_log, ctx jsonb)
returns void language plpgsql security definer set search_path = '' as $$
declare v_state jsonb;
begin
  select t.state into v_state from public.live_timer t where t.stage_id = e.stage_id;
  v_state := coalesce(v_state, '{}'::jsonb) || case e.type
    when 'timer.started' then jsonb_build_object('status', 'running',
      'phase', e.payload ->> 'phase', 'duration_s', (e.payload ->> 'duration_s')::int,
      'started_at', e.effective_at)
    when 'timer.paused' then jsonb_build_object('status', 'paused',
      'remaining_ms', (e.payload ->> 'remaining_ms')::int)
    else jsonb_build_object('status', 'stopped') end;
  insert into public.live_timer (stage_id, tournament_id, org_id, state, updated_at)
  values (e.stage_id, e.tournament_id, e.org_id, v_state, e.effective_at)
  on conflict (stage_id) do update set state = excluded.state, updated_at = excluded.updated_at;
  perform realtime.send(
    jsonb_build_object('kind', 'timer', 'stage_id', e.stage_id, 'state', v_state),
    'timer', 't:' || e.tournament_id || ':public', true);
end $$;

create function public.draw_lots(p_stage uuid, p_group_keys text[]) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  s public.stage;
  v_token uuid := gen_random_uuid();
  v_groups jsonb := '[]';
  v_key text;
  v_members uuid[];
  v_bytes bytea;
  v_order uuid[];
  v_res jsonb;
begin
  select * into s from public.stage where id = p_stage;
  if not found or not nysana_private.has_perm(s.tournament_id, 'tie.resolve',
                                              nysana_private.area_of(s.id, null)) then
    raise exception 'not_authorized' using errcode = '42501';
  end if;
  foreach v_key in array p_group_keys loop
    select array_agg(ps.entry_id order by ps.entry_id) into v_members
    from public.proj_standing ps where ps.stage_id = p_stage and ps.tie_group = v_key;
    if coalesce(cardinality(v_members), 0) < 2 or cardinality(v_members) > 256 then
      raise exception 'unknown tie group %', v_key using errcode = '22023';
    end if;
    v_bytes := extensions.gen_random_bytes(2 * cardinality(v_members));
    select array_agg(m order by k, m) into v_order from (
      select u.m, (get_byte(v_bytes, 2 * (u.n::int - 1)) << 8)
                  | get_byte(v_bytes, 2 * (u.n::int - 1) + 1) as k
      from unnest(v_members) with ordinality u (m, n)) q;
    v_groups := v_groups || jsonb_build_array(jsonb_build_object(
      'group_key', v_key, 'members', to_jsonb(v_members), 'order', to_jsonb(v_order),
      'method', 'draw', 'reason_code', 'draw', 'draw_entropy', encode(v_bytes, 'hex')));
  end loop;
  insert into public.draw_ticket (token) values (v_token);
  perform set_config('nysana.draw_ticket', v_token::text, true);
  v_res := nysana_private.submit_one(jsonb_build_object(
    'event_id', nysana_private.uuid_v7(), 'tournament_id', s.tournament_id,
    'stage_id', s.id, 'type', 'tie.resolved', 'source', 'device',
    'payload', jsonb_build_object('groups', v_groups)));
  delete from public.draw_ticket where token = v_token;
  perform set_config('nysana.draw_ticket', '', true);
  return v_res;
end $$;
revoke execute on function public.draw_lots(uuid, text[]) from public, anon;
grant execute on function public.draw_lots(uuid, text[]) to authenticated;
```

- [ ] **Step 4: Run all tests**

Run: `npx supabase db reset && npx supabase test db`
Expected: `Result: PASS`.

- [ ] **Step 5: Commit**

```bash
git add supabase
git commit -m "feat(db): live timer mirror with realtime broadcast, server-side draw of lots

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---
