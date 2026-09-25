### Task 11: Аренда и права (шаги 14–15)

**Files:**
- Create: `supabase/migrations/20260924001100_ingest_authorize.sql`
- Create: `supabase/tests/ingest_authorize.test.sql`

**Interfaces:**
- Consumes: заглушка `ingest_authorize(e, ctx, p_lease) returns nysana_private.verdict` (задача 8); контекст `ingest_resolve` (задача 10); `event_type_rule`, `has_perm_person`, `area_of`, `scope_covers`, `result_unit_side`, `proj_match`.
- Produces:
  - настоящая `ingest_authorize`:
    - с арендой: область события вне аренды → `('outside_lease', null)`; нет права на `server_received_at` → `(null, 'outside_assignment')`;
    - без аренды: нет права → `('no_permission', null)`;
  - `nysana_private.event_areas(e public.event_log, ctx jsonb) returns jsonb[]` — области-кандидаты. Право или аренда подходят, если покрыта хоть одна область. Как выбираются области:
    - сторона: заявка стороны;
    - матч: заявки сторон из `result_unit_side` и `proj_match`, иначе этап;
    - этап: заявка из payload, если есть; иначе этап;
    - турнир: `{tournament_discipline_id}` или `{}`;
  - `nysana_private.required_perms(e public.event_log, ctx jsonb) returns public.permission[]` — подходит любое из перечисленных прав:
    - `score.entered/submitted`: с `on_behalf_of_person_id` — `score.enter_on_behalf`, иначе `score.write`;
    - `match.completed`: `score.write` или `score.correct`;
    - `score.corrected/voided`: своё событие цели в стороне `entered/submitted` (или уровня матча) — `score.write` или `score.correct`; иначе и всегда для уровня этапа — `score.correct`;
    - остальные типы: `event_type_rule.permission`.

- [ ] **Step 1: Write the failing test**

`supabase/tests/ingest_authorize.test.sql`:

