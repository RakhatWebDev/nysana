# Fix wave 2 report: PR #6 (feat/sync), fix round 1 (items 1–7) + I4 + I5

Branch `feat/sync`, 12 commits on top of `08e49bd`. Not pushed.

```
e8649c8 fix(sync): discard a batch answer when the shared client switched user mid-send (C1 race)
e6c3d17 fix(sync): rewind a user's receive cursor when their assignments change (C2 widening)
f784ac0 test(sync): chaos test with per-user, partially overlapping, widening areas (C2)
5613db5 fix(sync): retry the stage.started scope reload until it succeeds (I3)
6cf942c fix(sync): migrate a version 1 drift database to the per-user cursor
b50bd98 fix(sync): treat transient PostgREST/Postgres codes as offline (I2 follow-up)
faf2896 test(db): duplicate of an event from a previous import run keeps its status (I1)
78da7e4 fix(db): refuse register_device/start_work with the token of a deleted session (I4)
720f9d2 fix(sync): no new device from the session a revocation ended (I4 client)
d080312 feat(db): device signing keys and device_signing_key for export checks (I5)
9dbe7c5 feat(sync): sign events with a per-device Ed25519 key and verify exports (I5)
cf6b7eb test(sync): engine.record signs with the registered device key; wipe drops it (I5)
```

New migrations: `20260929000200_device_session_alive.sql` (I4) and `20260929000300_device_signing_key.sql` (I5). Both have the `expand` header. No committed migration was edited. No NEEDS_CONTEXT items. One ruling premise was wrong against the code (I4, see below); I adapted it and it did not block the work.

## PART A: fix round 1

### 1. C1 race (Important): `e8649c8`
- **Change:** after `submit_events` returns, `SupabaseTransport.submit` checks that the client's current session user is still the batch author. If not, it throws `TransportUnavailable` and the batch goes back to `pending`. The next attempt goes through the author's own vault session, and an already accepted event comes back as `duplicate` with its original status. `rejected` stays terminal otherwise. The README now documents the shared-tablet handoff order: `secretOf(client)` before B signs in, then B signs into the client, then `attach(B)`, then `engine.signIn(B, previousSecret:)`.
- **Tests (IT, real Auth), `test/it/shared_tablet_test.dart`:**
  - (a) Race test: an `http.Client` hook under `SupabaseClient` signs B in while A's `submit_events` request is in flight and sends it with B's token. This reproduces supabase-dart reading the token at send time.
  - (b) "B signed in on the shared client, no attach(B)": this exercises the `_client` check alone.
- **RED (a):** A's event was acked `ServerStatus(rejected, not_authorized)`.
- **RED (b)** (`_client` check disabled): same outcome, `rejected`/`not_authorized`.
- **GREEN:** the first flush records nothing and the entry stays `pending`. The second flush is `accepted`, and `event_log.author_user_id` is A.

### 2. C2 area widening (Important): `e6c3d17`
- **Change:** new `SyncWriter.resetCursor(tournament, user)` in memory and drift stores. `Revocation.refresh` resets that user's cursor in the same transaction as the new assignment snapshot whenever the known assignments change. The engine then pulls again in the same cycle (`AccessChange.cursorReset`).
- **Deviation:** the very first read of assignments (no snapshot stored yet) does not reset the cursor. Otherwise every first sign-in would download the journal twice. The pull runs before the first access refresh in the cycle.
- **Test:** engine unit test in which an event older than the cursor enters the area. Also a store contract test for `resetCursor` (memory + drift).
- **RED:** `store.event('old')` was null after the next cycle.
- **GREEN:** the event arrives in that cycle.

### 3. C2 chaos test (Important): `f784ac0`
- **Change:** the fake server evaluates visibility per caller at request time (`canSee`, like `covers_area` over current assignments) and records per-user deliveries. The chaos test works as follows:
  - u1/u2/u3 get partially overlapping areas ({a,b}, {b,c}, {c}), and areas widen at random.
  - Users switch on the shared tablet during the run.
  - At the end, every author signs in and catches up.
  - New invariant: each user received exactly what their area on the server shows now, and all of it is in the local store.
