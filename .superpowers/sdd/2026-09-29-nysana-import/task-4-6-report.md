# Tasks 4, 5 and 6 report: synthetic export, precheck, protocols

Status: DONE_WITH_CONCERNS (the concerns are about format assumptions, listed at the end).

Commits on `feat/import` (not pushed). Each ends with the trailer from the dispatch (`Co-Authored-By: Claude Opus 5.5 ...` and the `Claude-Session` line):
- `ed47296` feat(atyrau): deterministic synthetic export
- `decbd82` feat(atyrau): precheck with owner decisions
- `7a4d736` feat(atyrau): protocol template and two-copy reconciliation

Before each commit, in `tools/atyrau`: `dart format` (no changes), `dart analyze --fatal-infos` (No issues found) and `dart test` all passed. Test counts: 91 after Task 4, 118 after Task 5, 142 after Task 6. The old app was read as code only (`tools/backup_firestore.mjs`, `tools/generate_bracket.mjs` minus its login lines, `lib/utils/*.dart`, the duel, scoring, registration and protest screens). No data files were opened. `/home/user/nysana` was not touched.

## Task 4: `lib/src/synth.dart`, `test/synth_test.dart`

**API.**
- `synth(seed)` returns a `SynthBundle` with `exportFiles`, `protocolsA`, `protocolsB` and `manifest`.
- `writeTo(dir)` writes this layout:
  - `export/`: the 11 files plus `manifest.json`
  - `protocols/copy_a/`
  - `protocols/copy_b/`
  - `synth_manifest.json`
- `atyrau synth --seed N --out DIR` is wired through `lib/src/commands.dart` and `bin/atyrau.dart`.
- There is a `SynthRandom` generator (mulberry32, platform-independent), so `dart:math` is not used.

**Exact export format.** The export matches what `backup_firestore.mjs --full` writes:
- **JSON:** `jsStringify` reproduces `JSON.stringify(v, null, 2)`, including JS key order: array-index keys first in ascending order, then the rest in insertion order.
- **Documents:** document ids are sorted. Fields are in code-unit order. Timestamps are `{seconds, nanoseconds, type: 'firestore/timestamp/1.0'}`.
- **Manifest:** key order is `project, created_at, mode, collections, subcollections, files`, with collections in `FULL_COLLECTIONS` order. Subcollections carry `documents, parents_scanned, parents_with_documents, errors, error_kinds`. Each file hash is the SHA-256 of the written text, with no trailing newline.
- `readExport` verifies the result (tested).

**Content.**
- 3 disciplines × 2 categories.
- 38 registered athletes per category, with a few who skip a discipline, plus 2 late registrants in Mens.
- Athlete names are pseudonyms (`Synth M07 Karabek`), judges are `judgeNN@example.test`, and countries are fictional (6 delegations).
- Targets use the `12A` form, with women starting at target 13.
- Qualification is stored as one integer per end: `puta_rounds r1..r7`, `jamby_rounds round_1..5`, `qalqan_rounds round_1..7`, plus the flags the old screens write.
- The ranking uses the old app's comparator: total, then shoot-off, then countback, then name.
- Each bracket has 32 athletes. Seeding uses `pairSeeds32`. Promotion follows `computePromotion`. Later-stage documents are created by promotion, so they have no `matchId`, `stage` or `category`.
- Only finals are judged shot by shot (`arrowsByRound`), as in the old app.

**Planted cases.** Each one is listed in `synth_manifest.json` under `cases`:
- `tie_within_top_n`
  - The planted tie is Puta Mens, ranks 5–6, marked `planted: true`.
  - Natural ties are listed too. They occur only in Jamby, whose maximum is 25 points; Puta and Qalqan draw distinct top-32 totals.
- `boundary_shootoff`: Qalqan Womens, ranks 32 and 33, with distinct `shootOffScore_qalqan` values.
- `end_total_input`: qualification is stored as end totals.
- `winner_without_score`: `jamby_mens_1_16_5`. It is also `time_inferred`, because it has no audit fields.
- `protest_resolved` ×2, both without an outcome:
  - a qualification protest with category `Mens`;
  - a match protest with category `womens` stored in lowercase (the C1 case).
