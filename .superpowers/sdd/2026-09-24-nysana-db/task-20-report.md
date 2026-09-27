# Task 20 report — RLS: арендатор, персонал, делегация, область судьи; гранты колонок

## Status: DONE

## What was implemented

- `supabase/migrations/20260924002000_rls.sql` — full RLS lockdown per the brief's table:
  - Revokes all privileges from `anon` on all `public` tables and `TRUNCATE`/`TRIGGER`/`REFERENCES`
    from `authenticated`, plus matching `ALTER DEFAULT PRIVILEGES` so future tables inherit the same
    posture.
  - New `nysana_private` functions: `tournament_org(uuid)`, `can_read(uuid)`, `can_configure(uuid)`,
    `can_read_side(uuid, smallint)` — each followed by an explicit
    `revoke execute ... from public;` (controller ruling) before the brief's `grant ... to authenticated`.
  - `grant execute on function nysana_private.covers_stage(uuid, uuid) to authenticated;` (function
    already existed from Task 18, only the grant was added).
  - `grant execute on function nysana_private.scope_valid(jsonb) to authenticated;` — **Task 7
    carry-over**: the CHECK constraint on `staff_assignment`/`scoring_lease` runs with the inserting
    role's privileges, and `authenticated` now performs those inserts directly (via the new
    `assignment_write` policy), so it needs execute on the validator.
  - Column-level grants: `person` (name/identity/consent-status columns only, no `birth_date`, no
    `consent_source`/`consent_recorded_by`/`consent_at`/`verified_by_org`/`created_at`), `stage`
    (`params`, `protest_window`, `seq` only), `tournament_discipline` (`params` only), `event_log`
    (insert only, no update/delete). `person_identifier`, `config_audit`, `ingest_rate`,
    `draw_ticket`, `worker_cursor`, `worker_lease`, `recompute_job` fully revoked from
    `authenticated`, with `config_audit` re-granted `SELECT` (gated by its own policy to platform
    operators).
  - All 30+ policies from the brief's table: tenant boundary via `can_read`/`can_configure`
    (organization, tournament, category/competition/delegation, tournament_discipline, stage,
    match/stage_field/result_unit/protest_case/quarantine_outcome/live_timer and all `proj_*`
    projections, entry/entry_member, target_assignment, broadcast_state), delegation/team-manager
    scoping and judge-target scoping via `can_read_side`/`covers_area` on `result_unit_side` and
    `proj_unit_score`, `staff_assignment` (own row or `can_read`, insert/update gated by
    `staff.manage`), `scoring_lease` (own leases or `quarantine.resolve`), `event_log` (own events or
    `quarantine.resolve`/`score.correct`), `entry_request` (author, `entry.approve`,
    `delegation.read`), plus the platform-level tables (`app_user`, `platform_staff`,
    `org_membership`, `device`, `role`, `person`, `person_claim`, `claim_candidates`,
    `judge_accreditation`, `discipline`, catalog tables `event_payload_schema`/`event_type_rule`/
    `platform_setting`).
- `supabase/tests/_support/helpers.psql` — added `tests.count_as(p_sql text)`.
- `supabase/tests/rls.test.sql` — the 57-assertion pgTAP matrix from the brief (tenant isolation,
  team-manager delegation scoping, judge target scoping, column grants, stage-lifecycle write
  restriction, `security_invoker` check on views), with one minimal test fix (see Deviations).

## Carry-over item: `event_note`

