# Task 1 report: core team standing by qualification total, best-member tiebreak, 5c, presets

**Status:** NEEDS_CONTEXT on one item only (the shoot-off chain at the qualification boundary). Everything else is DONE and committed.

## Commits
- `f7d4527` feat(core): team standing by qualification total, best-member tiebreak
- `9f08e8a` feat(worker): feed qualification states to the team standing

## What I implemented
### Core (`packages/core`)
- `formats/team_params.dart`: `mode` now also accepts `qualification_total`. I added an optional `tiebreak: EnumSpec(['best_member'])`. New semantic errors: `qualification_total` together with `points` is rejected (`$.points`), and `medals` together with `tiebreak` is rejected (`$.tiebreak`). `best_n` is allowed with `qualification_total`. `TeamStandingParams.tiebreak` is a new `String?` field.
- `ranking/team_standing.dart`: `teamStanding` takes a new optional argument `qualifications: List<QualificationState>`, which defaults to `const []`, so existing callers don't change.
  - `qualification_total`: a member's points are `StandingRow.total` from the program's `QualificationState`. Status `dsq` or `dns` means the member brings nothing and is not counted. A `withdrawn` member keeps their total. Each program's best `best_n` go to the team, and the programs are added together, the same per-program rule `points_by_place` already uses. A team is listed if at least one member counts, even when its total is 0.
  - `tiebreak: best_member` works in both points modes. The comparison vector is `[sum, counted member points sorted descending…]`. A team with fewer counted members is padded with zeros. Equal vectors share the place, as before.
  - "Counted" means the members inside the best-`best_n` sum, pooled over all programs. Without the parameter the vector is `[sum]`, so older behaviour is unchanged. `medals` and `points_by_place` code paths are unchanged apart from sharing an `addProgram` helper.
- `presets/altyn_orda.dart`:
  - Every discipline's qualification now has `protest_window {duration_s: 1800, anchor: unit_submitted}`. `QualificationParams` already supported `protest_window`, so no spec change was needed.
  - `openQuestions` is empty for all three presets, and `frozen` stays false.
  - The Jamby comment now cites owner answer 2.
- `version.dart`: `coreVersion` `1.1.0` → `1.2.0`.
- `test/golden/param_schemas.json` regenerated with `dart run tool/export_schemas.dart test/golden`. The only change is the team_standing enum and the new `tiebreak` property.

### Worker (`server/worker`)
- `fold.dart` `_foldAggregate`: it already folded each source's `QualificationState` to get `finalRanking`. It now collects those states and passes them as `qualifications:`. They are added **before** the `ranking == null` check, so a program whose bracket is unfinished still contributes its qualification totals.
- `FinalRankingSource` needed no extension, because it already carries the raw qualification snapshot and events. Only its doc comment changed.
- `loop.dart` needed no change: the aggregate stage is already marked dirty when any qualification changes.
- Sync (`packages/sync`) does not fold aggregate stages (checked `lib/`), so nothing changed there.

### Checks with no code change
- **5c (unplayed final):** core already behaves as the owner confirmed. With both finalists `dns`, the final is `void`, 1st place is vacant, both finalists get 2nd, and the bronze match gives 4th and 5th. Qualification places follow from 6th. In the medal table there is no gold and there are two silvers.
- **Jamby, owner answer 2:** using the real preset's match params, a tie after phase 2 (1 arrow `[0..5]`) sets `shootoff_exhausted:m` with the match `in_progress`. `shootoff.judged` then makes it `decided/judged` with no flags.
- **coreVersion consumers:**
  - The worker's `recompute.dart:215` enqueues a `core_version` recompute when the stored cursor version differs. That is the expected behaviour on upgrade.
  - The DB `min_core_version` in `start_work`/`device_session` compares numerically. The test helper default is `0.1.0`, and 1.2.0 is above it.
  - Sync sends `core.coreVersion` on start-work.
  - Nothing compares against the literal `1.1.0`. `fold_error_row_test` uses its own literal `1.0.0` as data.