- **RED:**
  - With the memory store's cursor key collapsed to tournament-only: `seed 0: u2 received exactly its area ({b, c, a})` fails.
  - With the widening reset disabled: `seed 0: u3 …` fails.
- **Extra fix the test exposed:** `SyncEngine.signIn` did not mark access due. A switched-in user's assignments were only re-read after `accessInterval` counted from the previous user, so a widening that happened while they were away went unnoticed while they caught up. `signIn` now sets `_accessDue = true`. Without it, seed 0 failed for u3.
- **GREEN:** 400 and 3000 runs pass.

### 4. I3 retry (Important): `5613db5`
- **Change:** the receiver writes `scope_stale:<tournament>` in the same transaction as a page that contains `stage.started`. Every cycle with a successful pull retries `_reloadScope` while the flag is set. The flag is cleared only together with `putScope`, in one transaction. Transport and session errors keep the flag. Any other error goes to the new `CycleReport.scopeError`, and the rest of the cycle runs.
- **Tests** (engine unit):
  - the final empty-page request fails, and the next cycle reloads;
  - an unexpected reload error is reported, sends and access refresh still happen, and the next cycle reloads;
  - going offline during the reload keeps it due.
- **RED:** marker `null` twice, and `Bad state: unexpected scope row` escaped `runOnce`.
- **GREEN:** all pass. The IT I3 test still passes.

### 5. Drift schema (Minor): `6cf942c`
- **Change:** `schemaVersion` is now 2. Opening a version 1 database drops the old `sync_cursor` and recreates it with `user_id`. Queue, meta and the `client_seq` counter are kept.
- **Test:** a real v1-shaped DB file (old DDL, cursor, a queued event, meta) opens and keeps its data, and a `Receiver.pull` works.
- **RED:** `SqliteException: no such column: user_id`.
- **GREEN:** pass.

### 6. I2 transient codes (Minor): `b50bd98`
- **Change:** `PGRST000`–`PGRST003`, SQLSTATE classes `08` and `53`, and `57P01`–`57P03` now map to `TransportUnavailable`. The mapping `_guard` became the public static `SupabaseTransport.guard`, with no behaviour change, so it can be unit-tested.
- **Test:** new `test/unit/transport_supabase_test.dart` covering transient codes, real DB errors (`42501`, `57P04`, `PGRST004`, …) passed through unchanged, session errors, and network errors.
- **RED:** `PGRST000` came back as a `PostgrestException`.
- **GREEN:** pass.

### 7. I1 test (Minor): `faf2896`
- **Change:** a new pgTAP case where the original event comes from a previous import run (`nysana_import`, `stage.legacy_certified`, same importer). The next run's resubmission gets `duplicate` with `original_status = accepted`.
- **Correction to my first draft:** `timer.stopped` is `not_allowed_for_legacy_import`, so the test uses `stage.legacy_certified`.
- **RED** (I1 grant migration moved aside, section run alone with login): `permission denied for function own_event_status`.
- **GREEN:** pass.

## PART B: I4, then I5

### I4: server `78da7e4`, client and spec `720f9d2`
- **Server:** new `nysana_private.jwt_session_alive()` (revoked from public). `register_device` and `start_work` are recreated with identical bodies plus one check: they raise `not_authorized` (42501) when the JWT's `session_id` no longer exists in `auth.sessions`, and skip the check when the claim is absent. Grants are unchanged; I verified this with a diff against the original bodies.
- **Ruling vs code (adapted, not blocked):** the ruling assumed test fixtures carry no `session_id`. In fact `tests.login` always set `session_id := coalesce(p_session, p_user)`, which is a session that never exists. Applied literally, every fixture token would look deleted.
  - I changed `tests.login` to emit `session_id` only when a session is passed.
  - The one test that passes a session explicitly (`devices_leases.test.sql`) now inserts its `auth.sessions` row before registering, instead of later.
  - Only `devices_leases.test.sql` calls these RPCs. The sibling worktree's copy is on another branch and unaffected.
- **pgTAP** (`sync_fix_wave_2.test.sql`):
  - after revocation, the same `session_id` gets `not_authorized` from both `register_device` and `start_work`, even on another, unrevoked device;
  - a new existing session works;
  - a token without a session is not checked.
