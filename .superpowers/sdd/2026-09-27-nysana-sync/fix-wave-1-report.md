# Fix wave 1 report — PR #6 (feat/sync) final-review findings C1, C2, I1, I2, I3

Branch `feat/sync`, commits (newest last):

```
b620ef4 fix(sync): stop sending a shared-tablet author's queue under the wrong session (C1)
e16f54e test(sync): let the fake server give different users different visibility
f1db8e8 fix(sync): key the receive cursor by (tournament, user), not tournament alone (C2)
562f039 fix(sync): let nysana_import see duplicate status via own_event_status (I1)
04692fa fix(sync): stop misreading real Postgres error codes as offline (I2)
08e49bd fix(sync): reload the stage scope snapshot on stage.started (I3)
```

Not pushed (controller pushes after review), per instructions. I4, I5, I6 were not touched.

## C1 — shared-tablet queue sent under the wrong author (Critical)

**File:** `packages/sync/lib/src/transport_supabase.dart`

**Cause confirmed:** `attach(B, client)` left any other user id still mapped to that
same `SupabaseClient` instance in `_clients`. `_client(A)` then returned that
object without checking whose session it currently held.

**Fix:** two layers, matching the reviewer's suggested direction:
- `attach(userId, client)` now removes any *other* user id currently mapped to
  the exact same `client` instance (`identical()`), so a shared-tablet handoff
  can't leave a stale entry behind.
- `_client(userId)` independently verifies that a cached client's *current*
  session (`client.auth.currentSession?.user.id`) still belongs to `userId`
  before reusing it. A mismatch clears the stale mapping and falls back to
  that author's own saved session from `SessionVault` (the same path used
  today when there is no cached client at all).

**Deviation from the findings file:** the second half of the suggested fix
direction ("consider not treating a `not_authorized` rejection as terminal
when `author_user_id` doesn't match who the server says is logged in") was
**not** implemented. Reasoning: it was offered as optional hardening, not a
required fix; once the client never sends under the wrong session, the
scenario it guards against shouldn't occur; and the design doc explicitly
lists `rejected` as one of the three statuses that *should* be terminal
(`accepted, quarantined, rejected → acked`), so adding a heuristic to
sometimes un-terminal it needs a real "who is the server currently
authenticated as" signal the server doesn't expose today — that would be new
scope, not a quick patch, and risks silently resurrecting a genuinely correct
`rejected`.

**Regression test:** new `packages/sync/test/it/shared_tablet_test.dart`,
against real Supabase Auth: two real users, one `SupabaseClient` instance.
User A queues an event, A's session secret is saved to the vault (as the app
should before a real handoff), user B signs into the *same* client object,
`attach(B, client)` is called, then a send cycle runs for A's queue.

- **RED** (fix reverted): `ServerStatus(rejected, not_authorized)` — A's event
  acked as rejected, exactly the finding's predicted failure mode.
- **GREEN** (fix applied): `ServerStatus(accepted)`, and the DB row's
  `author_user_id` is verified to be A's.

Full IT suite (`test/it/supabase_test.dart` + the new file) and all 117 unit
tests pass with the fix in place.

## C2 — receive cursor not scoped per user (Critical)

**Files:** `packages/sync/lib/src/store.dart`, `store_memory.dart`,
`store_drift.dart`, `receiver.dart`.

**Cause confirmed:** `SyncCursor` was stored keyed by `tournament_id` alone
(`local_meta`/`sync_cursor`), while `events_since` is correctly scoped
server-side to the caller's own area. Whichever user pulled first advanced the
one shared cursor past positions the *other* user's own events sat at.