- **Protest board quorum (answer 3):** this is not a core or preset parameter, so I did not change DB defaults. The DB reads `tournament.settings #>> '{protest_board,quorum}'` with default `'all'` (`supabase/migrations/20260924001300_ingest_protests.sql:98`, `20260924001600_ingest_rules_quarantine.sql:417`). **The importer must set `settings.protest_board.quorum = 'majority'`** on the tournament row it creates (the task that builds the structure, §7.4).

## NEEDS_CONTEXT: shoot-off chain at the qualification boundary (answer 1)
- `qualification.ends@1` params (`qualificationSpec` in `formats/qualification_params.dart`) have **no `shootoff` field**. Core spec §4.2 lists one, but it was never implemented.
- At the boundary, the qualification tiebreak chain only has the marker `{'kind': 'shootoff'}`. The shoot-off outcome is recorded by `tie.resolved` with `method: shootoff` and optional `shootoff_scores`. Core only checks that the recorded order does not contradict the scores, and it has no phase list to validate against.
- So "make the boundary use the same phase list as the duel" is not expressible with today's params. As instructed, I did not add it on my own.
- **Proposal, if the controller approves:**
  - Add an optional `shootoff: shootoffSpec` to `qualificationSpec`, parsed into `QualificationParams.shootoff`. It would be declarative, and could also be used to check `shootoff_scores` bounds.
  - In the presets, set it to the same phase list as each discipline's duel.
  - Regenerate the golden param schemas. It would ship in the same 1.2.0, or bump again if 1.2.0 is already released.
- Note: I cleared `openQuestions` as instructed, including `10.1`. The owner's answer is known; only this implementation gap remains.

## Tests and results
- `packages/core`: `dart test` on VM plus Chrome (`CHROME_EXECUTABLE=/opt/chrome-nosandbox`) → **+472, all passed** (VM alone: 241).
- `server/worker`: `dart test` (unit plus integration, including the parity tests) → **+142, all passed**.
- `packages/sync`: `dart test test/unit` → **+140 passed**; `dart test test/it` → **+15 passed**.
  - I first had to run `dart pub get` in `packages/sync`, because this worktree had no resolution there. No tracked files changed.
- `tools/atyrau` (depends on core): `dart test` → **+154 passed**; analyze clean.
- pgTAP: `npx supabase db reset && npx supabase test db` → **Files=29, Tests=917, Result: PASS**.
- `dart format --set-exit-if-changed` shows 0 changed, and `dart analyze --fatal-infos` finds no issues in core, worker and sync.

New tests:
- `test/ranking/team_standing_test.dart`, `qualification_total`:
  - best three
  - equal sums decided by the best member, then the second
  - full equality shares the place
  - no tiebreak shares the place
  - dsq and dns bring nothing, and the 4th member steps in
  - a team of two with `best_n: 3`
  - `best_n` is per program and programs add up
  - an all-zero team is listed
- The same file, `points_by_place` with `best_member`: order unchanged, full equality shared, split by best member.
- `test/formats/params_test.dart`: the new params and their semantic and schema errors.
- `test/ranking/final_ranking_test.dart`: the 5c test, including the medal table.
- `test/presets/altyn_orda_test.dart`: empty open questions, the qualification protest window, and the Jamby exhausted → judged path.
- `server/worker/test/unit/loop_test.dart`: an end-to-end `WorkerLoop.iterate` on an aggregate stage with `qualification_total`, `best_n: 3` and `best_member`, over two programs with a dsq member. A later qualification correction re-ranks the teams.

## TDD evidence
- **RED (core):** `dart test -p vm test/ranking test/presets test/formats` failed to compile:
  - `No named parameter with the name 'qualifications'` / `'tiebreak'`
  - `The getter 'tiebreak' isn't defined for the type 'TeamStandingParams'`
  - preset tests: `Expected: empty, Actual: ['10.1', '10.3', '10.4', '10.5a', 'input_mode']`
  - the qualification protest window was null

  This was expected, because the API, params and presets did not exist yet.