`public.event_note` (created in Task 3's migration) is not named anywhere in the brief's RLS
matrix. Auditing every `create table public.*` in `supabase/migrations/*.sql` against the matrix
confirmed it is the **only** table left undecided; every other table listed in the carry-over's
double-check list (`result_unit_side`, `stage_field`, `protest_case`, `quarantine_outcome`,
`draw_ticket`, `ingest_rate`, `platform_setting`, `event_type_rule`, `event_payload_schema`,
`live_timer`, all `proj_*`, `worker_*`, `recompute_job`, `claim_candidates`, `broadcast_state`) is
covered by the brief's table and got policies (or an explicit deny) accordingly.

`event_note` already had `ROW LEVEL SECURITY` enabled (from the loop in
`20260924000300_structure.sql`) with **no policy** — which already means a default-deny for
`authenticated` (empty result set on `SELECT`, `42501` on `INSERT`/`UPDATE`/`DELETE` via RLS check
violation). To make the decision explicit and match the table-level treatment given to the other
"no client access" tables in the brief (`person_identifier`, `config_audit`, `ingest_rate`, …), I
added `revoke all on public.event_note from authenticated;` in this migration. This is a deviation
beyond the brief's literal SQL, driven by the carry-over instruction to leave no public table
undecided; it changes nothing behaviorally for clients (already fully denied by RLS), it only
removes the vestigial full grant Supabase applies to new tables by default. Verified with:

```sql
select c.relname
from pg_class c join pg_namespace n on n.oid = c.relnamespace
where n.nspname = 'public' and c.relkind = 'r' and c.relrowsecurity
  and not exists (select 1 from pg_policies p where p.schemaname='public' and p.tablename = c.relname);
```
→ exactly `draw_ticket, event_note, ingest_rate, person_identifier, recompute_job, worker_cursor,
worker_lease` (all deliberately policy-less, all confirmed to have zero `authenticated` grants after
the migration).

## Deviations from the brief

1. Added `grant execute on function nysana_private.scope_valid(jsonb) to authenticated;` (Task 7
   carry-over, not in the brief's literal SQL — required or the director's staff_assignment insert
   fails with "permission denied for function scope_valid").
2. Added `revoke execute on function nysana_private.<fn> from public;` immediately after creating
   `tournament_org`, `can_read`, `can_configure`, `can_read_side` (controller ruling: every new
   `nysana_private` function needs this; the brief's SQL omitted it). `nysana_private` already has
   `alter default privileges … revoke execute on functions from public` set from Task 1, so this is
   redundant in practice but added for explicitness/consistency per the ruling.
3. Added `revoke all on public.event_note from authenticated;` — see "Carry-over item" above.
4. Fixed the test `rls.test.sql` step 6 ("director assigns staff"): the brief's literal
   `tests.person_of(tests.wid('u_none'))` is evaluated while `role` is `authenticated` and the
   session is logged in as `u_director`. `tests.person_of` reads `public.app_user`, which now (post
   Task 20) is gated by the `app_user_self` policy (`id = auth.uid()`), so the director cannot see
   `u_none`'s `app_user` row and `person_of` returns `NULL`, producing `23502` (not-null violation on
   `person_id`) instead of testing the RLS insert path. Fixed by resolving
   `tests.person_of(tests.wid('u_none'))` **before** logging in as the director (while still
   `postgres`), stashing it with `tests.put('none_person', …)`, and reading it back with
   `tests.val('none_person')` inside the `format()` call — the pattern the carry-over notes
   prescribe ("fix the TEST minimally … read as postgres via tests.put/val"). No policy was
   weakened; `app_user_self` is unchanged and correctly restricts self-service reads to one's own
   row.

No other test file needed changes — the full pgTAP suite passed unmodified on the first run after
the migration (see TDD evidence below), confirming the ingest pipeline / RPC layer never reads
tables directly as `authenticated` outside `tests.*`/security-definer functions, as the brief
predicted.

## TDD evidence

**RED** — migration temporarily moved out, `npx supabase db reset`, then ran the new test file
directly (cloud-environment single-file method):

```
cd supabase/tests && PGPASSWORD=postgres psql -h 127.0.0.1 -p 54322 -U postgres -f rls.test.sql
```
Result: `# Looks like you failed 31 tests of 57` — `anon` could read every table (Supabase's default
grants, no RLS policies yet), person columns were all readable including `birth_date`, truncate and
direct writes to result/staff tables succeeded, stage lifecycle was writable, etc. — exactly what
the brief predicted ("FAIL — anon читает таблицы… политик нет").

**GREEN** — migration restored, `npx supabase db reset`, same command:
```
finish
--------
(0 rows)
```
(no "not ok" lines) — all 57 assertions pass.

**Full suite** — `npx supabase db reset && npx supabase test db`:
```
Files=21, Tests=782,  ...
Result: PASS
```
All 21 files (including the 20 from earlier tasks) pass unmodified except the one test fix in
`rls.test.sql` itself (item 4 above).

**Dart** — `cd server/db_it && dart test` (with `PATH`/`CHROME_EXECUTABLE` exported per
cloud-environment.md): `+1: All tests passed!` (the migration-label check; no Dart source changed
in this task).

## Verification queries (self-review)

- `anon` grants on `public` after migration: `0` rows.
- `person` columns granted `SELECT` to `authenticated`: exactly the 12 listed in the brief
  (`id, family_name, given_name, patronymic, latin_name, name_order, sex, country, merged_into,
  consent_status, consent_scope, anonymized_at`) — no `birth_date`.
- Tables with RLS enabled and zero policies: `draw_ticket, event_note, ingest_rate,
  person_identifier, recompute_job, worker_cursor, worker_lease` — all also have zero
  `authenticated` grants (confirmed via `information_schema.role_table_grants`).
- `pg_class`/`pg_namespace` view check confirms the only `public` view (`person_resolved`) is
  `security_invoker=true` (this predates Task 20; test 57 passes).

## Files changed

- `supabase/migrations/20260924002000_rls.sql` (new)
- `supabase/tests/rls.test.sql` (new)
- `supabase/tests/_support/helpers.psql` (added `tests.count_as`)

## Commit

`4dfc380` — `feat(db): row level security for tenants, staff, delegations and judge scope`

(Note: the first commit attempt used the trailer literally quoted in `cloud-environment.md`; the
current session's attribution reminder explicitly supersedes any earlier copy of that guidance, so
the commit was amended, before any push, to carry the session's actual trailer.)

## Concerns

- None blocking. `event_note`'s disposition (fully denied to clients) is a judgment call under
  "everything not explicitly allowed is forbidden" since it sits outside the brief's matrix — worth
  a quick confirmation from the plan owner that no client-facing feature needs it, but functionally
  nothing changed (it was already inert for `authenticated` before this migration; the explicit
  revoke only tidies the grant that Supabase applies to new tables by default).
- `person_full` (mentioned in spec §3.2 as the source of full person data) does not exist yet and
  was correctly out of scope — the brief does not ask Task 20 to create it.

---

# Fix report — review round 1 (controller rulings)

## Status: DONE

New commit `21f8aca`, editing `20260924002000_rls.sql` and `rls.test.sql` (this task's own
not-yet-final migration/test files) in place, per the coordinator's instruction.

## 1. Column-restricted INSERT on `stage` / `tournament_discipline` (+ audit)

Confirmed reproduction path: `stage` and `tournament_discipline` had `revoke update` (Task 20
original) but **no INSERT column restriction**, so a raw client `INSERT … VALUES (…, 'certified',
…)` landed forged `lifecycle`/`started_at`/`stage_event_no`/`scoring_closed_at`/`bracket_size` (or
`rules_hash`/`params_validated_hash`/`params_errors`/`approved_event_id`) directly, with no trigger
resetting them on `INSERT` (the `td_params_guard` trigger only fires `before update`, and `stage`
has no `before insert` trigger touching those columns at all — confirmed by reading
`20260924000300_structure.sql`, whose own `audit` trigger on `stage` explicitly lists
`{lifecycle,stage_event_no,started_at,scoring_closed_at,bracket_size}` as the columns "the ingest
trigger owns and audit doesn't record" — i.e. the codebase's own authoritative list of stage's
trigger-managed columns, which matches the coordinator's list exactly).

Fix, in `20260924002000_rls.sql`:
```sql
revoke insert on public.stage from authenticated;
grant insert (id, competition_id, tournament_id, org_id, kind, seq, params, protest_window)
  on public.stage to authenticated;
revoke insert on public.tournament_discipline from authenticated;
grant insert (id, tournament_id, org_id, discipline_id, params, format_version)
  on public.tournament_discipline to authenticated;
```
(exactly the columns the coordinator specified; excludes every one of the named trigger-managed
columns for both tables).

### Audit of every other authenticated-writable table for trigger/ingest/worker-managed columns

- **`tournament.import_owned`**: the `tournament_bi` `before insert` trigger unconditionally sets
  `new.import_owned := (current_user = 'nysana_import')` on **every** INSERT, so a forged value from
  `authenticated` is already neutralized (current_user is never `'nysana_import'` for a client
  session). Not exploitable today, but restricted anyway for defense in depth (matches the same
  principle applied to stage/tournament_discipline, and the coordinator named it explicitly):
  ```sql
  revoke insert on public.tournament from authenticated;
  grant insert (id, org_id, slug, name, starts_on, ends_on, venue, timezone, visibility,
                status, settings) on public.tournament to authenticated;
  ```
- **`entry`, `entry_member`, `target_assignment`**: also reachable through the event pipeline
  (`entry.status_changed` needs `entry.status_change`; `target.reassigned` needs `draw.manage`), but
  their RLS policies (`entry_write`, `target_write`) already require the **same or a broader**
  permission for direct table writes (`entry.approve` covers entry administration including status;
  `target_write` requires `draw.manage`, the identical permission the event handler checks) — so
  there is no column a lower-privileged role could reach only through a raw INSERT/UPDATE that the
  pipeline gates behind a stricter permission. No restriction added.
- **`staff_assignment`**: the `staff_assignment_check` `before insert or update` trigger already
  validates role/org/scope on INSERT and blocks any column change but `valid_to` on UPDATE. No
  column is populated by a separate ingest/worker path that a raw insert could shadow. No
  restriction added. (Noted but out of scope: `granted_by`/`valid_from` are plain client-supplied
  audit fields with no automatic population at all — not a "trigger/ingest-managed column" bypass,
  just a possible future hardening the brief doesn't ask for; left alone to avoid scope creep.)
- **`entry_request`**: `status`/`decided_by` have no separate managed path — `request_decide` (the
  `entry.approve` policy) is the *only* write path by design (there is no parallel event-log
  handler for entry-request decisions). No restriction added.
- **`delegation`, `category`, `competition`, `broadcast_state`**: their only cross-table-derived
  column is `org_id`, which the `aa_set_org` (`set_org_from_tournament`) `before insert or update`
  trigger unconditionally overwrites from the tournament on every INSERT (same mechanism as
  `tournament.import_owned`) and blocks changing on UPDATE — already safe. No other column has a
  separate owner. No restriction added.
- **`event_log`**: the `event_log_bi` `before insert` trigger (`nysana_private.ingest`)
  unconditionally recomputes `seq`, `tx_id`, `org_id`, `author_person_id`, `payload_hash`,
  `uploaded_by`, `ingest_status`, `ingest_reason`, `unit_event_no`, `stage_event_no`,
  `stage_event_no_seen` for *every* insert, regardless of what a raw statement supplies (verified by
  reading `nysana_private.ingest` in `20260924000800_ingest_pipeline.sql`, lines setting each of
  those fields unconditionally). A raw INSERT cannot forge any of them. Left as a plain (full
  remaining-column) `INSERT` grant.

### Tests

Added to `rls.test.sql` (section "2b"):
- `throws_ok` — director inserting a `stage` row with a forged `lifecycle = 'certified'` → `42501`.
- `lives_ok` — the same director's normal `stage` insert (no forbidden columns) still succeeds.
- `throws_ok` — director inserting a `tournament_discipline` row with a forged
  `rules_hash` → `42501`.
- `lives_ok` — the same director's normal `tournament_discipline` insert still succeeds.

## 2. `nysana_private.tournament_org` no longer directly callable by `authenticated`

`tournament_org(uuid)` returns a tournament's `org_id` with no tenant/visibility check at all —
called directly by a signed-in client it turns into an oracle for "does tournament X belong to org
Y", including tournaments the caller has no relationship to (a different tenant, or the private
world `b` used in this very test). Dropped the line
`grant execute on function nysana_private.tournament_org(uuid) to authenticated;`, keeping
`revoke execute on function nysana_private.tournament_org(uuid) from public;` as before.

`can_read`/`can_configure` (and the whole tenant/staff-scoped read/write surface built on them) keep
working unchanged: both are themselves `security definer`, so while they execute they already run
as the function owner, and PostgreSQL's privilege model resolves the nested call to `tournament_org`
against that owner (who implicitly has execute on their own function), not against the original
caller. This is confirmed by the full pgTAP run below — every tenant/tournament-read assertion in
`rls.test.sql` and all other files still passes.

Added test: `select nysana_private.tournament_org(<own tournament>)` as `authenticated` →
`throws_ok(..., '42501', ...)`. The pre-existing "staff sees own tournament" assertion (still
passing) is the positive-path evidence that `can_read` keeps working.

## 3. Wider tenant-isolation matrix

Added `quarantine_outcome`, `broadcast_state`, and all eight `proj_*` tables
(`proj_stage_status`, `proj_unit_score`, `proj_standing`, `proj_match`, `proj_bracket_slot`,
`proj_final_ranking`, `proj_team_standing`, `proj_protest`) to the tenant-isolation `unnest` array in
`rls.test.sql` (test 2), bringing that block from 16 to 26 tables. `select plan(72)` (was 57):
+10 (tenant matrix) + 4 (INSERT-forgery: 2 `throws_ok` + 2 `lives_ok`) + 1 (`tournament_org` direct
call) = +15.

## Commands and output

RED/GREEN was done incrementally against the single test file (cloud-environment method), then the
whole directory:

```
npx supabase db reset
cd supabase/tests && PGPASSWORD=postgres psql -h 127.0.0.1 -p 54322 -U postgres -f rls.test.sql
```
→ no `not ok` lines; `finish` returns `(0 rows)` (pgTAP prints nothing when every test passes),
72/72 pass. Verified column grants directly:
```sql
select table_name, column_name from information_schema.column_privileges
where table_schema='public' and grantee='authenticated' and privilege_type='INSERT'
  and table_name in ('stage','tournament_discipline','tournament');
-- stage: id, competition_id, tournament_id, org_id, kind, seq, params, protest_window (8 rows)
-- tournament_discipline: id, tournament_id, org_id, discipline_id, params, format_version (6 rows)
-- tournament: id, org_id, slug, name, starts_on, ends_on, venue, timezone, visibility, status,
--   settings (11 rows, no import_owned)
select has_function_privilege('authenticated','nysana_private.tournament_org(uuid)','execute');
-- f
```

Whole directory:
```
npx supabase db reset && npx supabase test db
```
```
Files=21, Tests=797,  5 wallclock secs ...
Result: PASS
```
(797 = 782 previous + 15 new in `rls.test.sql`; every other file unchanged and still green.)

Dart:
```
export PATH=/opt/dart-sdk/bin:$PATH CHROME_EXECUTABLE=/opt/chrome-nosandbox
cd server/db_it && dart test
```
```
+1: All tests passed!
```

## Files changed (this round)

- `supabase/migrations/20260924002000_rls.sql` — column-restricted `INSERT` grants for `stage`,
  `tournament_discipline`, `tournament`; dropped `authenticated` execute grant on `tournament_org`;
  audit comments for the tables checked and left unrestricted.
- `supabase/tests/rls.test.sql` — `plan(72)`, widened tenant-isolation array, new INSERT-forgery
  and `tournament_org` assertions.

## Concerns

- None blocking. The `progress.md` ledger entry left by the reviewer also notes: "Task 22 must apply
  the same column restriction to `nysana_import`'s insert grants" — that's for whichever task grants
  `nysana_import` its own `INSERT` privileges on `stage`/`tournament_discipline` (not yet in scope
  here; `nysana_import`'s grants were not touched by Task 20 and are unaffected by this fix).

---

# Fix report — review round 2 (small)

## Status: DONE

New commit `edcfaf3`, editing `20260924002000_rls.sql` and `rls.test.sql` again.

## Reproduced bug

`tournament`'s `INSERT` grant was column-restricted in round 1, but its `UPDATE` grant was never
touched (still the Supabase-default full-column grant). `tournament_bi`'s `before update` branch
only guards `org_id`/`tournament_id`-style immutability (`elsif new.org_id is distinct from
old.org_id then raise exception`) — it does **not** touch `import_owned` on `UPDATE` at all (that
branch only runs `on INSERT`). So, as reproduced: a tournament director running
`update public.tournament set import_owned = true where id = <own tournament>` succeeded, silently
flipping the tournament into "import-owned" (a flag meant to mark tournaments created by the legacy
importer, gating import-only behavior elsewhere).

## Fix

```sql
revoke update on public.tournament from authenticated;
grant update (slug, name, starts_on, ends_on, venue, timezone, visibility, status, settings)
  on public.tournament to authenticated;
```
Excludes `id`, `org_id` (already trigger-guarded, kept out for the same defense-in-depth reason as
round 1) and `import_owned` (the actual gap). Exactly the column list the coordinator specified.

## Audit: `information_schema.column_privileges` for `authenticated` / `UPDATE`, all `public` tables

```sql
select table_name, column_name
from information_schema.column_privileges
where table_schema='public' and grantee='authenticated' and privilege_type='UPDATE'
order by table_name, column_name;
```
→ 299 rows (full output kept in the session transcript; summarized below). Postgres's
`information_schema.column_privileges` lists one row per column for any table carrying the
Supabase-default full-table grant, so most read-only-by-RLS tables still show every column here —
that's expected and, on its own, inert: whether a column is *listed* here says nothing about
whether an `UPDATE` can actually reach it, since RLS governs that separately.

Cross-referencing against `pg_policies` (`cmd in ('UPDATE','ALL')`) narrows this to the only 18
tables where an `authenticated` `UPDATE` can actually take effect at all: `app_user`,
`broadcast_state`, `category`, `competition`, `delegation`, `discipline`, `entry`, `entry_member`,
`entry_request`, `judge_accreditation`, `org_membership`, `organization`, `role`,
`staff_assignment`, `stage`, `target_assignment`, `tournament`, `tournament_discipline`. Every other
table in the 299-row list (all `proj_*`, `match`, `result_unit`, `result_unit_side`, `stage_field`,
`protest_case`, `quarantine_outcome`, `live_timer`, `scoring_lease`, `event_payload_schema`,
`event_type_rule`, `platform_setting`, `person_claim`, `claim_candidates`, `device`,
`platform_staff`, `person_resolved` (a view — not auto-updatable regardless), etc.) has **no**
`UPDATE`/`ALL` policy, so RLS silently drops every row from the update's target set (`UPDATE 0`, no
error) no matter what the raw column grant allows — already verified in round 1 and unaffected by
this fix (`person`/`event_log`/`person_identifier`/etc. still show **zero** `UPDATE` rows in the
299, confirming their `revoke all` from the original migration holds).

Of the 18 tables that do have a live `UPDATE`/`ALL` policy, checked each against the same
trigger/ingest/worker-managed-column catalogue built in round 1:

- **`tournament`** — fixed above.
- **`stage`**, **`tournament_discipline`** — already column-restricted by the *original* Task 20
  migration (`params, protest_window, seq` / `params` only); confirmed present in the 299-row output
  with **only** those columns, none of the managed ones.
- **`org_id`** appears updatable on `category`, `competition`, `delegation`, `entry`,
  `entry_member`, `target_assignment`, `staff_assignment`, `entry_request`, `broadcast_state` (all
  carry the `aa_set_org` trigger). Not a live gap: `set_org_from_tournament()`'s `before update`
  branch raises `'tournament_id and org_id are immutable'` (`P0001`) on **any** attempt to change
  `org_id` or `tournament_id`, aborting the whole statement — the column being grant-visible doesn't
  make it forgeable. (Different error class than `42501`, since this is trigger-raised rather than
  grant-denied, but the forgery is blocked either way — same reasoning round 1 applied.)
- **`staff_assignment`** — every column besides `valid_to` is grant-visible for `UPDATE`, but
  `staff_assignment_check`'s `before update` branch rejects the **entire statement**
  (`'assignment_immutable'`) the instant any column other than `valid_to` changes value. No gap.
- **`discipline`** — `discipline_write`'s own `USING`/`WITH CHECK` (`org_id is not null and
  is_org_admin(org_id)` on both the old and new row) already prevents turning an org's discipline
  into a system one (`org_id => null` fails `WITH CHECK`) or moving it into an org the caller doesn't
  also admin. No separate managed column involved.
- **`role`**, **`entry`**, **`entry_member`**, **`target_assignment`**, **`entry_request`**,
  **`organization`**, **`app_user`**, **`org_membership`**, **`judge_accreditation`**,
  **`broadcast_state`** — re-checked against round 1's per-table notes; no column here has a
  separate trigger/ingest/worker owner that a direct `UPDATE` could shadow (matches round 1's
  findings, unchanged).

**Observation, not fixed (out of this round's scope):** `app_user_self` is a `for all` policy
(`using/with check (id = auth.uid())`) with a full-column grant, which lets a signed-in user run
`update public.app_user set person_id = <any other person id> where id = auth.uid()` — i.e.
re-point their own login to an arbitrary, unclaimed `person` row (a unique constraint on
`person_id` stops two `app_user` rows from both pointing at the *same* person, but nothing stops
grabbing any *unclaimed* one). This is a different bug class from this round's ask — `person_id`
isn't trigger/ingest/worker-managed, it's just not column-restricted, and no ruling has yet defined
what `app_user`'s self-service column set should be (only `locale` seems clearly intended for
self-service; `id`/`person_id` look like they should be immutable after account creation). Flagging
for a follow-up ruling rather than fixing blind, since I don't know the intended onboarding flow
that sets `person_id` today (`tests.new_user` sets it directly as `postgres`; there is no
`security definer` "claim my account" RPC in the migrations to date that this might collide with).

## Tests

Added to `rls.test.sql` (end of section "2b"):
- `throws_ok` — director: `update public.tournament set import_owned = true where id = <own>` →
  `42501`.
- `lives_ok` — the same director's `update public.tournament set venue = 'New venue' where id =
  <own>` still succeeds.

`select plan(74)` (was 72): +2.

## Commands and output

```
npx supabase db reset
cd supabase/tests && PGPASSWORD=postgres psql -h 127.0.0.1 -p 54322 -U postgres -f rls.test.sql
```
→ no `not ok` lines, 74/74 pass.

```
npx supabase db reset && npx supabase test db
```
```
Files=21, Tests=799,  ...
Result: PASS
```
(799 = 797 previous + 2 new.)

```
export PATH=/opt/dart-sdk/bin:$PATH CHROME_EXECUTABLE=/opt/chrome-nosandbox
cd server/db_it && dart test
```
```
+1: All tests passed!
```

## Files changed (this round)

- `supabase/migrations/20260924002000_rls.sql` — column-restricted `UPDATE` grant for `tournament`.
- `supabase/tests/rls.test.sql` — `plan(74)`, two new assertions.

## Concerns

- `app_user.person_id` self-service re-linking (see "Observation" above) — flagged for the
  coordinator to rule on; not fixed here since it's outside this round's ask and the correct
  restricted-column answer isn't specified anywhere yet.

---

# Fix report — review round 3

## Status: DONE

New commit `9e74ceb`, editing `20260924002000_rls.sql` and `rls.test.sql` again.

## Bug (confirmed by coordinator as privilege escalation)

`app_user_self` is a `for all` policy (`using/with check (id = auth.uid())`) with no column
restriction on `INSERT`/`UPDATE`. Any signed-in user could therefore run
`update public.app_user set person_id = <someone else's person id> where id = auth.uid()` (or
insert their own row with an arbitrary `person_id`), re-pointing their login at any `person` row —
including one that already carries a `staff_assignment` (e.g. a head judge's), since every
permission check in the system (`has_perm_person`, `is_staff`, `covers_area`, …) keys off
`app_user.person_id`, not the auth user id. That grants the attacker the target person's staff
rights for as long as the assignment stays valid.

## Fix

```sql
revoke insert, update on public.app_user from authenticated;
grant insert (id, locale) on public.app_user to authenticated;
grant update (locale) on public.app_user to authenticated;
```
Exactly the grants the coordinator specified. `app_user_self` itself is unchanged (still governs
`select`/`insert`/`update`/`delete` of one's own row) — `person_id` is now settable only by
`postgres` (server-side account creation / a future operator-linking flow), never by the client,
for either `INSERT` or `UPDATE`. Verified with
`information_schema.column_privileges` for `authenticated` on `app_user`:
```
 column_name | privilege_type
-------------+----------------
 id          | INSERT
 locale      | INSERT
 id          | SELECT
 locale      | SELECT
 person_id   | SELECT
 locale      | UPDATE
```
No `INSERT`/`UPDATE` privilege remains on `person_id` (its `SELECT` grant is unchanged and was
never in question — reading your own `person_id` is fine, only rewriting it is not).

## Tests

Added new section "5b" to `rls.test.sql`:
- Precomputed `tests.person_of(tests.wid('u_j2'))` as `postgres` (same `tests.put`/`tests.val`
  pattern used in round 1 — `app_user_self` blocks a `SELECT` of someone else's row, so this must be
  read before switching role/login).
- Created a fresh `auth.users` row (as `postgres`, mirroring `tests.new_user`'s own pattern) with no
  matching `app_user` row yet, and a fresh `person` row, to test the INSERT path cleanly.
- `throws_ok` — that new user inserting their own `app_user` row **with** `person_id` set → `42501`.
- `lives_ok` — the same insert **without** `person_id` (just `id`, `locale`) succeeds.
- `throws_ok` — `u_j1` updating their own row's `person_id` to `u_j2`'s person → `42501`.
- `lives_ok` — `u_j1` updating their own `locale` still succeeds.

`select plan(78)` (was 74): +4.

"Existing tests link persons as postgres — confirm nothing breaks": every existing `app_user`
creation/linking path (`tests.new_user`, `tests.assign`, `tests.world`, the claim-resolution flow
from Task 19, etc.) runs as `postgres` (either directly in a `do $$ … $$` block with no role switch,
or inside a `security definer` function owned by `postgres`), so none of them go through the
`authenticated` grant at all — confirmed by the unmodified full suite passing below.

## Commands and output

```
npx supabase db reset
cd supabase/tests && PGPASSWORD=postgres psql -h 127.0.0.1 -p 54322 -U postgres -f rls.test.sql
```
→ no `not ok` lines, 78/78 pass.

```
npx supabase db reset && npx supabase test db
```
```
Files=21, Tests=803,  ...
Result: PASS
```
(803 = 799 previous + 4 new; every other file, including all the `tests.new_user`/`tests.assign`
call sites across the whole directory, unchanged and still green.)

```
export PATH=/opt/dart-sdk/bin:$PATH CHROME_EXECUTABLE=/opt/chrome-nosandbox
cd server/db_it && dart test
```
```
+1: All tests passed!
```

## Files changed (this round)

- `supabase/migrations/20260924002000_rls.sql` — column-restricted `INSERT`/`UPDATE` grants for
  `app_user` (`id, locale` / `locale` only).
- `supabase/tests/rls.test.sql` — `plan(78)`, new section 5b with 4 assertions.

## Concerns

None. This closes the concern raised in the round 2 report.