**Fix (matches the findings file's first option, not the fallback):** kept
`local_events` as a single device-wide table (per the findings file, this side
effect is explicitly out of scope this round) but changed the **cursor** key
to `(tournament, user)`:
- `SyncStore.cursor`/`putEvents` now take a `userId` parameter.
- `store_memory.dart`: `cursors` keyed by a `(String, String)` record instead
  of `String`.
- `store_drift.dart`: `sync_cursor` table gets a `user_id` column and a
  composite primary key `(tournament_id, user_id)`.
- `receiver.dart` passes the pulling user's id through to both.

No deviation from the findings file's suggested direction here.

**Regression coverage** (three parts, per the findings file's explicit "not a
narrow unit test" requirement):
1. **Preceding infra commit:** `test/support/fake_server.dart`'s
   `publish()` gained an optional `visibleTo: Set<String>?` — a row outside it
   is invisible to that caller (cursor still advances past it for everyone),
   letting simulated users have distinct, non-overlapping areas.
2. **`receiver_test.dart`**, new case: on one shared `MemoryStore`, user A's
   event (visible only to A) is published *after* user B's event (visible
   only to B) in server order. A pulls first (advancing the shared cursor
   past B's position), then B pulls for the first time.
   - **RED** (temporarily collapsed the store's cursor key back to
     tournament-only, keeping the fixed interface/signatures intact so only
     the storage behavior under test changed): B's own earlier event came
     back as `[]` — permanently lost, reproducing the finding exactly.
   - **GREEN** (real fix restored): B receives `['b1']`.
3. **`store_contract.dart`**, new case run against *every* `SyncStore`
   implementation (memory and drift, both `:memory:` and file-backed):
   pins that `cursor(t, u1)` and `cursor(t, u2)` are independent regardless of
   which user's `putEvents` ran first.

Full unit suite (117 tests, including the extended chaos test unmodified in
behavior) and full IT suite pass with the fix in place.

## I1 — `nysana_import` duplicate resubmission fails with 42501 (Important)

**Files:** new migration
`supabase/migrations/20260929000100_import_own_event_status_grant.sql`
(the offending migration, `20260927000200_sync.sql`, was left untouched, per
constraints); new pgTAP file `supabase/tests/sync_fix_wave_1.test.sql`.

**Cause confirmed:** `nysana_private.own_event_status` was granted only to
`authenticated`; `submit_events` (which calls it whenever an item resolves to
`duplicate`) is also granted to `nysana_import`. `submit_events` runs
`security invoker`, so the in-flight role really is `nysana_import` when
called that way, and the `EXECUTE` check on the nested call fails.

**Fix:** `grant execute on function nysana_private.own_event_status(uuid) to
nysana_import;` — matching the grant `nysana_private.submit_one` already has.
No `revoke ... from public` needed (nothing new was created); the schema's
existing `alter default privileges ... revoke execute on functions from
public` already covers it.

I did **not** grant to `service_role`: `submit_events` itself is only granted
to `authenticated` and `nysana_import` in the existing migration (not
`service_role`), so `service_role` calling `submit_events` at all is a
separate, larger gap outside I1's scope (the finding's own text frames this as
"nysana_import (or service_role)" but only nysana_import's path is actually
reachable today).

**Regression test:** `sync_fix_wave_1.test.sql` submits an event as
`authenticated` (accepted), then resubmits the same envelope as
`nysana_import` with `source: legacy_import` (required for that role's path;
`source` is not part of the event's identity hash, so it still matches as the
same event) and asserts `duplicate`.

- **RED** (migration file moved out before `db reset`): `ERROR: permission
  denied for function own_event_status` — the exact error from the findings
  file.
- **GREEN** (migration applied): `duplicate`.

Full pgTAP suite: 888/888 pass.

## I2 — Postgres error codes misread as offline (Important)

**File:** `packages/sync/lib/src/transport_supabase.dart` (`_guard`).

**Cause confirmed:** `int.tryParse(e.code) >= 500` was meant to catch a
5xx-as-`code` fallback, but `e.code` for a *structured* Postgrest/Postgres
error is a 5-character SQLSTATE (`42501`, `23505`, `55P03`, ...), and nearly
every numeric SQLSTATE parses well past 500 by coincidence. Confirmed via the
`postgrest` package source: `PostgrestException.code` is either the JSON
body's real error code, or — only when Postgrest itself couldn't produce a
structured body — the raw HTTP status, always a bare 3-digit number.

**Fix:** only treat `code` as an HTTP-status fallback when it is exactly 3
digits; the three named contention codes (`57014`, `55P03`, `40P01`) stay
explicit as before. Everything else falls through to `rethrow`, restoring the
caller's own handling (e.g. `startWork`'s `_refusals` check).

**Regression test:** reused the real consequence from the findings file
directly rather than a synthetic exception — added an IT case in
`supabase_test.dart` that revokes a device (server raises `42501,
not_authorized` from `start_work`) and calls `leases.startWork` directly.

- **RED**: threw `TransportUnavailable: 42501: not_authorized` (uncaught by
  `startWork`'s `on PostgrestException` clause, since `_guard` had already
  converted it).
- **GREEN**: throws `StartWorkRefused('not_authorized')` as it should.

Full IT suite passes with the fix in place.

## I3 — local stage data not reloaded on `stage.started` (Important)

**File:** `packages/sync/lib/src/engine.dart`.

