# Tasks 2 and 3 report: tools/atyrau scaffold + CI, typed Firestore export reader

Status: DONE_WITH_CONCERNS (concerns in the last section).

Commits on `feat/import` (not pushed):
- `cface1c` feat(atyrau): tool scaffold and CI
- `ff17b0b` feat(atyrau): typed firestore export reader

Both carry the trailer from cloud-environment.md verbatim (`Co-Authored-By: Claude Sonnet 5 ...` and the `Claude-Session` line).

## Task 2: scaffold and CI

- `tools/atyrau/pubspec.yaml`: `environment.sdk: ^3.10.0`; deps `nysana_core` (path `../../packages/core`), `nysana_worker` (path `../../server/worker`), `postgres`, `args`, `yaml`, `uuid`; dev `lints`, `test`. `analysis_options.yaml` copied from packages/core (strict-casts/inference/raw-types, `avoid_dynamic_calls`, `prefer_final_locals`).
- `bin/atyrau.dart` (thin), `lib/src/cli.dart`: `runCli(args, out:, err:, handlers:)`. Commands `precheck | import | recompute | compare | run | synth`, each with an `ArgParser` and a typed args class (`PrecheckArgs`, `ImportArgs`, ...). Exit codes in `ExitCodes` (0 ok, 1 error, 2 unresolved). Handlers are injected; a command without one prints "not implemented yet" and exits 1 (the real work comes in later tasks).
- Options (from spec section 4): `precheck <export> [--report]`; `import <export> --db [--report]`; `recompute --db`; `compare <export> <expected> [--db] [--corrections] [--report]`; `run --export --expected [--corrections] [--db] [--out]`; `synth --seed N [--out]`. Default db is the local Supabase URL.
- `.github/workflows/atyrau.yml` modelled on core.yml/worker.yml: `dart pub get`, `dart format --output=none --set-exit-if-changed .`, `dart analyze --fatal-infos`, `dart test`, working dir `tools/atyrau`, Dart 3.10.7.
- README is a stub.

Tests (`test/cli_test.dart`, 21): parsing of every command (positionals, options, defaults, required options, extra/missing positionals, non-integer seed), unknown command -> exit 1 with the help, no args -> exit 1, `help`/`--help`/`cmd --help` -> exit 0, unknown option -> exit 1 with usage, missing handler, handler exit code passed through (incl. 2), handler exception -> exit 1.

## Task 3: typed Firestore export reader

Files: `lib/src/firestore/model.dart`, `lib/src/firestore/reader.dart`, `test/firestore_test.dart` (27 tests). `crypto` added to pubspec.

### API
- `FirestoreExport readExport(String dir)` (synchronous). Verifies `manifest.json`: every file the full export writes must be listed (11 files), present, with matching SHA-256 (hash of the file bytes, as the script hashes the text it writes); document counts per collection and per subcollection (also `parents_with_documents`); a non-null collection `error` or subcollection `errors > 0` is rejected (a failed read would otherwise look like an empty collection). Any problem is `ManifestException(file, message)` naming the file.
- Types: `AthleteDoc`, `MatchDoc` (+ `DuelRound`, `LiveRound`, `MatchTimer`), `JudgeDoc`, `BracketConfigDoc`, `ProtestDoc`, `TargetsSettings` (+ `DisciplineTargets`), `ArchiveDoc`, `LegacySeriesDoc` (`athletes/*/results`); archive results are `AthleteDoc`. Enums: `Discipline`, `Category`, `MatchStage`, `MatchStatus`, `ProtestStatus`, `ProtestRecordType`, `JudgeRole`. `FsTimestamp` for `{seconds, nanoseconds[, type]}`.
- `broadcast` and `judge_feedback`: counted (`broadcastCount`, `judgeFeedbackCount`), not parsed (manifest hash and count still verified). Their fields are listed below.
- Unknown field -> `ExportWarning(path, 'unknown field "x"')` (also inside `athlete1Data`, `liveRound`, ...); unknown file in manifest / unlisted `*.json` / unknown manifest collection / unknown `settings/*` document -> warning. Wrong type, missing required field, unknown enum value, bad round key -> `FirestoreFormatException(path, message)` with the field in the message.
- Judge document ids are emails. Paths in warnings/errors use a stable pseudonym `judges/judge-<8 hex of sha256(id)>` (`JudgeDoc.label`); the raw id stays in `JudgeDoc.id`. A test asserts the email does not appear in the error text.