- The 5c and Jamby tests were green from their first run. They are characterization tests confirming existing core behaviour, as the dispatch asked. No semantics changed.
- **GREEN (core):** the same command → `+59: All tests passed!`. Full suite after the version bump: one expected failure, the stale `param_schemas.json` golden. After regenerating it: `+241: All tests passed!`.
- **RED (worker):** with `lib/src/fold.dart` stashed, `dart test test/unit/loop_test.dart -N qualification_total` failed with `Null check operator used on a null value` at `teams()`, meaning no `proj_team_standing` rows. That was expected because the worker did not pass qualification states. **GREEN:** with the change → `+1: All tests passed!`.

## Files changed
- `packages/core/lib/src/formats/team_params.dart`
- `packages/core/lib/src/ranking/team_standing.dart`
- `packages/core/lib/src/presets/altyn_orda.dart`
- `packages/core/lib/src/version.dart`
- `packages/core/test/golden/param_schemas.json`
- `packages/core/test/formats/params_test.dart`
- `packages/core/test/ranking/team_standing_test.dart`
- `packages/core/test/ranking/final_ranking_test.dart`
- `packages/core/test/presets/altyn_orda_test.dart`
- `server/worker/lib/src/fold.dart`
- `server/worker/lib/src/snapshot.dart` (doc comment only)
- `server/worker/test/unit/loop_test.dart`

## Deviations from the brief
- The brief says "a participant with `dsq` gets 0 and is not counted". I also exclude `dns`, which is not ranked in qualification and has no shots. Otherwise a `dns` would add a 0-point member, which only matters for tiebreak padding (and padding already treats a missing member as 0).
- The brief lists "`protest_board.quorum = majority` as the tournament default for import". As instructed, I did not change the DB default; see above for where the importer sets it.
- The two commits are split into core and worker.

## Self-review and concerns
1. **A `dsq` in the bracket stage** (not in qualification) does not remove the member's qualification total from `qualification_total`. The contract names only the `QualificationState` status. Under `annul_all` ("results are excluded from tables"), the owner may expect the whole entry to be dropped. This is a question for the controller or owner. If needed, `teamStanding` could take the per-program bracket statuses as well.
2. **Which points `best_member` compares** was ambiguous. I compare only the members counted in the sum (the best `best_n` per program, pooled over programs), not the non-counted reserves.
3. **Qualification-boundary shoot-off phases**: NEEDS_CONTEXT, see above.
4. `proj_team_standing.breakdown` still carries only `medals`. The member vector used for the tiebreak is not exposed. I left it out (YAGNI), but compare/acceptance may want it later.

---

## Rulings round (after the coordinator's rulings)

**Status after this round: DONE.** Both commits are made and not pushed.

### Commits
- `2013609` feat(core): boundary shoot-off phases in qualification params
- `d71fc7d` feat(core): a bracket dsq under annul_all drops the qualification total. Core and worker changes are in one commit, because the worker call site had to change together with the API.

### Boundary shoot-off (approved ruling)
- `qualificationSpec` takes an optional `shootoff: shootoffSpec`. It is parsed through the duel's `parseShootoff` into `QualificationParams.shootoff`, of type `List<ShootoffPhase>?`, so the `closest_to_center must be the last phase` check applies here too.
- In the presets, each discipline's qualification `shootoff` is the same list as its duel `shootoff`, and a test checks this phase by phase.
- New `boundaryShootoffScoreError(phases, total:, arrows:)` in `stage/qualification.dart`. It returns a reason or `null`:
  - `shootoff_total_exceeds_phases`: the total is above the sum of `arrows × max value` over the arrow phases.
  - `shootoff_arrows_exceed_phases`: there are more arrows than all arrow phases hold. A `closest_to_center`/judged phase carries no numeric score, which is how the duel's validator rejects it as `not_a_scoring_phase`.
  - `shootoff_arrow_value_not_allowed`: an arrow value is outside its own phase's `arrow_values`. Arrows are mapped to phases in order, as in the duel's per-phase check.
- **Interpretation:** a `shootoff_scores` element has one `total`, with no phase index, so the bound is cumulative over the phases. I did not add a `phase` field, because that would change the `tie.resolved` payload schema, need a type-version bump and regenerate the DB catalog migration.
- **Fold:** with the param set, any out-of-bounds score marks the group bad through the existing path. The event gets `invalid_value:<event_id>`, and the group is not applied, so it stays `tie_unresolved`. Other groups in the same event are unaffected.
  - The reason string is available from `boundaryShootoffScoreError`, not in the flag. Flags stay `code:ref`, and I added no new flag code because the DB lists flag codes in `ingest_lifecycle.sql`.