- `shot_invalid_value`: puta_mens final, round 1, athlete 1 has a `2`. The sum is unchanged.
- `shots_sum_mismatch`: qalqan_mens final, round 2, athlete 2.
- `reopened_stale_arrows`: puta_womens final has `reopenedAt`, round 2 was re-entered by total, and the old arrows remain.
- `final_not_played`: jamby_womens final is pending; the third-place match was played.
- `test_archive`: `Tournament_28_8_1530` holds 4 `isTestData` results.
- `unknown_value_archive`: `category: Juniors` in an archived result.
- `unknown_value_current_athlete`: `disciplines` contains `Kishi Fetih`. This athlete is kept out of every bracket, so snapshots do not repeat the issue.
- `denied_subcollection`: `athletes/*/results` has `errors` equal to the number of athletes and `error_kinds: ['permission-denied']`, with an empty file.
- Extra cases for later tasks:
  - `qualification_total_mismatch` (Jamby, stored total = ends sum − 1, placed last);
  - `legacy_target_assignment` (Qalqan target only in `targetAssignment`);
  - `protocol_transcription_error` (both copies differ from Firestore in a bracket round, for Task 9);
  - `protocol_copy_discrepancy` (one cell differs between copy A and copy B).

**Tests (27).**
- The same seed gives byte-identical files; a different seed gives a different export.
- Seeds 0–11 all build and read, and the planted cases hold for each.
- The manifest has the right shape.
- `readExport` finds only the planted issue, and its only non-info warning is the archive one.
- Structure: 6 brackets × 32 matches, pairSeeds32, promotion and consistent winners.
- Every planted case is checked against the parsed export.
- Protocols: same rows in another order, only one differing cell, no names.
- `jsStringify` key order.
- The `synth` command itself.

## Task 5: `lib/src/precheck.dart`, `test/precheck_test.dart`

**Checks.** Core spec §7.2 plus the rulings:

*Qualification (`qualificationItems`):*
- `end_count`: missing ends, or ends outside 1..N, for 7/7/5 ends.
- `end_range`: an end outside 0..9 (Jamby 0..5).
- `total_mismatch`: the ends do not sum to the stored `total_x`.
- `unregistered_results`: results in a discipline the athlete is not registered for.
- `qual_shootoff`: a shoot-off value that separates no tie, or that another tied athlete also has.
- `test_athlete`: an athlete marked `isTestData`.
- Info only: `orta_azia` and `legacy_shootoff`.

*Format:* one `format_param/qualification_input/<Discipline>` item per discipline, with proposed decision `format_param` ("import qualification with input end_total").

*Duels (`duelItems`):*
- `shots_value`: `arrowsByRound` contains something other than 0/1.
- `shots_length`: not 9/9/5 arrows.
- `shots_sum`: the arrows do not sum to the current `roundScores` value.
- Stale arrows are `stale_arrows` at info level. This covers a round with no current score, and a reopened match whose arrows disagree with the re-entered round.
- `round_count`, `round_range`, `rounds_missing` (a finished match with fewer than 3 rounds) and `score_sum` (`score1/2` against the rounds).
- `winner` is flagged when:
  - there is no winner, or the winner is not one of the two athletes;
  - the score decided the match but the lower athlete won, or a shoot-off is stored anyway;
  - the score is tied and the shoot-off is missing, equal, or contradicts the winner.
- Info only:
  - `winner_without_score`;
  - `match_not_played` (a final or third-place match with no rounds);
  - `live_round` (a live round left in a document).
- `match_unfinished` (decision needed): any other pending or in-progress match.

*Protests:*
- Every resolved protest is a `protest_outcome` item. It is resolved only by `protest_outcomes: {<protest id>: upheld|rejected}`.
- A pending protest is a `protest_pending` item and needs a decision.