- **RED:** "caught: no exception" on both.
- **Client:**
  - `SyncTransport.sessionId(userId)`: the Supabase version reads the JWT locally and never uses the network.
  - `DeviceMeta.revokedSession` is recorded by `markDeviceRevoked`.
  - `ensureDevice` throws the new `FreshSignInRequired` instead of calling `register_device` while the transport still holds the session it had at revocation.
- **Verifying "§12 wipes the saved session":** it was only half true. `purgeAuthor` removed the `saved_session` row but left the secret in `SessionVault`. The engine now calls `sessions.forget(a)` when the step returns `wiped`.
- **Unit tests:**
  - same session gives no `registerDevice` call and `record` stays closed;
  - `freshSignIn` registers a new device;
  - the vault secret is removed.
- **RED:** a `Lease` on `dev-2` was issued, and the vault still held `{'u1': 'jwt-u1'}`.
- **Existing test changed:** the grace-wipe revocation test now signs in afresh before re-registering. It had encoded the old policy.
- **IT (real Auth):**
  - `FreshSignInRequired` is thrown;
  - a bypassing `registerDevice` gets `PostgrestException 42501 not_authorized` from the server;
  - there is still only one device row;
  - a fresh password sign-in gets a new device and its event is accepted.
- **RED check:** with the client check disabled, the IT got the raw server `PostgrestException` instead.
- **Spec §12:**
  - the device-revocation bullet is replaced with the ruling's text;
  - a second bullet keeps the wipe-scope facts (now including the vault secret) and the client-side `FreshSignInRequired` rule.

### I5: server `d080312`, client and spec `9dbe7c5`, test `cf6b7eb`
**Server:**
- `device.signing_public_key` has a check that it is base64 of exactly 32 bytes (same pattern as `export_public_key`).
- New overload `register_device(p_label, p_platform, p_signing_key)`: requires a key (`signing_key_required`, 22023) and applies the same I4 session check.
- New `device_signing_key(p_tournament, p_device)` (security definer, revoked from public and anon) returns `(user_id, signing_public_key, revoked)`:
  - only to callers with `quarantine.resolve` in the tournament, or platform operators;
  - otherwise it raises 42501;
  - **addition:** only for devices that held a lease in that tournament, so device-to-person mappings outside the tournament are not exposed.
- **Old 2-argument signature kept**, decided by grep: it is called by pgTAP in this branch and by `feat/import`'s `devices_leases.test.sql`. The new overload has no default, so PostgREST resolves 2-arg and 3-arg calls without ambiguity. A keyless device cannot produce importable events.
- **pgTAP:**
  - the key is stored;
  - a malformed key, a key of the wrong length, and a null key are refused;
  - the head judge gets owner and key;
  - a device without a lease in the tournament is not disclosed;
  - a plain judge and anon are refused;
  - a revoked device still returns its key with `revoked = true`.
- **RED:** failures before the migration.

**Client:**
- New `signing.dart` (Ed25519 from `cryptography`).
- `ensureDevice` generates the pair, registers the public key, and stores the seed in `local_meta` (`device_key:<user>`) in the same transaction as the device meta. The revocation wipe deletes it.
- `Outbox.record` signs the envelope with the assigned `client_seq`: `canonicalJson` minus `sig`, over the frozen JSON form. The signature is stored in the outbox envelope as `sig`. I checked that `submit_one` reads only named fields, so sending `sig` is harmless and it travels in the file with `device_id`.
- Format is now `nysana.outbox@2`, and the sealed format and HKDF info are bumped to `@2` as well. `@1` files are refused with `ExportUnreadable` before decryption, with a clear message.
- `openExport(file, key, keys: DeviceKeys)` verifies each event in this order:
  1. unsigned;
  2. tournament mismatch;
  3. unknown device or no key;
  4. author mismatch;
  5. bad signature.
- Rejected events go to `ExportFile.rejected` with their reason. `ExportFile` has only a private constructor, so `importEnvelopes()` can only ever return verified events. `ExportEvent.deviceRevoked` carries the informational flag.
- `SupabaseDeviceKeys(client)` calls the RPC.

