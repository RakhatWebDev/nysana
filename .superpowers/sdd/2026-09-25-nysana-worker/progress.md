# SDD ledger — plan: docs/superpowers/plans/2026-09-25-nysana-worker.md

Spec: docs/superpowers/specs/2026-09-25-nysana-worker-design.md (approved by owner 2026-09-25)
Branch: feat/worker (based on feat/db-schema 6c15398 + spec/plan commits); cloud container /home/user/nysana.
Owner directive: execute now in the cloud; implementers and task reviews on sonnet; final whole-branch review on opus. PR #4 (subproject 2) to be merged by the owner together with this work.
Plan format: interfaces + exact DB contracts + concrete test cases (no full bodies) — reviewers must check behaviour against the spec, not only the brief.

## Progress
Tasks 1–3: implemented (sonnet) fbc29e2 feat(core): coreVersion; b4dbf26 migration; 755da85 scaffold. Notes: placeholder it test (remove in Task 5); defaults httpPort/selfCheckEvery/holder chosen by implementer.
Tasks 1–3: complete (review Approved, no fix round). Defaults httpPort 8080, selfCheckEvery 500, holder 'worker' accepted (recommend setting NYSANA_WORKER_HOLDER per instance). Placeholder it test to be removed by Task 5.
Tasks 4–6: implemented (sonnet) eb65723, 9ae4179, ea650d1. Notes: PgStore.connect untested until main; projBegin helper added; no worker_lease/proj_guard conflict.
- Tasks 4–6: review (sonnet) APPROVED, no Critical/Important. Minors carried: (a) toCoreEvent stageId=null unit case + qualification stageInputs IT case → with Task 7; (b) PgStore.connect smoke test + Lease.tryAcquire cleanup when epoch update fails, and lost-lock-session → exit 4 → Task 14. CLOSED.
- Tasks 7–8: implemented (sonnet) 9045ffc, 8baa0ce, ece8ecf. Review: Needs fixes (Critical: error row missing NOT NULL cols; Important: entry:<id> bracket_conflict; cross-stage feeding/sources gap). Controller rulings 895640e → task-9 (absent table = untouched, empty = delete) and task-10 (loop assembles feeding/sources, dirty propagation qual→elim→aggregate, buildSnapshot+foldStage in one try). Fix round 1 cc4e648 → re-review APPROVED. CLOSED.
  Open for final review / client subproject: shapes of proj_match.live, proj_team_standing.breakdown, proj_bracket_slot (slot,side)→position encoding are implementer designs; IT tests share worker_lease state (a transient failure before db reset was reported).
- Task 9: implemented (sonnet) 2be3f7c. Accepted deviations: public channel sent with private=true (policy nysana_public_channel authorizes it; verified); new migration 20260925000200_worker_broadcast.sql (security definer wrapper — worker lacks insert on realtime.messages; realtime.send swallows the error). Review: Needs fixes (diff compared fold metadata). Ruling: diff ignores computed_at_seq/core_version; proj_stage_status always written; staff message always, public only if a public table changed; proj_final_ranking single emitter (elimination with feeding). Fix 724dd98 → re-review APPROVED. CLOSED. Carried minor → Task 10: private-tournament IT test should use a real data row (compare with public).