- Once the phases are exhausted with equal scores, the judge's order in `tie.resolved` is applied, same as today.
- Without the param the behaviour is unchanged; a test runs the same out-of-bounds event with and without it.
- `coreVersion` stays 1.2.0. `test/golden/param_schemas.json` is regenerated (the only change is the qualification `shootoff` property).
- **Tests:**
  - preset boundary chain equals duel chain
  - params parse, absent means `null`, bad phase order is a semantic error
  - a valid boundary shoot-off with arrows is applied
  - exhausted phases with equal scores: the judge's order decides
  - an out-of-bounds score is rejected (`invalid_value` plus `tie_unresolved`); the same event without the param is accepted
  - the reason codes, including per-phase values in a Jamby-like chain and an empty chain

### Concern 1: combined DSQ status (ruling)
- `final_ranking.dart`: the combined-status logic moved into the exported `programStatuses(qualification, elimination)`, and `finalRanking` uses it. Behaviour is unchanged.
- `team_standing.dart`: new `qualificationTotals(qualification, elimination?, dsqEffect)` returns entry → total in qualification-table order.
  - It excludes qualification `dns`/`dsq`.
  - Under `annul_all` it also excludes anyone whose combined status is `dsq`, which includes a bracket `dsq`.
  - Under other `dsq_effect` values only the qualification status counts. A bracket `dns` never excludes.
- `teamStanding`'s argument changed from `qualifications: List<QualificationState>` to `qualificationTotals: List<Map<String, int>>`. This is unreleased API from `f7d4527`, with no other callers.
- The worker's `_foldAggregate` now calls `qualificationTotals` with the folded bracket (finished or not) and `source.dsqEffect`.
- **Core tests:**
  - `annul_all` + bracket `dsq` → excluded; bracket `dns` stays counted
  - `forfeit_remaining` + bracket `dsq` → counted
  - a qualification `dsq` is excluded under every `dsq_effect`
- **Worker tests:** `fold_test` runs an aggregate with an unfinished bracket and a bracket `dsq`, under `annul_all` (excluded) and `forfeit_remaining` (counted).

### TDD evidence
- **RED (boundary):** `dart test -p vm test/stage/qualification_test.dart test/presets test/formats` failed to compile:
  - `No named parameter with the name 'shootoff'`
  - `Method not found: 'boundaryShootoffScoreError'`
  - `The getter 'shootoff' isn't defined for the type 'QualificationParams'`

  **GREEN:** after the implementation, the golden regeneration and the preset change, the core VM run gave `+247: All tests passed!`.
- **RED (concern 1, worker):** with the worker temporarily not passing `elimination:` to `qualificationTotals`, `fold_test -N bracket` failed: `Expected: [['G2', 1, 2], ['G1', 2, 1]]  Actual: [['G1', 1, 4], ['G2', 2, 2]]`. **GREEN** after restoring. On the core side the new API did not exist before this change, so the core tests could only fail to compile.

### Test runs (final)
- core, VM plus Chrome (`CHROME_EXECUTABLE=/opt/chrome-nosandbox`): **+490, all passed**
- worker, unit plus integration: **+144, all passed**
- sync unit: **+140, all passed**
- tools/atyrau: **+154, all passed**
- pgTAP after `npx supabase db reset`: **Files=29, Tests=917, Result: PASS**
- `dart format` shows 0 changed and `dart analyze --fatal-infos` finds no issues in core, worker, sync and atyrau.

### Notes
- `task-7-brief.md` shows as modified in the worktree; that is the coordinator's quorum note. I left it out of my commits.

---

## Fix round 1 (review "Needs fixes")

**Status: DONE.** Commit `78242f9` fix(core): boundary shoot-off accepts extra windows and late-phase records. Not pushed.