**Tests:**
- **RED** (before the change): a forged file claiming author `victim` was returned by `importEnvelopes()`.
- **Unit:**
  - genuine file;
  - genuine multi-author shared-tablet file (two devices, two keys);
  - forged author three ways: re-signed with the attacker's key (`author_mismatch`), the victim's device id with the attacker's key (`bad_signature`), unsigned;
  - tampered payload;
  - tournament mismatch;
  - unknown device;
  - revoked device (accepted, flagged);
  - `@1` files;
  - the existing damaged-file, key-less and duplicate-resend cases;
  - engine `record` signs with the key the server holds, and the wipe drops the key.
- **IT (real RPC):**
  - a genuine export verifies and is imported into quarantine, then the device resend is a `duplicate`;
  - a forged-author file is rejected with `author_mismatch` while the genuine event in the same file passes;
  - a plain judge cannot verify (`PostgrestException`);
  - a victim device revoked later still verifies, with `deviceRevoked` set.

**Spec §12:**
- the Выгрузка bullet is updated to `@2`;
- new bullets cover device signatures and import verification;
- the residual-risk note (shared-tablet keys in one local DB; mitigated by quarantine and head-judge review; hardware-backed keys are the full fix) is added verbatim in substance.

## Final test results (all run last, `db reset` before each DB-using group)
- `packages/sync`: `dart format` clean, `dart analyze --fatal-infos` gives no issues.
  - unit: **139/139** pass;
  - integration: **13/13** pass;
  - `CHAOS_RUNS=3000`: pass (3 min 45 s).
- pgTAP (`npx supabase db reset && npx supabase test db`): **908/908** pass, 28 files.
- `server/worker`: unit **91/91** pass, integration **50/50** pass.
- `packages/core` (`dart test -p vm`): **228/228** pass. `packages/core` was not touched.

## Concerns
- **Chaos and unit runtime:** every recorded event is now signed. Pure-Dart Ed25519 on the VM costs about 4–8 ms per signature; I added a one-entry key-pair cache. Results:
  - the 400-run chaos test takes about 30 s instead of about 2 s;
  - `CHAOS_RUNS=3000` takes about 4 min.

  On devices, the app should register `cryptography_flutter` for native Ed25519.
- **Items the ruling did not ask for:**
  - The C1 post-send identity check covers `submit` only. `eventsSince` under a switched session could in principle advance A's cursor with B's visibility. That is lower impact, since re-pulls are idempotent and a later widening or reset repairs it, but it is still open.
  - `register_device` rejections (42501) still surface as raw `PostgrestException` when the client-side check is bypassed. Mapping them to `FreshSignInRequired` would be a small follow-up.
- **Only the `submit` path is checked:** the transport's owned client for a wiped author (restored from the vault earlier) stays cached in memory until `close()`. The server refuses its session anyway (I4).
- **Deferred as instructed:** I6 remains deferred. The device-wide `local_events` visibility across authors (the C2 side note) is unchanged.

## Fix round 1 (opus review of wave 2: "Needs fixes")

Seven commits on top of `cf6b7eb`, one per item. Not pushed.

```
4269976 fix(db): revoke_device ends every session the device worked in (I4, review 1)
41e4369 fix(sync): drop pages and rights read under a switched session (review 2)
59eaefb test(sync): no-op signer in the chaos test (review minor e)
19e7de3 fix(sync): a register_device refusal (42501) is FreshSignInRequired (review minor f)
c400c62 fix(db): explicit execute grant for device_signing_key (review minor)
ca515e6 fix(sync): export envelopes are deeply unmodifiable after verification (review minor)
92f87d9 docs(sync): the server does not verify signatures on manual_import (review minor)
```

### 1. I4: a later session survived revocation (Important), `4269976`
New migration `20260929000400_device_session.sql`:
- **Table `public.device_session(device_id → device, session_id, primary key both)`:**
  - RLS enabled with no client policies;
  - all privileges revoked from public, anon and authenticated;
  - backfilled from `device.session_id`.
