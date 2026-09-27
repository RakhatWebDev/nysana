### Task 20: RLS — арендатор, персонал, делегация, область судьи; гранты колонок

**Files:**
- Create: `supabase/migrations/20260924002000_rls.sql`
- Create: `supabase/tests/rls.test.sql`
- Modify: `supabase/tests/_support/helpers.psql`

**Interfaces:**
- Consumes: `has_perm`, `is_staff`, `is_org_admin`, `is_platform_operator`, `covers_area`, `covers_stage`, `area_of`.
- Produces:
  - функции `nysana_private.tournament_org(p_t uuid)`, `can_read(p_t uuid)` (персонал турнира, администратор организации-хозяина или оператор), `can_configure(p_t uuid)` (`tournament.configure`, администратор организации или оператор), `can_read_side(p_unit uuid, p_side smallint)` (область заявки стороны);
  - политики `authenticated` по таблице ниже; всё, что в ней не разрешено, запрещено. Для `anon` отозваны все права на базовые таблицы (публичное чтение — задача 21). У `anon` и `authenticated` отозваны `TRUNCATE`, `TRIGGER`, `REFERENCES` (TRUNCATE обходит RLS);
  - гранты колонок:
    - `person` — чтение без `birth_date` и полей согласия, кроме `consent_status` и `consent_scope`;
    - `stage` — изменение только `params`, `protest_window`, `seq` (и только до старта — политикой);
    - `tournament_discipline` — изменение только `params`;
  - помощник `tests.count_as(p_sql text) returns bigint` — выполняет `select count(*) from (<p_sql>)` от текущей роли.

| Таблица | Чтение | Запись |
|---|---|---|
| `organization` | администратор, оператор, персонал её турниров | вставка — оператор; изменение — администратор |
| `app_user` | своя строка | своя строка |
| `platform_staff` | своя строка, оператор | — |
| `org_membership` | своя строка, администратор организации | администратор организации |
| `device` | свои устройства | — (через функции) |
| `role` | системные и своей организации | администратор организации (не системные) |
| `person` | все вошедшие, ограниченные колонки | — (через функции) |
| `person_identifier`, `config_audit`, `ingest_rate`, `draw_ticket`, `worker_*`, `recompute_job` | — (`config_audit` — оператор) | — |
| `person_claim` | автор заявки, `entry.approve` | — (через функции) |
| `claim_candidates` | `entry.approve` | — |
| `judge_accreditation` | все вошедшие | администратор организации-эмитента |
| `discipline` | системные, своей организации, дисциплины турниров, где пользователь — персонал | администратор организации |
| `tournament` | `can_read` | вставка — администратор организации; изменение — `can_configure` |
| `category`, `competition`, `delegation` | `can_read` | `can_configure` |
| `tournament_discipline` | `can_read` | `can_configure` (только `params`) |
| `stage` | `can_read` | `can_configure` и этап не начат |
| `match`, `stage_field`, `result_unit`, `protest_case`, `quarantine_outcome`, `live_timer`, проекции этапа/матча/итогов | `can_read` | — |
| `result_unit_side`, `proj_unit_score` | `can_read_side` | — |
| `entry`, `entry_member` | `can_read` | `entry.approve` |
| `target_assignment` | `can_read` | `draw.manage` |
| `entry_request` | автор, `entry.approve`, `delegation.read` делегации | вставка — `entry.submit` делегации (автор = вызывающий); изменение — `entry.approve` |
| `staff_assignment` | `can_read`, своя строка | `staff.manage` |
| `scoring_lease` | свои аренды, `quarantine.resolve` | — (через функции) |
| `event_log` | свои события, `quarantine.resolve`, `score.correct` | вставка — политика задачи 8 |
| `broadcast_state` | `can_read` | `broadcast.control` |
| `event_payload_schema`, `event_type_rule`, `platform_setting` | все вошедшие | — |

- [ ] **Step 1: Помощник тестов**

