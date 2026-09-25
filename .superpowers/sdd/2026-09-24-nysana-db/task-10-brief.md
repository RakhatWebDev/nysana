### Task 10: Сущности турнира, ключ единицы, структурные проверки §2.9 (шаги 12–13)

**Files:**
- Create: `supabase/migrations/20260924001000_ingest_resolve.sql`
- Create: `supabase/tests/ingest_resolve.test.sql`
- Modify: `supabase/tests/_support/helpers.psql`

**Interfaces:**
- Consumes: заглушки `ingest_resolve(e) returns jsonb` и `ingest_structure(e, ctx) returns text` (задача 8); `stage_field`, `match`, `result_unit`, `protest_case`, `event_log.level`.
- Produces:
  - `ingest_resolve` возвращает контекст:
    - `stage_id` — `null`, если этап не найден в этом турнире;
    - `stage_kind`, `level` (`unit|match|stage|tournament`);
    - для событий по единице: `unit_kind` (`end|round|shootoff|match`), `unit_seq`, `unit_entry_id` (для `end`), `match_id`, `side`, `entry_id` (заявка стороны), `unit_id` (если единица уже есть, иначе `null`);
    - для исправлений: `target_event_id`, `target_type`, `target_level`, `target_author_person_id`, `target_unit_id`;
    - для решений по протесту: `protest_id`;
    - `reject` — код отказа, если есть;
  - `ingest_structure` — коды шага 13;
  - в `event_log.level` триггер пишет уровень события. Аннулирующий void (`score.voided` события класса этапа) имеет `level = 'stage'`;
  - `nysana_private.stage_class_types() returns text[]` — `{bracket.override, seed.swapped, entry.status_changed, tie.resolved, match.legacy_result}`;
  - помощники `tests.row(p_env jsonb, p_world text default 'a') returns public.event_log` (строка журнала без вставки), `tests.raw_event(p_type text, p_stage uuid, p_extra jsonb default '{}') returns uuid` (вставка в обход триггера, от имени `u_hj`).

Классы целей исправления (дополнение §6.3):

| Цель | `score.corrected` | `score.voided` |
|---|---|---|
| `score.entered/submitted/corrected`, void уровня очков | уровень `unit`, единица и сторона цели | уровень `unit` (void от void — no-op) |
| `match.completed`, `shootoff.*`, void уровня матча | `supersedes_target_invalid` | уровень `match`, единица цели |
| класс этапа | `supersedes_target_invalid` | уровень `stage` — аннулирование |
| аннулирующий void (`score.voided`, `level = 'stage'`) | `correct_of_stage_annulment` | уровень `stage`, no-op |
| прочие | `supersedes_target_invalid` | `supersedes_target_invalid` |

- [ ] **Step 1: Помощники тестов**

Дописать в `supabase/tests/_support/helpers.psql`:

```sql
-- Строка журнала для прямого вызова шагов конвейера (без вставки).
create function tests.row(p_env jsonb, p_world text default 'a')
returns public.event_log language sql as $$
  select jsonb_populate_record(null::public.event_log,
    jsonb_build_object(
      'event_id', gen_random_uuid(),
      'tournament_id', tests.wid('t', p_world),
      'org_id', tests.wid('org', p_world),
      'author_user_id', tests.wid('u_hj', p_world),
      'author_person_id', tests.person_of(tests.wid('u_hj', p_world)),
      'source', 'device',
      'payload', '{}'::jsonb) || p_env)
$$;

-- Вставка в журнал в обход триггера приёма: готовые цели для исправлений.
create function tests.raw_event(p_type text, p_stage uuid, p_extra jsonb default '{}')
returns uuid language plpgsql as $$
declare
  v uuid := gen_random_uuid();
  r public.event_log;
begin
  r := jsonb_populate_record(null::public.event_log, jsonb_build_object(
    'event_id', v,
    'tournament_id', (select tournament_id from public.stage where id = p_stage),
    'org_id', (select org_id from public.stage where id = p_stage),
    'stage_id', p_stage,
    'author_user_id', tests.wid('u_hj'),
    'author_person_id', tests.person_of(tests.wid('u_hj')),
    'source', 'device', 'type', p_type, 'payload', '{}'::jsonb,
    'payload_hash', '\x00', 'effective_at', now(), 'server_received_at', now(),
    'ingest_status', 'accepted', 'level', 'stage') || p_extra);
  r.seq := nextval('public.event_log_seq_seq');
  r.tx_id := pg_current_xact_id();
  alter table public.event_log disable trigger event_log_ingest;
  insert into public.event_log select r.*;
  alter table public.event_log enable trigger event_log_ingest;
  return v;
end $$;
```

