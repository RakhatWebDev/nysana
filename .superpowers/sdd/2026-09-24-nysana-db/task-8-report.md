# Task 8 report — submit_events, ingest pipeline (steps 1–7)

Status: DONE_WITH_CONCERNS
Commit: d8677aa feat(db): submit_events and ingest pipeline: identity first, size and rate limits, duplicates (branch feat/db-schema)

## Implemented
- `supabase/migrations/20260924000800_ingest_pipeline.sql`: the brief's migration as written: verdict type, set_result, event_hash (without source/lease_id), apply_ctx, ingest_rate (step 1), stubs for steps 8–18 with the exact signatures from the brief (ingest_content, ingest_resolve, ingest_structure, ingest_authorize, ingest_lock, ingest_conditions, ingest_counters, ingest_apply, ingest_after), ingest_reject, the ingest pipeline, BEFORE/AFTER insert triggers on event_log, submit_one, public.submit_events, device_of/lease_of/import_tournament, the two insert policies, and the grants. Deviations are listed below.
- Following the controller's ruling, every nysana_private function is followed by `revoke execute ... from public;` (22 revokes). The only grants are the ones in the brief, plus one for current_uid (see deviation 2). public.submit_events: revoke from public, anon; grant to authenticated, nysana_import.
- `supabase/tests/_support/helpers.psql`: the tests-schema grant is extended, and tests.put/val/ev/submit/sub/device/lease are added verbatim.
- `supabase/tests/ingest_identity.test.sql`: verbatim from the brief (29 assertions).