### Field table: field -> where read / written in the old code
Paths are relative to `/home/user/asia_championsip`. "W" = written, "R" = read.

**athletes/{id}** (also `archives/*/results/{id}` = a verbatim copy of the athlete data, W `admin_settings_screen.dart:~247/~545`, `registration_screen.dart:~281`)

| Field | Type | Where |
|---|---|---|
| fullName | string | W registration_screen.dart:~93 (create), :~860 (rename, also patches matches); csv_import_screen.dart:~215; tools/import_*_roster*.mjs. R everywhere (83 reads); sort key qualification_ranking.dart compareByQualification |
| country | string | W registration_screen.dart:~94, csv_import_screen.dart; R tv_*, site_*, archive_screen.dart:~232 |
| category | 'Mens' or 'Womens' | W registration/csv import; R jamby/qalqan/orta scoring `data['category'] ?? "Mens"`, admin_settings_screen.dart:~640 |
| disciplines | list of 'Puta','Jamby','Qalqan' ('Orta Azia' hidden but supported) | W registration_screen.dart:~103 (options :33-36); R jamby_scoring_screen.dart:~85, admin_settings_screen.dart:~640 |
| targetAssignment | string ('' initially) | W registration_screen.dart:~96 = ''; legacy shared position; R target_config.dart athleteTargetFor fallback |
| target_puta / target_jamby / target_qalqan | string "12A" | W admin_settings_screen.dart:~791 (`update({field: position})`), _runAssignment; R target_config.dart targetFieldFor/athleteTargetFor; deleted on reset admin_settings_screen.dart:~336 |
| createdAt | timestamp | W registration_screen.dart:~97 serverTimestamp |
| total_puta, total_jamby, total_qalqan, total_orta_azia | int | init 0 registration_screen.dart:~101-105; W scoring_puta_screen.dart:~130 (scoreField), jamby_scoring_screen.dart:~151, qalqan_scoring_screen.dart:~134, orta_azia_scoring_screen.dart:~100; R qualification_ranking.dart:qualificationScoreField ("total_" + lowercase, spaces -> "_") |
| last_completed_round (Puta), last_completed_round_jamby / _orta / _qalqan | int | W same scoring screens; R scoring_puta_screen.dart:~62; names qualification_ranking.dart:qualificationLastRoundField |
| isFinished (Puta), isFinishedJamby / Orta / Qalqan | bool | W jamby/qalqan/orta scoring screens (`allFilled`); Puta screen never writes isFinished (only reset :280 and test filler); qualification_ranking.dart:qualificationFinishedField |
| puta_rounds | map `r1..r7` -> int (0..9) | W scoring_puta_screen.dart:~98 (`roundsData['r$currentRound']`), then whole-map update; test_data_filler.dart:~48, tools/fill_test_scores.mjs:66 (`roundsMap(.., 'r')`) |
| jamby_rounds | map `round_1..round_5` -> int (0..5) | W jamby_scoring_screen.dart:~136 (dot path `jamby_rounds.round_N`); R :~51 |
| qalqan_rounds | map `round_1..round_7` -> int (0..9) | W qalqan_scoring_screen.dart:~127 (`qalqan_rounds.round_N`); R :~52 |
| orta_azia_rounds | map `round_1..round_9` -> int | W orta_azia_scoring_screen.dart:~93; R :~48 (sum only; the round value is an integer, no arrows) |
| shootOffScore_puta / _jamby / _qalqan | int (a unique priority per tied athlete, higher = better; absent = no shoot-off) | W judge_shootoff_screen.dart:~100 (`_shootOffField: priority`); name qualification_ranking.dart:qualificationShootOffField; R qualification_ranking.dart:_shootOffValue |
| shootOffScore | int (legacy shared field) | R fallback qualification_ranking.dart:~78 `_shootOffValue`; W admin/jamby_table_screen.dart:~298 (old manual sort); cleared admin_settings_screen.dart:~331 |
| photoUrl | string | W registration_screen.dart:~110 (only when a photo was uploaded); R tv_*, pdf_service.dart |
| lastEnteredBy / lastEnteredAt | string / timestamp | W judge_audit.dart auditFields(), mixed into every qualification and match write |
| isTestData | bool | W tools/gen_country_participants_test.mjs:95; R tools/import_foreign_roster_sept2026.mjs:185 (test athletes are deleted before the real roster). Import must ignore or flag these |
| rank (only inside athlete1Data / athlete2Data) | int | W admin_panel_screen.dart:~838 and tools/generate_bracket.mjs (`{...athlete.data(), 'rank': rank1}`); R tournament_bracket_screen.dart:~284 |