- [ ] **Step 2: Write the failing test**

`supabase/tests/ingest_resolve.test.sql`:

```sql
begin;
\ir _support/helpers.psql
select plan(34);

do $$
begin
  perform tests.world();
  perform tests.world('b');
  perform tests.force_start(tests.wid('s1'));
  perform tests.force_start(tests.wid('s2'));
end $$;

create function pg_temp.res(p_env jsonb, p_world text default 'a') returns jsonb
language sql as $$ select nysana_private.ingest_resolve(tests.row(p_env, p_world)) $$;
create function pg_temp.st(p_env jsonb) returns text
language sql as $$
  select nysana_private.ingest_structure(tests.row(p_env), '{}'::jsonb)
$$;
create function pg_temp.endsub(p_entry uuid, p_end int default 1) returns jsonb
language sql as $$ select jsonb_build_object('subject', 'end', 'entry_id', p_entry, 'end', p_end) $$;

-- этап и турнир
select is(pg_temp.res(jsonb_build_object('type', 'stage.validated', 'stage_id', tests.wid('s1', 'b'))) ->> 'reject',
  'unknown_entity', 'a stage of another tournament is unknown');
select is(pg_temp.res(jsonb_build_object('type', 'stage.validated', 'stage_id', gen_random_uuid())) ->> 'reject',
  'unknown_entity', 'a non-existent stage is unknown, the same way');
select is(pg_temp.res(jsonb_build_object('type', 'quarantine.resolved', 'stage_id', tests.wid('s1'))) ->> 'reject',
  'unknown_entity', 'tournament-level events carry no stage');
select is(pg_temp.res(jsonb_build_object('type', 'rules.approve',
    'payload', jsonb_build_object('tournament_discipline_id', tests.wid('td', 'b')))) ->> 'reject',
  'unknown_entity', 'a discipline of another tournament is unknown');
select is(pg_temp.res(jsonb_build_object('type', 'rules.approve',
    'payload', jsonb_build_object('tournament_discipline_id', tests.wid('td')))),
  '{"level": "tournament"}'::jsonb, 'own discipline resolves at tournament level');

-- единицы
select is(pg_temp.res(jsonb_build_object('type', 'score.entered', 'stage_id', tests.wid('s1'),
    'payload', jsonb_build_object('subject', pg_temp.endsub(tests.wid('e1'), 3)))) - 'stage_id',
  jsonb_build_object('stage_kind', 'qualification', 'level', 'unit', 'unit_kind', 'end',
    'unit_seq', 3, 'unit_entry_id', tests.wid('e1'), 'side', 1, 'entry_id', tests.wid('e1'),
    'unit_id', null),
  'end subject resolves to an end unit (side 1)');
select is(pg_temp.res(jsonb_build_object('type', 'score.entered', 'stage_id', tests.wid('s1'),
    'payload', jsonb_build_object('subject', pg_temp.endsub(tests.wid('e1', 'b'))))) ->> 'reject',
  'not_in_stage_field', 'an entry outside the stage field');
select is(pg_temp.res(jsonb_build_object('type', 'score.entered', 'stage_id', tests.wid('s2'),
    'payload', jsonb_build_object('subject', pg_temp.endsub(tests.wid('e1'))))) ->> 'reject',
  'unknown_entity', 'an end subject on an elimination stage');
select is(pg_temp.res(jsonb_build_object('type', 'score.entered', 'stage_id', tests.wid('s2'),
    'payload', jsonb_build_object('subject', jsonb_build_object('subject', 'round',
      'match_id', tests.match_id(tests.wid('s2'), 'main', 1, 1), 'round', 2,
      'side', 2, 'entry_id', tests.wid('e4'))))) - 'stage_id' - 'stage_kind',
  jsonb_build_object('level', 'unit', 'unit_kind', 'round', 'unit_seq', 2,
    'match_id', tests.match_id(tests.wid('s2'), 'main', 1, 1), 'side', 2,
    'entry_id', tests.wid('e4'), 'unit_id', null),
  'round subject resolves to the round unit and its side');
select is(pg_temp.res(jsonb_build_object('type', 'score.entered', 'stage_id', tests.wid('s2'),
    'payload', jsonb_build_object('subject', jsonb_build_object('subject', 'round',
      'match_id', gen_random_uuid(), 'round', 1, 'side', 1, 'entry_id', tests.wid('e1'))))) ->> 'reject',
  'unknown_entity', 'unknown match');
select is(pg_temp.res(jsonb_build_object('type', 'score.entered', 'stage_id', tests.wid('s1', 'b'),
    'payload', jsonb_build_object('subject', pg_temp.endsub(tests.wid('e1', 'b'))) ), 'b') ->> 'reject',
  'stage_not_started', 'scores on a stage that has not started');
select is(pg_temp.res(jsonb_build_object('type', 'match.completed', 'stage_id', tests.wid('s2'),
    'payload', jsonb_build_object('match_id', tests.match_id(tests.wid('s2'), 'main', 1, 1)))) ->> 'unit_kind',
  'match', 'match-level events get the match-level unit');
select is(pg_temp.res(jsonb_build_object('type', 'match.completed', 'stage_id', tests.wid('s2'),
    'payload', jsonb_build_object('match_id', tests.match_id(tests.wid('s2'), 'main', 1, 1)))) ->> 'unit_seq',
  '0', 'match-level unit has seq 0');
select is(pg_temp.res(jsonb_build_object('type', 'entry.status_changed', 'stage_id', tests.wid('s1'),
    'payload', jsonb_build_object('entry_id', tests.wid('e1', 'b'), 'status', 'dns', 'reason_code', 'x'))) ->> 'reject',
  'not_in_stage_field', 'status change for an entry outside the field');
select is(pg_temp.res(jsonb_build_object('type', 'tie.resolved', 'stage_id', tests.wid('s1'),
    'payload', jsonb_build_object('groups', jsonb_build_array(jsonb_build_object(
      'group_key', 'tb:0,1', 'members', jsonb_build_array(tests.wid('e1'), tests.wid('e1', 'b')),
      'order', jsonb_build_array(tests.wid('e1', 'b'), tests.wid('e1')),
      'method', 'protocol', 'reason_code', 'x'))))) ->> 'reject',
  'not_in_stage_field', 'tie group members must be in the field');
select is(pg_temp.res(jsonb_build_object('type', 'score.entered', 'stage_id', tests.wid('s1'),
    'source', 'paper', 'on_behalf_of_person_id', gen_random_uuid(),
    'payload', jsonb_build_object('subject', pg_temp.endsub(tests.wid('e1'))))) ->> 'reject',
  'unknown_entity', 'unknown on-behalf person');
select is(pg_temp.res(jsonb_build_object('type', 'protest.decision_signed', 'stage_id', tests.wid('s1'),
    'payload', jsonb_build_object('protest_id', gen_random_uuid(), 'outcome', 'upheld'))) ->> 'reject',
  'unknown_entity', 'decision on an unknown protest');

-- цели исправлений
do $$
declare v_unit uuid;
begin
  insert into public.result_unit (stage_id, tournament_id, kind, entry_id, seq)
  values (tests.wid('s1'), tests.wid('t'), 'end', tests.wid('e1'), 1) returning id into v_unit;
  perform tests.put('score', tests.raw_event('score.entered', tests.wid('s1'),
    jsonb_build_object('level', 'unit', 'unit_id', v_unit, 'side', 1))::text);
  perform tests.put('score_s2', tests.raw_event('score.entered', tests.wid('s2'),
    jsonb_build_object('level', 'unit'))::text);
  perform tests.put('rejected', tests.raw_event('score.entered', tests.wid('s1'),
    '{"ingest_status": "rejected", "level": "unit"}')::text);
  perform tests.put('tie', tests.raw_event('tie.resolved', tests.wid('s1'))::text);
  perform tests.put('annul', tests.raw_event('score.voided', tests.wid('s1'),
    jsonb_build_object('supersedes_event_id', tests.val('tie')))::text);
  perform tests.put('completed', tests.raw_event('match.completed', tests.wid('s2'),
    '{"level": "match"}')::text);
  perform tests.put('unit', v_unit::text);
end $$;

create function pg_temp.fix(p_type text, p_target text, p_stage text default 's1') returns jsonb
language sql as $$
  select pg_temp.res(jsonb_build_object('type', p_type, 'stage_id', tests.wid(p_stage),
    'supersedes_event_id', coalesce(tests.val(p_target), gen_random_uuid()::text)))
$$;
do $$ begin perform tests.put('none', gen_random_uuid()::text); end $$;

select is(pg_temp.fix('score.voided', 'none') ->> 'reject', 'supersedes_target_unknown', 'unknown target');
select is(pg_temp.fix('score.voided', 'score_s2') ->> 'reject', 'supersedes_target_other_stage',
  'target on another stage');
select is(pg_temp.fix('score.voided', 'rejected') ->> 'reject', 'supersedes_target_rejected',
  'a rejected event cannot be corrected');
select is(pg_temp.fix('score.corrected', 'score') -> 'unit_id', to_jsonb(tests.val('unit')),
  'score correction takes the unit of its target');
select is(pg_temp.fix('score.corrected', 'score') ->> 'level', 'unit', 'score correction is unit-level');
select is(pg_temp.fix('score.corrected', 'tie') ->> 'reject', 'supersedes_target_invalid',
  'a stage decision cannot be corrected, only annulled');
select is(pg_temp.fix('score.voided', 'tie') ->> 'level', 'stage', 'voiding a stage decision annuls it');
select is(pg_temp.fix('score.corrected', 'annul') ->> 'reject', 'correct_of_stage_annulment',
  'an annulment is undone only by a new decision');
select ok(not (pg_temp.fix('score.voided', 'annul') ? 'reject'), 'void of an annulment is a stage-level no-op');
select is(pg_temp.fix('score.corrected', 'completed', 's2') ->> 'reject', 'supersedes_target_invalid',
  'match.completed cannot be corrected');
select is(pg_temp.fix('score.voided', 'completed', 's2') ->> 'level', 'match', 'voiding match.completed is match-level');

-- структура
select is(pg_temp.st(jsonb_build_object('type', 'tie.resolved', 'payload', jsonb_build_object('groups',
    jsonb_build_array(jsonb_build_object('group_key', 'tb:0', 'method', 'protocol', 'reason_code', 'x',
      'members', jsonb_build_array(tests.wid('e1'), tests.wid('e2')),
      'order', jsonb_build_array(tests.wid('e1'), tests.wid('e3'))))))),
  'tie_order_not_permutation', 'order must be a permutation of members');
select is(pg_temp.st(jsonb_build_object('type', 'tie.resolved', 'payload', jsonb_build_object('groups',
    jsonb_build_array(jsonb_build_object('group_key', 'tb:0', 'method', 'protocol', 'reason_code', 'x',
      'members', jsonb_build_array(tests.wid('e1'), tests.wid('e2')),
      'order', jsonb_build_array(tests.wid('e2'), tests.wid('e1')),
      'shootoff_scores', jsonb_build_array(
        jsonb_build_object('entry_id', tests.wid('e1'), 'total', 1),
        jsonb_build_object('entry_id', tests.wid('e2'), 'total', 0)))))))),
  'tie_shootoff_scores_invalid', 'shootoff scores only with method shootoff');
select is(pg_temp.st(jsonb_build_object('type', 'tie.resolved', 'payload', jsonb_build_object('groups',
    jsonb_build_array(jsonb_build_object('group_key', 'tb:0', 'method', 'draw', 'reason_code', 'x',
      'draw_entropy', 'ab',
      'members', jsonb_build_array(tests.wid('e1'), tests.wid('e2')),
      'order', jsonb_build_array(tests.wid('e2'), tests.wid('e1'))))))),
  'draw_outside_draw_lots', 'a draw must come from draw_lots');
select is(pg_temp.st(jsonb_build_object('type', 'seed.swapped', 'stage_id', tests.wid('s2'),
    'payload', '{"seed_a": 1, "seed_b": 5, "reason_code": "x"}'::jsonb)),
  'seed_out_of_range', 'seed beyond the bracket size');
select is(pg_temp.st(jsonb_build_object('type', 'quarantine.resolved',
    'payload', '{"outcome": "accept", "filter": {"client_seq_from": 5, "client_seq_to": 2}}'::jsonb)),
  'quarantine_selector_invalid', 'client_seq_from must not exceed client_seq_to');
select is(pg_temp.st(jsonb_build_object('type', 'rules.reapproval_signed',
    'payload', jsonb_build_object('tournament_discipline_id', tests.wid('td'),
      'from_version', 2, 'to_version', 1, 'reason_code', 'x'))),
  'reapproval_version_order', 'reapproval must move the version forward');

select * from finish();
rollback;
```

