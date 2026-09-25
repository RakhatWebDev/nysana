### Task 15: Жизненный цикл этапа — закрытие ввода, актуальность, сертификация, отзыв, публикация

**Files:**
- Create: `supabase/migrations/20260924001500_ingest_lifecycle.sql`
- Create: `supabase/tests/lifecycle.test.sql`

**Interfaces:**
- Consumes:
  - заглушки `cond_lifecycle` и `apply_lifecycle` (задача 12);
  - `proj_stage_status` (пишет воркер; в тестах — фикстура), `quarantine_outcome`, `protest_case`, `recompute_stage_deadlines`, `role_keys`, `authority_ok`;
  - настройки турнира `settings.certification.required_signers` и `settings.certification.signer_roles`.
- Produces:
  - `nysana_private.final_instance_ok(e public.event_log) returns boolean` — `authority_ref` указывает на принятое решение окончательной инстанции турнира: `appeal.decided`, если `settings.appeals.enabled`, иначе `protest.decision_signed` решённого протеста или `protest.legacy_decided` (используют отзыв сертификации и переутверждение правил, задача 16);
  - `nysana_private.blocking_flags() returns text[]` — 11 кодов §2.8;
  - `nysana_private.stage_fresh(p_stage uuid) returns boolean` — проверка актуальности §2.8:
    - строка `proj_stage_status` есть и в ней нет `error`;
    - нет событий этапа (`accepted`/`quarantined`) с `(tx_id, seq)` выше курсора, кроме событий своей транзакции;
    - нет неразобранного карантина;
    - нет ни одного флага из `blocking_flags()` (формат элемента `flags`: `code` или `code:ref`);
  - условия и переходы:

    | Событие | Условия | Переход |
    |---|---|---|
    | `stage.scoring_closed` | этап `open`; ввод ещё не закрыт (`scoring_closed`); нет сторон в `entered` (`units_not_submitted`) | `scoring_closed_at = effective_at`, пересчёт дедлайнов этапа |
    | `stage.validated` | `open`; `stage_fresh` (`not_fresh`); нет протестов `open`/`disagreement` (`open_protests`); нет дедлайна позже `server_received_at` (`protest_window_open`) | → `validated` |
    | `stage.certified` | `validated` (`stage_not_validated`); `stage_fresh`; роль автора среди подписантов (`not_signer`); этот `person` ещё не подписывал текущий цикл (`duplicate_signature`) | → `certified` на `required_signers`-й подписи разных `person` |
    | `stage.published` | `certified` (`stage_not_certified`) | → `published` |
    | `certification.revoked` | этап не `open` (`stage_not_validated`); из `certified`/`published` — только с `authority_ref` на решение окончательной инстанции (`final_instance_ok`), иначе карантин `authority_required` | → `open` |
    | `stage.legacy_certified` | `open` | → `certified` |

    Цикл подписей — подписи `stage.certified` с `stage_event_no` больше, чем у последнего принятого `stage.validated` этапа. Все типы группы требуют начатого этапа (`stage_not_started`).

- [ ] **Step 1: Write the failing test**

`supabase/tests/lifecycle.test.sql`:

```sql
begin;
\ir _support/helpers.psql
select plan(22);

do $$
begin
  perform tests.world();
  perform tests.world('b');
  update public.tournament
    set settings = jsonb_set(settings, '{certification,required_signers}', '2')
    where id = tests.wid('t');
  perform tests.force_start(tests.wid('s1'));
  perform tests.put('decision', tests.raw_event('protest.legacy_decided', tests.wid('s1'),
    '{"level": "unit"}')::text);
  perform tests.put('qres', tests.raw_event('quarantine.resolved', tests.wid('s1'),
    '{"level": "tournament"}')::text);
end $$;

create function pg_temp.endev(p_type text, p_entry text, p_end int) returns jsonb
language sql as $$
  select tests.ev(p_type,
    jsonb_build_object('subject', jsonb_build_object('subject', 'end', 'entry_id', tests.wid(p_entry), 'end', p_end))
    || case when p_type = 'score.entered' then '{"value": {"kind": "total", "total": 7}}'::jsonb else '{}'::jsonb end,
    jsonb_build_object('stage_id', tests.wid('s1')))
$$;
create function pg_temp.life(p_type text, p_extra jsonb default '{}', p_payload jsonb default '{}',
                             p_stage text default 's1', p_world text default 'a') returns jsonb
language sql as $$
  select tests.ev(p_type, p_payload,
    jsonb_build_object('stage_id', tests.wid(p_stage, p_world)) || p_extra, p_world)
$$;
create function pg_temp.lc() returns text language sql as $$
  select lifecycle::text from public.stage where id = tests.wid('s1')
$$;

do $$ begin perform tests.login(tests.wid('u_j1')); end $$;
set local role authenticated;
do $$
begin
  perform tests.submit(pg_temp.endev('score.entered', 'e1', 1));
  perform tests.submit(pg_temp.endev('score.submitted', 'e1', 1));
  perform tests.submit(pg_temp.endev('score.entered', 'e2', 1));
end $$;
reset role;

do $$ begin perform tests.login(tests.wid('u_hj')); end $$;
set local role authenticated;
select is(tests.sub(pg_temp.life('stage.validated')), 'rejected:not_fresh',
  'validation needs a fresh projection');
select is(tests.sub(pg_temp.life('stage.scoring_closed')), 'rejected:units_not_submitted',
  'closing waits for every existing side to be submitted');
reset role;
do $$ begin perform tests.login(tests.wid('u_j1')); end $$;
set local role authenticated;
do $$ begin perform tests.submit(pg_temp.endev('score.submitted', 'e2', 1)); end $$;
reset role;
do $$ begin perform tests.login(tests.wid('u_hj')); end $$;
set local role authenticated;
select is(tests.sub(pg_temp.life('stage.scoring_closed')), 'accepted', 'scoring closes');
select is(tests.sub(pg_temp.life('stage.scoring_closed')), 'rejected:scoring_closed', 'closing is once');
reset role;

-- проекция воркера (фикстура): курсор на последнем событии этапа (все события теста — в этой транзакции), флаг равенства
insert into public.proj_stage_status (stage_id, tournament_id, cursor_tx, cursor_seq,
  computed_at_stage_event_no, flags, computed_at_seq, core_version)
select tests.wid('s1'), tests.wid('t'), pg_current_xact_id(), max(seq), 0, '{tie_unresolved:tb:0}', max(seq), 'test'
from public.event_log where stage_id = tests.wid('s1');
set local role authenticated;
select is(tests.sub(pg_temp.life('stage.validated')), 'rejected:not_fresh', 'a blocking flag blocks validation');
reset role;
update public.proj_stage_status set flags = '{}' where stage_id = tests.wid('s1');
set local role authenticated;
select is(tests.sub(pg_temp.life('stage.validated')), 'rejected:protest_window_open',
  'validation waits for protest windows to close');
reset role;
update public.result_unit_side s set protest_deadline = now() - interval '1 minute'
  from public.result_unit u where u.id = s.unit_id and u.stage_id = tests.wid('s1');
do $$ begin perform tests.put('q', tests.raw_event('score.entered', tests.wid('s1'),
  '{"ingest_status": "quarantined", "level": "unit"}')::text); end $$;
set local role authenticated;
select is(tests.sub(pg_temp.life('stage.validated')), 'rejected:not_fresh',
  'an unresolved quarantine blocks validation');
reset role;
insert into public.quarantine_outcome (event_id, resolution_event_id, tournament_id, org_id, outcome)
values (tests.val('q')::uuid, tests.val('decision')::uuid, tests.wid('t'), tests.wid('org'), 'reject');
set local role authenticated;
select is(tests.sub(pg_temp.life('stage.validated')), 'accepted', 'fresh stage is validated');
reset role;
select is(pg_temp.lc(), 'validated', 'stage is validated');

-- после validated исправления закрыты (id цели — от postgres)
do $$ begin perform tests.put('first_entry', (select event_id from public.event_log
  where type = 'score.entered' and ingest_status = 'accepted' order by seq limit 1)::text); end $$;
set local role authenticated;
select is(tests.sub(tests.ev('score.voided', '{"reason_code": "typo"}', jsonb_build_object(
    'stage_id', tests.wid('s1'), 'supersedes_event_id', tests.val('first_entry')))),
  'rejected:stage_not_open', 'no corrections after validation');
reset role;

-- подписи: technical_delegate + head_judge, две разные person
do $$ begin perform tests.login(tests.wid('u_td')); end $$;
set local role authenticated;
select is(tests.sub(pg_temp.life('stage.certified')), 'accepted', 'first signature');
select is(tests.sub(pg_temp.life('stage.certified')), 'rejected:duplicate_signature', 'one person signs once');
reset role;
select is(pg_temp.lc(), 'validated', 'one of two signatures does not certify');
do $$ begin perform tests.login(tests.wid('u_hj')); end $$;
set local role authenticated;
select is(tests.sub(pg_temp.life('stage.certified')), 'accepted', 'second signature');
reset role;
select is(pg_temp.lc(), 'certified', 'two signatures of different people certify');

do $$ begin perform tests.login(tests.wid('u_director')); end $$;
set local role authenticated;
select is(tests.sub(pg_temp.life('stage.published')), 'accepted', 'director publishes');
reset role;

-- отзыв сертификации
do $$ begin perform tests.login(tests.wid('u_td')); end $$;
set local role authenticated;
select is(tests.sub(pg_temp.life('certification.revoked', '{}', '{"reason_code": "protest"}')),
  'quarantined:authority_required', 'revoking a published stage needs the final-instance decision');
select is(tests.sub(pg_temp.life('certification.revoked',
    jsonb_build_object('authority_ref', tests.val('qres')), '{"reason_code": "protest"}')),
  'quarantined:authority_required', 'a quarantine resolution is not a final-instance decision');
select is(tests.sub(pg_temp.life('certification.revoked',
    jsonb_build_object('authority_ref', tests.val('decision')), '{"reason_code": "protest"}')),
  'accepted', 'revocation with authority');
reset role;
select is(pg_temp.lc(), 'open', 'revocation reopens the stage');
do $$ begin perform tests.login(tests.wid('u_director')); end $$;
set local role authenticated;
select is(tests.sub(pg_temp.life('stage.published')), 'rejected:stage_not_certified', 'only a certified stage is published');
reset role;

-- импорт: legacy-сертификация
update public.tournament set import_owned = true,
  settings = settings || '{"import_mode": true}' where id = tests.wid('t', 'b');
do $$
begin
  perform tests.force_start(tests.wid('s1', 'b'));
  perform tests.login(tests.wid('u_hj', 'b'));
end $$;
set local role nysana_import;
do $$
begin
  perform tests.submit(pg_temp.life('stage.legacy_certified',
    '{"source": "legacy_import", "client_recorded_at": "2026-09-11T12:00:00Z"}', '{}', 's1', 'b'));
end $$;
reset role;
select is((select lifecycle::text from public.stage where id = tests.wid('s1', 'b')), 'certified',
  'legacy certification certifies the imported stage');

select * from finish();
rollback;
```

