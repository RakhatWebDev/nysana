# SDD ledger — plan: docs/superpowers/plans/2026-09-24-nysana-db.md

Spec: docs/superpowers/specs/2026-09-24-nysana-db-design.md (addendum, approved 2026-09-24) over docs/superpowers/specs/2026-09-23-nysanalive-core-design.md (rev 4)
Worktree: C:\Users\rzhus\nysana-wt\db, branch feat/db-schema, merge base ddd889e (main); plan commits 3c0d31a..489cb4c
Owner directive: execution subagent-driven; tasks 8–17 and ALL reviews on the strongest model (opus). Tasks 1–7, 18–24: sonnet (full code in plan, but Windows/Supabase environment work).
Tooling: supabase CLI via `npx supabase` (2.117.0 pinned in Task 1); Docker local images present; bash (Git Bash) available.

## Pre-flight scan

| Pair / task | Produces → consumes | Finding |
|---|---|---|
| T1 → all DB tasks | helpers.psql (tests schema, login/logout); util migration (uuid_v7, deny_mutation, platform_setting) | T8 edits the exact grant line of T1 (`grant usage on schema tests to anon, authenticated;`) — text matches |
| T1 → T23 | server/db_it package, CI db.yml runs `dart test` there | consistent (T23 adds dart_test.yaml concurrency: 1) |
| T2 → T6, T9, T23 | Permission, LockClass, EventLevel, eventTypeRules; payload rename reason→reason_code | T6 generator and T23 parity use the same wire names |
| T3 → T4..T22 | enums incl. permission (order = core), person/app_user/device/role(+presets), audit() | T6 catalog test asserts the enum order equals core — both lists copied from spec §2.2 in the same order |
| T4 → T7..T22 | world fixture keys (u_time scope = disciplines[td]), force_start, match_id, scope_is_empty, triggers aa_set_org/freeze/staff check | T8 identity test relies on u_time scope covering stage-level events (T11) — consistent |
| T5 → T6, T8..T22 | event_log (+side/level/uploaded_by), protest_case/quarantine_outcome FKs deferrable, catalog tables, proj_* (+tournament_id/org_id, seed), roles | consistent |
| T6 → T9, T23 | generated catalog migration 000600 + generated/catalog.test.sql; sql_literal (generatedHeader) | T9 tool extends export_sql.dart; T23 parity compares same fields |
| T7 → T8..T21 | scope_covers, area_of, has_perm(_person), role_keys, is_member, is_staff, covers_area | consistent |
| T8 → T9..T17 | ingest pipeline + stubs (exact signatures listed in T8 Interfaces) | each later task `create or replace`s only its stub with the same signature — checked T9 content, T10 resolve/structure, T11 authorize, T12 lock/conditions/counters/apply/after |
| T10 → T11..T16 | ctx keys (level, unit_*, side, entry_id, target_*, protest_id) | T11 event_areas/required_perms and T12 ensure_unit read exactly these keys |
| T12 → T13..T17, T21 | cond_/apply_ group stubs (protests, stage_decisions, lifecycle, rules_quarantine, timer), recompute_* stubs, after_protests, after_broadcast, lock_quarantine | T13/T14/T15/T16/T17/T21 replace exactly these names |
| T13 → T15, T16 | recompute_stage_deadlines, in_force, match_completed_at | consistent |
| T15 → T16 | final_instance_ok, stage_fresh | T16 cond uses final_instance_ok (added with owner clarification) |
| T18 → T20 | covers_stage (T20 grants execute) | defined before T20 |
| T20 ↔ T21 | T20 anon-closed table list vs T21 anon-open tables | disjoint (tournament/stage/entry/entry_member/live_timer/proj_* open in T21 are not in T20 list); T20 makes tournament B private so T21 public reads do not break tenant-isolation checks |
| T20 ↔ earlier tests | RLS policies start in T20; earlier tests reading tables as `authenticated` would see nothing before T20 | plan moved such reads to postgres (tests.put) or security definer pg_temp helpers in T12, T14, T15 |
| T22 ↔ T8 | import role policies on config tables; T8 import tests create import tournament as postgres | consistent |
| T23 ↔ helpers | db_it installs helpers.psql, which now starts with `drop schema if exists tests cascade` | pgTAP rerun after db_it is safe |
| self-consistency per task | plan(N) vs assertion count in each pgTAP file | counted by script for all 21 pgTAP files (incl. unnest-expanded has_table/has_column/throws_ok) — all match |
| self-consistency | helper functions used vs defined; nysana_private functions used vs defined | all defined in or before the using task (cond_timer created by T12 DO-loop) |

