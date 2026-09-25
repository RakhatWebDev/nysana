### Task 5: Журнал событий, служебные таблицы приёма, проекции, воркер, роли БД

**Files:**
- Create: `supabase/migrations/20260924000400_journal.sql`
- Create: `supabase/tests/journal.test.sql`

**Interfaces:**
- Consumes: таблицы задач 3–4.
- Produces:
  - типы `public.ingest_status` (`accepted|quarantined|rejected`), `public.event_source` (`device|paper|manual_import|legacy_import`);
  - `public.event_log` — колонки §3.6 плюс `side`, `level`, `uploaded_by`; только дописывается;
  - служебные таблицы: `public.quarantine_outcome(event_id pk, resolution_event_id, tournament_id, org_id, outcome, reason)`, `public.live_timer(stage_id pk, …, state, updated_at)`, `public.protest_case(id pk, tournament_id, org_id, stage_id, unit_id, side, filed_event_id, status open|decided|disagreement, outcome, decided_event_id)`, `public.ingest_rate(key, window_start, count)`, `public.draw_ticket(token pk, tx_id)`;
  - каталог: `public.event_payload_schema(type pk, version, schema, enabled_in_v1, legacy_only, legacy_import_allowed)`, `public.event_type_rule(type pk → event_payload_schema, permission, alt_permission, lock_class, level)`;
  - проекции `proj_stage_status`, `proj_unit_score`, `proj_standing` (+ `seed`), `proj_match`, `proj_bracket_slot` (+ `kind`), `proj_final_ranking`, `proj_team_standing`, `proj_protest` — у каждой `tournament_id`, `org_id`, `computed_at_seq`, `core_version`;
  - воркер: `worker_cursor`, `worker_lease` (одна строка, `epoch = 0`), `recompute_job`; `broadcast_state`;
  - роли БД `nysana_import`, `nysana_worker` (`NOLOGIN`, в них входит `postgres`).

- [ ] **Step 1: Write the failing test**

`supabase/tests/journal.test.sql`:

```sql
begin;
\ir _support/helpers.psql
select plan(29);

select has_table('public', t, 'table ' || t) from unnest(array[
  'event_log', 'quarantine_outcome', 'live_timer', 'protest_case',
  'ingest_rate', 'draw_ticket', 'event_payload_schema', 'event_type_rule',
  'proj_stage_status', 'proj_unit_score', 'proj_standing', 'proj_match',
  'proj_bracket_slot', 'proj_final_ranking', 'proj_team_standing',
  'proj_protest', 'worker_cursor', 'worker_lease', 'recompute_job',
  'broadcast_state'
]) t;

select has_column('public', 'event_log', c, 'event_log.' || c) from unnest(array[
  'tx_id', 'side', 'level', 'uploaded_by', 'effective_at']) c;
select has_column('public', 'proj_standing', 'seed', 'proj_standing.seed');

select is((select epoch from public.worker_lease), 0::bigint, 'worker lease starts at epoch 0');

do $$ begin perform tests.world(); end $$;
insert into public.event_log (event_id, tournament_id, org_id, author_user_id,
  author_person_id, source, type, payload, payload_hash, effective_at, ingest_status)
values (gen_random_uuid(), tests.wid('t'), tests.wid('org'), tests.wid('u_hj'),
  tests.person_of(tests.wid('u_hj')), 'device', 'timer.stopped', '{}', '\x00',
  now(), 'accepted');
select throws_ok('update public.event_log set payload = ''{"x": 1}''',
  'P0001', null, 'event_log rows cannot be updated');
select throws_ok('delete from public.event_log', 'P0001', null,
  'event_log rows cannot be deleted');

select * from finish();
rollback;
```

(20 `has_table` + 6 `has_column` + 3 проверки = 29.)

- [ ] **Step 2: Run test to verify it fails**

Run: `npx supabase db reset && npx supabase test db supabase/tests/journal.test.sql`
Expected: FAIL — `relation "public.event_log" does not exist`.

- [ ] **Step 3: Миграция**

`supabase/migrations/20260924000400_journal.sql`:

```sql
-- nysana:migration expand
-- Журнал событий (§3.6), служебные таблицы приёма, каталог, проекции (§3.7),
-- воркер, broadcast_state (§3.8), роли БД.

do $$
begin
  if not exists (select 1 from pg_roles where rolname = 'nysana_import') then
    create role nysana_import nologin;
  end if;
  if not exists (select 1 from pg_roles where rolname = 'nysana_worker') then
    create role nysana_worker nologin;
  end if;
end $$;
grant nysana_import to postgres;
grant nysana_worker to postgres;
grant usage on schema public to nysana_import, nysana_worker;
grant usage on schema nysana_private to nysana_import, nysana_worker;

create type public.ingest_status as enum ('accepted', 'quarantined', 'rejected');
create type public.event_source as enum ('device', 'paper', 'manual_import', 'legacy_import');

create table public.event_payload_schema (
  type text primary key,
  version int not null check (version >= 1),
  schema jsonb not null,
  enabled_in_v1 boolean not null,
  legacy_only boolean not null,
  legacy_import_allowed boolean not null
);

create table public.event_type_rule (
  type text primary key references public.event_payload_schema (type),
  permission public.permission,
  alt_permission public.permission,
  lock_class text not null check (lock_class in (
    'unit', 'match_units', 'stage_exclusive', 'discipline_row',
    'discipline_stages', 'quarantine', 'timer', 'by_target')),
  level text not null check (level in ('unit', 'match', 'stage', 'tournament', 'by_target'))
);

create table public.event_log (
  seq bigserial primary key,
  tx_id xid8 not null default pg_current_xact_id(),
  event_id uuid not null unique,
  tournament_id uuid not null references public.tournament (id),
  org_id uuid not null references public.organization (id),
  -- stage_id / unit_id / on_behalf_of_person_id без FK: у отклонённых
  -- событий они могут быть неизвестны; целостность принятых держит триггер.
  stage_id uuid,
  unit_id uuid,
  side smallint check (side in (1, 2)),
  level text check (level in ('unit', 'match', 'stage', 'tournament')),
  device_id uuid references public.device (id),
  lease_id uuid references public.scoring_lease (id),
  author_user_id uuid not null references public.app_user (id),
  author_person_id uuid not null references public.person (id),
  on_behalf_of_person_id uuid,
  uploaded_by uuid references public.app_user (id),
  source public.event_source not null,
  client_seq bigint,
  unit_event_no int,
  stage_event_no int,
  stage_event_no_seen int,
  type text not null,
  payload jsonb not null,
  payload_hash bytea not null,
  supersedes_event_id uuid,
  authority_ref uuid,
  client_recorded_at timestamptz,
  server_received_at timestamptz not null default now(),
  effective_at timestamptz not null,
  ingest_status public.ingest_status not null,
  ingest_reason text,
  unique (device_id, client_seq)
);
create index event_log_tournament_order on public.event_log (tournament_id, tx_id, seq);
create index event_log_stage_order on public.event_log (stage_id, tx_id, seq);
create index event_log_unit_order on public.event_log (unit_id, unit_event_no);
create index event_log_not_accepted on public.event_log (tournament_id, ingest_status)
  where ingest_status <> 'accepted';
create index event_log_supersedes on public.event_log (supersedes_event_id)
  where supersedes_event_id is not null;
create trigger event_log_append_only before update or delete on public.event_log
  for each row execute function nysana_private.deny_mutation();

create table public.quarantine_outcome (
  -- FK отложены: строки пишет BEFORE-триггер события-разрешения, которого
  -- в журнале ещё нет.
  event_id uuid primary key references public.event_log (event_id)
    deferrable initially deferred,
  resolution_event_id uuid not null references public.event_log (event_id)
    deferrable initially deferred,
  tournament_id uuid not null references public.tournament (id),
  org_id uuid not null references public.organization (id),
  outcome text not null check (outcome in ('accept', 'reject')),
  reason text
);
create trigger quarantine_outcome_append_only before update or delete
  on public.quarantine_outcome
  for each row execute function nysana_private.deny_mutation();

create table public.live_timer (
  stage_id uuid primary key references public.stage (id),
  tournament_id uuid not null references public.tournament (id),
  org_id uuid not null references public.organization (id),
  state jsonb not null,
  updated_at timestamptz not null
);

create table public.protest_case (
  id uuid primary key,
  tournament_id uuid not null references public.tournament (id),
  org_id uuid not null references public.organization (id),
  stage_id uuid not null references public.stage (id),
  unit_id uuid not null references public.result_unit (id),
  side smallint not null check (side in (1, 2)),
  -- FK отложены: строку пишет BEFORE-триггер события protest.filed.
  filed_event_id uuid not null references public.event_log (event_id)
    deferrable initially deferred,
  status text not null default 'open' check (status in ('open', 'decided', 'disagreement')),
  outcome text check (outcome in ('upheld', 'rejected')),
  decided_event_id uuid references public.event_log (event_id)
    deferrable initially deferred
);

create table public.ingest_rate (
  key text not null,
  window_start timestamptz not null,
  count int not null,
  primary key (key, window_start)
);

create table public.draw_ticket (
  token uuid primary key,
  tx_id xid8 not null default pg_current_xact_id()
);

create table public.proj_stage_status (
  stage_id uuid primary key references public.stage (id),
  tournament_id uuid not null references public.tournament (id),
  org_id uuid not null references public.organization (id),
  cursor_tx xid8 not null,
  cursor_seq bigint not null,
  computed_at_stage_event_no int not null,
  flags text[] not null default '{}',
  error text,
  computed_at_seq bigint not null,
  core_version text not null
);

create table public.proj_unit_score (
  unit_id uuid not null references public.result_unit (id),
  side smallint not null check (side in (1, 2)),
  tournament_id uuid not null references public.tournament (id),
  org_id uuid not null references public.organization (id),
  arrows jsonb,
  total int,
  flags jsonb not null default '[]',
  computed_at_seq bigint not null,
  core_version text not null,
  primary key (unit_id, side)
);

create table public.proj_standing (
  stage_id uuid not null references public.stage (id),
  entry_id uuid not null references public.entry (id),
  tournament_id uuid not null references public.tournament (id),
  org_id uuid not null references public.organization (id),
  rank int,
  total int,
  tiebreak jsonb,
  tie_group text,
  qualified boolean not null default false,
  seed int check (seed >= 1),
  computed_at_seq bigint not null,
  core_version text not null,
  primary key (stage_id, entry_id),
  unique (stage_id, seed)
);

create table public.proj_match (
  match_id uuid primary key references public.match (id),
  tournament_id uuid not null references public.tournament (id),
  org_id uuid not null references public.organization (id),
  entry1 uuid,
  entry2 uuid,
  state jsonb,
  status text,
  winner_entry uuid,
  live jsonb,
  computed_at_seq bigint not null,
  core_version text not null
);

create table public.proj_bracket_slot (
  stage_id uuid not null references public.stage (id),
  kind text not null default 'main' check (kind in ('main', 'third')),
  round int not null,
  position int not null,
  tournament_id uuid not null references public.tournament (id),
  org_id uuid not null references public.organization (id),
  entry_id uuid,
  source text,
  conflict boolean not null default false,
  computed_at_seq bigint not null,
  core_version text not null,
  primary key (stage_id, kind, round, position)
);

create table public.proj_final_ranking (
  competition_id uuid not null references public.competition (id),
  entry_id uuid not null references public.entry (id),
  tournament_id uuid not null references public.tournament (id),
  org_id uuid not null references public.organization (id),
  place int not null check (place >= 1),
  computed_at_seq bigint not null,
  core_version text not null,
  primary key (competition_id, entry_id)
);

create table public.proj_team_standing (
  stage_id uuid not null references public.stage (id),
  group_key text not null,
  tournament_id uuid not null references public.tournament (id),
  org_id uuid not null references public.organization (id),
  rank int,
  points int,
  breakdown jsonb,
  computed_at_seq bigint not null,
  core_version text not null,
  primary key (stage_id, group_key)
);

create table public.proj_protest (
  protest_event_id uuid primary key,
  tournament_id uuid not null references public.tournament (id),
  org_id uuid not null references public.organization (id),
  unit_id uuid references public.result_unit (id),
  status text,
  deadline timestamptz,
  signatures jsonb,
  appeal_status text,
  computed_at_seq bigint not null,
  core_version text not null
);

create table public.worker_cursor (
  tournament_id uuid primary key references public.tournament (id),
  cursor_tx xid8 not null,
  cursor_seq bigint not null,
  core_version text not null,
  rebuilt_at timestamptz
);

create table public.worker_lease (
  singleton boolean primary key default true check (singleton),
  epoch bigint not null default 0,
  holder text,
  heartbeat_at timestamptz
);
insert into public.worker_lease (singleton, epoch) values (true, 0);

create table public.recompute_job (
  id uuid primary key default nysana_private.uuid_v7(),
  scope jsonb not null,
  reason text not null,
  priority int not null default 0,
  status text not null default 'queued'
    check (status in ('queued', 'running', 'done', 'failed')),
  requested_by uuid references public.app_user (id),
  report jsonb,
  created_at timestamptz not null default now()
);

create table public.broadcast_state (
  tournament_id uuid primary key references public.tournament (id),
  org_id uuid not null references public.organization (id),
  program jsonb not null default '{}',
  updated_by uuid references public.app_user (id)
);
create trigger aa_set_org before insert or update on public.broadcast_state
  for each row execute function nysana_private.set_org_from_tournament();
create trigger audit after insert or update or delete on public.broadcast_state
  for each row execute function nysana_private.audit('values');

do $$
declare t text;
begin
  foreach t in array array[
    'event_payload_schema', 'event_type_rule', 'event_log', 'quarantine_outcome',
    'live_timer', 'protest_case', 'ingest_rate', 'draw_ticket',
    'proj_stage_status', 'proj_unit_score', 'proj_standing', 'proj_match',
    'proj_bracket_slot', 'proj_final_ranking', 'proj_team_standing',
    'proj_protest', 'worker_cursor', 'worker_lease', 'recompute_job',
    'broadcast_state'
  ] loop
    execute format('alter table public.%I enable row level security', t);
  end loop;
end $$;
```

- [ ] **Step 4: Run test to verify it passes**

Run: `npx supabase db reset && npx supabase test db`
Expected: `Result: PASS`.

- [ ] **Step 5: Commit**

```bash
git add supabase
git commit -m "feat(db): event log, ingest bookkeeping, catalog tables, projections, worker tables

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