### I1: extra windows and late-phase records (`boundaryShootoffScoreError`, `stage/qualification.dart`)
- **Chain ending in an `ArrowsPhase`** (Jamby, owner answer 2: after the last phase comes another window and the judge decides): arrows beyond the chain are repeats of the last phase. Each repeat is checked against the last phase's `arrow_values`, and neither the total nor the arrow count is capped.
- **Chain ending in `closest_to_center`** (measured or judged): the cumulative cap stays, on both the total and the arrow count, because nobody shoots after that phase. An empty chain is treated the same way, since there are no arrow phases: any numeric score is rejected.
- **Accepted `arrows` forms**, documented in the doc comment. Each arrow is checked against its own phase, as in the duel.
  - (a) From the first arrow of phase 1, phase by phase.
  - (b) From the first arrow of any later arrow phase, i.e. only a later stage of the shoot-off was recorded.
  - Repeats follow the chain end in both forms, when the chain ends in an arrow phase.
  - A score is accepted if any starting phase fits. When none fits, the reason from reading (a) is returned.
  - This covers "aligned to end at the last phase" without ambiguity: `[4]` alone on Jamby is read as starting at phase 2.
- Consequence: on a chain that ends in an arrow phase, a sequence such as `[5, 0, 1]` is now accepted as a phase-2 window plus repeats. An earlier test expected it to be rejected; I replaced it with the new semantics and a value no phase allows (`6`).

### Minor 3: sum of arrows
- When `arrows` is present, `total` must equal `sum(arrows)`. Otherwise the reason is `shootoff_total_mismatch`, and the fold takes the same `invalid_value:<event_id>` path, leaving the group unresolved.

### Minor 4: rename
- The `teamStanding` parameter is renamed from `qualificationTotals` to `programTotals`. The doc now points to the `qualificationTotals` function that builds it. Tests and the worker call site are updated.

### Minor 5: diagnostic function
- `boundaryShootoffScoreError` stays public. Its doc comment now says it is the diagnostic for the `invalid_value` flag on `tie.resolved`, meant for people and the import report; the fold itself only sets the flag.

### Tests
New or changed tests in `test/stage/qualification_test.dart`:
- **Presets:**
  - Jamby total 12 with 7 arrows `[1,1,1,1,1,4,3]` is accepted.
  - Jamby `[4]` alone is accepted as a phase-2 window.
  - Puta and Qalqan: total 10 is accepted, 11 gives `shootoff_total_exceeds_phases`, and 11 arrows give `shootoff_arrows_exceed_phases`.
- **Reason codes on a Jamby-like chain:** extra windows, no cap, late-phase starts, and a value no phase allows.
- **Chain ending with the judge:** phase 2 alone, and the mismatch reason.
- **Fold:** a mismatching total becomes `invalid_value` plus `tie_unresolved`.

### TDD evidence
- **RED:** `dart test -p vm test/stage/qualification_test.dart` gave `+25 -3`:
  - `reasons follow the phases`: `Expected: 'shootoff_total_mismatch' Actual: <null>`
  - `ALTYN ORDA boundary chains`: `Expected: null Actual: 'shootoff_total_exceeds_phases'` (Jamby total 12)
  - `a total that is not the sum of its arrows is invalid_value`: `Expected: ['invalid_value:ev-00001', 'tie_unresolved:tb:2'] Actual: []`
- **GREEN:** after the implementation, the full core VM suite gave `+252: All tests passed!`. On the way I fixed my own wrong test data: `[0,0,0,1]` with total 4 became total 1.

### Test runs
- core, VM plus Chrome: **+494, all passed**
- worker, unit plus integration: **+144, all passed**
- sync unit: **+140, all passed**
- tools/atyrau: **+154, all passed**
- pgTAP after `npx supabase db reset`: **Files=29, Tests=917, Result: PASS**. A second `test db` run without a reset reports `Tests=905`, still PASS; some files plan fewer tests on an already-used DB, which is pre-existing behaviour. Right after a reset it is 917.
- `dart format` shows 0 changed and `dart analyze --fatal-infos` is clean in core, worker, sync and atyrau.

### I2
- No code change, per the ruling (task-8-brief).