**athletes/{id}/results/{auto}** (legacy series): discipline, seriesNum, scores (list of int), total, category, target, timestamp. W scoring_screen.dart:~52-63 (generic screen, `results` `.add`). No R found except the export. Kept as text discipline (screen also knew 'Kishi Fetih').

**matches/{discipline_category_stage_n}** (ids lowercase, spaces -> "_", e.g. `puta_mens_1_16_3`, `..._final_1`, `..._third_1`; parse in bracket_progression.dart:parseMatchId)

| Field | Type | Where |
|---|---|---|
| matchId | string | W admin_panel_screen.dart:~827, tools/generate_bracket.mjs |
| discipline, category | string | W generation (same places); duel screens also stamp discipline `duel_scoring_screen.dart:~627`, `qalqan_duel_scoring_screen.dart:~552`; may be absent in old docs (admin_panel_screen.dart:~800 comment) |
| stage | '1_32','1_16','1_8','1_4','1_2','third','final' | W generation; R protests_screen.dart:~140, duel_scoring_screen.dart isFinalStage (from id) |
| status | 'pending' / 'in_progress' / 'finished' | W generation ('pending'), duel screens :~626 (`finish ? 'finished' : 'in_progress'`), _reopenMatch :~262, _promoteWinner ('pending'); R protests_screen.dart:~55 |
| athlete1Id / athlete2Id, athlete1Name / athlete2Name | string | W generation; W by promotion duel_scoring_screen.dart:~699-725 (later stages start without them); rename patch registration_screen.dart:~865-880 |
| athlete1Data / athlete2Data | athlete snapshot + rank | W generation, promotion (`winnerData`); R everywhere (18 reads) |
| score1 / score2 | int (sum of the three rounds, excluding shoot-off) | W duel_scoring_screen.dart:~622-623 |
| winnerId | string, '' until decided; can be null | W generation '', duel :~627 (`winnerId` may be null), promotion '' |
| createdAt | timestamp | W generation |
| roundScores | map "1","2","3" -> {"1": int?, "2": int?} (1 = athlete1, 2 = athlete2) | W duel_scoring_screen.dart:~605-620 (`dbScores`); R :~91; deleted on reopen :~264 |
| shootOff1 / shootOff2 | int or null | W duel :~624-625; R :~103; tools/playout_bracket.mjs writes null |
| arrowsByRound | map "N" -> {"1": [0/1..], "2": [0/1..]} (only rounds judged shot by shot: finals) | W duel_scoring_screen.dart:~641; qalqan_duel_scoring_screen.dart:~557 |
| liveRound | {round, shots1[], shots2[], maxArrows} | W duel :~472 (per arrow), deleted on confirm; R :~127 |
| timer | {running, startedAt, durationSeconds, phase, athleteTurn, shots1/2, maxShots, roundComplete, roundNum, isShootOff} | W shot_timer_screen.dart:~183-224; R tv_live_overlay_screen.dart:~408. Broadcast state, no scoring value |
| openedBy / openedAt | string / timestamp | W duel :~164 (edit lock); R :~110 |
| lastEnteredBy / lastEnteredAt | string / timestamp | W auditFields(); R protests_screen.dart:~78 (protest window) |
| reopenedBy / reopenedAt | string / timestamp | W duel _reopenMatch :~268 |

