# Final whole-branch review of PR #6 (feat/sync, 640993e..a289d4a) — findings for the fix wave

Reviewer: opus, ran all suites against a fresh local Supabase, wrote and ran temporary
repro tests for C1/C2 before reporting (confirmed as real, not theoretical), then
deleted the repro files. Full verdict: "needs a fix wave first: C1, C2, I1, I2, I3,
each with a regression test... owner should rule on I4/I5 before merge; I6 can wait."
This fix wave covers C1, C2, I1, I2, I3 only. I4 (device revocation persistence
policy) and I5 (export key forgeability) are deferred pending an owner ruling — do
not fix them in this round unless later told otherwise.

## C1 (Critical) — shared-tablet queue can be sent under the wrong author and permanently rejected

- Where: `packages/sync/lib/src/transport_supabase.dart:47-54` (`attach`) and `:64-66`
  (`_client`), combined with `packages/sync/lib/src/sender.dart:173` (a `rejected`
  answer is treated as final/done).
- Cause: `attach(B, client)` never removes/updates the entry that still points user A
  at that same `SupabaseClient`. If the app signs user B into that same client
  instance (the README's own setup uses one shared client), `_client(A)` later
  returns a client that now actually holds B's session.
- Consequence: A's still-queued events go out authenticated as B. The server
  rejects them as `not_authorized` (ingest re-validates author against the login —
  this is correct server behavior, not a server bug). The client then marks those
  events `done`/acked and never resends them — A's data is permanently lost.
- Repro (deleted by reviewer, rebuild similarly): a temporary integration test
  against real Auth users — sign in A, queue events, attach A's client, then sign in
  B on the *same* `SupabaseClient` instance without a fresh `attach`/detach for A,
  run a send cycle for A's queued events, observe `SendState.acked` with
  `ServerStatus(rejected, not_authorized)`.
- Fix direction (reviewer's suggestion, not mandatory in these exact words):
  `_client(userId)` must verify the client it would return is actually currently
  authenticated as `userId` (compare against the client's current session user id),
  and if not, resolve/load the correct session for that user from wherever sessions
  are kept (the vault path used elsewhere in this package), rather than returning a
  stale client. Separately, consider not treating a `not_authorized` rejection as
  terminal when the envelope's `author_user_id` doesn't match who the server says is
  logged in for that request — a mismatch like that is a strong signal the send used
  the wrong session, not that the event is actually invalid, so a blind
  mark-as-done there is unsafe regardless of the first fix.
- **Required regression test:** a real shared-tablet scenario — two real Auth users,
  the SAME `SupabaseClient` instance (or whatever object graph the real app shares
  across users), user switch happens while user A still has queued/unsent events,
  and the test asserts A's events end up correctly delivered under A's identity
  (not silently dropped as `rejected`).

## C2 (Critical) — shared-tablet/per-area sync cursor is not scoped per user, hiding events

- Where: `packages/sync/lib/src/store.dart:18`, `packages/sync/lib/src/store_drift.dart:180`,
  `packages/sync/lib/src/receiver.dart:39`.
- Cause: the download cursor for `events_since` is stored keyed by tournament only,
  but the server's `events_since` response is filtered by the calling user's own
  area of visibility (their assigned targets/disciplines — this is correct,
  existing server-side scoping from subproject 2, not new).
- Consequence: if user A pulls first and advances the tournament-level cursor past
  events that only user B can see (because A's area didn't include them), then when
  B signs in later on the same device, those events are past B's cursor and are
  never fetched — including B's OWN previously-accepted events, which then appear
  permanently "unconfirmed" locally, and other judges' events inside B's own area
  that A's pull happened to skip past. Same failure mode, second trigger: a single
  user whose assignment widens later never backfills the newly-in-scope older
  events, because the cursor is already past them.
- Minor side effect noted by the reviewer (not required to fix in this round, but
  don't make it worse): A's already-downloaded local events remain visible to B on
  the same device.
- Fix direction: key the local cursor (and, if relevant, the set of downloaded
  events used for local folding) by (tournament, user) instead of tournament alone;
  OR reset/re-derive the cursor on every user switch and on any change to the
  user's assignment/area. Pick whichever matches how `receiver.dart`/`store*.dart`
  already model per-user vs per-device state — read those files' existing shape
  before deciding, don't just bolt on a new column if there's already a natural
  per-user key nearby.
- **Required regression test:** the chaos test's fake server currently gives every
  simulated user identical visibility, which is exactly why it missed this — do NOT
  just add a narrow unit test and call it done. Extend the chaos test (or add a
  sibling scenario) so different simulated users have different, non-overlapping
  (or partially overlapping) areas of visibility, and assert each user's local
  state converges to exactly what their own area should show, even when another
  user pulled first on the same local store.

## I1 (Important) — resubmitting an already-imported event via the import role now fails the whole batch

- Where: `supabase/migrations/20260927000200_sync.sql:53` and `:73`.
- Cause: `own_event_status` was granted only to `authenticated`, but `submit_events`
  (which calls it) is also granted to `nysana_import` and `service_role`. A
  `duplicate` outcome for those roles now raises a permission error
  (`42501: permission denied for function own_event_status`) instead of returning a
  status — this regresses legacy import's ability to safely retry a batch that
  partially succeeded before.
- Fix: this is a DB fix — add a NEW migration (never edit `20260927000200_sync.sql`,
  it's already committed) that either grants `execute on function
  nysana_private.own_event_status(...) to nysana_import` (check the real function
  name/signature in that migration first), or changes `submit_events`'s call site
  to skip the `own_event_status` lookup entirely when there is no `auth.uid()`
  (i.e., when called as `nysana_import`/`service_role` rather than `authenticated`).
  Follow repo convention: header `-- nysana:migration expand`, `revoke execute …
  from public` on anything new, migration filename pattern
  `YYYYMMDDHHmmss_description.sql` dated after the branch's latest migration.
- **Required regression test:** a pgTAP case that submits a duplicate event as
  `nysana_import` (or `service_role`) and asserts a normal `duplicate` status is
  returned, not a permission error.

## I2 (Important) — server DB error codes are misread by the client as "offline"

- Where: `packages/sync/lib/src/transport_supabase.dart:115-121`.
- Cause: the code does `int.tryParse(e.code)` and treats any parsed value ≥ 500 as
  "this was a server/network error, treat as offline". But for a Postgrest/Postgres
  error, `e.code` holds the *database* error code (e.g. `42501`, `22023`, `23505`),
  not an HTTP status — so nearly every real database error numerically parses into
  the "offline" bucket by accident.
- Consequence: e.g. `start_work` called by a judge whose device was revoked throws
  `PostgrestException(code: '42501', message: 'not_authorized', ...)`, which this
  code currently classifies as offline instead of surfacing
  `StartWorkRefused('not_authorized')`. Lease renewal on a revoked/unauthorized
  device silently "goes offline" instead of failing loudly, and something like
  `invalid_cursor` would retry forever instead of surfacing an error.
- Fix: stop conflating Postgres/Postgrest error codes with HTTP status. Distinguish
  actual network/transport failure (timeout, socket error, DNS failure — whatever
  the actual exception types are for those) from a PostgrestException carrying a
  real Postgres error code, and route the latter through the existing
  refusal/error path (`StartWorkRefused` etc.) instead of `TransportUnavailable`.
- **Required regression test:** a test that simulates a PostgrestException with a
  real Postgres error code (e.g. `42501`) and asserts it does NOT get classified as
  `TransportUnavailable`/offline.

## I3 (Important) — local stage data is not reloaded when a stage starts after sign-in

- Where: `packages/sync/lib/src/lease.dart:87` is currently the only place that
  loads stage data (field list / bracket matches for local folding).
- Spec: approved spec §4 (docs/superpowers/specs/2026-09-27-nysana-sync-design.md)
  says this should refresh on a new `stage.started`.
- Consequence: a judge who starts work (signs in / gets a lease) BEFORE the stage
  actually starts has no local field list or match data. For an elimination stage
  specifically, this makes `eliminationSnapshotOf` throw ("no round-1 matches").
  This persists until the next lease renewal, which could be hours later.
- Fix: make the stage-data load also trigger on receiving a `stage.started` event
  for the currently-active stage (via the receiver/cursor path, or wherever
  `stage.started` already surfaces locally), not only at lease-acquisition time in
  `lease.dart`.
- **Required regression test:** an integration test where the device signs in
  BEFORE `stage.started` is submitted (the existing test does it in the other
  order, which is why this was missed) and asserts local stage data becomes
  available once `stage.started` arrives, without waiting for a lease renewal.

## Explicitly deferred (do not fix in this round)

- I4 — device revocation persistence: whether re-registering on sign-in after
  revocation should be allowed at all is a product-policy question for the owner;
  the spec (§6) and the implementing session's own §12 execution notes disagree.
- I5 — export-key forgeability: any staff member who can read
  `organization.export_public_key` can build a validly-encrypted export file
  claiming any `author_user_id`; fixing this needs a design decision (e.g. a
  device signing key), not a quick patch.
- I6 (Minor) — grace-period wipe while the author is signed in but offline: can wait.

## Constraints for this fix wave

- Branch `feat/sync` (based on `feat/worker`, which is itself PR #5, not yet merged
  to `main` — do not rebase onto `main`).
- Do not edit any already-committed migration; new fixes to DB behavior are new
  migration files.
- Every new `nysana_private` function: `revoke execute … from public`.
- Local Supabase stack: 127.0.0.1:54322, postgres/postgres. Start it if down:
  `npx supabase start -x studio,imgproxy,storage-api,edge-runtime,logflare,vector,mailpit,postgres-meta`.
  `npx supabase db reset && npx supabase test db` for the full pgTAP suite.
- Dart SDK: `/opt/dart-sdk/bin` (add to PATH). Chrome wrapper (if ever needed):
  `/opt/chrome-nosandbox`.
- Run `dart format` and `dart analyze --fatal-infos` on `packages/sync` (and
  `server/worker`/`packages/core` if touched) before each commit.
- Commit granularity: one commit per finding (C1, C2, I1, I2, I3) is preferred so
  each is independently reviewable; a shared regression-test-infrastructure change
  (e.g. extending the chaos test's fake server to support per-user visibility) can
  be its own commit that C2's fix then builds on.
- Do not push — the controller pushes after review.
