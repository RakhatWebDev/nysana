# Controller rulings on I4 and I5 (owner delegated the decision, 2026-09-29)

Scope: second fix wave on feat/sync, after fix wave 1 (C1, C2, I1–I3) is reviewed.
Also amend spec §12 accordingly (replace the conflicting bullet).

## I4 — device revocation vs re-registration

Facts checked in code:
- Server model (subproject 2, reviewed): `revoke_device` retires one device row,
  revokes its leases and deletes its auth session (`auth.sessions`). Person-level
  exclusion is a different mechanism: ending the `staff_assignment`, which
  `start_work` checks. `register_device` allows any app_user to register a device.
- So "device revoked" means "this device instance is untrusted" (lost/stolen/
  compromised tablet), not "this person is banned". Blocking re-registration only
  in the client would be meaningless — the client is not a trust boundary.
- The real hole: Supabase access JWTs are stateless and stay valid until `exp`
  (up to ~1 h) even after `auth.sessions` row is deleted. Within that window the
  revoked device, once its queue drains, auto-calls `register_device` +
  `start_work` (lease.dart `ensureDevice`) and regains full input WITHOUT anyone
  re-entering credentials. That undoes the admin's revocation silently.

Ruling:
1. Keep the model: after revocation, drain, wipe — a new device may be registered,
   but ONLY from a fresh credential sign-in (a new auth session).
2. Enforce it on the server (new migration, never edit old ones):
   `register_device` and `start_work` raise `not_authorized` (42501) when the
   JWT carries a `session_id` claim that no longer exists in `auth.sessions`.
   (Real Supabase tokens always carry `session_id`; when the claim is absent — test
   fixtures — skip the check.) Keep `revoke execute … from public`, grants as before.
   pgTAP: revoke a device, then with the same JWT claims (same session_id) calling
   register_device and start_work → not_authorized; with a new existing session → ok.
3. Client: after a revocation's drain + wipe, the author's saved session is dropped
   (already per §12 "стирает … сохранённую сессию" — verify) and `ensureDevice` must
   not register a new device using a session obtained before the revocation mark.
   Unit test: revoked mark + empty queue + same session → no registerDevice call;
   after a fresh signIn → new device registered.
4. Spec §12 bullet rewritten: "Отзыв устройства выводит из работы экземпляр
   устройства, не человека (человека — окончание назначения). После досылки и
   стирания новое устройство регистрируется только после нового входа с учётными
   данными: сервер отклоняет `register_device`/`start_work` с токеном удалённой
   сессии."

## I5 — forged manual-export files

Facts: the sealed file proves only "encrypted for the federation"; anyone who can
read `organization.export_public_key` (all staff) can build a file with any
`author_user_id`. Import puts events into quarantine attributed to the victim;
a bulk accept would accept them. The server cannot verify Ed25519 in SQL
(no reliable extension), so verification happens in the importer, with public keys
stored on the server.

Ruling — per-event device signatures:
1. Each device gets an Ed25519 signing key pair (package `cryptography`, already a
   dependency) at registration. Private key: in the local store meta next to the
   device (the app DB is encrypted by the app per §1). Public key: registered on the
   server — new migration adds `device.signing_public_key text` (base64, 32 bytes,
   check constraint on length) and a `register_device(p_label, p_platform,
   p_signing_key text)` overload (keep the old signature working for now or drop it
   if nothing else calls it — decide by grep; client uses the new one).
2. Every event is signed when it is recorded into the outbox: signature over the
   canonical JSON (core `canonicalJson`) of the envelope without the `sig` field;
   stored in the outbox row; carried as `sig` + the author's `device_id` in the
   export file. (Live `submit_events` may ignore `sig`; do not send it if the server
   rejects unknown fields — check.)
3. Export format bumps to `nysana.outbox@2` (v1 is unreleased; no @1 files exist in
   the wild — reader rejects @1 with ExportUnreadable).
4. Import verification in `openExport`/`importEnvelopes`: for each event fetch the
   device's (user_id, signing_public_key) through a new security-definer RPC
   `device_signing_key(p_tournament uuid, p_device uuid)` that returns them only
   when the caller has `quarantine.resolve` in that tournament (or is platform
   operator); verify: device.user_id == event.author_user_id, signature valid,
   event.tournament_id == file header tournament_id (the related minor). Events
   failing any check are NOT importable: returned as a separate rejected list with
   a reason; the admin can never submit them via `importEnvelopes`.
   A signature from a device that was later revoked is still valid (revocation does
   not retroactively forge history) — surface `device_revoked: true` as info.
5. Tests: forged author (valid file, wrong author) rejected; tampered payload
   rejected; tournament mismatch rejected; genuine multi-author shared-tablet file
   accepted; pgTAP for the RPC permission and the new column constraint.
6. Documented residual risk (spec §12): on a shared tablet the private keys of all
   its authors live in one local DB, so a co-located author with local DB access
   could sign as another author of the same tablet. Accepted for v1 — mitigated by
   quarantine + head-judge review; full fix needs hardware-backed keys (app side).

## I6
Unchanged: deferred (Minor).