```sql
begin;
\ir _support/helpers.psql
select plan(24 + 2 * (select count(*)::int from public.event_type_rule
  where permission is not null and type not in ('score.corrected', 'score.voided')));

do $$
declare v_unit uuid; v_m uuid;
begin
  perform tests.world();
  perform tests.force_start(tests.wid('s1'));
  perform tests.force_start(tests.wid('s2'));
  -- подход e1 (мишень 1) со стороной в entered; матч e1–e4 (мишень 1) с одной стороной
  insert into public.result_unit (stage_id, tournament_id, kind, entry_id, seq)
  values (tests.wid('s1'), tests.wid('t'), 'end', tests.wid('e1'), 1) returning id into v_unit;
  insert into public.result_unit_side (unit_id, side, entry_id, tournament_id)
  values (v_unit, 1, tests.wid('e1'), tests.wid('t'));
  v_m := tests.match_id(tests.wid('s2'), 'main', 1, 1);
  perform tests.put('m11', v_m::text);
  perform tests.put('j1_score', tests.raw_event('score.entered', tests.wid('s1'), jsonb_build_object(
    'level', 'unit', 'unit_id', v_unit, 'side', 1,
    'author_user_id', tests.wid('u_j1'), 'author_person_id', tests.person_of(tests.wid('u_j1'))))::text);
  perform tests.put('tie', tests.raw_event('tie.resolved', tests.wid('s1'))::text);
  perform tests.put('d1', tests.device(tests.wid('u_j1'))::text);
  perform tests.put('lease1', tests.lease(tests.wid('u_j1'), tests.val('d1')::uuid, '{"targets": [1]}')::text);
  insert into public.proj_match (match_id, tournament_id, entry1, entry2, computed_at_seq, core_version)
  values (v_m, tests.wid('t'), tests.wid('e1'), tests.wid('e4'), 0, 'test');
end $$;

-- результат шагов 12 и 14–15 для события от имени p_user
create function pg_temp.az(p_user text, p_env jsonb, p_lease text default null) returns text
language plpgsql as $$
declare
  r public.event_log := tests.row(jsonb_build_object(
    'author_user_id', tests.wid(p_user),
    'author_person_id', tests.person_of(tests.wid(p_user)),
    'server_received_at', now(),
    'lease_id', case when p_lease is null then null else tests.val(p_lease) end) || p_env);
  v_ctx jsonb := nysana_private.ingest_resolve(r);
  v nysana_private.verdict;
begin
  if v_ctx ? 'reject' then return 'resolve:' || (v_ctx ->> 'reject'); end if;
  v := nysana_private.ingest_authorize(r, v_ctx,
    (select l from public.scoring_lease l where l.id = r.lease_id));
  return coalesce('reject:' || v.reject, 'quarantine:' || v.quarantine, 'ok');
end $$;

create function pg_temp.score(p_entry text, p_extra jsonb default '{}') returns jsonb
language sql as $$
  select jsonb_build_object('type', 'score.entered', 'stage_id', tests.wid('s1'),
    'payload', jsonb_build_object('subject', jsonb_build_object('subject', 'end',
      'entry_id', tests.wid(p_entry), 'end', 1),
      'value', '{"kind": "total", "total": 5}'::jsonb)) || p_extra
$$;

select is(pg_temp.az('u_j1', pg_temp.score('e1')), 'ok', 'judge scores own target');
select is(pg_temp.az('u_j1', pg_temp.score('e3')), 'reject:no_permission', 'judge cannot score another target');
select is(pg_temp.az('u_j1', pg_temp.score('e3'), 'lease1'), 'reject:outside_lease',
  'offline event outside the lease is rejected');
select is(pg_temp.az('u_hj', pg_temp.score('e1')), 'reject:no_permission', 'head judge has no score.write');
select is(pg_temp.az('u_hj', pg_temp.score('e1', jsonb_build_object('source', 'paper',
    'on_behalf_of_person_id', tests.person_of(tests.wid('u_j1'))))), 'ok',
  'head judge enters a paper card on behalf');
select is(pg_temp.az('u_j1', pg_temp.score('e1', jsonb_build_object('source', 'paper',
    'on_behalf_of_person_id', tests.person_of(tests.wid('u_j2'))))), 'reject:no_permission',
  'a judge cannot enter on behalf');

-- стороны раунда: права по мишени стороны
select is(pg_temp.az('u_j2', jsonb_build_object('type', 'score.entered', 'stage_id', tests.wid('s2'),
    'payload', jsonb_build_object('subject', jsonb_build_object('subject', 'round',
      'match_id', tests.val('m11'), 'round', 1, 'side', 2, 'entry_id', tests.wid('e4')),
      'value', '{"kind": "total", "total": 5}'::jsonb))),
  'reject:no_permission', 'judge of target 2 cannot score a side on target 1');
select is(pg_temp.az('u_j1', jsonb_build_object('type', 'match.completed', 'stage_id', tests.wid('s2'),
    'payload', jsonb_build_object('match_id', tests.val('m11')))), 'ok',
  'judge of the match target completes the match');
select is(pg_temp.az('u_j2', jsonb_build_object('type', 'match.completed', 'stage_id', tests.wid('s2'),
    'payload', jsonb_build_object('match_id', tests.val('m11')))), 'reject:no_permission',
  'judge of another target cannot complete the match');
select is(pg_temp.az('u_hj', jsonb_build_object('type', 'match.completed', 'stage_id', tests.wid('s2'),
    'payload', jsonb_build_object('match_id', tests.val('m11')))), 'ok',
  'head judge completes a match with score.correct');

-- протесты: только своя делегация
select is(pg_temp.az('u_tm1', jsonb_build_object('type', 'protest.filed', 'stage_id', tests.wid('s1'),
    'payload', jsonb_build_object('protest_id', gen_random_uuid(), 'subject',
      jsonb_build_object('subject', 'end', 'entry_id', tests.wid('e1'), 'end', 1)))), 'ok',
  'team manager files for own delegation');
select is(pg_temp.az('u_tm1', jsonb_build_object('type', 'protest.filed', 'stage_id', tests.wid('s1'),
    'payload', jsonb_build_object('protest_id', gen_random_uuid(), 'subject',
      jsonb_build_object('subject', 'end', 'entry_id', tests.wid('e3'), 'end', 1)))), 'reject:no_permission',
  'team manager cannot file for another delegation');

-- исправления
select is(pg_temp.az('u_j1', jsonb_build_object('type', 'score.voided', 'stage_id', tests.wid('s1'),
    'supersedes_event_id', tests.val('j1_score'), 'payload', '{"reason_code": "typo"}'::jsonb)), 'ok',
  'a judge voids own unconfirmed score');
select is(pg_temp.az('u_j2', jsonb_build_object('type', 'score.voided', 'stage_id', tests.wid('s1'),
    'supersedes_event_id', tests.val('j1_score'), 'payload', '{"reason_code": "typo"}'::jsonb)), 'reject:no_permission',
  'another judge cannot void it');
select is(pg_temp.az('u_hj', jsonb_build_object('type', 'score.voided', 'stage_id', tests.wid('s1'),
    'supersedes_event_id', tests.val('j1_score'), 'payload', '{"reason_code": "typo"}'::jsonb)), 'ok',
  'head judge voids any score');
update public.result_unit_side set authority_state = 'confirmed';
select is(pg_temp.az('u_j1', jsonb_build_object('type', 'score.corrected', 'stage_id', tests.wid('s1'),
    'supersedes_event_id', tests.val('j1_score'),
    'payload', '{"value": {"kind": "total", "total": 4}, "reason_code": "typo"}'::jsonb)), 'reject:no_permission',
  'after confirmation only the head judge corrects');
select is(pg_temp.az('u_hj', jsonb_build_object('type', 'score.voided', 'stage_id', tests.wid('s1'),
    'supersedes_event_id', tests.val('tie'), 'payload', '{"reason_code": "error"}'::jsonb)), 'ok',
  'head judge annuls a stage decision');
select is(pg_temp.az('u_j1', jsonb_build_object('type', 'score.voided', 'stage_id', tests.wid('s1'),
    'supersedes_event_id', tests.val('tie'), 'payload', '{"reason_code": "error"}'::jsonb)), 'reject:no_permission',
  'a judge cannot annul a stage decision');

-- прочие типы
select is(pg_temp.az('u_time', jsonb_build_object('type', 'timer.started', 'stage_id', tests.wid('s1'),
    'payload', '{"phase": "end_1", "duration_s": 180}'::jsonb)), 'ok', 'timekeeper controls the timer');
select is(pg_temp.az('u_td', jsonb_build_object('type', 'rules.approve',
    'payload', jsonb_build_object('tournament_discipline_id', tests.wid('td'), 'rules_hash', repeat('a', 64)))),
  'ok', 'technical delegate approves rules');
select is(pg_temp.az('u_hj', jsonb_build_object('type', 'rules.approve',
    'payload', jsonb_build_object('tournament_discipline_id', tests.wid('td'), 'rules_hash', repeat('a', 64)))),
  'reject:no_permission', 'head judge does not approve rules');
select is(pg_temp.az('u_j1', jsonb_build_object('type', 'quarantine.resolved',
    'payload', '{"outcome": "accept", "event_ids": ["00000000-0000-7000-8000-000000000001"]}'::jsonb)),
  'reject:no_permission', 'a judge cannot resolve quarantine');

-- Review Focus 3: назначение отозвано, живая аренда — карантин, а не отказ.
-- Внутри одной транзакции now() неизменен, поэтому интервал назначения
-- сдвигается в прошлое целиком (в рабочей системе отзыв меняет только valid_to).
alter table public.staff_assignment disable trigger staff_assignment_check;
update public.staff_assignment
  set valid_from = now() - interval '2 hours', valid_to = now() - interval '1 hour'
  where person_id = tests.person_of(tests.wid('u_j1'));
alter table public.staff_assignment enable trigger staff_assignment_check;
select is(pg_temp.az('u_j1', pg_temp.score('e1'), 'lease1'), 'quarantine:outside_assignment',
  'revoked assignment with a live lease goes to quarantine');
select is(pg_temp.az('u_j1', pg_temp.score('e1')), 'reject:no_permission',
  'the same judge online, without a lease, is rejected');

-- §10.1 дополнения: каждая строка «событие → право». Для каждого типа —
-- человек с ролью только из этого права проходит, человек со всеми правами,
-- кроме основного и альтернативного, получает no_permission.
-- (Исправления score.corrected/voided проверены выше: их право зависит от цели.)
create function pg_temp.perm_matrix() returns setof text language plpgsql as $$
declare
  r public.event_type_rule;
  v_x uuid;
  v_y uuid;
  v_role_x uuid;
  v_role_y uuid;
  e public.event_log;
  v_ctx jsonb;
begin
  for r in select * from public.event_type_rule
           where permission is not null and type not in ('score.corrected', 'score.voided')
           order by type loop
    insert into public.role (org_id, key, name, permissions)
    values (tests.wid('org'), 'x_' || replace(r.type, '.', '_'), '{}', array[r.permission])
    returning id into v_role_x;
    insert into public.role (org_id, key, name, permissions)
    values (tests.wid('org'), 'y_' || replace(r.type, '.', '_'), '{}',
            array(select p from unnest(enum_range(null::public.permission)) p
                  where p <> r.permission and p is distinct from r.alt_permission))
    returning id into v_role_y;
    v_x := tests.new_user('x');
    v_y := tests.new_user('y');
    insert into public.staff_assignment (tournament_id, person_id, role_id)
    values (tests.wid('t'), tests.person_of(v_x), v_role_x),
           (tests.wid('t'), tests.person_of(v_y), v_role_y);
    v_ctx := jsonb_build_object('level',
      case when r.level = 'tournament' then 'tournament' else 'stage' end);
    e := tests.row(jsonb_build_object('type', r.type,
      'stage_id', case when r.level = 'tournament' then null else tests.wid('s1') end,
      'author_user_id', v_x, 'author_person_id', tests.person_of(v_x),
      'server_received_at', now()));
    return next ok((nysana_private.ingest_authorize(e, v_ctx, null)).reject is null,
      r.type || ': the rule permission allows it');
    e.author_user_id := v_y;
    e.author_person_id := tests.person_of(v_y);
    return next is((nysana_private.ingest_authorize(e, v_ctx, null)).reject, 'no_permission',
      r.type || ': without the permission it is rejected');
  end loop;
end $$;
select * from pg_temp.perm_matrix();

select * from finish();
rollback;
```

