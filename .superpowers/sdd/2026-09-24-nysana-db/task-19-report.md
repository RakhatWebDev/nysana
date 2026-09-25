# Task 19 report — Реестр: person_claim с HMAC, разбор, слияние, полные данные

## What was implemented

- `supabase/migrations/20260924001900_registry_functions.sql`:
  - Seeds `platform_setting('doc_hash_key_version', '1')`.
  - `nysana_private.doc_hash(p_doc text)`: normalizes the document number
    (`upper(regexp_replace(p_doc, '[^0-9A-Za-z]', '', 'g'))`), reads the HMAC
    key from `vault.decrypted_secrets` (name `doc_hash_key`), raises
    `P0001 doc_hash_key_missing` when no key is stored, and returns the hex
    `HMAC-SHA256`. It never echoes `p_doc` in any exception.
  - `public.submit_person_claim(...)`: requires `entry.submit` scoped to the
    delegation or `entry.approve` (else `42501`), hashes the document number
    (if given) via `nysana_private.doc_hash`, stamps `key_version` from
    `platform_setting`, and inserts the claim. The plaintext number is used
    only transiently in a local variable/argument — it is written nowhere.
  - `public.resolve_person_claim(p_claim, p_action, p_person)`: requires
    `entry.approve` in the claim's tournament; `link` attaches to an existing
    `person`; `create` inserts a `person` and, if a `doc_hash` was captured, a
    `person_identifier(kind='doc_hash')`; `reject` just closes the claim. All
    three paths purge the claim's personal columns and set
    `purged_at`/`resolved_by`. A non-`pending` claim raises
    `P0001 claim_not_pending`.
  - `public.merge_person` / `public.unmerge_person`: gated on
    `nysana_private.is_platform_operator()` (else `42501`); they only flip
    `person.merged_into` — the no-chain invariant is enforced by the Task 3
    trigger (`person_merge_guard`), not reimplemented here.
  - `public.person_full(p_id)`: returns the full `public.person` row for the
    platform operator, for staff holding `entry.approve` in a tournament
    where the person has an `entry_member` row, or for the admin
    (`org_membership`) of a `federation`-kind organization whose `country`
    matches the person's; everyone else gets `42501`.
  - Standard revoke/grant block: all five public functions revoked from
    `public, anon` and granted to `authenticated`; the new private helper
    `nysana_private.doc_hash` is revoked from `public` (per the controller's
    per-function-revoke convention) and, since it is only ever invoked from
    inside another `security definer` function, not granted to anyone else.
- `supabase/tests/registry.test.sql`: the 15-assertion pgTAP file from the
  brief, verbatim.

## TDD evidence

RED — with the new migration moved aside, from `supabase/tests`:
```
PGPASSWORD=postgres psql -h 127.0.0.1 -p 54322 -U postgres -f registry.test.sql
```
```
psql:registry.test.sql:20: ERROR:  function public.submit_person_claim(uuid, uuid, unknown, unknown, unknown, unknown, unknown, unknown, unknown, text) does not exist
LINE 3:   select public.submit_person_claim(tests.wid('t'), tests.wi...
                 ^
HINT:  No function matches the given name and argument types. You might need to add explicit type casts.
```
Expected and matches the brief's predicted RED.

GREEN — migration restored, `npx supabase db reset`, then:
```
cd supabase/tests && PGPASSWORD=postgres psql -h 127.0.0.1 -p 54322 -U postgres -f registry.test.sql
```
```
ok 1 - without the key the number is not accepted
ok 2 - a team manager files claims only for own delegation
ok 3 - doc_hash is HMAC of the normalized number
ok 4 - the document number is stored nowhere in plain text
ok 5 - a claim is resolved once
ok 6 - create makes a person with the doc_hash identifier
ok 7 - resolved claim keeps no personal fields
ok 8 - link binds the claim to an existing person
ok 9 - only the platform operator merges people
ok 10 - operator merges a duplicate
ok 11 - operator unmerges
ok 12 - secretary of a tournament where the person is entered reads the birth date
ok 13 - secretary of another tournament does not read full data
ok 14 - a judge does not read full personal data
ok 15 - admin of the person's national federation reads full data
```

Full suite:
```
npx supabase db reset && npx supabase test db
```
```
Files=20, Tests=725,  5 wallclock secs
Result: PASS
```
(all 20 files, including the new `registry.test.sql`, pass)

Dart:
```
export PATH=/opt/dart-sdk/bin:$PATH
cd server/db_it && dart test
```
```
+1: All tests passed!
```
(`migration_labels_test.dart` confirms every migration, including the new one, starts with the `nysana:migration` label.)

## Files changed

- `supabase/migrations/20260924001900_registry_functions.sql` (new)
- `supabase/tests/registry.test.sql` (new)

## Deviations from the brief

1. Added `revoke execute on function nysana_private.doc_hash(text) from public;`
   right after creating it — the brief's SQL omitted this for the one new
   `nysana_private` function, but the controller's standing ruling requires a
   revoke for every `nysana_private` function created. This is a
   security-tightening addition only; `doc_hash` is never granted to any
   role and is only reachable through `submit_person_claim`, which already
   runs as the function owner, so behavior is unchanged. No other deviation
   from the brief's SQL or test file — both were used essentially verbatim.

## Self-review

- Confirmed the raw document number is used only as a transient PL/pgSQL
  argument/local (`p_doc`, `p_doc_number`) that is hashed immediately; it is
  never assigned to a table column, never interpolated into a `RAISE`
  message, and `person_claim`'s audit trigger runs in `'columns'` mode (set
  in Task 3), so even the audit log records only the list of changed column
  names, never values. Test 4 (`the document number is stored nowhere in
  plain text`) exercises this directly against both `person_claim` and
  `config_audit`.
- Confirmed the merge/unmerge functions do not attempt to re-implement the
  no-chain guard — they rely on the Task 3 `person_merge_guard` trigger
  (`for share` lock on the target, fires on insert and update), matching the
  brief's "цепочек нет — это держат триггеры задачи 3".
- Confirmed `person_full` is checked against all three required access
  paths (operator, tournament secretary via `entry_member` + `entry.approve`,
  and federation admin by country) and that a secretary of a *different*
  tournament, and a judge with no `entry.approve`, are both refused with
  `42501` (tests 13 and 14).
- Verified no RLS select policy was added to any table (none needed — every
  new function is `security definer` and every read goes through a
  `security definer` helper such as `nysana_private.has_perm` or
  `nysana_private.is_org_admin`), consistent with the ruling that select
  policies land in Task 20.
- Checked for the known Supabase CLI statement-splitter quirk with
  `case … when … end` inside function bodies (it has bitten earlier tasks).
  Both `case` expressions in this migration (in `submit_person_claim` and
  `resolve_person_claim`) applied cleanly under `npx supabase db reset` with
  no splitter error, so no rewrite was needed.
- No RLS/table changes beyond the two new files; no earlier migration was
  touched.

## Concerns

- None. All tests (pgTAP full suite and Dart) pass; no known gaps against
  the brief.