Scan result: no conflicts requiring rulings.

## Progress
Task 1: implemented 489cb4c..68e7ed9 (sonnet). Concern: trailer names actual model (Sonnet) — Ruling: accept model-accurate trailer per session attribution rules — cost if wrong: cosmetic amend.
Task 1: review — Important (plan-mandated): migration_labels_test.dart not dart-format clean; CI does not format/analyze server/db_it.
Task 1: Ruling: format server/db_it and add `dart format --output=none --set-exit-if-changed .` + `dart analyze --fatal-infos` to the db_it CI step — Global Constraint "dart format и dart analyze чистые" applies to all Dart; T24 already runs format there — cost if wrong: one extra CI step.
Task 1: Ruling: fold two cheap minors into fix round 1 — `set client_min_messages = warning;` at top of helpers.psql (pgTAP NOTICE noise in every later task) and `[db.seed] enabled = false` in config.toml (seed.sql warning on every reset) — pristine test output is a review requirement — cost if wrong: none.
Task 1: minor (deferred): service_role has no usage on nysana_private / execute on uuid_v7 (relevant when a service_role writer appears — subproject 3 uses nysana_worker, which T22 grants)
Task 1: minor (deferred): no direct tests of deny_mutation (covered by T3/T5 append-only tests) and tests.login/logout
Task 1: minor (deferred): CI docker image cache key ignores image tags pulled by a pinned CLI
Task 1: fix round 1/5 (3 addressed, 0 open — db_it format + CI format/analyze step, pgTAP notice silence, seed disabled; commits 68e7ed9..bc9b5cf)
Task 1: complete (commits 489cb4c..bc9b5cf, review clean after fix round 1)
Task 2: complete (commits bc9b5cf..25db1f6, review clean)
Task 2: Ruling: addendum §3 lists lock classes `stage_exclusive|match_units|unit|none` and levels without by_target; the plan's extended sets (unit, match_units, stage_exclusive, discipline_row, discipline_stages, quarantine, timer, by_target; levels + by_target) stand — they implement addendum §6.3/§6.4; Task 24 must update addendum §3 wording — cost if wrong: doc wording only.
Task 2: minor (deferred): permissions_test does not assert score.corrected alt/level, timer.* lock/level, rules.* lock classes
Task 2: minor (deferred): core progress ledger line 47 still lists 'filter key reason vs reason_code' debt — resolved by 25db1f6 (note for Issue #2)
Task 2: minor (deferred): EventTypeRule.lock/level lack doc comments; _unit/_stage aliases inconsistent
Task 3: implemented 25db1f6..9a5fd30 (sonnet). Concern: `alter default privileges in schema nysana_private revoke execute on functions from public` (Task 1) does not affect functions created by later migrations in this stack (verified in pg_default_acl) — util.test "not executable by PUBLIC" failed until explicit revokes were added.
Task 3: Ruling: every task that creates a function in nysana_private must add `revoke execute on function <sig> from public;` right after it (then grant precisely as the plan says); carry this into every later dispatch; util.test.sql remains the guard — cost if wrong: a few redundant revoke lines.
Task 3: review — Important x2 (plan-mandated): merge guard races (unlocked exists) and does not run on INSERT → merged_into chains possible.
Task 3: Ruling: fix in the task's own migration (pre-merge fix exception): guard `before insert or update of merged_into`, lock the target row `for share` and re-check under the lock; add pgTAP cases (insert pointing at a merged person refused; cycle B→A refused); also fold minor: audit row_id for person_identifier includes kind — spec §3.2 "слияние в уже слитую запись запрещено триггером" — cost if wrong: none.
Task 3: minor (deferred): TRUNCATE not blocked on config_audit (T20 revokes truncate from API roles)
Task 3: minor (deferred): device.label free text audited in values mode (possible PII)
Task 3: minor (deferred): no tests for resolve_person/person_resolved, values-mode payload, DELETE audit, ignore list
Task 3: fix round 1/5 (4 addressed, 0 open — locked merge guard, insert guard, 2 pgTAP cases, identifier row_id; commits 9a5fd30..3e41c93)
Task 3: complete (commits 25db1f6..3e41c93, review clean after fix round 1)
Task 3: minor (deferred): audit() appends `kind` by column name for id-less rows (correct for today's tables; untested)
Task 4: review — Important x3 (plan-mandated): (1) freeze bypass by re-pointing parent keys on UPDATE; (2) tournament.org_id mutable → stale child org_id (RLS column); (3) missing composite FKs: result_unit.entry_id/match_id, result_unit_side.unit_id/entry_id, claim_candidates.claim_id, entry_request.claim_id (+ unique(id,tournament_id) on result_unit, person_claim).
Task 4: Ruling: fix all three in the task's own migration with tests — spec §2.1 tenant boundary / §3.5 freeze are binding; later tasks insert these rows with matching tournament_id, so composite FKs do not break them — cost if wrong: small schema churn.
Task 4: Ruling: fold cheap minors — individual_entry_check also on entry UPDATE of kind and old+new entry on entry_member UPDATE; scope_is_empty treats '{}' as empty — cost if wrong: none.
Task 4: minor (deferred): td_params_guard ignores approved_event_id reset / format_version / discipline_id change (writes gated by RLS in T20)
Task 4: minor (deferred): staff_assignment valid_to can be relaxed/cleared (revocation undoable); team_manager delegation not checked to belong to the tournament
Task 4: minor (deferred): structure tests miss depth bypass, entry_member/DELETE freeze, role_of_other_org, params_errors clearing; stage-audit test would pass with no trigger
Task 4: fix round 1/5 (4 addressed, 0 open — freeze old+new parent, immutable tournament.org_id, composite FKs, individual check/scope_is_empty minors; commits e41e514..8d2c63b)
Task 4: complete (commits 3e41c93..8d2c63b, review clean after fix round 1)
Task 4: minor (deferred): no pgTAP for entry_member/target_assignment re-pointing, update of kind, scope_is_empty('{"x":{}}'); scope_is_empty errors on non-object jsonb
Task 5: review — Important (plan-mandated): journal/projection tables use single-column parent FKs and do not derive org_id (tenant boundary columns RLS relies on).
Task 5: Ruling: composite (x_id, tournament_id) FKs for stage/unit/entry/match/competition refs in live_timer, protest_case, proj_*; attach aa_set_org to live_timer, protest_case, proj_* (org_id derived from tournament). NOT on event_log / quarantine_outcome: aa_set_org would fire before the ingest trigger (alphabetical BEFORE order) and raise 23503 for unknown tournaments, breaking identity-first 'not_authorized without storing' (addendum §6.2); their org_id is set by the trusted ingest trigger from the tournament row — cost if wrong: event_log org_id relies on trigger code, not a constraint.
Task 5: Ruling: fold cheap minors — proj_standing unique(stage_id, seed) DEFERRABLE INITIALLY IMMEDIATE (worker seed swaps in one statement); protest_case unique(filed_event_id) — cost if wrong: none.
Task 5: minor (deferred): journal tests use throws_ok(P0001, null) without message; no tests for roles NOLOGIN, deferred FKs, unique(device_id, client_seq)
Task 5: minor (deferred): protest_case.id has no default (id = client protest_id by design — document); TRUNCATE not blocked on append-only tables (T20 revokes truncate from API roles)
Task 5: fix round 1/5 (5 addressed, 0 open — composite FKs, aa_set_org on proj/live_timer/protest_case, deferrable seed unique, unique filed_event_id, 2 pgTAP; commits 7a48cdb..b2e01ea)
Task 5: complete (commits 8d2c63b..b2e01ea, review clean after fix round 1)
Task 5: minor (deferred): proj_match.entry1/entry2/winner_entry and proj_bracket_slot.entry_id have no FK
Task 6: implemented b2e01ea..ba4e25c (sonnet). Deviation: export 'sql_literal.dart' from catalog_sql.dart (needed by the brief's own test imports).
Task 6: complete (commits b2e01ea..ba4e25c, review clean)
Task 6: minor (deferred): generated_files_test path depends on cwd (packages/core); _ruleRow untyped map casts; catalog upsert never deletes removed types (whole-table pgTAP would flag)
Task 7: implemented ba4e25c..3b6d3fa (sonnet).
Task 7: review — Important: scope_is_empty vs scope_covers disagree — unknown keys (typo 'target') pass the scope_required trigger yet cover everything (fail open); non-array dimension values make every has_perm call error.
Task 7: Ruling: add nysana_private.scope_valid(s jsonb) — object with only keys disciplines/categories/targets/delegation_id; disciplines/categories arrays of lowercase uuid strings, targets array of positive integers, delegation_id lowercase uuid string or null — enforced by CHECK constraints on staff_assignment.scope and scoring_lease.scope added in Task 7's migration; scope_covers delegation comparison coalesced to false; pgTAP cases — addendum §4.1 binding (scope-required role without real restriction gives no rights) — cost if wrong: clients must send well-formed scopes (they are generated by the admin UI).
Task 7: Ruling: fold cheap minors — tests for disciplines/categories dimensions and a delegation scope vs stage-level area; is_staff/role_keys ignore roles with empty permissions — cost if wrong: none.
Task 7: minor (deferred): area_of is security definer granted to authenticated and returns ids for any stage/entry (ids only); does not check stage/entry tournament consistency (callers must)
Task 7: minor (deferred): no tests for covers_area, is_member p_since boundary, is_org_admin
Task 7: Ruling: CHECK constraints run with the inserting role's privileges — Task 20 (which adds the staff_assignment insert policy for staff.manage) must also `grant execute on function nysana_private.scope_valid(jsonb) to authenticated` (pure function, no data) — carry into Task 20 dispatch — cost if wrong: director assignment inserts fail with permission denied.
Task 7: fix round 1/5 (4 addressed, 0 open — scope_valid + CHECK on staff_assignment/scoring_lease, fail-closed delegation, zero-permission roles ignored, 7 pgTAP; commits 3b6d3fa..55bdb8c)
Task 7: complete (commits ba4e25c..55bdb8c, review clean after fix round 1)
Task 7: minor (deferred): scope_valid element-level branches untested (uppercase uuid, target 0/1.5, bad delegation_id); targets check relies on OR short-circuit before numeric cast (planner may reorder — use CASE)
Task 8: implemented 55bdb8c..d8677aa (opus). Deviations: (1) text casts in quarantine-candidate array appends; (2) nysana_private.current_uid() security-definer wrapper for auth.uid() (nysana_import has no usage on schema auth); (3) helpers grant extensions usage to nysana_import/nysana_worker; (4) journal.test.sql logs in before its raw event_log insert (insert now passes the ingest trigger).
Task 8: Ruling: accept deviations 1–4 — mechanical, required for the brief's own behavior; current_uid is the minimal way to give the import role auth.uid() — cost if wrong: one extra function in nysana_private.
Task 8: Ruling: pause point — owner asked to stop after Task 8 completes; resume at Task 9 next session.
Task 8: review — Important x4: (1) submit_one handlers catch errors from the whole pipeline (masking bugs as malformed_envelope / endless concurrent_duplicate retry / not_authorized); envelope not validated first; (2) payload_hash depends on session TimeZone (client_recorded_at rendering); (3) direct INSERT lets clients set server-owned columns (seq, uploaded_by, unit_id, side, level, counters); (4) internal (auto-protest) events overwrite the outer event's result.
Task 8: Ruling: (1) parse/validate the envelope in its own block before the INSERT (only that maps to malformed_envelope); in the INSERT block catch lock_not_available → retry lock_timeout; unique_violation → retry concurrent_duplicate ONLY for constraints event_log_event_id_key / event_log_device_id_client_seq_key; insufficient_privilege → rejected not_authorized (RLS WITH CHECK is its only source); every other error re-raises (a pipeline bug fails the call loudly instead of producing a wrong final status) — spec §6.1 per-event isolation is about rejections, not internal faults — cost if wrong: a bug in one event fails the whole batch until fixed (visible, retriable).
Task 8: Ruling: (2) hash client_recorded_at as UTC text (to_char at time zone 'UTC') + test resending under another session timezone; (3) at ingest start overwrite server-owned columns (seq := nextval, uploaded_by null unless manual_import, unit_id/side/level/counters/ingest_status/ingest_reason reset) + direct-INSERT test; (4) set_result is a no-op when pg_trigger_depth() > 1 — cost if wrong: none.
Task 8: Ruling: fold minors — rate-limit fallback per key (1200 user / 600 device); manual_import requires the named author to be a member of the tournament (is_member) — cost if wrong: none.
Task 8: minor (deferred): envelope-malformed / RLS-failing attempts are not rate-limited (rolled back); old ingest_rate windows cleaned only per active key; counter row lock serialises concurrent batches of one user
Task 8: minor (deferred): device_of/lease_of callable as ownership oracles; ingest guard only pg_trigger_depth>=1; extensions grant in helpers persists when db_it materialises helpers
Task 8: minor (deferred): identity tests miss device-key limit, import exemption, quarantine priority accumulation
Task 8: fix round 1/5 (6 addressed, 0 open — envelope-first parsing + narrow handlers, UTC hash, server-owned column reset, internal set_result no-op, rate fallback, manual_import author membership; commits d8677aa..58f68d4)
Task 8: complete (commits 55bdb8c..58f68d4, review clean after fix round 1)
Task 8: minor (deferred): each insert consumes two seq values (gaps only); forged-insert test does not assert unit_id/side/counters/ingest_reason reset; insufficient_privilege anywhere in the pipeline maps to not_authorized
SESSION PAUSED by owner after Task 8 (2026-09-25). Resume at Task 9 (implementer: opus per owner directive for 8–17; all reviews: opus). BASE for Task 9 = 58f68d4. Carry into dispatches: revoke-from-public rule for nysana_private functions; Task 20 must grant execute on nysana_private.scope_valid(jsonb) to authenticated; Task 24 must update addendum §3 lock-class wording.
Session moved to cloud (2026-09-25): repo /home/user/nysana, handoff commit f6f57c8 (ledger force-added). Env: supabase CLI 2.117.0 via npm ci, Dart 3.10.7 at /opt/dart-sdk. Baseline: pgTAP 166/166 PASS, db_it labels PASS. Instruction files path-rewritten; cloud-environment.md added. Task 9 base = f6f57c8 (docs-only after 58f68d4).
Task 9: implemented f6f57c8..af95594 (opus). Deviation: explicit revoke on ingest_content (controller rule). Env concerns resolved by controller: /opt/chrome-nosandbox wrapper; single-file supabase test db unsupported here — run whole dir.
Task 9: review — Important (plan-mandated): client_recorded_at_required returned inside the legacy block before supersedes/paper checks → a DB-only reason hides a core reason (reproduced: legacy score.entered with supersedes / on_behalf and no client_recorded_at → client_recorded_at_required, core expects supersedes_not_allowed / on_behalf_requires_paper). Violates addendum §3 conformance.
Task 9: Ruling: move the client_recorded_at check after all core checks (just before return null); generator option to omit client_recorded_at + generated case combining missing time with a core violation — spec §3 binding — cost if wrong: none.
Task 9: Ruling: fold minors — (a) core test: set of codes produced across all conformance cases equals coreReasonCodes (no drift, every code exercised); (b) helpers conformance(): for core-ok cases also fail if the trigger answered with an identity/envelope code (not_authorized, no_person, legacy_source_mismatch, malformed_envelope, payload_too_large) — cost if wrong: none.
Task 9: minor (deferred): samples hand-written, not from EventBuilder (brief-mandated, validated by validatePayload); wrong-type cases mutate only the first top-level key (nested schema parts unexercised)
Task 9: fix round 1/5 (4 addressed, 0 open — client_recorded_at check after core checks, 2 generated legacy cases, reason-code coverage test, stricter core-ok helper; commits af95594..5478f58)
Task 9: complete (commits f6f57c8..5478f58, review clean after fix round 1)
Task 10: implemented 439e35c..3b2e92b (opus). Deviations: (1) ingest_identity test 25 forged level 'stage'→'unit' and expects 'stage' (resolve now sets level; the forged value must differ from the ingest-decided one to prove the reset); (2) removed an extra ')' in the brief's tie_shootoff_scores_invalid assertion.
Task 10: Ruling: accept both — (1) keeps the Task 8 review intent (forged server-owned column is overwritten) — cost if wrong: none.
Task 10: review — Important x2 (plan-mandated): (1) quarantine.resolved with neither event_ids nor filter passes step 13 (NULL in the NOT expression); (2) on_behalf_of_person_id checked against the global person registry → an id of another tournament answers differently from a missing id (oracle).
Task 10: Ruling: (1) coalesce the selector check + test; (2) on-behalf person must have a staff_assignment in THIS tournament (any validity), else unknown_entity; test foreign vs missing id answer identically — addendum §6.2 "reasons never reveal another tournament" — cost if wrong: on-behalf for a non-staff person is rejected at resolve instead of at authorize (it would fail there anyway).
Task 10: Ruling: fold minors — test 26 asserts level = 'stage'; started_at check for bracket.override / match.legacy_result too (stage_not_started); draw ticket GUC compared as text (no cast exception); tests for a real target of another tournament, a match of another tournament, shootoff_scores with other people — cost if wrong: none.
Task 10: minor (deferred): in_field needlessly security definer; no tests for field checks of bracket.override/target.reassigned/match.legacy_result, protest decision on another stage; unit creation race safety and quarantine event_ids tenant check verified in later tasks (12, 16)
Task 10: Ruling: draw ticket compared by token as text (not event_id) — matches the draw_ticket design (token proves draw_lots issued it) — cost if wrong: none.
Task 10: fix round 1/5 (6 addressed, 0 open — NULL-safe quarantine selector, tenant-scoped on-behalf person, test 26 level, unstarted-stage reason, text draw-ticket compare, 3 cross-tenant tests; commits 3b2e92b..a8e7d36)
Task 10: complete (commits 439e35c..a8e7d36, review clean after fix round 1)
Task 10: note for Task 17: draw_lots must set nysana.draw_ticket to token::text (canonical lowercase) — ingest compares as text.
Task 11: implemented ca4cbb9..0a0dcb8 (opus). No deviations beyond revokes/trailer.
Task 11: review — Important (plan-mandated): side area taken from the client's subject.entry_id → judge of target 2 scores side 2 of a target-1 match by naming an entry on target 2 (probe: ok), and then passes match.completed (any-side area) and shootoff.measured.
Task 11: Ruling: side area = union requirement — the author must cover the claimed entry's area AND, when the server knows the side's entry (existing result_unit_side row for (unit, side), else proj_match entry1/entry2 by side), that entry's area too; match-level payload.entry_id must be one of the server-known match entries when any are known, otherwise the claimed entry; match-level "any side" areas use only server-known entries (side rows created by accepted events count only after acceptance — they already exist only for accepted/quarantined events). Residual risk (to report to owner): before the worker writes proj_match and before any side row exists, the first event of a side is judged by the claimed entry only — cost if wrong: residual first-event gap until subproject 3 worker exists.
Task 11: Ruling: fold minors — outside_assignment quarantine only when the permission was held at lease.issued_at (has_perm_person at issued_at in area), else reject no_permission; matrix test asserts every non-null event_type_rule.alt_permission is accepted; positive leased case (in lease + right → ok) — cost if wrong: none.
Task 11: minor (deferred): alternative permissions hard-coded in required_perms (tested against event_type_rule now); target.reassigned area = entry's current target (owner note); no tournament-level case with discipline-scoped role
Task 11: Ruling (round 2, from implementer concerns): shootoff.measured uses payload.side — entry must equal the server-known entry of THAT side when known (else reject); if that side is unknown, the claimed entry's area applies (same rule as round sides). Rejecting when only the other side is known was over-strict — cost if wrong: none.
Task 11: Ruling: accept wide reading — side-N entry from any unit of the match (match-level unit first), then proj_match; matches intent — cost if wrong: none.
Task 11: re-review — all 4 addressed; new Minor: match_side_entry lets a side row of another unit win over proj_match (planted-row carry-over).
Task 11: Ruling: fix round 3 — lookup order: the unit's own side row, else proj_match by side, else a side row of another unit of the match — proj_match is the worker's authoritative view — cost if wrong: none.
Task 11: carry into Task 12: side rows (result_unit_side) must be created only by accepted/quarantined events after authorization (never by rejected ones) — authorization trusts them.
Task 11: minor (deferred): measure naming an entry outside the match accepted when its side is unknown; unscoped-lease reason outside_lease instead of no_permission; alt matrix uses synthetic stage ctx
Task 11: fix round 3/5 verified by controller (diff read: lookup order unit row → proj_match → other units; probe test added; 425 PASS reported)
Task 11: complete (commits ca4cbb9..762d323, review clean after fix rounds 1–3)
Task 11: owner note: residual first-event gap — before the worker writes proj_match and before any side row exists, a side's first event is authorized by the claimed entry only (closable by deriving round-1 entries from stage.started seeds; deferred to subproject 3 unless owner asks earlier).
Task 12: implemented 74dace2..2af31b3 (opus). Deviations: unit created in lock only when the event names one; +4 tests (rejected events leave no side row). Concerns: empty unit may remain after a later rejection; protest.filed creates a side row; auto-protest inherits the confirming judge's lease (expired → quarantined lease_expired) — sent to review.
Task 12: review — Important x2: (1) plan-mandated: timer.* takes stage FOR SHARE then ingest_counters UPDATEs the same stage row (share→update upgrade) → two timekeepers deadlock (40P01 uncaught, whole batch fails); (2) side rows created by any unit-level event with side+entry → accepted protest.filed planted side 2 → e1; real side-2 judge then rejected.
Task 12: Ruling: (1) timer class takes stage FOR UPDATE first, then live_timer (no upgrade); (2) side rows created only by score.entered / score.submitted (+ test: accepted protest.filed creates none); (3) deadlock_detected in submit_one's INSERT block → retry 'deadlock' (same shape as lock_timeout) via create or replace in this task's migration — a batch mixing unit and stage events can deadlock legitimately; addendum §6.1 retry semantics — cost if wrong: none.
Task 12: Ruling: fold minors — under the unit lock reject when the side row exists with entry_id <> ctx.entry_id (side_entry_mismatch or the brief's nearest reason); ingest_lock raises an explicit exception instead of leaving a unit-class event without a unit — cost if wrong: none.
Task 12: minor (deferred): auto-protest test cannot distinguish outer/inner response; void reopens only a still-submitted side (document intent); leftover empty units after late rejection (Task 15 must check sides, not unit state); phantom round unit vs match.completed (Task 13/21); quarantined disputed confirmation accepted later files no auto-protest (Task 16)
Task 12: fix round 1 (08a68ae): 5 rulings applied; 462 PASS. side_entry_mismatch added to global-constraints step-16 reason list; Task 24 must add it (and retry reason 'deadlock') to the addendum reason table.
Task 12: carry into Task 23: add a two-session test — two concurrent timer.started on the same stage both succeed (no deadlock) and get consecutive stage_event_no.
Task 12: fix round 1/5 (5 addressed, 0 open — timer stage FOR UPDATE, side rows only from scores, deadlock retry, side_entry_mismatch, unit_required; commits 2af31b3..08a68ae)
Task 12: complete (commits 74dace2..08a68ae, review clean after fix round 1)
Task 12: note: enabling appeals (post-v1) must resolve appeal.* to a unit first (ingest_lock now raises unit_required).