Дописать в `supabase/tests/_support/helpers.psql`:

```sql
-- Счёт строк от имени текущей роли (для матрицы RLS).
create function tests.count_as(p_sql text) returns bigint
language plpgsql as $$
declare n bigint;
begin
  execute format('select count(*) from (%s) q', p_sql) into n;
  return n;
end $$;
```

- [ ] **Step 2: Write the failing test**

`supabase/tests/rls.test.sql`:

```sql
begin;
\ir _support/helpers.psql
select plan(57);

do $$
begin
  perform tests.world();
  perform tests.world('b');
  -- турнир B приватный: публичное чтение (задача 21) не должно смешиваться
  -- с проверкой изоляции арендаторов
  update public.tournament set visibility = 'private' where id = tests.wid('t', 'b');
  perform tests.force_start(tests.wid('s1'));
  perform tests.force_start(tests.wid('s1', 'b'));
end $$;

-- стороны подходов: e1 (мишень 1, делегация d1) и e3 (мишень 2, делегация d2)
do $$ begin perform tests.login(tests.wid('u_j1')); end $$;
set local role authenticated;
do $$ begin perform tests.submit(tests.ev('score.entered', jsonb_build_object('subject',
  jsonb_build_object('subject', 'end', 'entry_id', tests.wid('e1'), 'end', 1),
  'value', '{"kind": "total", "total": 5}'::jsonb), jsonb_build_object('stage_id', tests.wid('s1')))); end $$;
reset role;
do $$ begin perform tests.login(tests.wid('u_j2')); end $$;
set local role authenticated;
do $$ begin perform tests.submit(tests.ev('score.entered', jsonb_build_object('subject',
  jsonb_build_object('subject', 'end', 'entry_id', tests.wid('e3'), 'end', 1),
  'value', '{"kind": "total", "total": 5}'::jsonb), jsonb_build_object('stage_id', tests.wid('s1')))); end $$;
reset role;

-- 1) anon не читает служебных и сырых таблиц (20). Публичные таблицы
-- (турнир, этапы, заявки, проекции итогов, таймер) открывает задача 21.
set local role anon;
select throws_ok(format('select 1 from public.%I limit 1', t), '42501', null, 'anon cannot read ' || t)
from unnest(array[
  'organization', 'app_user', 'platform_staff', 'org_membership', 'person_identifier',
  'person_claim', 'claim_candidates', 'tournament_discipline', 'target_assignment',
  'stage_field', 'result_unit', 'result_unit_side', 'staff_assignment', 'scoring_lease',
  'event_log', 'quarantine_outcome', 'protest_case', 'proj_unit_score', 'config_audit',
  'device'
]) t;
reset role;

-- 2) чужой арендатор: главный судья A не видит ни одной строки турнира B (16)
do $$ begin perform tests.login(tests.wid('u_hj')); end $$;
set local role authenticated;
select is(tests.count_as(format('select 1 from public.%I where tournament_id = %L', t, tests.wid('t', 'b'))),
  0::bigint, 'tenant A sees nothing of tenant B in ' || t)
from unnest(array[
  'category', 'competition', 'stage', 'match', 'delegation', 'entry', 'entry_member',
  'target_assignment', 'stage_field', 'result_unit', 'result_unit_side', 'staff_assignment',
  'event_log', 'protest_case', 'live_timer', 'tournament_discipline'
]) t;
select is(tests.count_as(format('select 1 from public.tournament where id = %L', tests.wid('t', 'b'))),
  0::bigint, 'tenant A does not see tournament B');
select is(tests.count_as(format('select 1 from public.tournament where id = %L', tests.wid('t'))),
  1::bigint, 'staff sees own tournament');
reset role;

-- чужой арендатор не пишет
do $$ begin perform tests.login(tests.wid('u_director')); end $$;
set local role authenticated;
update public.tournament set venue = 'hijacked' where id = tests.wid('t', 'b');
select throws_ok(format($f$insert into public.delegation (tournament_id, name, country)
    values (%L, '{"en": "X"}', 'KZ')$f$, tests.wid('t', 'b')),
  '42501', null, 'director of A cannot insert into tournament B');
select lives_ok(format($f$insert into public.delegation (tournament_id, name, country)
    values (%L, '{"en": "X"}', 'KZ')$f$, tests.wid('t')),
  'director configures own tournament');
reset role;
select is((select venue from public.tournament where id = tests.wid('t', 'b')), 'Venue',
  'an update of another tenant''s tournament changes nothing');

-- 3) руководитель делегации: сырые результаты только своей делегации
do $$ begin perform tests.login(tests.wid('u_tm1')); end $$;
set local role authenticated;
select is(tests.count_as(format('select 1 from public.result_unit_side where entry_id = %L', tests.wid('e1'))),
  1::bigint, 'team manager sees own delegation raw results');
select is(tests.count_as(format('select 1 from public.result_unit_side where entry_id = %L', tests.wid('e3'))),
  0::bigint, 'team manager of another delegation sees nothing');
reset role;

-- 4) судья вне области
do $$ begin perform tests.login(tests.wid('u_j1')); end $$;
set local role authenticated;
select is(tests.count_as(format('select 1 from public.result_unit_side where entry_id = %L', tests.wid('e3'))),
  0::bigint, 'judge does not see sides outside the assigned targets');
select is(tests.count_as(format('select 1 from public.event_log where tournament_id = %L', tests.wid('t'))),
  1::bigint, 'judge sees only own events in the log');
reset role;
do $$ begin perform tests.login(tests.wid('u_hj')); end $$;
set local role authenticated;
select is(tests.count_as(format('select 1 from public.event_log where tournament_id = %L', tests.wid('t'))),
  2::bigint, 'head judge sees all events');
reset role;

-- 5) персональные данные и колонки
do $$ begin perform tests.login(tests.wid('u_j1')); end $$;
set local role authenticated;
select throws_ok('select birth_date from public.person limit 1', '42501', null, 'birth dates are not readable');
select lives_ok('select family_name, given_name from public.person limit 1', 'names are readable to signed-in users');
select throws_ok('select value from public.person_identifier limit 1', '42501', null, 'identifiers are not readable');
select throws_ok('truncate public.event_log', '42501', null, 'truncate is not allowed');
select throws_ok(format($f$insert into public.result_unit (stage_id, tournament_id, kind, entry_id, seq)
    values (%L, %L, 'end', %L, 9)$f$, tests.wid('s1'), tests.wid('t'), tests.wid('e1')),
  '42501', null, 'clients never write result tables');
select throws_ok(format($f$insert into public.staff_assignment (tournament_id, person_id, role_id, scope)
    values (%L, %L, (select id from public.role where org_id is null and key = 'jury'), '{}')$f$,
    tests.wid('t'), tests.person_of(tests.wid('u_j1'))),
  '42501', null, 'a judge cannot assign staff');
reset role;

-- 6) этап меняется только до старта и только в разрешённых колонках
do $$ begin perform tests.login(tests.wid('u_director')); end $$;
set local role authenticated;
update public.stage set params = '{"x": 1}' where id = tests.wid('s1');
update public.stage set params = '{"x": 1}' where id = tests.wid('s2');
select throws_ok(format('update public.stage set lifecycle = ''published'' where id = %L', tests.wid('s2')),
  '42501', null, 'lifecycle is not writable by clients');
select lives_ok(format($f$insert into public.staff_assignment (tournament_id, person_id, role_id, scope)
    values (%L, %L, (select id from public.role where org_id is null and key = 'jury'), '{}')$f$,
    tests.wid('t'), tests.person_of(tests.wid('u_none'))),
  'director assigns staff');
reset role;
select is((select params from public.stage where id = tests.wid('s1')), '{}'::jsonb,
  'a started stage is not reconfigured');
select is((select params from public.stage where id = tests.wid('s2')), '{"x": 1}'::jsonb,
  'a stage is configured before its start');

-- 7) представления — security_invoker
select is((select count(*)::int from pg_class c join pg_namespace n on n.oid = c.relnamespace
           where n.nspname = 'public' and c.relkind = 'v'
             and not coalesce(c.reloptions @> array['security_invoker=true'], false)),
  0, 'every public view is security_invoker');

select * from finish();
rollback;
```