- [ ] **Step 2: Run test to verify it fails**

Run: `npx supabase db reset && npx supabase test db supabase/tests/ingest_authorize.test.sql`
Expected: FAIL — заглушка отвечает `ok` на все случаи отказа.

- [ ] **Step 3: Миграция**

`supabase/migrations/20260924001100_ingest_authorize.sql`:

```sql
-- nysana:migration expand
-- Шаги 14–15: аренда и права (§2.2, §2.8, дополнение §4.2, §5.2).

create function nysana_private.event_areas(e public.event_log, ctx jsonb) returns jsonb[]
language plpgsql stable security definer set search_path = '' as $$
declare
  v_entries uuid[];
  v_unit uuid := (ctx ->> 'unit_id')::uuid;
  v_match uuid;
begin
  if ctx ->> 'level' = 'tournament' then
    return array[case when e.payload ? 'tournament_discipline_id'
      then jsonb_build_object('tournament_discipline_id', e.payload ->> 'tournament_discipline_id')
      else '{}'::jsonb end];
  end if;
  if ctx ? 'entry_id' then
    v_entries := array[(ctx ->> 'entry_id')::uuid];
  elsif v_unit is not null and ctx ? 'side' and ctx ->> 'side' is not null then
    select array[s.entry_id] into v_entries from public.result_unit_side s
    where s.unit_id = v_unit and s.side = (ctx ->> 'side')::smallint;
  elsif ctx ->> 'level' = 'match' then
    v_match := coalesce((ctx ->> 'match_id')::uuid,
      (select u.match_id from public.result_unit u where u.id = v_unit));
    if e.payload ? 'entry_id' then
      v_entries := array[(e.payload ->> 'entry_id')::uuid];
    else
      select array_agg(distinct x) into v_entries from (
        select s.entry_id x from public.result_unit_side s
        join public.result_unit u on u.id = s.unit_id where u.match_id = v_match
        union
        select unnest(array[p.entry1, p.entry2]) from public.proj_match p where p.match_id = v_match
      ) q where x is not null;
    end if;
  elsif coalesce(e.payload ->> 'entry_id', e.payload ->> 'winner_entry_id') is not null then
    v_entries := array[coalesce(e.payload ->> 'entry_id', e.payload ->> 'winner_entry_id')::uuid];
  end if;
  if v_entries is null or cardinality(v_entries) = 0 then
    return array[nysana_private.area_of(e.stage_id, null)];
  end if;
  return array(select nysana_private.area_of(e.stage_id, x) from unnest(v_entries) x);
end $$;

create function nysana_private.required_perms(e public.event_log, ctx jsonb)
returns public.permission[] language plpgsql stable security definer set search_path = '' as $$
declare r public.event_type_rule;
begin
  select * into r from public.event_type_rule t where t.type = e.type;
  if e.type in ('score.entered', 'score.submitted') then
    return case when e.on_behalf_of_person_id is not null
      then array['score.enter_on_behalf']::public.permission[]
      else array['score.write']::public.permission[] end;
  end if;
  if e.type = 'match.completed' then
    return array['score.write', 'score.correct']::public.permission[];
  end if;
  if e.type in ('score.corrected', 'score.voided') then
    if ctx ->> 'level' <> 'stage'
       and (ctx ->> 'target_author_person_id')::uuid = e.author_person_id
       and (ctx ->> 'level' = 'match' or exists (
         select 1 from public.result_unit_side s
         where s.unit_id = (ctx ->> 'unit_id')::uuid and s.side = (ctx ->> 'side')::smallint
           and s.authority_state in ('entered', 'submitted'))) then
      return array['score.write', 'score.correct']::public.permission[];
    end if;
    return array['score.correct']::public.permission[];
  end if;
  return array[r.permission];
end $$;

create or replace function nysana_private.ingest_authorize(
  e public.event_log, ctx jsonb, p_lease public.scoring_lease)
returns nysana_private.verdict
language plpgsql stable security definer set search_path = '' as $$
declare
  v_areas jsonb[] := nysana_private.event_areas(e, ctx);
  v_perms public.permission[] := nysana_private.required_perms(e, ctx);
  v_ok boolean;
begin
  select exists (
    select 1 from unnest(v_areas) a, unnest(v_perms) p
    where nysana_private.has_perm_person(e.tournament_id, e.author_person_id, p, a,
                                         e.server_received_at))
  into v_ok;
  if e.lease_id is not null then
    if not exists (select 1 from unnest(v_areas) a
                   where nysana_private.scope_covers(p_lease.scope, a)) then
      return ('outside_lease', null)::nysana_private.verdict;
    end if;
    if not v_ok then
      return (null, 'outside_assignment')::nysana_private.verdict;
    end if;
  elsif not v_ok then
    return ('no_permission', null)::nysana_private.verdict;
  end if;
  return (null, null)::nysana_private.verdict;
end $$;
```

- [ ] **Step 4: Run all tests**

Run: `npx supabase db reset && npx supabase test db`
Expected: `Result: PASS`; `ingest_identity` не меняется: его действующее лицо — хронометрист с `timer.control` на дисциплину, а у ручной выгрузки шаги прав пропускаются.

- [ ] **Step 5: Commit**

```bash
git add supabase
git commit -m "feat(db): lease scope and permission checks per side, quarantine for revoked assignments

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---