## Deviations (all mechanical, behaviour as specified)
1. **Quarantine array literals.** `v_q := v_q || 'lease_expired'` (and the same for manual_import, device_revoked and client_time_out_of_lease) resolved to `text[] || text[]` and failed with `22P02 malformed array literal`. submit_one's `invalid_text_representation` handler caught that error, so it surfaced as `rejected:malformed_envelope`. Fixed with a `::text` cast on the four literals.
2. **nysana_import cannot call auth.uid().** The role has no USAGE on schema `auth`. `grant usage on schema auth to nysana_import` does not work when run as postgres (the migration owner): it prints "no privileges were granted", because postgres has U on auth without grant option. As a result, submit_one (security invoker) and the policy `event_log_insert_import` raised 42501. That was caught as `rejected:not_authorized`, and test 26 failed. Fix: I added `nysana_private.current_uid()`, a SQL stable security definer function that returns `auth.uid()`, with revoke from public and grant to authenticated and nysana_import. It is used in submit_one's author default and in `event_log_insert_import`. auth.uid() stays unchanged in the security-definer pipeline and in the staff policy.
3. **Test helper: pgTAP under nysana_import.** Under `set local role nysana_import`, `is()` failed with "function is(text, unknown, unknown) does not exist" because the role has no USAGE on schema `extensions`, where pgTAP lives. I added `grant usage on schema extensions to nysana_import, nysana_worker;` to helpers.psql. It is transactional and rolled back with the test.
4. **journal.test.sql (Task 5 test file, not a migration).** Its raw `insert into public.event_log` runs as postgres without a login. With the new ingest trigger that insert becomes `not_authorized`: the trigger returns null and no row is stored, so the append-only update/delete `throws_ok` checks (tests 28–29) caught no exception. Fix: that test now logs in as `u_hj` (the event's author) before the insert (one line, with a comment). The row now passes the pipeline and is stored.

## TDD evidence
- RED: `npx supabase db reset && npx supabase test db supabase/tests/ingest_identity.test.sql` failed with `psql:.../_support/helpers.psql:214: ERROR:  function public.submit_events(jsonb) does not exist` and `Result: FAIL`. This is expected: the helper tests.submit references the RPC that did not exist yet.
- Intermediate runs: tests 16–20 failed with `malformed_envelope` (deviation 1). The run then aborted at line 172 on `is(text, unknown, unknown)` (deviation 3). After that, tests 26–28 failed with `not_authorized` (deviation 2).
- GREEN: `npx supabase test db supabase/tests/ingest_identity.test.sql` gives Tests=29, `Result: PASS`.
- Full suite: `npx supabase db reset && npx supabase test db` runs 7 files and 162 tests. It first failed on journal 28–29 (deviation 4); after that fix, `All tests successful`, `Result: PASS`.
- `server/db_it` `dart test` (migration label check): passes.

## Files
- C:\Users\rzhus\nysana-wt\db\supabase\migrations\20260924000800_ingest_pipeline.sql (new)
- C:\Users\rzhus\nysana-wt\db\supabase\tests\ingest_identity.test.sql (new)
- C:\Users\rzhus\nysana-wt\db\supabase\tests\_support\helpers.psql (modified)
- C:\Users\rzhus\nysana-wt\db\supabase\tests\journal.test.sql (modified, one line)

## Self-review / concerns
- The `invalid_text_representation` handler in submit_one (and the not_null_violation and similar handlers) catches errors raised anywhere inside the trigger pipeline, not only bad envelope casts. A bug in a later step can therefore surface as `rejected:malformed_envelope` instead of an error, which is how deviation 1 was hidden. Tasks 9–17 should keep this in mind. One option is to cast the envelope in a separate block before the insert.
- Deviation 2 adds a production function, `nysana_private.current_uid()`, that the brief does not have. The controller may prefer a different approach, for example granting `auth` USAGE through a supabase_admin-run step.
- Deviation 4 edits an earlier task's test file. From Task 8 on, every direct insert into event_log goes through the ingest trigger, so such inserts need a logged-in author.
- The stubs keep the brief's signatures byte-for-byte.

---

## Fix round 1 (commit 58f68d4, new commit on top of d8677aa)

Changes in `supabase/migrations/20260924000800_ingest_pipeline.sql`. Stub signatures are unchanged, and every function still has revoke-from-public.
1. **submit_one** now works in two blocks.
   - Parse block: checks that the envelope is an object and that event_id, tournament_id and type are present, then casts every envelope field into a `public.event_log` variable. Only this block maps errors, via `data_exception`, to `rejected:malformed_envelope`, and nothing is stored.
   - Insert block: catches only these errors:
     - `lock_not_available` becomes retry/lock_timeout/500.
     - `unique_violation` becomes retry/concurrent_duplicate/100, but only when the `constraint_name` from `get stacked diagnostics` is `event_log_event_id_key` or `event_log_device_id_client_seq_key`. Any other unique violation is re-raised.
     - `insufficient_privilege` becomes rejected/not_authorized.
     - Every other error propagates.
2. **event_hash** hashes client_recorded_at as `to_char(... at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.US"Z"')`, so the hash no longer depends on the session TimeZone.
3. **ingest**, right after the depth guard, overwrites the server-owned columns: seq := nextval('public.event_log_seq_seq'), and uploaded_by, unit_id, side, level, unit_event_no, stage_event_no, stage_event_no_seen and ingest_reason := null. For manual_import, uploaded_by is still set afterwards.
4. **set_result** is now plpgsql and returns without writing when `pg_trigger_depth() > 1`.
5. **ingest_rate** falls back to 1200 for a user key and 600 for a device key.
6. **manual_import** now also requires `is_member(tournament, author_person_id, server_received_at, server_received_at)` for the named author. Otherwise the result is not_authorized and nothing is stored.

Tests in `supabase/tests/ingest_identity.test.sql` (plan 29 → 33):
- A manual upload that names a non-member author (u_none) → `rejected:not_authorized`.
- A timezone check:
  - An event with client_recorded_at is submitted → `accepted`.
  - After `set local timezone = 'Asia/Almaty'`, the same envelope is resent → `duplicate`. The timezone is reset afterwards.
- u_time does a direct `insert into public.event_log` with a forged seq=1, level='stage' and uploaded_by=u_hj. The stored row has seq≠1, uploaded_by null, level null and status accepted.
- These cases sit before the rate-limit section. That section sets the per-user limit to 2 and shifts the rate windows, which would otherwise rate-limit u_time.

TDD evidence:
- RED: the new tests ran against the migration as committed in d8677aa. Test 21 failed (have `quarantined:manual_import`, want `rejected:not_authorized`). Test 24 failed (have `duplicate_mismatch`, want `duplicate`). The run then stopped at the forged insert, with 24 of 33 tests run. `Result: FAIL`.
- GREEN: `npx supabase db reset && npx supabase test db` ran 7 files and 166 tests: `All tests successful`, `Result: PASS`. The server/db_it `dart test` also passed (`All tests passed!`).

Notes:
- The forged-row test inserts `decode('', 'hex')` for payload_hash instead of a `'\x'` literal, because my editing tool mangled the backslash. The effect is the same.
- The old seq value is simply replaced, so the default nextval is consumed and then a second nextval is taken. That leaves harmless gaps in seq.