**judges/{email}**: role ('admin'/'judge'; default 'judge'), targetStart, targetEnd (int), assignedDisciplines (list of string), lastUpdated (timestamp). W admin_judges_screen.dart:~36, tools/create_judge_accounts.mjs; R current_judge.dart:~46-56, admin_guard.dart:~59, login_screen.dart:~45, firestore.rules `myRole()`.

**bracket_config/{discipline_category}** (lowercase, e.g. `puta_mens`): discipline, category, startStage, size (int 64/32/16/8/4), updatedAt. W admin_panel_screen.dart:~852, tools/generate_bracket.mjs; R tournament_bracket_screen.dart:~138, jamby_bracket_screen.dart:~139, playout_bracket.mjs (startStage).

**protests/{auto}**: discipline, category, recordId (athlete id for qualification, match id for match), recordType ('match' / 'qualification'), disputedByAthleteId, disputedByAthleteName, scoresAtDispute (map athleteId -> score label string), reportedByJudge, status ('pending' / 'resolved'), createdAt. W result_confirmation.dart:~188 (`_fileProtest`). Decision W protests_screen.dart:~339: status 'resolved', resolvedBy, resolvedAt, resolutionNote (free text). Note: there is no outcome field; the old app records only "resolved" plus a note.

**settings/targets** (the only settings document in code): `puta` / `jamby` / `qalqan` -> {count, perTargetMens, perTargetWomens, legacy perTarget}, updatedAt. W/R target_config.dart:~171-190 (`TargetConfig.save/fromSnapshot`).

**archives/{id}**: createdAt, tournamentName, archiveDate (`DateTime.toString()`). W admin_settings_screen.dart:~315 (new tournament), :~576 (per discipline reset), registration_screen.dart:~309 (full wipe; header written only when some athlete had results); R archive_screen.dart:~69-71. Ids are `Tournament_<d>_<m>_<hm>[_wipe]` or `<discipline>_<d>_<m>_<hm>`.

**Listed, not parsed**
- `broadcast`: doc `control` with view ('overlay' / 'bracket' / 'journey' / 'stats'), discipline, category, stage, slot. W tv_control_screen.dart:~226; R tv_program_screen.dart.
- `judge_feedback`: text, category, reportedBy, status ('open'), createdAt. W judge_feedback.dart:~101; R admin/judge_feedback_screen.dart.

## Verification
- `dart format --output=none --set-exit-if-changed .`, `dart analyze --fatal-infos`, `dart test` in `tools/atyrau`: clean, 48 tests pass (21 CLI + 27 firestore), run before each commit.
- RED evidence (honest note: tests were written together with the code, so RED was reproduced by temporarily moving the implementation away): `dart test` with `lib/src/cli.dart` absent -> "Failed to load test/cli_test.dart ... Error when reading 'lib/src/cli.dart': No such file or directory"; with `lib/src/firestore/*.dart` absent -> "Error when reading 'lib/src/firestore/model.dart' / reader.dart". GREEN: all pass after restoring. One test-helper bug found on the first run (an inferred `Map<String, int?>` in the fixture writer) was fixed in the test, not the implementation.
- No database and no packages/core change was needed or made.

## Deviations from the brief
1. `nysana_worker` path is `../../server/worker` (the package lives in `server/worker`, not `packages/`).
2. `crypto` added to the dependencies (SHA-256 for the manifest); not in the Task 2 list.
3. `readExport` is synchronous.
4. Helper choices the brief left open: `--db` optional (local default) for compare/run, required for import/recompute; CLI has `help`.

