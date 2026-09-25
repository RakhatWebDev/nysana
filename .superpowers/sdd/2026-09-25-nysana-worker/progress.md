# SDD ledger — plan: docs/superpowers/plans/2026-09-25-nysana-worker.md

Spec: docs/superpowers/specs/2026-09-25-nysana-worker-design.md (approved by owner 2026-09-25)
Branch: feat/worker (based on feat/db-schema 6c15398 + spec/plan commits); cloud container /home/user/nysana.
Owner directive: execute now in the cloud; implementers and task reviews on sonnet; final whole-branch review on opus. PR #4 (subproject 2) to be merged by the owner together with this work.
Plan format: interfaces + exact DB contracts + concrete test cases (no full bodies) — reviewers must check behaviour against the spec, not only the brief.

## Progress
Tasks 1–3: implemented (sonnet) fbc29e2 feat(core): coreVersion; b4dbf26 migration; 755da85 scaffold. Notes: placeholder it test (remove in Task 5); defaults httpPort/selfCheckEvery/holder chosen by implementer.
Tasks 1–3: complete (review Approved, no fix round). Defaults httpPort 8080, selfCheckEvery 500, holder 'worker' accepted (recommend setting NYSANA_WORKER_HOLDER per instance). Placeholder it test to be removed by Task 5.