- [ ] **Step 3: Run test to verify it fails**

Run: `npx supabase db reset && npx supabase test db supabase/tests/ingest_resolve.test.sql`
Expected: FAIL — заглушка возвращает `{}`, ожидания `reject` не выполняются.

- [ ] **Step 4: Миграция**

`supabase/migrations/20260924001000_ingest_resolve.sql`:

```sql
-- nysana:migration expand
-- Шаги 12–13: сущности этого турнира, ключ единицы, классы целей
-- исправлений, структурные проверки §2.9 (дополнение §5.1, §6.3).

create function nysana_private.stage_class_types() returns text[]
language sql immutable set search_path = '' as $$
  select array['bracket.override', 'seed.swapped', 'entry.status_changed',
               'tie.resolved', 'match.legacy_result']
$$;

create function nysana_private.in_field(p_stage uuid, p_entry uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.stage_field f
                 where f.stage_id = p_stage and f.entry_id = p_entry)
$$;

create or replace function nysana_private.ingest_resolve(e public.event_log) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  v_level text;
  s public.stage;
  v_ctx jsonb;
  v_sub jsonb;
  v_entry uuid;
  v_match public.match;
  v_kind text;
  v_seq int;
  v_target public.event_log;
  v_case public.protest_case;
  v_id uuid;
begin
  select r.level into v_level from public.event_type_rule r where r.type = e.type;

  if e.on_behalf_of_person_id is not null
     and not exists (select 1 from public.person p where p.id = e.on_behalf_of_person_id) then
    return jsonb_build_object('stage_id', null, 'reject', 'unknown_entity');
  end if;

  -- уровень турнира
  if v_level = 'tournament' then
    if e.stage_id is not null then
      return jsonb_build_object('stage_id', null, 'level', 'tournament', 'reject', 'unknown_entity');
    end if;
    if e.type in ('rules.approve', 'rules.reapproval_signed') and not exists (
        select 1 from public.tournament_discipline td
        where td.id = (e.payload ->> 'tournament_discipline_id')::uuid
          and td.tournament_id = e.tournament_id) then
      return jsonb_build_object('level', 'tournament', 'reject', 'unknown_entity');
    end if;
    return jsonb_build_object('level', 'tournament');
  end if;

  -- этап только этого турнира: чужой неотличим от несуществующего
  select * into s from public.stage st
  where st.id = e.stage_id and st.tournament_id = e.tournament_id;
  if not found then
    return jsonb_build_object('stage_id', null, 'reject', 'unknown_entity');
  end if;
  v_ctx := jsonb_build_object('stage_id', s.id, 'stage_kind', s.kind);

  -- исправления: уровень и единица — от цели
  if e.type in ('score.corrected', 'score.voided') then
    select * into v_target from public.event_log l
    where l.event_id = e.supersedes_event_id and l.tournament_id = e.tournament_id;
    if not found then
      return v_ctx || '{"level": "stage", "reject": "supersedes_target_unknown"}';
    end if;
    if v_target.ingest_status = 'rejected' then
      return v_ctx || '{"level": "stage", "reject": "supersedes_target_rejected"}';
    end if;
    if v_target.stage_id is distinct from s.id then
      return v_ctx || '{"level": "stage", "reject": "supersedes_target_other_stage"}';
    end if;
    v_ctx := v_ctx || jsonb_build_object(
      'target_event_id', v_target.event_id, 'target_type', v_target.type,
      'target_level', v_target.level, 'target_author_person_id', v_target.author_person_id,
      'target_unit_id', v_target.unit_id);
    if v_target.type in ('score.entered', 'score.submitted', 'score.corrected')
       or (v_target.type = 'score.voided' and v_target.level = 'unit') then
      return v_ctx || jsonb_build_object('level', 'unit', 'unit_id', v_target.unit_id,
        'side', v_target.side);
    end if;
    if v_target.type in ('match.completed', 'shootoff.measured', 'shootoff.judged')
       or (v_target.type = 'score.voided' and v_target.level = 'match') then
      if e.type = 'score.corrected' then
        return v_ctx || '{"level": "match", "reject": "supersedes_target_invalid"}';
      end if;
      return v_ctx || jsonb_build_object('level', 'match', 'unit_id', v_target.unit_id);
    end if;
    if v_target.type = any (nysana_private.stage_class_types()) then
      if e.type = 'score.corrected' then
        return v_ctx || '{"level": "stage", "reject": "supersedes_target_invalid"}';
      end if;
      return v_ctx || '{"level": "stage"}';
    end if;
    if v_target.type = 'score.voided' and v_target.level = 'stage' then
      if e.type = 'score.corrected' then
        return v_ctx || '{"level": "stage", "reject": "correct_of_stage_annulment"}';
      end if;
      return v_ctx || '{"level": "stage"}';
    end if;
    return v_ctx || '{"level": "stage", "reject": "supersedes_target_invalid"}';
  end if;

  -- события по subject (§5.1 дополнения)
  if e.payload ? 'subject' then
    v_sub := e.payload -> 'subject';
    v_entry := (v_sub ->> 'entry_id')::uuid;
    if s.started_at is null then
      return v_ctx || '{"level": "unit", "reject": "stage_not_started"}';
    end if;
    if not nysana_private.in_field(s.id, v_entry) then
      return v_ctx || '{"level": "unit", "reject": "not_in_stage_field"}';
    end if;
    if v_sub ->> 'subject' = 'end' then
      if s.kind <> 'qualification' then
        return v_ctx || '{"level": "unit", "reject": "unknown_entity"}';
      end if;
      v_seq := (v_sub ->> 'end')::int;
      select u.id into v_id from public.result_unit u
      where u.kind = 'end' and u.stage_id = s.id and u.entry_id = v_entry and u.seq = v_seq;
      v_ctx := v_ctx || jsonb_build_object('level', 'unit', 'unit_kind', 'end',
        'unit_seq', v_seq, 'unit_entry_id', v_entry, 'side', 1, 'entry_id', v_entry,
        'unit_id', v_id);
    else
      select * into v_match from public.match m
      where m.id = (v_sub ->> 'match_id')::uuid and m.stage_id = s.id;
      if not found then
        return v_ctx || '{"level": "unit", "reject": "unknown_entity"}';
      end if;
      v_kind := v_sub ->> 'subject';
      v_seq := coalesce((v_sub ->> 'round')::int, (v_sub ->> 'phase')::int);
      select u.id into v_id from public.result_unit u
      where u.match_id = v_match.id and u.kind = v_kind::public.unit_kind and u.seq = v_seq;
      v_ctx := v_ctx || jsonb_build_object('level', 'unit', 'unit_kind', v_kind,
        'unit_seq', v_seq, 'match_id', v_match.id, 'side', (v_sub ->> 'side')::int,
        'entry_id', v_entry, 'unit_id', v_id);
    end if;
    if e.type = 'protest.filed' then
      v_ctx := v_ctx || jsonb_build_object('protest_id', e.payload ->> 'protest_id');
    end if;
    return v_ctx;
  end if;

  -- события уровня матча
  if e.type in ('match.completed', 'shootoff.measured', 'shootoff.judged') then
    if s.started_at is null then
      return v_ctx || '{"level": "match", "reject": "stage_not_started"}';
    end if;
    select * into v_match from public.match m
    where m.id = (e.payload ->> 'match_id')::uuid and m.stage_id = s.id;
    if not found then
      return v_ctx || '{"level": "match", "reject": "unknown_entity"}';
    end if;
    if e.type = 'shootoff.measured'
       and not nysana_private.in_field(s.id, (e.payload ->> 'entry_id')::uuid) then
      return v_ctx || '{"level": "match", "reject": "not_in_stage_field"}';
    end if;
    select u.id into v_id from public.result_unit u
    where u.match_id = v_match.id and u.kind = 'match' and u.seq = 0;
    return v_ctx || jsonb_build_object('level', 'match', 'unit_kind', 'match',
      'unit_seq', 0, 'match_id', v_match.id, 'unit_id', v_id);
  end if;

  -- решения по протесту
  if e.type in ('protest.decision_signed', 'protest.legacy_decided') then
    select * into v_case from public.protest_case c
    where c.id = (e.payload ->> 'protest_id')::uuid and c.tournament_id = e.tournament_id;
    if not found or v_case.stage_id <> s.id then
      return v_ctx || '{"level": "unit", "reject": "unknown_entity"}';
    end if;
    return v_ctx || jsonb_build_object('level', 'unit', 'unit_id', v_case.unit_id,
      'side', v_case.side, 'protest_id', v_case.id);
  end if;

  -- уровень этапа
  v_ctx := v_ctx || '{"level": "stage"}';
  if e.type in ('entry.status_changed', 'target.reassigned') then
    if s.started_at is null then
      return v_ctx || '{"reject": "stage_not_started"}';
    end if;
    if not nysana_private.in_field(s.id, (e.payload ->> 'entry_id')::uuid) then
      return v_ctx || '{"reject": "not_in_stage_field"}';
    end if;
  elsif e.type in ('bracket.override', 'match.legacy_result') then
    if not exists (select 1 from public.match m
                   where m.id = (e.payload ->> 'match_id')::uuid and m.stage_id = s.id) then
      return v_ctx || '{"reject": "unknown_entity"}';
    end if;
    v_entry := coalesce(e.payload ->> 'entry_id', e.payload ->> 'winner_entry_id')::uuid;
    if v_entry is not null and not nysana_private.in_field(s.id, v_entry) then
      return v_ctx || '{"reject": "not_in_stage_field"}';
    end if;
  elsif e.type = 'tie.resolved' then
    if exists (
        select 1
        from jsonb_array_elements(e.payload -> 'groups') g,
             lateral (select jsonb_array_elements_text(g -> 'members') x
                      union all select jsonb_array_elements_text(g -> 'order')
                      union all select jsonb_array_elements(coalesce(g -> 'shootoff_scores', '[]')) ->> 'entry_id') ids
        where not nysana_private.in_field(s.id, ids.x::uuid)) then
      return v_ctx || '{"reject": "not_in_stage_field"}';
    end if;
  end if;
  return v_ctx;
end $$;

create or replace function nysana_private.ingest_structure(e public.event_log, ctx jsonb) returns text
language plpgsql security definer set search_path = '' as $$
declare
  g jsonb;
  v_size int;
  v_members text[];
  v_order text[];
  v_scores text[];
begin
  if e.type = 'tie.resolved' then
    for g in select value from jsonb_array_elements(e.payload -> 'groups') loop
      select array_agg(x order by x) into v_members from jsonb_array_elements_text(g -> 'members') x;
      select array_agg(x order by x) into v_order from jsonb_array_elements_text(g -> 'order') x;
      if v_members is distinct from v_order
         or cardinality(v_members) <> (select count(distinct x) from unnest(v_members) x) then
        return 'tie_order_not_permutation';
      end if;
      if g ? 'shootoff_scores' then
        select array_agg(x ->> 'entry_id' order by x ->> 'entry_id') into v_scores
        from jsonb_array_elements(g -> 'shootoff_scores') x;
        if g ->> 'method' <> 'shootoff' or v_scores is distinct from v_members then
          return 'tie_shootoff_scores_invalid';
        end if;
      end if;
      if g ->> 'method' = 'draw' and not exists (
          select 1 from public.draw_ticket t
          where t.token = nullif(current_setting('nysana.draw_ticket', true), '')::uuid
            and t.tx_id = pg_current_xact_id()) then
        return 'draw_outside_draw_lots';
      end if;
    end loop;
  elsif e.type = 'seed.swapped' then
    select st.bracket_size into v_size from public.stage st where st.id = e.stage_id;
    if v_size is null or (e.payload ->> 'seed_a')::int > v_size
       or (e.payload ->> 'seed_b')::int > v_size then
      return 'seed_out_of_range';
    end if;
  elsif e.type = 'quarantine.resolved' then
    -- нужен event_ids или непустой filter (пустой filter разрешил бы весь карантин)
    if not (e.payload ? 'event_ids' or (e.payload -> 'filter') <> '{}'::jsonb) then
      return 'quarantine_selector_invalid';
    end if;
    if (e.payload #>> '{filter,client_seq_from}')::bigint
       > (e.payload #>> '{filter,client_seq_to}')::bigint then
      return 'quarantine_selector_invalid';
    end if;
  elsif e.type = 'rules.reapproval_signed' then
    if (e.payload ->> 'to_version')::int <= (e.payload ->> 'from_version')::int then
      return 'reapproval_version_order';
    end if;
  end if;
  return null;
end $$;
```

(`ingest` пишет `level` в строку журнала через `apply_ctx` — задача 8.)

- [ ] **Step 5: Run all tests**

Run: `npx supabase db reset && npx supabase test db`
Expected: `Result: PASS`, в том числе без изменений `ingest_identity`, `ingest_content` и `generated/conformance`.

- [ ] **Step 6: Commit**

```bash
git add supabase
git commit -m "feat(db): resolve tournament entities, unit keys and correction targets; section 2.9 structure checks

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---
