### Task 16: Утверждение и переутверждение правил, разбор карантина

**Files:**
- Create: `supabase/migrations/20260924001600_ingest_rules_quarantine.sql`
- Create: `supabase/tests/rules_quarantine.test.sql`

**Interfaces:**
- Consumes:
  - заглушки задачи 12: `cond_rules_quarantine`, `apply_rules_quarantine`, `lock_quarantine`;
  - `ingest_resolve`, `ingest_conditions`, `ingest_apply`, `after_protests`, `authority_ok`, `role_keys`;
  - `tournament_discipline` (`params_validated_hash` пишет воркер), настройка `settings.reapproval.signer_roles`.
- Produces:
  - `nysana_private.quarantine_selection(e public.event_log) returns setof public.event_log` — события турнира в карантине без исхода, по `event_ids` и/или `filter` (`device_id`, `lease_id`, `client_seq_from`, `client_seq_to`, `reason_code` = `ingest_reason`), в порядке `seq`;
  - `lock_quarantine` — этапы выбранных событий `FOR UPDATE` строго в порядке `stage_id` (решение плана 12), затем их единицы `FOR UPDATE` в порядке `id`: два пересекающихся массовых разбора не создают взаимной блокировки (тест — задача 23);
  - условия и переходы:

    | Событие | Условия | Применение |
    |---|---|---|
    | `rules.approve` | уже утверждено → `rules_already_approved`; `params_validated_hash` пуст, есть `params_errors` или `payload.rules_hash ≠ params_validated_hash` → `params_not_validated` | `rules_hash`, `approved_event_id` |
    | `rules.reapproval_signed` | не утверждено → `rules_not_approved`; `from_version ≠ format_version` → `reapproval_from_mismatch`; роль не в `settings.reapproval.signer_roles` → `not_signer`; этот `person` уже подписал тот же переход → `duplicate_signature`; среди затронутых этапов есть `certified`/`published`, а `authority_ref` не указывает на решение окончательной инстанции (`final_instance_ok`, задача 15) → **отказ** `authority_required` | на 2-й подписи разных `person`: `recompute_job(reason = 'rules_reapproved', scope = {tournament_discipline_id, from_version, to_version, reapproval_event_id, stages: [{stage_id, lifecycle_before}]})` — по нему воркер пишет `rules_change_report`; `format_version = to_version`; затронутые этапы `validated`/`certified`/`published` → `open` (решение плана 13; опубликованный этап публикуется заново только после новой сертификации) |
    | `quarantine.resolved` | выборка пуста → `nothing_to_resolve` | по каждому событию выборки пишется `quarantine_outcome`: при `reject` — отказ; при `accept` дополнительные условия проверяются заново (решение плана 2): при отказе условия — исход `reject` с причиной, иначе `accept`, затем `ingest_apply` и `after_protests` |

- [ ] **Step 1: Write the failing test**

`supabase/tests/rules_quarantine.test.sql`:

```sql
begin;
\ir _support/helpers.psql
select plan(24);

do $$
begin
  perform tests.world();
  perform tests.force_start(tests.wid('s1'));
  perform tests.put('d1', tests.device(tests.wid('u_j1'))::text);
  perform tests.put('stale', tests.lease(tests.wid('u_j1'), tests.val('d1')::uuid,
    '{"targets": [1]}', '30 seconds')::text);
  perform tests.put('auth', tests.raw_event('protest.legacy_decided', tests.wid('s1'),
    '{"level": "unit"}')::text);
end $$;

create function pg_temp.td(p_type text, p_payload jsonb, p_extra jsonb default '{}') returns jsonb
language sql as $$
  select tests.ev(p_type, jsonb_build_object('tournament_discipline_id', tests.wid('td')) || p_payload, p_extra)
$$;
create function pg_temp.endev(p_type text, p_entry text, p_end int, p_seq int default null) returns jsonb
language sql as $$
  select tests.ev(p_type,
    jsonb_build_object('subject', jsonb_build_object('subject', 'end', 'entry_id', tests.wid(p_entry), 'end', p_end))
    || case when p_type = 'score.entered' then '{"value": {"kind": "total", "total": 7}}'::jsonb else '{}'::jsonb end,
    jsonb_build_object('stage_id', tests.wid('s1'))
    || case when p_seq is null then '{}'::jsonb else jsonb_build_object(
         'device_id', tests.val('d1'), 'lease_id', tests.val('stale'), 'client_seq', p_seq) end)
$$;
create function pg_temp.resolve(p_outcome text, p_selector jsonb) returns jsonb
language sql as $$
  select tests.ev('quarantine.resolved', jsonb_build_object('outcome', p_outcome) || p_selector)
$$;
create function pg_temp.outcome(p_key text) returns text language sql as $$
  select outcome || coalesce(':' || reason, '') from public.quarantine_outcome where event_id = tests.val(p_key)::uuid
$$;

-- утверждение правил
do $$ begin perform tests.login(tests.wid('u_td')); end $$;
set local role authenticated;
select is(tests.sub(pg_temp.td('rules.approve', jsonb_build_object('rules_hash', repeat('a', 64)))),
  'rejected:params_not_validated', 'params must be validated by the worker first');
reset role;
-- срез v1: параметры с entry_mode double или match.sets воркер отклоняет
-- (params_errors) — утвердить их нельзя
update public.tournament_discipline
  set params_validated_hash = repeat('a', 64),
      params_errors = '[{"path": "$.stages[0].params.entry_mode", "code": "not_enabled_in_v1"}]'
  where id = tests.wid('td');
set local role authenticated;
select is(tests.sub(pg_temp.td('rules.approve', jsonb_build_object('rules_hash', repeat('a', 64)))),
  'rejected:params_not_validated', 'parameters with worker errors (e.g. double entry) are not approvable');
reset role;
update public.tournament_discipline set params_errors = null where id = tests.wid('td');
set local role authenticated;
select is(tests.sub(pg_temp.td('rules.approve', jsonb_build_object('rules_hash', repeat('b', 64)))),
  'rejected:params_not_validated', 'the approved hash must be the validated one');
select is(tests.sub(pg_temp.td('rules.approve', jsonb_build_object('rules_hash', repeat('a', 64)))),
  'accepted', 'technical delegate approves validated rules');
select is(tests.sub(pg_temp.td('rules.approve', jsonb_build_object('rules_hash', repeat('a', 64)))),
  'rejected:rules_already_approved', 'rules are approved once');
reset role;
select ok((select approved_event_id is not null and rules_hash = repeat('a', 64)
           from public.tournament_discipline where id = tests.wid('td')), 'approval is recorded');

-- переутверждение: две подписи разных людей, откат validated
update public.stage set lifecycle = 'validated' where id = tests.wid('s1');
set local role authenticated;
select is(tests.sub(pg_temp.td('rules.reapproval_signed', '{"from_version": 2, "to_version": 3, "reason_code": "bug"}')),
  'rejected:reapproval_from_mismatch', 'reapproval starts from the current version');
select is(tests.sub(pg_temp.td('rules.reapproval_signed', '{"from_version": 1, "to_version": 2, "reason_code": "bug"}')),
  'accepted', 'first reapproval signature');
select is(tests.sub(pg_temp.td('rules.reapproval_signed', '{"from_version": 1, "to_version": 2, "reason_code": "bug"}')),
  'rejected:duplicate_signature', 'one person signs once');
reset role;
select is((select format_version from public.tournament_discipline where id = tests.wid('td')), 1,
  'one signature does not change the version');
do $$ begin perform tests.login(tests.wid('u_hj')); end $$;
set local role authenticated;
select is(tests.sub(pg_temp.td('rules.reapproval_signed', '{"from_version": 1, "to_version": 2, "reason_code": "bug"}')),
  'accepted', 'second signature');
reset role;
select is((select format_version || ':' || (select lifecycle::text from public.stage where id = tests.wid('s1'))
           from public.tournament_discipline where id = tests.wid('td')),
  '2:open', 'the second signature switches the version and rolls validated stages back');
-- опубликованный этап: без решения окончательной инстанции — отказ;
-- с ним — откат в open, повторная публикация только после новой
-- сертификации, задание пересчёта для rules_change_report (§4.6)
update public.stage set lifecycle = 'published' where id = tests.wid('s1');
do $$ begin perform tests.login(tests.wid('u_td')); end $$;
set local role authenticated;
select is(tests.sub(pg_temp.td('rules.reapproval_signed', '{"from_version": 2, "to_version": 3, "reason_code": "bug"}')),
  'rejected:authority_required', 'a published stage needs the final-instance decision');
select is(tests.sub(pg_temp.td('rules.reapproval_signed', '{"from_version": 2, "to_version": 3, "reason_code": "bug"}',
    jsonb_build_object('authority_ref', tests.val('auth')))),
  'accepted', 'with the final-instance decision the first signature is accepted');
reset role;
do $$ begin perform tests.login(tests.wid('u_hj')); end $$;
set local role authenticated;
select is(tests.sub(pg_temp.td('rules.reapproval_signed', '{"from_version": 2, "to_version": 3, "reason_code": "bug"}',
    jsonb_build_object('authority_ref', tests.val('auth')))),
  'accepted', 'second signature with the decision');
reset role;
select is((select format_version || ':' || (select lifecycle::text from public.stage where id = tests.wid('s1'))
           from public.tournament_discipline where id = tests.wid('td')),
  '3:open', 'the published stage is rolled back to open');
select ok((select scope -> 'stages' @> jsonb_build_array(jsonb_build_object(
              'stage_id', tests.wid('s1'), 'lifecycle_before', 'published'))
           from public.recompute_job
           where reason = 'rules_reapproved' and scope ->> 'to_version' = '3'),
  'the reapproval queues a recompute that lists the previously published stage (rules_change_report)');
do $$ begin perform tests.login(tests.wid('u_director')); end $$;
set local role authenticated;
select is(tests.sub(tests.ev('stage.published', '{}', jsonb_build_object('stage_id', tests.wid('s1')))),
  'rejected:stage_not_certified', 'a rolled-back stage is published again only after recertification');
reset role;
update public.stage set lifecycle = 'open' where id = tests.wid('s1');

-- карантин: истёкшая аренда судьи
do $$ begin perform tests.login(tests.wid('u_j1')); end $$;
set local role authenticated;
do $$
begin
  perform tests.put('qa', tests.submit(pg_temp.endev('score.entered', 'e1', 1, 1)) ->> 'event_id');
  perform tests.submit(pg_temp.endev('score.entered', 'e2', 1));
  perform tests.put('qb', tests.submit(pg_temp.endev('score.submitted', 'e2', 1, 2)) ->> 'event_id');
  perform tests.submit(pg_temp.endev('score.submitted', 'e2', 1));
  perform tests.put('qc', tests.submit(pg_temp.endev('score.entered', 'e1', 2, 3)) ->> 'event_id');
end $$;
reset role;

do $$ begin perform tests.login(tests.wid('u_hj')); end $$;
set local role authenticated;
select is(tests.sub(pg_temp.resolve('accept', jsonb_build_object('filter',
    jsonb_build_object('device_id', gen_random_uuid())))), 'rejected:nothing_to_resolve',
  'a selector that matches nothing');
select is(tests.sub(pg_temp.resolve('accept', jsonb_build_object('event_ids', jsonb_build_array(tests.val('qa'))))),
  'accepted', 'head judge accepts one event');
do $$
begin
  perform tests.submit(pg_temp.resolve('accept', jsonb_build_object('event_ids', jsonb_build_array(tests.val('qb')))));
  perform tests.submit(pg_temp.resolve('reject', jsonb_build_object('filter',
    jsonb_build_object('device_id', tests.val('d1'), 'reason_code', 'lease_expired'))));
end $$;
reset role;
select is(pg_temp.outcome('qa'), 'accept', 'accepted event gets outcome accept');
select is(pg_temp.outcome('qb'), 'reject:side_submitted',
  'an accepted event that no longer fits is rejected with the reason');
select is(pg_temp.outcome('qc'), 'reject', 'the filter rejects the rest of the device queue');
set local role authenticated;
select is(tests.sub(pg_temp.resolve('accept', jsonb_build_object('filter',
    jsonb_build_object('device_id', tests.val('d1'))))), 'rejected:nothing_to_resolve',
  'resolved events are not resolved twice');
reset role;

select * from finish();
rollback;
```