## Concerns / things later tasks must know
1. **Qualification has no per-arrow data.** Athlete documents store one integer per round (`puta_rounds.r1..r7`, `jamby_rounds.round_1..5`, `qalqan_rounds.round_1..7`), so the import must always use `input: end_total`; spec 7.2 "shots contain only 0 and 1" and "sum of shots equals stored total" can only apply to duels (`arrowsByRound`, `liveRound`, finals judged shot by shot). Round sums must be 0..9 (Jamby 0..5); precheck should check the totals against the round maps (`total_x` vs sum of rounds) instead. Format facts: Puta 7x9, Qalqan 7x9, Jamby 5x5, Orta Azia 9 rounds (hidden); duels have 3 rounds plus `shootOff1/2` and `score1/2` exclude the shoot-off.
2. **Protest decisions carry no outcome**, only `status: resolved` and a free-text `resolutionNote`; `protest.legacy_decided(outcome)` in the design will need a mapping rule (or a constant outcome) decided by the owner.
3. **Timestamp format is assumed** from firebase JS SDK 12 (`tools/package.json` ^12): `JSON.stringify(Timestamp)` gives `{seconds, nanoseconds, type}`. The reader also accepts `_seconds/_nanoseconds`. If a real export differs, the reader fails with a path (no silent loss), a one-line fix.
4. **Strictness choices** (all fail loudly with the path): required fields are `fullName`, `category`, `disciplines` (athlete), `status` (match), `discipline/category/recordId/recordType` (protest), bracket_config fields; `country` defaults to '' and totals to 0 as the old code does. An unknown enum value (for example a discipline other than the four, or a stage other than the seven) is an error, not a warning; if the real data has such values the owner will see a clear message and the enum needs extending.
5. `isTestData` athletes exist in the old code path (test rosters were deleted before the real one, but the flag survives in the model); import should skip or report them.
6. Duel `winnerId` normalises '' and null to null; `roundScores` null values (unentered) are kept as null; `*_rounds` null values are dropped (same as absent in the old code).
7. **Security note about the old repo (not touched):** `tools/generate_bracket.mjs` and `tools/playout_bracket.mjs` contain a hard-coded admin login and password. I did not copy them anywhere; the owner should rotate that credential and remove it from the old repo history.
8. Commit trailer: cloud-environment.md says `Claude Sonnet 5`; the session attribution reminder says `Claude Sonnet 5.5`. I used cloud-environment.md, as the dispatch instructed.
9. `.superpowers/sdd/2026-09-29-nysana-import/progress.md` shows as modified in the worktree; that is not from these tasks and was left unstaged.
10. No data files were opened; the field table is derived from `lib/**/*.dart`, `tools/*.mjs` code only (roster import scripts were only grepped for field keys, not read).

## Fix round 1

Status: DONE. One commit `fix(atyrau): read genuine exports — protest categories, denied subcollection, lenient enums` (trailer: Claude Opus 5.5 + session line, as the fix-round dispatch instructed).

