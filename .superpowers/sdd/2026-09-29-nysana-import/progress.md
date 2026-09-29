# SDD ledger — plan: docs/superpowers/plans/2026-09-29-nysana-import.md

Spec: docs/superpowers/specs/2026-09-29-nysana-import-design.md (approved by owner 2026-09-29).
Branch: feat/import from main bf936a2 (worker merged). Worktree /home/user/nysana-import.
Owner directive: implementers and task reviews on sonnet; final whole-branch review on opus.
Owner answers to core §10 recorded in spec §2 (1 both, 2 judge decides, 3 majority, 4 yes, 5 qualification hits best 3 + best-member tiebreak, 5a 30 min from submit, 5b hidden, 5c confirmed, 8 encrypted archive on owner's disk).

## Progress
- 2026-09-29 owner directive: from now on all subagents (implementers, reviews, final review) on Opus 5.5. Tasks 2–3 were already dispatched on sonnet before the directive.
- Tasks 2–3: implemented (sonnet) cface1c, ff17b0b. Findings from the old code:
  (a) qualification in Firestore has one integer per round (no per-arrow data); duels have arrowsByRound. Controller ruling: the imported Atyrau tournament's discipline params use qualification `input: end_total` (how the old system recorded; a per-tournament param, presets for new tournaments unchanged); the 0/1 `shots` precheck applies to duels only; recorded as a `format_param` item in precheck. → task-5, task-7, task-8 briefs.
  (b) protests have no outcome field (status resolved + free-text note). Ruling: precheck lists every resolved protest; the owner sets `outcome` per protest in precheck_decisions.yaml (`protest_outcomes`); import refuses to run with a resolved protest lacking an outcome. → task-5, task-8 briefs.
  (c) old repo tools/generate_bracket.mjs and playout_bracket.mjs hard-code an admin login → owner told to rotate the password.
- Tasks 2–3 review (opus): Needs fixes — C1 match protests store lowercase category (mens/womens); C2 athletes/*/results unreadable under old rules (permission-denied) → every real export rejected; I3 strict enums should become precheck findings; I4 TypeError escapes exit-code contract; minors 5–9. Rulings: C1 case-insensitive + derive from match id; C2 option (a) downgrade permission-denied on athletes/*/results to warning (subcollection never written by the old app); I3 per reviewer recommendation; minor 8 → task-5 brief. Fix round dispatched (opus, per owner directive).
- Tasks 2–3 fix round cfb6abc → re-review (opus) APPROVED. CLOSED. Follow-ups carried to task-5 brief (info level for the denied subcollection; reopened-match stale arrows).
- Tasks 4–6: implemented (opus) ed47296, decbd82, 7a4d736; review Needs fixes (I1 raw values in report, I2 empty cells, I3 no transcription guide; minors) → fix e2bdbb2 → re-review APPROVED. CLOSED. Carried → task-9 (shootoff rule, winner wording, bye in synth, unreconciled coverage); tasks 7–10 notes (handler signature, masking). Old repo: import_puta_roster.mjs also hard-codes the admin login (owner told).
- Task 1: implemented (opus) f7d4527, 9f08e8a; NEEDS_CONTEXT (no shootoff in qualification params) → controller approved optional qualification shootoff (duel phases in presets) and bracket-dsq-under-annul_all drops qualification_total → 2013609, d71fc7d. Shoot-off score bound checked against the total over all phases (no phase field in tie.resolved) — accepted. Awaiting review.
- Task 1 review (opus): Needs fixes — I1 boundary bound rejects Jamby extra-window scores (owner answer 2); I2 legacy shootOffScore_* are priorities, not scores → task-8 ruling appended; minors 3–5. Fix round dispatched.
- Task 1 fix 78242f9 → re-review (opus) APPROVED. CLOSED. Carried: producer rule for shootoff arrows (task-8 brief; also for the subproject 6 scoring UI brief). Found: pgTAP files timer_draw/journal/roles_worker not isolated from committed IT data (fail on a reused DB after worker/sync IT; CI resets first) → GitHub issue.
