# HANDOFF — subproject 3 (worker), branch feat/worker

> **Update (session 2, 2026-09-27):** Subproject 3 is COMPLETE — tasks
> 14–16 done and the final whole-branch review's 10 findings verified and
> fixed or accepted (see the end of progress.md). Nothing is left in the
> plan; the branch awaits the owner (PR together with #4). Everything below
> is historical. Cloud container notes: install Dart 3.10.7 to
> /opt/dart-sdk, start dockerd with `setsid nohup dockerd &`, and if
> `supabase start` fails pulling storage-api (Docker Hub 429), temporarily
> set `[storage] enabled = false` in supabase/config.toml for the start (do
> not commit it).

Session cut short by a weekly usage-limit error mid-Task-14. Committing
current state as WIP per owner instruction. This file records what's done,
what's mid-flight, and what a fresh session/agent needs to pick up.

## Done and closed (see .superpowers/sdd/2026-09-25-nysana-worker/progress.md)

Tasks 1–13 are implemented, reviewed (sonnet implementer + sonnet reviewer,
fix rounds where needed) and closed. All pushed to `feat/worker`. Latest
closed commit before this WIP: `3e9de35` (chore(sdd): close worker tasks
12-13).

Full ledger with every ruling and carried item: see progress.md. Headline
carried items going into Task 14 (from the Task 11 and Task 12–13 reviews):

1. `recompute.dart` `_continueJob`'s stage-alignment check (added in
   `7b0329c`) uses `assert(...)`, which is a no-op in `dart compile exe`
   release builds (no `--enable-asserts`). Needs to become a real
   `if (...) throw StateError(...)` before the worker ships as a compiled
   binary. Not done yet.
2. A DB bug candidate flagged by the Task 12–13 reviewer: they read only
   `20260924001300_ingest_protests.sql`'s *original* definition of
   `nysana_private.protest_tally`, which filters prior signatures by
   `ingest_status = 'accepted'`. **This turned out to be a false alarm** —
   `20260924001600_ingest_rules_quarantine.sql:399-462` already redefines
   `protest_tally` and its current body filters by
   `nysana_private.admitted(l)` (verified directly by reading the live
   migration, see below). **No new migration is needed for this.** What's
   still open is only a pgTAP regression test pinning that behavior (started
   below, not finished/passing).
3. `Lease.tryAcquire` cleanup, `requeueRunningJobs()` wiring into `main`,
   exit codes 0/1/2/3/4, `/health`/`/metrics`, `PgStore.connect` smoke test,
   Dockerfile — all still to do, this is the actual body of Task 14.

## In-flight, uncommitted-then-reverted (see below), not resolved

The agent that was running Task 14 spent its remaining time on item 2 above,
not on the HTTP/main/Dockerfile work itself. It:

- Confirmed (by reading `20260924001600_ingest_rules_quarantine.sql`
  directly) that `protest_tally` already uses `nysana_private.admitted(l)`,
  not `ingest_status = 'accepted'` — so the reviewer's carried finding is
  stale and **no migration fix is needed**. This should be recorded in
  progress.md as "investigated, no defect: reviewer read an older
  redefinition; the live function already uses admitted()".
- Added a regression pgTAP case to `supabase/tests/protests.test.sql`
  (raises `plan(39)` to `plan(43)`, adds a `pg_temp.resolve` helper and a
  block that signs a protest with one live signature, then injects a second
  signature directly as `ingest_status = 'quarantined'`, then releases it via
  `quarantine.resolved`, asserting the protest ends up `decided:upheld`).
  **This is kept in the working tree (staged into this WIP commit)** —
  the test file diff is real and intentional, but:
  **all 4 new assertions were failing** when the agent was cut off,
  mid-investigation into why. It had not yet identified the root cause
  (list of candidates it had not yet ruled out: the `credentials_chair`/
  `head_judge` board-roles setup, `tests.raw_event`'s exact column list for
  a quarantined row, `tests.person_of`/`role_keys` timing, or the
  `quarantine.resolved` payload shape via `pg_temp.resolve`'s
  `event_ids`/outcome fields — check `nysana_private.ingest_apply`'s
  quarantine-resolution path and `packages/core`'s payload spec first).
- A scratch debug file `supabase/tests/zz_probe.sql` was created by the
  agent to isolate the protest-filing step in isolation. It was **not**
  committed (deleted before this handoff) since it's pure debug scratch, not
  a deliverable — recreate it ad hoc if useful, or just run
  `protests.test.sql` directly with more granular `\echo`/manual psql steps.

**Next step for whoever resumes:** either (a) debug and fix the 4 failing
assertions in `protests.test.sql` so the regression test passes, then commit
it as part of Task 14 (or a small standalone fix commit), or (b) if the
board-roles/quarantine-injection scaffolding turns out not worth the
complexity for what is ultimately a "reviewer misread an older migration"
non-bug, revert the `protests.test.sql` diff entirely and just note in
progress.md that the Task 12–13 finding was investigated and is not a real
defect (no test needed, since `protest_tally`'s current body already has
correct pgTAP coverage from Task 2 of subproject 2 — check
`supabase/tests/protests.test.sql`'s existing cases first before assuming
coverage is missing).

## Not started

Task 14 proper (`lib/src/http.dart`, `bin/worker.dart`, `Dockerfile`,
`test/unit/http_test.dart`) — see
`.superpowers/sdd/2026-09-25-nysana-worker/task-14-brief.md` for the full
contract (health/metrics shape, main's startup sequence, exit codes, the
carried items above). Task 15 (end-to-end parity + freshness tests) and
Task 16 (docs/README) come after.

## Standing constraints (unchanged)

- Branch `feat/worker`; do not open a PR unless the owner asks (subproject 2
  is PR #4, to be merged by the owner together with this branch's eventual
  PR).
- Implementers commit but the controller pushes; commit trailer as configured
  for this session (see `.superpowers/sdd/2026-09-25-nysana-worker/
  cloud-environment.md` — note it was written for the opus-attributed
  session; whichever model resumes should use its own correct attribution
  per its own system reminder, not copy the file verbatim if it names a
  different model).
- Never edit already-committed migrations; new fixes are new migrations.
- Every `nysana_private` function gets `revoke execute … from public`.