*Reader output:*
- Every `ExportIssue` is an `unknown_value` item and needs a decision.
- Warnings:
  - `WarningLevel.info`, or anything under `archives/` (archives are never imported), is info.
  - Any other warning needs a decision.
- Each archive gets an `archive` info item.

**Ids.** Every id is stable and has the form `<kind>/<document path>[/<detail>]`, for example `shots_sum/matches/qalqan_mens_final_1/round_2/athlete_2`. Issue and warning ids end in 8 hex characters of the SHA-256 of the raw value or message. Items come in a fixed order (sorted by document id).

**Decisions (`PrecheckDecisions.parse`, strict).**
- `decisions: {id: data_error|format_param|fix}` or `{id: {decision, note}}`.
- `protest_outcomes: {id: upheld|rejected}`.
- An unknown key or value, or invalid YAML, is a `DecisionsFormatException`, which exits 1.
- Decisions or outcomes that match no item are listed in the report and do not block.
- Exit codes: 2 while any decision item or resolved protest lacks an answer, 0 otherwise, 1 for a broken export or decisions file.

**Report (`renderReport`).** It contains no names, only ids, numbers and enum values:
- the manifest line (file count, SHA-256, documents per collection);
- the status;
- the items that need a decision, with the proposed decision;
- the protests that need an outcome;
- decided items (a note is shown only as "with a note");
- info items;
- stale decisions;
- a YAML template. Every template line is **commented out**, so pasting it unreviewed decides nothing (a test checks this).

**CLI.** `precheck` gained `--decisions` (default `precheck_decisions.yaml`; a missing file means no decisions yet).

**Reader follow-up (re-review item 1).** `reader.dart` now emits the permission-denied downgrade of `athletes/*/results` with `warnings.info(...)`. The firestore test asserts the info level.

**On the synthetic export (seed 1).**
- 7 items need a decision:
  - 3 `format_param` items;
  - `total_mismatch`, `shots_value`, `shots_sum`;
  - `unknown_value` for `Kishi Fetih`.
- 2 protest outcomes are needed.
- 6 info items:
  - the winner without a score;
  - the final not played;
  - the stale arrows;
  - the denied subcollection;
  - the archive's unknown value;
  - the archive.
- The tests assert these sets exactly.

**Tests (26).**
- On the synthetic export:
  - precheck finds exactly the planted decision items, protest items and info items;
  - the report contains every id and no athlete name, judge email, protest name or note;
  - the ids are the same across two runs.
- Through the command:
  - exit 2 with a report and template, and the pasted template is empty;
  - exit 0 with a complete decisions file;
  - exit 2 when one protest outcome is missing;
  - exit 1 for a broken export.
- Decisions parsing: both forms, plus 6 kinds of rejected input.
- Stale decisions are listed and do not block.
- Unit tests for each duel check and each qualification check.

## Task 6: `templates/*.csv`, `lib/src/protocols.dart`, `test/protocols_test.dart`

**Templates (header only, keys only).**
- `protocol_qualification.csv`: `discipline,category,target,position,end_1..end_7,total,place`.
- `protocol_bracket.csv`: `discipline,category,stage,match,slot,target,position,round_1..round_3,shoot_off,total,winner,place`.
  - The row key is `discipline/category/stage/match/slot`.
  - `target` and `position` name the athlete in that slot and must not be empty.
  - `place` is filled only on final and third-place rows.

**`parseProtocol(kind, text, source:)` (strict).** Each of these is a `ProtocolFormatException` naming `source:line`:
- an unknown, duplicate or missing column;
- a wrong number of cells;
- an empty key (including target and position);
- a non-numeric value;
- an unknown discipline, category or stage;
- a slot other than 1/2, a winner other than 0/1, a position that is not one letter A–Z, a target or match number of 0;
- an unterminated quote;
- the same key twice (the message names the earlier line).

Accepted and normalised input:
- columns in any order;
- a leading BOM, CRLF line endings, quoted cells, blank lines;
- cells are trimmed, and numbers are normalised (`07` becomes `7`).