### Changes
1. **Protest category (C1).** `ProtestDoc.category` is read case-insensitively (`wireValue(..., ignoreCase: true)`). For `recordType: match` the category is also derived from `recordId` with new `categoryFromMatchId` (knows multi-word discipline prefixes, so `orta_azia_womens_...` gives Womens even though the old duel screens would have stored `azia` from `split('_')[1]`); the match id wins and a disagreeing field is a warning. Neither readable → `ExportIssue`, category null.
2. **Denied subcollection (C2).** In `readExport`, `athletes/*/results` with `errors > 0` and every `error_kinds` entry `permission-denied` → `ExportWarning` on `athletes__results.json` naming the old firestore.rules (no read rule; subcollection not written by the old app); read as empty. Any other kind, a mixed list, or any other subcollection (`archives/*/results`) stays a fatal `ManifestException`.
3. **Lenient enums (I3).** New `ExportIssue(path, field, rawValue, message)`; `WarningSink.issues`; `FirestoreExport.issues`. JSON type errors and missing required fields stay fatal (`FirestoreFormatException`). An unknown enum value now records an issue and the field is null (`AthleteDoc.category`, `MatchDoc.status`, `BracketConfigDoc.*`, `ProtestDoc.discipline/category/recordType/status`, `JudgeDoc.role` are nullable); unknown `disciplines` list elements are left out, one issue each. Archive results are `ArchivedAthlete(raw, parsed)`: parsed with a local sink, a type error → warning with `parsed == null`, issues → warnings (archives are only listed). Task-5 and task-8 briefs got a "From Tasks 2–3 fix round" line (precheck: issues unresolved → exit 2; import refuses only when an affected doc is in scope).
4. **Exit-code contract (I4).** Manifest reads are checked: `project`, `created_at`, `mode`, `collections.*.error` must be string or null, `error_kinds` a list of strings, else `ManifestException('manifest.json', ...)` (no `as String?` casts left). `runCli` also catches `Error` → `atyrau <cmd>: internal error: <message>`, exit 1, no stack trace.
5. **Minors.** `ArchiveDoc.archiveDate` doc: Dart `DateTime.toString()` from the app or JS `Date.toString()` from tools/reset_discipline.mjs:95, not parsed. Manifest file keys containing `/`, `\` or `..` (or empty) → `ManifestException`. "Contains personal data — never print" doc comments on `fullName`, `lastEnteredBy` (athlete and match), `openedBy`, `reopenedBy`, `athlete1Name/athlete2Name`, `disputedByAthleteName`, `reportedByJudge`, `resolvedBy`, `resolutionNote`, `ArchivedAthlete.raw`. `_roundMap` null values → `WarningLevel.info` warning (`ExportWarning.level`, default `warning`; `toString` marks info).

### TDD evidence
- RED (behaviour, against the committed reader via a throwaway test file, deleted afterwards): item 1 `ProtestDoc.parse` of a `mens` match protest → `protests/p2: field category: unknown value "mens" (expected one of Mens, Womens)`; item 2 → `athletes__results.json: the export could not read 2 parent(s): permission-denied`; item 3 → `athletes/a2: field category: unknown value "Juniors"`; item 4 `project: 5` → `threw _TypeError: type 'int' is not a subtype of type 'String?' in type cast` (not a ManifestException). CLI: new test `a handler Error (a TypeError) becomes exit 1 without a stack trace` failed with the TypeError escaping `runCli` (cli.dart 315). The new firestore tests themselves failed to compile first (`WarningLevel`, `issues`, `categoryFromMatchId`, `parsed` undefined) — expected, new API.
- GREEN: `dart format .` (no changes), `dart analyze --fatal-infos` → No issues found, `dart test` → 64 tests pass (22 CLI + 42 firestore).

### New / changed tests
CLI: Error in a handler → exit 1, no `#0`. Firestore: lowercase match protest (unit and through `readExport`); case-insensitive qualification protest; category/match-id mismatch → warning, id wins; `orta_azia_*` id; unknown protest category → issue; `categoryFromMatchId`; unknown stage → issue; unknown category + discipline on a current athlete → issues, no throw (unit and through `readExport`); JSON type error in an enum field still fatal; archive result with unknown discipline → warning, no throw, and archive result with a type error → kept raw, `parsed == null`; permission-denied on `athletes/*/results` → warning naming firestore.rules; mixed error kinds and `archives/*/results` permission-denied stay fatal; malformed manifest values (project, created_at, collection error, error_kinds) → ManifestException; manifest keys `../x.json`, `a/b.json`, `a\b.json`, `..` → ManifestException; null round value → info warning. Changed: the old "bad enums are errors" test now expects an issue; the old subcollection-failure test uses mixed kinds.

### Notes
- `FieldReader.enumValue` now returns `T?` (required = present and a string; unknown = issue). Later tasks must handle null enum fields (the issues list says why).
- The protest category mismatch warning text contains the raw category and the canonical one only, no ids beyond the protest path.
