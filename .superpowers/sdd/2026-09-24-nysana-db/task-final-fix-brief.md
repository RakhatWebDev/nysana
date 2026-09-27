### Final fix wave (after whole-branch review)

**Files:** Create `supabase/migrations/20260924002300_final_review_fixes.sql` (first line `-- nysana:migration expand`), `supabase/tests/final_review_fixes.test.sql`; Modify `supabase/tests/ingest_scores.test.sql`, `supabase/tests/lifecycle.test.sql`, `supabase/tests/rls.test.sql`, `supabase/tests/roles_worker.test.sql`, `docs/superpowers/specs/2026-09-24-nysana-db-design.md`.

Do NOT edit earlier migrations; redefine/regrant in the new one. For every function you redefine, start from its LATEST definition (grep all migrations) and change only what is listed; keep its revoke/grants.

1. (Important, reproduced) Organization: `revoke update on public.organization from authenticated; grant update (name, default_locale) on public.organization to authenticated;` (check real column names). Test: an organizer admin's `update organization set kind='federation'` and `set country=…` → 42501; person_full for a person of that country still not_authorized for that admin.
2. (Important, reproduced) Import after exit: replace policy import_tournament_update on public.tournament with `using (nysana_private.import_tournament(id)) with check (import_owned)` (check import_tournament's signature). Test: after import_mode is switched off, nysana_import `update tournament set name = …` changes 0 rows / is refused — assert the row is unchanged.
3. org_read policy: the subquery must compare `t.org_id = organization.id` (currently resolves to t.id). Recreate the policy. Test: staff of a tournament can read its organizer's organization row.
4. Import disciplines: nysana_import insert on discipline must require `org_id is not null` (policy with check). Test.
5. Reapproval authority (cond for rules.reapproval_signed, latest definition in 20260924001600): accept only the case's deciding event (protest_case.decided_event_id = authority_ref) for protest decisions — same rule as certification.revoked — plus appeal.decided / protest.legacy_decided, still limited to stages of the discipline. Test with a non-deciding signature of a decided case → rejected authority_required.
6. Tests order-independence: in ingest_scores.test.sql (~49, ~81-82) and lifecycle.test.sql (~99-100) filter event_log reads by the test world's tournament (tests.wid('t') or the relevant stage). Verify by running `cd server/db_it && dart test` FIRST and then `npx supabase test db` WITHOUT a reset → must pass; then reset.
7. Replace `lives_ok` on UPDATE statements with assertions that check affected rows / resulting values (rls.test.sql ~107, ~177; roles_worker.test.sql ~20). Keep plan() counts right.
8. Addendum fixes: the line saying quarantined stage.validated/stage.certified are refused with resolution_not_releasable → they are refused with not_fresh (resolution_not_releasable applies only to quarantine.resolved); §6.5 draw_lots description → groups from proj_standing.tie_group, proof via draw_ticket token GUC nysana.draw_ticket (not proj_stage_status / nysana.draw_lots).

Checks: `npx supabase db reset && npx supabase test db` PASS; the order check in 6; server/db_it format/analyze/test; core untouched.
Commit: `fix(db): final review — organization and import write scopes, org_read, deciding-event reapproval authority, order-independent tests`