- [ ] **Step 2: Run test to verify it fails**

Run: `npx supabase db reset && npx supabase test db supabase/tests/rules_quarantine.test.sql`
Expected: FAIL — заглушки принимают всё, исходов карантина нет.

- [ ] **Step 3: Миграция**

`supabase/migrations/20260924001600_ingest_rules_quarantine.sql`:

```sql
-- nysana:migration expand
-- rules.approve (§3.3), переутверждение (§4.6), разбор карантина (§2.8;
-- решения плана 2 и 12).

create function nysana_private.quarantine_selection(e public.event_log)
returns setof public.event_log language sql stable security definer set search_path = '' as $$
  select l.* from public.event_log l
  where l.tournament_id = e.tournament_id
    and l.ingest_status = 'quarantined'
    and not exists (select 1 from public.quarantine_outcome q where q.event_id = l.event_id)
    and (not (e.payload ? 'event_ids') or l.event_id in (
          select x::uuid from jsonb_array_elements_text(e.payload -> 'event_ids') x))
    and (e.payload #>> '{filter,device_id}' is null
         or l.device_id = (e.payload #>> '{filter,device_id}')::uuid)
    and (e.payload #>> '{filter,lease_id}' is null
         or l.lease_id = (e.payload #>> '{filter,lease_id}')::uuid)
    and (e.payload #>> '{filter,client_seq_from}' is null
         or l.client_seq >= (e.payload #>> '{filter,client_seq_from}')::bigint)
    and (e.payload #>> '{filter,client_seq_to}' is null
         or l.client_seq <= (e.payload #>> '{filter,client_seq_to}')::bigint)
    and (e.payload #>> '{filter,reason_code}' is null
         or l.ingest_reason = e.payload #>> '{filter,reason_code}')
  order by l.seq
$$;

create or replace function nysana_private.lock_quarantine(e public.event_log) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform 1 from public.stage s
  where s.id in (select q.stage_id from nysana_private.quarantine_selection(e) q)
  order by s.id for update;
  perform 1 from public.result_unit u
  where u.id in (select q.unit_id from nysana_private.quarantine_selection(e) q)
  order by u.id for update;
end $$;

create function nysana_private.reapproval_stages(p_td uuid) returns setof public.stage
language sql stable security definer set search_path = '' as $$
  select s.* from public.stage s
  join public.competition c on c.id = s.competition_id
  where c.tournament_discipline_id = p_td
$$;

create or replace function nysana_private.cond_rules_quarantine(e public.event_log, ctx jsonb)
returns nysana_private.verdict language plpgsql security definer set search_path = '' as $$
declare
  td public.tournament_discipline;
  v_signers text[];
begin
  if e.type = 'quarantine.resolved' then
    if not exists (select 1 from nysana_private.quarantine_selection(e)) then
      return ('nothing_to_resolve', null)::nysana_private.verdict;
    end if;
    return (null, null)::nysana_private.verdict;
  end if;
  select * into td from public.tournament_discipline t
  where t.id = (e.payload ->> 'tournament_discipline_id')::uuid;
  if e.type = 'rules.approve' then
    if td.approved_event_id is not null then
      return ('rules_already_approved', null)::nysana_private.verdict;
    end if;
    if td.params_validated_hash is null or td.params_errors is not null
       or td.params_validated_hash <> e.payload ->> 'rules_hash' then
      return ('params_not_validated', null)::nysana_private.verdict;
    end if;
  elsif e.type = 'rules.reapproval_signed' then
    if td.approved_event_id is null then
      return ('rules_not_approved', null)::nysana_private.verdict;
    end if;
    if (e.payload ->> 'from_version')::int <> td.format_version then
      return ('reapproval_from_mismatch', null)::nysana_private.verdict;
    end if;
    select array(select jsonb_array_elements_text(t.settings #> '{reapproval,signer_roles}'))
    into v_signers from public.tournament t where t.id = e.tournament_id;
    if not (nysana_private.role_keys(e.tournament_id, e.author_person_id, e.server_received_at)
            && v_signers) then
      return ('not_signer', null)::nysana_private.verdict;
    end if;
    if exists (select 1 from public.event_log l
               where l.type = 'rules.reapproval_signed' and l.ingest_status = 'accepted'
                 and l.payload ->> 'tournament_discipline_id' = e.payload ->> 'tournament_discipline_id'
                 and l.payload ->> 'from_version' = e.payload ->> 'from_version'
                 and l.payload ->> 'to_version' = e.payload ->> 'to_version'
                 and l.author_person_id = e.author_person_id) then
      return ('duplicate_signature', null)::nysana_private.verdict;
    end if;
    -- §4.6: затронут certified/published этап — нужно решение окончательной
    -- инстанции; без него событие отклоняется (не карантин)
    if exists (select 1 from nysana_private.reapproval_stages(td.id) s
               where s.lifecycle in ('certified', 'published'))
       and not nysana_private.final_instance_ok(e) then
      return ('authority_required', null)::nysana_private.verdict;
    end if;
  end if;
  return (null, null)::nysana_private.verdict;
end $$;

create or replace function nysana_private.apply_rules_quarantine(e public.event_log, ctx jsonb)
returns void language plpgsql security definer set search_path = '' as $$
declare
  v_td uuid := (e.payload ->> 'tournament_discipline_id')::uuid;
  v_signed int;
  l public.event_log;
  v_ctx jsonb;
  v_reason text;
begin
  if e.type = 'rules.approve' then
    update public.tournament_discipline
    set rules_hash = e.payload ->> 'rules_hash', approved_event_id = e.event_id
    where id = v_td;
  elsif e.type = 'rules.reapproval_signed' then
    select count(distinct p) into v_signed from (
      select l2.author_person_id p from public.event_log l2
      where l2.type = 'rules.reapproval_signed' and l2.ingest_status = 'accepted'
        and l2.payload ->> 'tournament_discipline_id' = e.payload ->> 'tournament_discipline_id'
        and l2.payload ->> 'from_version' = e.payload ->> 'from_version'
        and l2.payload ->> 'to_version' = e.payload ->> 'to_version'
      union all select e.author_person_id) sig;
    if v_signed >= 2 then
      -- задание воркеру: пересчёт и rules_change_report (§4.6, §5.3); в
      -- scope — затронутые этапы с их состоянием до отката
      insert into public.recompute_job (scope, reason, priority, requested_by)
      select jsonb_build_object(
               'tournament_discipline_id', v_td,
               'from_version', (e.payload ->> 'from_version')::int,
               'to_version', (e.payload ->> 'to_version')::int,
               'reapproval_event_id', e.event_id,
               'stages', coalesce(jsonb_agg(jsonb_build_object(
                 'stage_id', s.id, 'lifecycle_before', s.lifecycle) order by s.id), '[]'::jsonb)),
             'rules_reapproved', 100, e.author_user_id
      from nysana_private.reapproval_stages(v_td) s;
      update public.tournament_discipline
      set format_version = (e.payload ->> 'to_version')::int where id = v_td;
      update public.stage set lifecycle = 'open'
      where id in (select s.id from nysana_private.reapproval_stages(v_td) s)
        and lifecycle in ('validated', 'certified', 'published');
    end if;
  elsif e.type = 'quarantine.resolved' then
    for l in select * from nysana_private.quarantine_selection(e) loop
      v_reason := null;
      if e.payload ->> 'outcome' = 'accept' then
        v_ctx := nysana_private.ingest_resolve(l);
        v_reason := coalesce(v_ctx ->> 'reject',
                             (nysana_private.ingest_conditions(l, v_ctx)).reject);
      end if;
      insert into public.quarantine_outcome (event_id, resolution_event_id, tournament_id, org_id, outcome, reason)
      values (l.event_id, e.event_id, e.tournament_id, e.org_id,
              case when e.payload ->> 'outcome' = 'accept' and v_reason is null then 'accept' else 'reject' end,
              v_reason);
      if e.payload ->> 'outcome' = 'accept' and v_reason is null then
        perform nysana_private.ingest_apply(l, v_ctx);
        perform nysana_private.after_protests(l);
      end if;
    end loop;
  end if;
end $$;
```

- [ ] **Step 4: Run all tests**

Run: `npx supabase db reset && npx supabase test db`
Expected: `Result: PASS`.

- [ ] **Step 5: Commit**

```bash
git add supabase
git commit -m "feat(db): rules approval and reapproval, bulk quarantine resolution with re-checked conditions

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---