**`reconcile(copyA, copyB)`.**
- Rows are matched by key, so row order does not matter.
- Rows with identical values go to `matched`, in canonical order: disciplines Puta, Jamby, Qalqan; category; stage; numbers compared numerically.
- Every other row becomes a `ProtocolDiscrepancy` with the key, `lineA`/`lineB` (null when a copy lacks the row) and the differing columns with both values.
- `protocolCsv` writes the expected files.
- `renderReconcileReport` prints keys and values only.

**New CLI command** `atyrau reconcile <copyA> <copyB> [--out acceptance/atyrau/expected] [--report reconcile_report.md]`.
- It writes both expected files and the report.
- Exit 0 when the copies agree, 2 when they disagree, 1 for a malformed copy (the message names file and line).
- On the synthetic copies: 219 qualification rows and 384 bracket rows go to expected, and the single planted qualification row is reported with its line in each copy.

The column definitions moved from `synth.dart` to `ProtocolKind` in this commit. The synthetic output is unchanged.

**Tests (21 + 3 CLI).**
- The templates equal the columns, and parsing a template gives no rows.
- Every strict-parse error case, with its line number.
- Normalisation, BOM, CRLF and quoted cells.
- Matching copies (rows reversed) give the full expected set.
- The planted difference is reported (not in expected), and the line numbers point at that row in each copy.
- `reconcile(A,B)` and `reconcile(B,A)` give the same expected output.
- A row present in only one copy is reported.
- The command: exit 2 and a canonical expected file that parses back to the same text; exit 0 for identical copies; exit 1 naming `protocol_bracket.csv:5`.

## TDD evidence
- **Task 4, RED:** `dart test test/synth_test.dart` gave `Failed to load ... Error when reading 'lib/src/synth.dart': No such file or directory` (expected: the implementation did not exist yet). GREEN: `+25: All tests passed!` Then I added the multi-seed and command tests and got `+91` for the whole suite.
- **Task 5, reader:** RED after adding `expect(w.level, WarningLevel.info)`: `Expected: WarningLevel.info, Actual: WarningLevel.warning` (expected, since the reader still used `add`). GREEN: `+91`.
- **Task 5, precheck:** RED gave `Error when reading 'lib/src/precheck.dart'`. The first GREEN attempt failed to compile (YAML map type promotion inside a closure; a test cast). After fixing: `+118: All tests passed!`
- **Task 6, RED:** `Error when reading 'lib/src/protocols.dart'`. GREEN: `+139`, then `+142` with the CLI tests.

## Deviations from the briefs (and why)
1. **Layout.** `synth --out` writes `export/`, `protocols/copy_{a,b}/` and `synth_manifest.json`. The manifest sits outside the export so the export directory is exactly what the real script writes. No `fixtures/` are stored: everything is generated in tests.
2. **New CLI surface.**
   - `lib/src/commands.dart` holds the handler map, and `bin/atyrau.dart` passes it (the binary had no handlers before).
   - `precheck --decisions` names the decisions file.
   - New command `reconcile`. Spec §4 does not list it, but the owner needs a way to run the two-copy check. I changed nothing else in the CLI.
3. **Reader changed** to emit the denied-subcollection warning at info level. Re-review item 1 allowed either this or classifying it in precheck.
4. **Extra planted cases** beyond the brief (qualification total mismatch, legacy `targetAssignment`, `time_inferred`, the protocol transcription error in both copies), because Tasks 7–9 need them.
5. **Extra precheck checks** beyond the literal §7.2 list: `rounds_missing`, `score_sum`, `unregistered_results`, `test_athlete` (Task 2–3 concern 5), `qual_shootoff`, `match_unfinished`, `protest_pending`, and the `live_round`/`orta_azia`/`legacy_shootoff` info items. All of them stay silent on the synthetic export except where cases were planted.
6. **Plain warnings** from the reader need a decision, except under `archives/`, which are info because archives are never imported.