(20 + 18 + 3 + 2 + 3 + 6 + 4 + 1 = 57 проверок.)

- [ ] **Step 3: Run test to verify it fails**

Run: `npx supabase db reset && npx supabase test db supabase/tests/rls.test.sql`
Expected: FAIL — `anon` читает таблицы (права Supabase по умолчанию), политик нет.

- [ ] **Step 4: Миграция**

`supabase/migrations/20260924002000_rls.sql`:

```sql
-- nysana:migration expand
-- RLS (§2.1, §3.2, §8.2): арендатор, персонал, делегация, область судьи.

revoke all on all tables in schema public from anon;
revoke truncate, trigger, references on all tables in schema public from authenticated;
alter default privileges in schema public revoke all on tables from anon;
alter default privileges in schema public revoke truncate, trigger, references on tables from authenticated;

create function nysana_private.tournament_org(p_t uuid) returns uuid
language sql stable security definer set search_path = '' as $$
  select org_id from public.tournament where id = p_t
$$;

create function nysana_private.can_read(p_t uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select nysana_private.is_staff(p_t)
      or nysana_private.is_org_admin(nysana_private.tournament_org(p_t))
      or nysana_private.is_platform_operator()
$$;

create function nysana_private.can_configure(p_t uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select nysana_private.has_perm(p_t, 'tournament.configure')
      or nysana_private.is_org_admin(nysana_private.tournament_org(p_t))
      or nysana_private.is_platform_operator()
$$;

create function nysana_private.can_read_side(p_unit uuid, p_side smallint) returns boolean
language sql stable security definer set search_path = '' as $$
  select coalesce((
    select nysana_private.covers_area(u.tournament_id, nysana_private.area_of(u.stage_id, s.entry_id))
    from public.result_unit u
    join public.result_unit_side s on s.unit_id = u.id and s.side = p_side
    where u.id = p_unit), false)
$$;

grant execute on function nysana_private.tournament_org(uuid) to authenticated;
grant execute on function nysana_private.can_read(uuid) to authenticated;
grant execute on function nysana_private.can_configure(uuid) to authenticated;
grant execute on function nysana_private.can_read_side(uuid, smallint) to authenticated;
grant execute on function nysana_private.covers_stage(uuid, uuid) to authenticated;

-- Колонки
revoke select, insert, update, delete on public.person from authenticated;
grant select (id, family_name, given_name, patronymic, latin_name, name_order, sex, country,
              merged_into, consent_status, consent_scope, anonymized_at)
  on public.person to authenticated;
revoke update on public.stage from authenticated;
grant update (params, protest_window, seq) on public.stage to authenticated;
revoke update on public.tournament_discipline from authenticated;
grant update (params) on public.tournament_discipline to authenticated;
revoke insert, update, delete on public.event_log from authenticated;
grant insert on public.event_log to authenticated;
revoke all on public.person_identifier, public.config_audit, public.ingest_rate,
  public.draw_ticket, public.worker_cursor, public.worker_lease, public.recompute_job
  from authenticated;
grant select on public.config_audit to authenticated;

-- Платформа
create policy org_read on public.organization for select to authenticated using (
  nysana_private.is_org_admin(id) or nysana_private.is_platform_operator()
  or exists (select 1 from public.tournament t where t.org_id = id and nysana_private.is_staff(t.id)));
create policy org_insert on public.organization for insert to authenticated
  with check (nysana_private.is_platform_operator());
create policy org_update on public.organization for update to authenticated
  using (nysana_private.is_org_admin(id));

create policy app_user_self on public.app_user for all to authenticated
  using (id = auth.uid()) with check (id = auth.uid());
create policy platform_staff_read on public.platform_staff for select to authenticated
  using (user_id = auth.uid() or nysana_private.is_platform_operator());
create policy membership_read on public.org_membership for select to authenticated
  using (user_id = auth.uid() or nysana_private.is_org_admin(org_id));
create policy membership_write on public.org_membership for all to authenticated
  using (nysana_private.is_org_admin(org_id)) with check (nysana_private.is_org_admin(org_id));
create policy device_own on public.device for select to authenticated using (user_id = auth.uid());
create policy role_read on public.role for select to authenticated
  using (org_id is null or nysana_private.is_org_admin(org_id)
         or exists (select 1 from public.tournament t
                    where t.org_id = role.org_id and nysana_private.is_staff(t.id)));
create policy role_write on public.role for all to authenticated
  using (org_id is not null and nysana_private.is_org_admin(org_id))
  with check (org_id is not null and nysana_private.is_org_admin(org_id));
create policy person_read on public.person for select to authenticated using (true);
create policy claim_read on public.person_claim for select to authenticated
  using (submitted_by = auth.uid() or nysana_private.has_perm(tournament_id, 'entry.approve'));
create policy candidates_read on public.claim_candidates for select to authenticated
  using (nysana_private.has_perm(tournament_id, 'entry.approve'));
create policy accreditation_read on public.judge_accreditation for select to authenticated using (true);
create policy accreditation_write on public.judge_accreditation for all to authenticated
  using (nysana_private.is_org_admin(issuer_org_id)) with check (nysana_private.is_org_admin(issuer_org_id));
create policy discipline_read on public.discipline for select to authenticated
  using (org_id is null or nysana_private.is_org_admin(org_id)
         or exists (select 1 from public.tournament_discipline td
                    where td.discipline_id = discipline.id and nysana_private.is_staff(td.tournament_id)));
create policy discipline_write on public.discipline for all to authenticated
  using (org_id is not null and nysana_private.is_org_admin(org_id))
  with check (org_id is not null and nysana_private.is_org_admin(org_id));
create policy config_audit_read on public.config_audit for select to authenticated
  using (nysana_private.is_platform_operator());
create policy catalog_read on public.event_payload_schema for select to authenticated using (true);
create policy rule_read on public.event_type_rule for select to authenticated using (true);
create policy setting_read on public.platform_setting for select to authenticated using (true);

-- Турнир
create policy tournament_read on public.tournament for select to authenticated
  using (nysana_private.can_read(id));
create policy tournament_insert on public.tournament for insert to authenticated
  with check (nysana_private.is_org_admin(org_id));
create policy tournament_update on public.tournament for update to authenticated
  using (nysana_private.can_configure(id)) with check (nysana_private.can_configure(id));

do $$
declare t text;
begin
  -- чтение персоналом
  foreach t in array array[
    'category', 'competition', 'delegation', 'tournament_discipline', 'stage', 'match',
    'stage_field', 'result_unit', 'protest_case', 'quarantine_outcome', 'live_timer',
    'entry', 'entry_member', 'target_assignment', 'broadcast_state',
    'proj_stage_status', 'proj_standing', 'proj_match', 'proj_bracket_slot',
    'proj_final_ranking', 'proj_team_standing', 'proj_protest'
  ] loop
    execute format('create policy staff_read on public.%I for select to authenticated
                    using (nysana_private.can_read(tournament_id))', t);
  end loop;
  -- конфигурация
  foreach t in array array['category', 'competition', 'delegation'] loop
    execute format('create policy configure on public.%I for all to authenticated
                    using (nysana_private.can_configure(tournament_id))
                    with check (nysana_private.can_configure(tournament_id))', t);
  end loop;
end $$;

create policy configure on public.tournament_discipline for update to authenticated
  using (nysana_private.can_configure(tournament_id))
  with check (nysana_private.can_configure(tournament_id));
create policy configure_insert on public.tournament_discipline for insert to authenticated
  with check (nysana_private.can_configure(tournament_id));
create policy configure on public.stage for update to authenticated
  using (nysana_private.can_configure(tournament_id) and started_at is null)
  with check (nysana_private.can_configure(tournament_id));
create policy configure_insert on public.stage for insert to authenticated
  with check (nysana_private.can_configure(tournament_id));

create policy entry_write on public.entry for all to authenticated
  using (nysana_private.has_perm(tournament_id, 'entry.approve'))
  with check (nysana_private.has_perm(tournament_id, 'entry.approve'));
create policy entry_member_write on public.entry_member for all to authenticated
  using (nysana_private.has_perm(tournament_id, 'entry.approve'))
  with check (nysana_private.has_perm(tournament_id, 'entry.approve'));
create policy target_write on public.target_assignment for all to authenticated
  using (nysana_private.has_perm(tournament_id, 'draw.manage'))
  with check (nysana_private.has_perm(tournament_id, 'draw.manage'));

create policy request_read on public.entry_request for select to authenticated
  using (submitted_by = auth.uid()
         or nysana_private.has_perm(tournament_id, 'entry.approve')
         or nysana_private.has_perm(tournament_id, 'delegation.read',
              jsonb_build_object('delegation_id', delegation_id)));
create policy request_insert on public.entry_request for insert to authenticated
  with check (submitted_by = auth.uid()
              and nysana_private.has_perm(tournament_id, 'entry.submit',
                    jsonb_build_object('delegation_id', delegation_id)));
create policy request_decide on public.entry_request for update to authenticated
  using (nysana_private.has_perm(tournament_id, 'entry.approve'))
  with check (nysana_private.has_perm(tournament_id, 'entry.approve'));

create policy side_read on public.result_unit_side for select to authenticated
  using (nysana_private.can_read_side(unit_id, side));
create policy unit_score_read on public.proj_unit_score for select to authenticated
  using (nysana_private.can_read_side(unit_id, side));

create policy assignment_read on public.staff_assignment for select to authenticated
  using (nysana_private.can_read(tournament_id)
         or person_id = (select u.person_id from public.app_user u where u.id = auth.uid()));
create policy assignment_write on public.staff_assignment for insert to authenticated
  with check (nysana_private.has_perm(tournament_id, 'staff.manage'));
create policy assignment_revoke on public.staff_assignment for update to authenticated
  using (nysana_private.has_perm(tournament_id, 'staff.manage'))
  with check (nysana_private.has_perm(tournament_id, 'staff.manage'));

create policy lease_read on public.scoring_lease for select to authenticated
  using (person_id = (select u.person_id from public.app_user u where u.id = auth.uid())
         or nysana_private.has_perm(tournament_id, 'quarantine.resolve'));

create policy event_read on public.event_log for select to authenticated
  using (author_user_id = auth.uid()
         or nysana_private.has_perm(tournament_id, 'quarantine.resolve')
         or nysana_private.has_perm(tournament_id, 'score.correct'));

create policy broadcast_write on public.broadcast_state for all to authenticated
  using (nysana_private.has_perm(tournament_id, 'broadcast.control'))
  with check (nysana_private.has_perm(tournament_id, 'broadcast.control'));
```

- [ ] **Step 5: Run all tests**

Run: `npx supabase db reset && npx supabase test db`
Expected: `Result: PASS` — включая все прежние файлы: они действуют через функции `security definer` и `submit_events`, прямого чтения чужих таблиц от `authenticated` в них нет, кроме чтения `pg_temp`-функций и `tests.*`.

- [ ] **Step 6: Commit**

```bash
git add supabase
git commit -m "feat(db): row level security for tenants, staff, delegations and judge scope

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---