- **Deviation:** I added a worker read (`grant select` plus a `worker_read` policy), because `worker_role.test.sql` requires `nysana_worker` to be able to SELECT every public table. That is the convention from `20260924002200_roles_worker.sql`. Without it, the full pgTAP suite fails.
- **`nysana_private.note_device_session(uuid)`** (revoked from public) records the JWT `session_id` when one is present (`on conflict do nothing`). Both `register_device` overloads and `start_work` call it; in `start_work` it runs after all checks pass.
- **`revoke_device`** deletes every `auth.sessions` row listed in `device_session`, plus `device.session_id`.
- Function bodies are otherwise unchanged. Grants are kept and now explicit.

**pgTAP** (`sync_fix_wave_2_round_1.test.sql`), the reviewer's exact scenario:
- register in s1, `start_work` in s2, revoke;
- s1 and s2 are both deleted;
- with s2, `register_device` and `start_work` (on another device) are refused;
- clients get 42501 when they select from `device_session`.

**RED:** "revoking the device ends the later session" failed, and both s2 calls reported "caught: no exception".
**GREEN:** pass.

### 2. Receive-side identity race (Important), `41e4369`
- **Change:** a shared helper `_ensureStill(client, userId)` runs after `events_since` returns and at the end of `readAccess`, which is when all four of its reads are done. `submit` uses the same helper. On a mismatch it throws `TransportUnavailable`:
  - the receiver drops the page before `putEvents`;
  - `_refreshAccess` treats it as offline.
- **IT (real Auth,** the HTTP hook now takes a path suffix and signs B in during that request):
  - **Switch during `/rpc/events_since`:** the pull fails, A's cursor is unchanged, and the next pull (under A's vault session) receives A's event.
  - **Switch during the `/rest/v1/device` read:** `TransportUnavailable`, and the next read reports `deviceRevoked == false`.
- **RED:**
  - the pull reported success under B's session;
  - `readAccess` returned `AccessSnapshot` with `deviceRevoked=true`, which would have started wiping A's data.
- **GREEN:** pass.

### Minors
- **(e) Injectable signer, `59eaefb`:** `EventSigner` (default `Ed25519Signer`) can now be passed through `SyncEngine`, `LeaseManager` and `Outbox`. The chaos test uses a `NoopSigner` from `test/support/world.dart`: 400 runs take about 2 s and 3000 runs about 13 s, back from about 30 s and 3 min 45 s. Real signing is still tested by the export unit tests, the engine I4 test (it verifies an engine-recorded event against the server-held key) and the IT export tests.
- **(f) 42501 mapping, `19e7de3`:** `SupabaseTransport.registerDevice` maps 42501 to `FreshSignInRequired(userId)`. RED (IT): the call threw a raw `PostgrestException(42501)`.
- **Explicit grants, `c400c62`:** new migration `20260929000500_device_signing_key_grant.sql` grants `device_signing_key` to authenticated. The 3-argument `register_device` got its grant in `20260929000400`. pgTAP checks that authenticated can execute both and anon cannot.
- **Unmodifiable envelopes, `ca515e6`:** `openExport` freezes every envelope with `frozenJson` before verifying it, so both `ExportEvent.envelope` and rejected envelopes are deeply unmodifiable. RED: assigning `author_user_id` on a verified envelope succeeded.
- **Spec §12, `92f87d9`:** new bullet stating that the server neither reads nor verifies `sig` on `manual_import`. Trust rests on the importer's `openExport` plus `event_log.uploaded_by` (set to `auth.uid()`, which must hold `quarantine.resolve`), and the events still land in quarantine.

### Test results (`db reset` before each DB-using group)
- pgTAP: **917/917** pass (29 files).
- `packages/sync`: format and analyze clean.
  - unit: **140/140** pass;
  - integration: **15/15** pass;
  - `CHAOS_RUNS=3000`: pass (13 s).
- `server/worker`: unit **91/91**, integration **50/50** pass.
- `packages/core` VM: **228/228** pass.

### Remaining concerns
- **Stale session list:** `device_session` only grows. When a session ends normally, its row stays, which is harmless because revocation deletes by id and a missing id is a no-op. Nothing cleans the table up.
- **`readAccess` check timing:** it runs once, after all four reads. A switch from A to B and back to A inside one `readAccess` would not be caught. I judge this implausible.