## Self-review notes
- Report text is built only from ids, numbers, enum wire values and reader messages. Reader messages contain field names and raw enum values, never names. Tests check the precheck report against every athlete name, judge email, protest name and note.
- Determinism: no clock, no `dart:math`, and every collection is iterated in a sorted or fixed order.
- In the synthetic export, the Jamby maximum of 25 makes ties within the top 32 frequent (18 groups for seed 1). This is realistic, but Task 8 will create a `tie.resolved(protocol)` event for each group.

## Concerns
1. **Protocol format is my design.** I have never seen a real protocol. I made choices that the owner may want to change before transcription starts:
   - the target is split into `target` + `position` (`12A` becomes `12`, `A`);
   - top-32 places are sequential in protocol order, and below the cut equal totals share a place;
   - bracket `place` appears only on final and third-place rows;
   - for an unplayed final, the finalists are 2/2 and the third-place match gives 4/5, following spec 5c literally.
2. **Firestore field order in real exports is unknown.** The synthetic export uses code-unit order. It does not matter for reading, because hashes are over the bytes as written. The timestamp JSON form is the same assumption as in Task 3.
3. **Duel shoot-off values** in the synthetic export are 0/1. The old app only compares `shootOff1` and `shootOff2` as numbers.
4. **Raw unknown enum values** (e.g. `Kishi Fetih`, `Juniors`) appear in the precheck report. They are enum strings, but in principle a person could have typed free text into such a field.

## Fix round 1

Status: DONE. One commit, `e2bdbb2 fix(atyrau): mask unknown values, strict protocol cells, transcription guide`, with the Opus 5.5 trailer and the session line. Not pushed.

Checks, run in `tools/atyrau`:
- `dart format --output=none --set-exit-if-changed .`: 0 changed.
- `dart analyze --fatal-infos`: No issues found.
- `dart test`: **154 tests pass**.

### I1: masking unknown values
- **Mask format.** `maskValue(raw)` in `firestore/model.dart` produces `value #<hash8> (N chars)`. The hash is the same one the item ids already used, so no id changed.
- **Where values are now masked.** Everywhere a reader message carried a raw value:
  - `FieldReader.unknownValue` (the `ExportIssue.message`);
  - the protest category-mismatch warning;
  - archive warnings (`archived athlete: field …`).
- **Raw values kept in memory only.** `ExportIssue.rawValue` is unchanged. New `ExportWarning.rawValue`. Neither is printed.
- **Report.** `precheck_report.md` builds its messages from these masked messages, so the report never contains a raw value.
- **`precheck --reveal-values`.** `revealValues` writes `mask = "raw" (path, field)` lines to **stderr only**. It never writes to the report or to stdout.
- **Handler signature.** `CommandHandler` now also receives the `err` sink, which is how the reveal lines reach stderr. `runCli` passes it; all handlers and cli tests were updated.
- **Test.** `precheck_test`: "a name-like unknown value never reaches the report".
  - Plants `Surname, Name` as the `category` of a current athlete and of an archived result, rewriting the file and its manifest hash.
  - Asserts the report and stdout do not contain `Surname`, and that the report contains the mask.
  - With `--reveal-values`, asserts stderr has the raw value and the mask, while the report and stdout still do not.
- **Test updates.** Firestore and synth tests now expect the masked form and check that the raw value is kept only in `rawValue`. New unit test for the mask format.
- **RED, behavioural.** I first added the API without masking. `dart test` then gave **5 failures**, for example:
  - `Expected: not contains 'Surname' / Actual: 'unknown value "Surname, Name" (expected one of Mens, Womens)'`
  - `Actual: 'archived athlete: field category: unknown value "Juniors" …' does not contain 'value #26a91a3c (7 chars)'`
  - the same failure for the report file and for the `azia` protest mismatch.
- **GREEN:** `+144: All tests passed!`