**Cause confirmed:** `lease.dart`'s `startWork` was the only call site for
`loadScope`/`putScope`. A judge who signs in before a stage (especially an
elimination stage, whose round-1 `match` rows are created by `stage.started`
itself) actually starts keeps a stale, matchless snapshot until the next
lease renewal.

**Fix:** `SyncEngine.runOnce` now reloads the scope snapshot
(`transport.loadScope` → `store.putScope`) whenever the just-pulled page
contains a `stage.started` event, guarded the same way `_refreshAccess` is
(`TransportUnavailable` → offline, `SessionExpired` → needs login).

**Regression test:** new IT case in `supabase_test.dart`: sets the
tournament's discipline to a real bracket-capable preset (`puta`), certifies
the qualification stage and seeds `proj_standing` directly (mirroring the
existing pgTAP pattern for "as the worker would have written"), signs a judge
in for the elimination stage *before* submitting a real `stage.started` (with
`entries`/`seeds`/`matches`), then runs one ordinary `engine.runOnce()` cycle
(no new lease).

- **RED**: `engine.stage(s2)!.error` stayed `"no round-1 matches found for
  elimination stage"` after `stage.started` arrived.
- **GREEN**: `error` is `null` once the fix reloads the scope.

**Side note on test flakiness I found and fixed while building this test:**
the real server's lease expiry is `tournament.settings.lease_day_end_local` +
`lease_grace` (default 22:00 local + 2h) — this container's clock happened to
be within 30 minutes of that boundary while I was working, which made
`leases.renewIfDue` fire on its own and call `loadScope` anyway, silently
masking the bug regardless of whether the fix was present. I set
`lease_grace` to 720 hours for this test's tournament so the regression
doesn't depend on wall-clock time. This is a real, if minor, time-of-day
dependent gap in test isolation for anything using `tests.world()`'s default
lease settings against a real server around that boundary — worth being aware
of for future IT tests, though I judged it out of scope to fix generally here
since it only actually bit this one new test.

## Full test results (final run, in order)

- `packages/sync`: `dart format` clean, `dart analyze --fatal-infos .` — no
  issues.
- `packages/sync` unit tests: **117/117 pass** (`dart test test/unit`).
- `packages/sync` integration tests (local Supabase, real Auth users):
  **9/9 pass** (`dart test test/it`) — 8 in `supabase_test.dart` (6 original +
  the new I2 and I3 cases) + 1 in the new `shared_tablet_test.dart` (C1).
- `server/worker` unit tests: **91/91 pass**.
- `server/worker` integration tests: **50/50 pass** (includes
  `parity_test.dart`'s full-tournament and dual-worker scenarios, confirming
  the shared `qualificationSnapshotOf`/`eliminationSnapshotOf`/etc. move to
  `nysana_core` from the previous session still holds).
- `packages/core` tests: **228/228 pass on the VM platform**
  (`dart test -p vm`); the Chrome/Dart2Js platform failed to *load*
  `validate_event_test.dart` in this container, unrelated to anything in this
  fix wave (packages/core was not touched) — looks like a browser-sandbox
  environment quirk, not a code issue; the same file passes cleanly on the VM
  platform.
- pgTAP (`npx supabase db reset && npx supabase test db`): **888/888 pass**,
  27 files.
  - Note: I hit one non-reproducing false failure (`roles_worker.test.sql`,
    `journal.test.sql` — "worker lease starts at epoch 0" wanting 0, having
    1) when I ran `supabase test db` a second time *without* an intervening
    `db reset`, right after running the Dart IT suite (which spawns a real
    `bin/worker.dart` against the same local DB and commits real lease/epoch
    state outside any pgTAP transaction). Re-running `db reset` immediately
    before `test db`, as the instructions specify, gives a clean, deterministic
    888/888 every time. Not a regression from this fix wave — just noting it
    as a test-execution-order trap for whoever runs these suites next.

## New concerns for the next round (beyond I4/I5/I6, which remain deferred)

- The C2 fix note in the findings file (`local_events` staying visible across
  authors on the same device) is still open, as instructed — not fixed here.
- The `not_authorized`-as-terminal question from C1's fix direction (see
  above) may be worth an explicit owner ruling similar to I4/I5 if the team
  wants defense-in-depth beyond "the client should never send under the wrong
  identity in the first place."
- The lease-expiry/wall-clock IT test fragility noted under I3 is narrow (it
  only actually surfaced in the one new test I added, which I've now pinned),
  but the same day-boundary interaction could in principle affect any other
  IT test that calls `renewIfDue` implicitly near a tournament's
  `lease_day_end_local` cutoff; I didn't audit the rest of the suite for it.