- [ ] **Step 2: Run test to verify it fails**

Run: `npx supabase db reset && npx supabase test db supabase/tests/lifecycle.test.sql`
Expected: FAIL — заглушки принимают всё, `lifecycle` не меняется.

- [ ] **Step 3: Миграция**

`supabase/migrations/20260924001500_ingest_lifecycle.sql`:

```sql
-- nysana:migration expand
-- Жизненный цикл этапа (§2.5), проверка актуальности (§2.8), подписи
-- сертификации, отзыв, публикация, legacy-сертификация (§7.5).

create function nysana_private.blocking_flags() returns text[]
language sql immutable set search_path = '' as $$
  select array['score_conflict', 'tie_unresolved', 'tie_resolution_stale',
               'tie_order_contradicts_score', 'invalid_value', 'incomplete_value',
               'bracket_conflict', 'protest_board_disagreement', 'match_completion_missing',
               'match_completion_invalid', 'shootoff_exhausted']
$$;

create function nysana_private.stage_fresh(p_stage uuid) returns boolean
language plpgsql stable security definer set search_path = '' as $$
declare p public.proj_stage_status;
begin
  select * into p from public.proj_stage_status where stage_id = p_stage;
  if not found or p.error is not null then
    return false;
  end if;
  if exists (
      select 1 from public.event_log l
      where l.stage_id = p_stage and l.ingest_status in ('accepted', 'quarantined')
        and (l.tx_id, l.seq) > (p.cursor_tx, p.cursor_seq)
        and l.tx_id <> pg_current_xact_id()) then
    return false;
  end if;
  if exists (
      select 1 from public.event_log l
      where l.stage_id = p_stage and l.ingest_status = 'quarantined'
        and not exists (select 1 from public.quarantine_outcome q where q.event_id = l.event_id)) then
    return false;
  end if;
  if exists (select 1 from unnest(p.flags) f
             where split_part(f, ':', 1) = any (nysana_private.blocking_flags())) then
    return false;
  end if;
  return true;
end $$;

-- Решение окончательной инстанции (§2.5): жюри, если апелляции включены,
-- иначе решение коллегии по протестам (в силе) или перенесённое решение.
create function nysana_private.final_instance_ok(e public.event_log) returns boolean
language sql stable security definer set search_path = '' as $$
  select e.authority_ref is not null and exists (
    select 1 from public.event_log a
    join public.tournament t on t.id = a.tournament_id
    where a.event_id = e.authority_ref
      and a.tournament_id = e.tournament_id
      and a.ingest_status = 'accepted'
      and case when coalesce((t.settings #>> '{appeals,enabled}')::boolean, false)
               then a.type = 'appeal.decided'
               else a.type = 'protest.legacy_decided'
                    or (a.type = 'protest.decision_signed' and exists (
                          select 1 from public.protest_case c
                          where c.id = (a.payload ->> 'protest_id')::uuid and c.status = 'decided'))
          end)
$$;

create function nysana_private.cert_cycle_start(p_stage uuid) returns int
language sql stable security definer set search_path = '' as $$
  select coalesce(max(l.stage_event_no), 0) from public.event_log l
  where l.stage_id = p_stage and l.type = 'stage.validated' and l.ingest_status = 'accepted'
$$;

create or replace function nysana_private.cond_lifecycle(e public.event_log, ctx jsonb)
returns nysana_private.verdict language plpgsql security definer set search_path = '' as $$
declare
  s public.stage;
  v_signers text[];
begin
  select * into s from public.stage where id = e.stage_id;
  if s.started_at is null then
    return ('stage_not_started', null)::nysana_private.verdict;
  end if;
  if e.type = 'stage.scoring_closed' then
    if s.lifecycle <> 'open' then
      return ('stage_not_open', null)::nysana_private.verdict;
    end if;
    if s.scoring_closed_at is not null then
      return ('scoring_closed', null)::nysana_private.verdict;
    end if;
    if exists (select 1 from public.result_unit_side sd
               join public.result_unit u on u.id = sd.unit_id
               where u.stage_id = s.id and sd.authority_state = 'entered') then
      return ('units_not_submitted', null)::nysana_private.verdict;
    end if;
  elsif e.type = 'stage.validated' then
    if s.lifecycle <> 'open' then
      return ('stage_not_open', null)::nysana_private.verdict;
    end if;
    if not nysana_private.stage_fresh(s.id) then
      return ('not_fresh', null)::nysana_private.verdict;
    end if;
    if exists (select 1 from public.protest_case c
               where c.stage_id = s.id and c.status in ('open', 'disagreement')) then
      return ('open_protests', null)::nysana_private.verdict;
    end if;
    if exists (select 1 from public.result_unit_side sd
               join public.result_unit u on u.id = sd.unit_id
               where u.stage_id = s.id and sd.protest_deadline > e.server_received_at) then
      return ('protest_window_open', null)::nysana_private.verdict;
    end if;
  elsif e.type = 'stage.certified' then
    if s.lifecycle <> 'validated' then
      return ('stage_not_validated', null)::nysana_private.verdict;
    end if;
    if not nysana_private.stage_fresh(s.id) then
      return ('not_fresh', null)::nysana_private.verdict;
    end if;
    select array(select jsonb_array_elements_text(t.settings #> '{certification,signer_roles}'))
    into v_signers from public.tournament t where t.id = e.tournament_id;
    if not (nysana_private.role_keys(e.tournament_id, e.author_person_id, e.server_received_at)
            && v_signers) then
      return ('not_signer', null)::nysana_private.verdict;
    end if;
    if exists (select 1 from public.event_log l
               where l.stage_id = s.id and l.type = 'stage.certified' and l.ingest_status = 'accepted'
                 and l.stage_event_no > nysana_private.cert_cycle_start(s.id)
                 and l.author_person_id = e.author_person_id) then
      return ('duplicate_signature', null)::nysana_private.verdict;
    end if;
  elsif e.type = 'stage.published' then
    if s.lifecycle <> 'certified' then
      return ('stage_not_certified', null)::nysana_private.verdict;
    end if;
  elsif e.type = 'certification.revoked' then
    if s.lifecycle = 'open' then
      return ('stage_not_validated', null)::nysana_private.verdict;
    end if;
    if s.lifecycle in ('certified', 'published') and not nysana_private.final_instance_ok(e) then
      return (null, 'authority_required')::nysana_private.verdict;
    end if;
  elsif e.type = 'stage.legacy_certified' then
    if s.lifecycle <> 'open' then
      return ('stage_not_open', null)::nysana_private.verdict;
    end if;
  end if;
  return (null, null)::nysana_private.verdict;
end $$;

create or replace function nysana_private.apply_lifecycle(e public.event_log, ctx jsonb)
returns void language plpgsql security definer set search_path = '' as $$
declare
  v_required int;
  v_signed int;
begin
  if e.type = 'stage.scoring_closed' then
    update public.stage set scoring_closed_at = e.effective_at where id = e.stage_id;
    perform nysana_private.recompute_stage_deadlines(e.stage_id);
  elsif e.type = 'stage.validated' then
    update public.stage set lifecycle = 'validated' where id = e.stage_id;
  elsif e.type = 'stage.certified' then
    select coalesce((t.settings #>> '{certification,required_signers}')::int, 1)
    into v_required from public.tournament t where t.id = e.tournament_id;
    select count(distinct p) into v_signed from (
      select l.author_person_id p from public.event_log l
      where l.stage_id = e.stage_id and l.type = 'stage.certified' and l.ingest_status = 'accepted'
        and l.stage_event_no > nysana_private.cert_cycle_start(e.stage_id)
      union all select e.author_person_id) sig;
    if v_signed >= v_required then
      update public.stage set lifecycle = 'certified' where id = e.stage_id;
    end if;
  elsif e.type = 'stage.published' then
    update public.stage set lifecycle = 'published' where id = e.stage_id;
  elsif e.type = 'certification.revoked' then
    update public.stage set lifecycle = 'open' where id = e.stage_id;
  elsif e.type = 'stage.legacy_certified' then
    update public.stage set lifecycle = 'certified' where id = e.stage_id;
  end if;
end $$;
```

- [ ] **Step 4: Run all tests**

Run: `npx supabase db reset && npx supabase test db`
Expected: `Result: PASS`.

- [ ] **Step 5: Commit**

```bash
git add supabase
git commit -m "feat(db): stage lifecycle with freshness check, certification signatures, revoke and publish

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---