### I2: strict protocol cells
- **`-` token.** An empty cell is now an error: `empty cell in column "X" (write "-" when the protocol shows no value)`. `-` (`noValue`) is the explicit "no value". Key columns cannot be `-`, and neither can the bracket `target`.
- **Checks within one row (`_checkRow`), each naming its line:**
  - Jamby `end_6`/`end_7` must be `-`;
  - a filled `total` must equal the sum of the discipline's ends or the 3 rounds; the check is skipped if any of them is `-`;
  - bracket `place` is only allowed on `final`/`third` rows;
  - `BYE` in `target` if and only if `position` is `-`.
- **Checks across the rows of a match (`_checkMatches`):**
  - both slots must be present (`match has no slot N row`);
  - a played match (any winner or total shown) needs exactly one `1` and one `0`; the error is on the later line and cites both.
- **Qualification column `shootoff`.** Added, holding the printed string (`1+33`, digits joined by `+`) or `-`.
- **Tests.** The strict-parsing group was rewritten for the new format (21 tests), and the reconcile and command tests were adapted.
- **RED:** after the test changes, `dart test test/protocols_test.dart test/synth_test.dart` gave **24 failures**:
  - every strict-parsing test (new `shootoff` column, `-`, the new rules);
  - reconcile and command tests (`unreconciled.csv`, the `columns` list);
  - synth protocol tests (header, `values_a/values_b`).
- **GREEN:** `+151: All tests passed!`

### I3: transcription guide
- **`templates/README.md`**, marked "Draft — to be confirmed by the owner against one real protocol page before transcription starts". It covers:
  - general rules: keys only, every cell filled, copy what is printed;
  - bracket target/position: look the name up in the qualification protocol;
  - match numbering: top to bottom within each stage as printed; `final`/`third` are match 1;
  - slot 1 is the upper name;
  - qualification place: exactly as printed, or `-`;
  - the `shootoff` column holds the printed string, or `-`;
  - ends: `-` when only totals are shown;
  - byes: `BYE` / `-` (M5);
  - the list of checks the tool runs.
- **Synth follows the guide:**
  - qualification places are 1..n as printed; the invented shared-place rule is gone;
  - every empty cell is now `-`;
  - `shootoff` carries the boundary priority or `-`;
  - non-final `place` is `-`.
- **Planted copy discrepancy changed.** It is now a transposition of two different end values in one copy-B row (columns `end_2;end_4` for seed 1). The old version (one mistyped end) would now fail the sum check. The manifest records `columns`, `values_a` and `values_b`.

### Minors
- **M1.**
  - `evaluate` rejects `format_param` on any item that is not a `format_param` item, with a `DecisionsFormatException` naming the id; the command exits 1.
  - stdout prints `precheck: N decision(s) match no item`.
  - Both are tested through the command.
- **M2.** The report template notes that `warning/<path>/<hash>` ids hash the warning text, and that `format_param` is accepted only on `format_param/...` items.
- **M3.** The CSV parser rejects a quote that does not enclose a whole cell (`Pu"ta`, `"Puta"x`) with `a quote inside cell N`. Numbers longer than 4 digits give `too long`. Both errors name the line; tested.
- **M4.** `reconcile` also writes `<out>/unreconciled.csv` with the columns `file,key,line_a,line_b,columns`. It holds keys, line numbers (`-` when a copy lacks the row) and column names, no values. Tested.
- **M6.** New `cutItems` produces an info item `cut_tie/qualification_cut/<Discipline>/<Category>` when the totals at ranks size and size+1 are equal and nobody in that total group has a shoot-off value. The size comes from `bracket_config`, else 32. The message says the old app ordered by countback, then name, which is a known_corrections category. Unit-tested: the tie case, the case with shoot-offs, no tie, and no cut. On the synthetic export it produces nothing, because its only tie at the cut has shoot-offs, so the planted item sets are unchanged.

### Notes
- Precheck on the synthetic export: the report contains no `Kishi` or `Juniors`. With `--reveal-values`, stderr lists both values with their masks.
- `reconcile` on the synthetic copies: 219 + 384 rows go to expected; `unreconciled.csv` holds one row, `Puta/Womens/15/A,48,55,end_2;end_4`.
- **API change for later tasks.** Command handlers now take `(args, out, err)`.
