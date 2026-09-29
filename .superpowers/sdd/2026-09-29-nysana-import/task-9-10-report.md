# Tasks 9 and 10 report: recompute and three-source compare; one-command run, runbook, CI

**Status: DONE_WITH_CONCERNS.** Everything the briefs and the carried notes ask for is implemented, tested and committed. The concerns are listed at the end: the 5c final places, the synthetic bye's shape, and the extended categories.

## Commits (feat/import, not pushed)

Every commit ends with the Opus 5.5 trailer and the session line from the dispatch.

| Commit | Subject |
|---|---|
| `ece96ad` | feat(atyrau): one shoot-off rule for the protocols; byes end to end |
| `3484962` | feat(atyrau): recompute and three-source compare (Task 9) |
| `b432198` | feat(atyrau): one-command run, runbook and CI (Task 10) |

## What I implemented

### 1. The Tasks 4–6 re-review items (first commit)

**The shoot-off rule.** One rule now covers both protocol files. `1+33` means `total` = 33 and `shootoff` = `1+33`.
- The bracket column `shoot_off` is renamed to `shootoff`, in the template, in `ProtocolKind` and in synth. This gives one column name in both files.
- The cell is the shoot-off followed by the total, joined by `+`. There must be at least two parts.
- Strict parsing checks that the last part equals `total`. When `total` is `-` while a shoot-off is filled, the file and line are named.
- `printedShootoffScore(row)` in `protocols.dart` sums the parts before the total: `1+33` gives 1, `9+1+33` gives 10.
- It replaces the provisional `shootoffTotalOf` from Tasks 7–8 in `events.dart`. The old unit tests of that function are replaced by protocol tests.

**Transcription guide (`templates/README.md`).**
- A "Shoot-offs (one rule for both files)" section.
- `winner` wording: on the `final` and `third` rows it is the athlete who won that match.
- A bye has `-` in every score cell.
- The bracket checks list now includes the shoot-off check.

**Synth.**
- The printed shoot-offs follow the rule, in the qualification (`<priority>+<total>`) and in the bracket (`<shootOff>+<score>`).
- The planted transcription error keeps its shoot-off cell consistent with the changed total.

**The bye, planted end to end.**
- Jamby Womens now has 30 entrants, so seeds 1 and 2 have a bye (planted case `bracket_bye`).
- `jamby_womens_1_16_1` has an empty slot 2 and `…_1_16_16` an empty slot 1. These documents have no athlete fields, status `finished`, the present athlete as winner and no scores.
- The protocols print `BYE,-` with `-` scores and winner `0`.
- Precheck reports it as an info item `bye`. A bye with scores is a `winner` finding.
- The import sends nothing for a bye (the core decides it from the seeds) and lists it under "Byes".
- `compare` checks the pair, the winner and the bracket size. `bye` agrees in all three sources.

### 2. Task 9

**`recompute` (`recompute.dart`).** This extends the Tasks 7–8 helper; nothing is duplicated.
- `InProcessWorker` keeps its `PgStore` and, when it holds the lease, also a `RecomputeQueue` (same epoch).
- `drain()` mirrors the worker's main loop:
  - first, `requeueRunningJobs` and `checkCoreVersion` for every tournament with a cursor;
  - then passes of `iterate()` plus one `recomputeStep(budget)`;
  - it stops when the queue has no `queued`/`running` job and `tournamentsWithWork()` is empty (cursor at the horizon).
- If another worker holds the lease, it waits for that one.
- `atyrau recompute --db` returns exit 1 when any recompute job is `failed`.

**`known_corrections.yaml` (`corrections.dart`).**
- Each entry has `id`, `category`, `what`, `why`, `approved_by` and `items`: the exact compare item ids.
- Parsing is strict: every field is required and non-empty; unknown keys and categories are refused; an item may belong to only one entry, and an id may be used only once.
- Categories:
  - the three of §7.6: `tie_order_protocol`, `boundary_order_firestore`, `legacy_rule`;
  - `protocol_edit`: the §7.6 verdict "ручная правка протокола или ошибка переноса", confirmed against the PDF;
  - `data_error`: an old-data error decided in precheck.
- `correctionsYaml` writes the same format back (round trip tested).

**`compare` (`compare.dart`).** The core values are read as `nysana_worker` in a read-only session from `proj_standing`, `match` + `proj_match` (state rounds and totals, winner), the shoot-off `result_unit` + `proj_unit_score`, and `proj_final_ranking`.
- Athletes are keyed by target and position (`12A`), else by document id. Names are never used.

Items per programme:

| Item | Core | Firestore | Protocol |
|---|---|---|---|
| `qualification/<D>/<C>/<tp>/place` | rank | place in the old order (`compareOld`) | place |
| `qualification/<D>/<C>/<tp>/total` | total | stored total | total |
| `bracket/<D>/<C>/size` | 2 × round-1 matches | `bracket_config.size` | 2 × matches of the first printed stage |
| `bracket/<D>/<C>/<stage>/<n>/slot<k>/athlete` | the slot's entry | the slot's athlete | the slot's row |
| `…/round_1..3`, `…/shootoff`, `…/total`, `…/winner` | from the core's match | from the old match | from the row |
| `…/place` (final and third) | final ranking | old match (1–2 / 3–4) | printed place |

- `athlete` is `bye` for an empty first-round slot.
- Matches are the union from all three sources, so a match missing from one source still shows up.

Classification follows the §7.6 table:
- `agree`;
- `core_bug`: core ≠ Firestore = protocol;
- `protocol_edit`: core = Firestore ≠ protocol;
- `firestore_error`: core = protocol ≠ Firestore. This combination is not in the table; it is added (deviation 1);
- `manual`: all three differ, or core ≠ Firestore when there is no protocol row.

Nothing passes by being skipped:
- An entry or match slot with no protocol row is a `coverage` item (`…/row`).
- A protocol row that matches nothing imported is a `coverage` item (`…/unmatched`).
- Every row of `<expected>/unreconciled.csv` is an `unreconciled` item that no correction can describe.
- The report notes when `unreconciled.csv` is absent.
- The exit code is 2 when any discrepancy is undescribed.

`compare_report.md` contains:
- the counts and a coverage section;
- the undescribed discrepancies, as a table of item, the three values and the verdict;
- the described discrepancies, with the entry id and category;
- correction items that match nothing;
- a verdict legend.

It holds ids, numbers and codes only. The corrections' free text (what, why, approved_by) is never printed.

**CLI.**
- `compare` gains `--slug`.
- `recompute` and `compare` are registered in `commandHandlers`, with the `(args, out, err)` signature.

**Synth (for the synthetic run).**
- It writes `protocols/copy_b_checked/`: copy B with the planted transposition corrected, so A reconciled with it leaves `unreconciled.csv` empty.
- It writes `precheck_decisions.yaml`: the synthetic owner. `syntheticDecisionsYaml` moved there from the IT test.
- It writes `known_corrections.yaml`, built from the planted data. It has four entries:
  - `countback-below-the-cut` (`legacy_rule`): the places of equal totals below the cut;
  - `jamby-mens-stored-total` (`data_error`);
  - `puta-womens-1-8-transcription` (`protocol_edit`);
  - `jamby-womens-final-not-held` (`protocol_edit`).

**On synthetic seed 1:** 3146 items, 10 discrepancies, all described, exit 0.
- Countback: 3 items, verdict `core_bug`.
- Transcription error: round and total, verdict `protocol_edit`.
- M40 total: `firestore_error`.
- Unplayed Jamby Womens final: 2 items `protocol_edit` and 2 items `manual` (see Concern 1).
- The byes, the bracket sizes and all other items agree.

**Carried from Tasks 7–8.** The IT test "a stage is certified only when…" is now self-contained. It first imports its own small fixture export (3 + 3 Puta athletes, no matches or protests) and takes the unit and two spare `stage.started` events from that fixture.

### 3. Task 10

**`run` (`run.dart`).** `run --export --expected [--decisions] [--corrections] [--registry] [--operator] [--slug] [--out] [--reset] [--supabase-dir]`.
- The steps run in order, precheck → import → recompute → compare, and the run stops at the first non-zero exit, returning that step's code.
- The four reports go to `--out`. The registry file defaults to `<out>/registry_decisions.yaml`.

Safety:
- The database URL must be local (127.0.0.1, localhost or ::1); otherwise the run returns exit 1.
- `--reset` runs `npx supabase db reset` in the nearest directory above that holds `supabase/config.toml`, or in `--supabase-dir`.
- Without `--reset`, the run refuses a database that holds another tournament, because the worker folds every tournament.

The operator:
- Without `--operator`, the run creates (idempotently) the local operator. This is an `auth.users` row plus a `person` coded `OPERATOR` with no name, plus an `app_user` with deterministic v5 ids.
- With `--operator`, that id is used as given.

The steps are injectable (`RunSteps`) for the unit tests.

**README (`tools/atyrau/README.md`).** New sections for Import, Recompute, Compare (item table, verdicts, the corrections format and categories) and Run. The owner's runbook covers:
- prerequisites, with a clean local stack only (never shared or production, and why);
- the export with `backup_firestore.mjs --full`;
- `7z a -p -mhe=on`, or `tar | age -p`, then deleting the plain folder;
- the two-copy reconcile until `unreconciled.csv` is empty;
- decrypting into `mktemp -d`;
- `run --reset` with all the paths;
- the operator: the default local one, or a specific `app_user` linked to a `person`, with SQL and a run without `--reset`;
- decisions on each report;
- repeating until exit 0, then the owner approves the file;
- clean-up (update the archive, `rm -rf "$WORK"`, `git status`);
- pseudonyms: the table "pseudonym → person" (the export plus `registry_decisions.yaml`) lives only in the archive;
- switching `import_mode` off only after acceptance, with the SQL and the reason (a repeat would answer `legacy_source_mismatch`);
- then Task 11 (the preset freeze).

**Root `README.md`.** A section for subproject 5 in Russian: the command table, a summary of the runbook, the checks and CI.

**CI (`.github/workflows/atyrau.yml`).** A new job, `run_synthetic`, modelled on `db.yml`: node and `npm ci`, Dart, the Docker image cache, and `supabase start`. It then runs `synth --seed 1`, `reconcile copy_a copy_b_checked`, and `run --reset …` with the synthetic decisions and corrections; the run must exit 0. The synthetic reports are uploaded as an artifact. The IT tests (including the new `compare_test.dart`) still run in `db.yml`.

## Tests and results

Environment: after `npx supabase db reset` in `/home/user/nysana-import`.

- **tools/atyrau.**
  - `dart format --set-exit-if-changed`: 0 changed.
  - `dart analyze --fatal-infos`: no issues.
  - `dart test -x it`: **+203 passed**.
  - `dart test -t it`: **+11 passed** (2 structure, 4 events, 5 compare), 2 min 25 s.
- **pgTAP.** `npx supabase test db` → **Files=30, Tests=937, Result: PASS**.
- **Real end-to-end run.** From `tools/atyrau`, run on seed 1: `synth` → `reconcile copy_a copy_b_checked` → `run --reset …`.
  - All four steps exit 0; compare reports 3146 items, 10 discrepancies, 0 undescribed.
  - A repeat without `--reset` also exits 0, and the import report shows `duplicate 7782` only.
- **Untouched packages.** `packages/core` and `server/worker` were not changed, so their suites were not re-run. The worker's `RecomputeQueue` is only used, not modified.

New tests:

- **`test/compare_test.dart`, 17 unit tests.** No database: a "core like Firestore" is built from the synthetic export. They cover:
  - every combination of the §7.6 table;
  - the planted transcription error → `protocol_edit`, and M40 → `firestore_error`;
  - the synthetic corrections describe everything (exit 0);
  - byes and bracket size agree;
  - a correction removed → exit 2 with its report line;
  - coverage `row` / `unmatched`;
  - unreconciled rows are never describable;
  - the `unreconciled.csv` parser;
  - corrections round trip, plus 9 rejection cases.
- **`test/it/compare_test.dart`, 5 IT tests.** The chain is import → `recompute` (CLI) → `compare` (CLI):
  - a second recompute leaves no work: no event above any cursor, no queued job;
  - the synthetic corrections give exit 0, with every entry used and no names in the report;
  - without `jamby-mens-stored-total`: exit 2, and the undescribed table has the `firestore_error` line with the values;
  - without the transcription entry: the planted error is `protocol_edit` (the line and the legend);
  - reconciled with copy B (not checked): exit 2, the `unreconciled/…` line and the `…/row` coverage line.
- **`test/run_test.dart`, 10 unit tests.**
  - The order, and the paths passed to each step.
  - A stop at each failing step, with its exit code.
  - A failed reset stops the run.
  - A non-local URL is refused.
  - Other tournaments are refused.
  - `--operator` is used as given.
  - `findSupabaseProject`, and the command is registered.
- **Other unit tests.**
  - `protocols_test`: the shoot-off rule, in both files and its errors.
  - `synth_test`: the bye (documents, promotion, BYE rows); shoot-off cells; the new files in the layout; `copy_b_checked` reconciles clean for seeds 0–5 and the corrections parse.
  - `precheck_test`: a bye is info, a bye with scores is a finding; the synthetic decisions decide everything.
  - `cli_test`: the compare `--slug`, and the new run options.

## TDD evidence

- **Carried IT fix, RED.** The committed version of "a stage is certified only when…" was run alone on a fresh reset, from a temporary copy that was deleted afterwards. It failed with `Bad state: No element` at `.single`: it depended on another test's tournament. **GREEN:** the new version passes alone on a fresh reset (`+1: All tests passed`, 35 s).
- **Compare, RED by mutation.** In `compare.dart` I (a) let corrections describe unreconciled rows and (b) disabled the no-protocol-row branch of `classify`. Three tests failed:
  - the §7.6 table: `Expected: Verdict.agree, Actual: Verdict.protocolEdit`;
  - coverage (the missing-row item was not classified as expected);
  - unreconciled: `Expected: <2> Actual: <0>`.

  **GREEN** after restoring the file: `+17`.
- **The run, a real RED.** The first real `run --reset` failed at the operator step with `Contains superfluous variables: p` (postgres named parameters). It stopped with exit 1 before import, as designed. **GREEN** after the fix: all four steps exit 0.
- **Shoot-off rule.** After the parser change and before synth followed it, the protocol tests failed on the synthetic copies with `column "shootoff": "2" is not a shoot-off with its total like 1+33`. That was expected; they are GREEN after the synth change.
- Honest note: the compare and run code was written together with its tests. The RED evidence above comes from mutation or from the run's first real failure, not from writing every test strictly first.

## Files changed

- **New.**
  - `tools/atyrau/lib/src/{compare,corrections,run}.dart`
  - `tools/atyrau/test/{compare_test,run_test}.dart`
  - `tools/atyrau/test/it/compare_test.dart`
- **Changed.**
  - `tools/atyrau/lib/src/{cli,commands,protocols,precheck,recompute,synth}.dart`
  - `tools/atyrau/lib/src/import/{events,structure,command}.dart`
  - `tools/atyrau/templates/{README.md,protocol_bracket.csv}`
  - `tools/atyrau/README.md`
  - tests: `cli`, `import`, `precheck`, `protocols`, `synth`, and `it/import_events`
  - `.github/workflows/atyrau.yml`
  - root `README.md`
- **Shared helpers.**
  - `StructureIds.match(...)` is used by both the import and compare; the ids are unchanged, since the key is the same string.
  - `compareOld` is now public, and compare uses it for the Firestore places.

## Deviations

1. **§7.6 table extended.**
   - The fourth combination, core = protocol ≠ Firestore (not in the table), is classified `firestore_error`.
   - With no protocol row, core ≠ Firestore is `manual`.
   - Coverage and unreconciled get their own verdicts.
2. **Categories beyond the three of §7.6.**
   - `protocol_edit` is the table's own verdict for row 3.
   - `data_error` covers an old-data error decided in precheck.
   - Without them, the planted data errors (spec §9: "заложенные ошибки данных описаны в синтетическом known_corrections.yaml") could not be described.
3. **The run takes more inputs.** It needs `--decisions` (precheck and import), `--registry` and `--operator`. The brief lists only `--export --expected`; these are the other inputs the steps need.
4. **A local operator is created.** The run creates it when `--operator` is not given, because a `db reset` would wipe an operator made before the run. The runbook also documents a specific operator: reset by hand, create or link it with SQL, then run without `--reset`.
5. **Unused correction items only warn.** They are listed in the report but do not fail the run. They describe nothing, and a mistyped id still leaves its real discrepancy undescribed, which gives exit 2.
6. **Synth writes more files.** It writes the synthetic decisions and corrections. Both are marked as synthetic, and the corrections carry `approved_by: synthetic data (CI), not an owner approval`.

## Concerns

1. **5c is not reproduced by the core for an imported unplayed final.**
   - The core leaves the final `pending`, so `finalRanking` is null and the programme gets **no** `proj_final_ranking` at all.
   - The legacy import cannot record the finalists' absence: `entry.status_changed` is not a `legacyImportTypes` event.
   - In the synthetic run this is described as `protocol_edit` (the organisers placed 2, 2, 4, 5 by hand).
   - If the owner wants the core's final places for such a programme, a small core or import rule is needed. One option is to allow a legacy "match not held" marker that makes the final void (`double_walkover`). Not done here.
2. **The synthetic bye has a shape the old app cannot produce.**
   - `generate_bracket.mjs` and `_generateBrackets` refuse fewer athletes than `topCount`.
   - A real programme with fewer than 32 athletes would have a **smaller** bracket (16/8/4, `startStage` `1_8`…), while the preset is a fixed 32.
   - `compare` would then show a `bracket/…/size` discrepancy and diverging pairs, and the import would note `bracket_divergence`.
   - The planted bye proves byes run end to end (protocol BYE rows, reconcile, compare, core bye). The real smaller-bracket case needs an owner decision if it occurs at Atyrau.
3. **Per-programme first-stage label.** `compare` assumes the core's bracket of 32, where round 1 is `1_16`.
4. **`recompute` and `run` fold every tournament.** This is now enforced in `run` (local URL only, other tournaments refused without `--reset`) and stated in the runbook. The standalone `recompute` command does not refuse; its help and README warn instead.
5. **Report language.** The owner's runbook is in English, like the rest of the tool README. The root README section in Russian summarises it.

## Self-review

- **No names anywhere.**
  - Reports use targets and positions, ids and numbers.
  - The corrections' free text is never printed.
  - The synthetic corrections contain no `Synth` names (tested for seeds 0–5).
  - The IT asserts that the compare report holds no athlete names.
  - The run's operator person is `OPERATOR` / `atyrau run`.
- **`compare` cannot pass by skipping.**
  - Items are the union of the three sources.
  - A missing source is a value (`(none)`), not a skip.
  - Missing protocol rows, unmatched rows and unreconciled rows are discrepancies.
  - A correction matches exact item ids only, and unreconciled rows cannot be described.
- **No bypass.** No direct writes to `event_log` or projections. `compare` reads in a read-only transaction as `nysana_worker`. The run's only direct writes are the local operator account (`auth.users`, `person`, `app_user`) as the connecting login, on a local database only.
- **Handler signature.** All handlers take `(args, out, err)`.
- **Scratch and other worktrees.** Scratch files went to the session scratchpad only, and one temporary test copy was deleted. Nothing in `/home/user/nysana` was touched. The DB resets affect the shared local stack, as `cloud-environment.md` expects.

---

## Rulings round

**Status: NEEDS_CONTEXT on ruling 1. Rulings 2–4 are DONE.** Nothing is pushed. Each commit carries the Opus 5.5 trailer and the session line.

| Commit | Ruling | Subject |
|---|---|---|
| `0203fa5` | 4 | feat(atyrau): recompute has the run guard (local only, import tournaments or --force) |
| `4e07f71` | 2 | feat(atyrau): a programme's bracket size from bracket_config (format_param) |
| `74ec116` | 3 | docs(import): verdicts and known_corrections categories added to core 7.6 |

### Ruling 1: unplayed final (5c), NEEDS_CONTEXT, nothing changed

The core 5c test is `packages/core/test/ranking/final_ranking_test.dart`, "unplayed final (5c)". It makes the final `void` by marking both finalists absent with `b.statusChanged(id, 'dns')`. The builder in `test/support/event_builder.dart` turns that into the event type **`entry.status_changed`**, with payload `{entry_id, status, reason_code}`.

That type is **not allowed for `legacy_import`**:
- it is not in `legacyImportTypes` (`packages/core/lib/src/validate_event.dart`);
- the catalog v2 row in `supabase/migrations/20260929000700_core_catalog_v2.sql` has `legacy_import_allowed = false`.

No other allowed type makes a match `void`: `match.legacy_result` requires `winner_entry_id`.

As instructed, I did not widen the catalog. The synthetic correction `jamby-womens-final-not-held` stays, and so does precheck's info item `match_not_played`, which reports it.

What is needed:
- a decision to add `entry.status_changed` to `legacyImportTypes`, as a new catalog migration with a regenerated conformance file (the same pattern as `match.completed` in Tasks 7–8);
- then the import sends status `dns` for both finalists on the bracket stage, with `reason_code: legacy_final_not_played`, whenever Firestore shows the final unplayed (no roundScores and no winnerId after the semifinals);
- then I remove the correction.

This path is scoped to the bracket stage. Whether a bracket `dns` also has to keep the finalists' qualification status is a question for the coordinator.

### Ruling 2: bracket size

**Precheck.** A `format_param` item with id `format_param/bracket_size/<D>/<C>` is raised for every imported programme whose `bracket_config` size is not 32. It proposes `format_param` only when the size is a power of two.

**Import.** When the item is decided `format_param`, the programme gets `bracket_size {kind: fixed, size}` in the tournament's params.
- **Deviation:** the bracket size lives in the discipline params (`tournament_discipline.params`), and both categories share them. The worker reads the size from there.
  - So a programme with its own size gets a tournament discipline of its own, `tournament_discipline/<D>/<C>`. The schema allows several per discipline.
  - All other programmes keep the shared tournament discipline and their ids.
- The tie cut, the seeds and the match structure follow the programme's size.
- When the item is not decided, the core seeds 32 as before, and the report notes it.

**Compare.** Compare takes the size from the core's match structure, uses it for the stage labels, and checks it against `bracket_config` and the protocol.

**Synth.**
- Jamby Womens (30 entrants) is now a bracket of 16, built the way the old app builds it: `1_8`, `pairSeeds16` from `admin_panel_screen.dart`, `bracket_config {size: 16, startStage: 1_8}`, planted case `bracket_size`.
- 30 entrants need no bye in a bracket of 16, so the earlier unrealistic bye in a bracket of 32 is gone.
- The bye code: no synthetic bye runs end to end any more (a real one cannot come from the old generator). *Corrected in Fix round 1:* at this point only the precheck info and the protocol BYE rows had unit tests. The claim that the import skip and the compare `bye` were covered was wrong. Both now have unit tests (`isLegacyBye`, and `compareSources` with a hand-built bye).
- The synthetic owner decides the item `format_param`.

**End-to-end result.** Import, recompute and compare run the bracket of 16 with no bracket divergence: the core's seeding matches `pairSeeds16`. Compare shows size 16 = 16 = 16.

### Ruling 3: documentation

- The subproject 5 spec gets a new **§4.1**, "Дополнение к §7.6 ядра". It records:
  - the verdicts: `firestore_error`, plus `coverage` and `unreconciled`;
  - the categories `protocol_edit` and `data_error`, next to the three of §7.6;
  - the entry format of `known_corrections.yaml`.
- The runbook (step 6) explains how to read each verdict and which category describes it. The Compare section points to §4.1.

### Ruling 4: guard on the standalone `recompute`

- A non-local URL is always refused (exit 1).
- A database that holds a tournament with `import_owned = false` is refused unless `--force` is given.
- `run` shares the local-host check.
- The IT database is shared with other suites (in `db.yml`, worker, sync and db_it create tournaments that are not import ones), so the compare IT calls recompute with `--force`.
- A new IT test creates a tournament that is not an import one, then checks that recompute refuses it without `--force` and exits 0 with `--force`. Unit tests cover the non-local refusal, the other-tournaments refusal and the flag.

### Tests (after `npx supabase db reset`)

- **tools/atyrau.**
  - format: 0 changed.
  - analyze: no issues.
  - `dart test -x it`: **+208**.
  - `dart test -t it`: **+12** (the new one is the recompute guard).
- **pgTAP.** Files=30, Tests=937, **Result: PASS**.
- **Full synthetic run.** `synth --seed 1` → `reconcile copy_a copy_b_checked` → `run --reset …` exits 0: 2922 items, 19 discrepancies, 0 undescribed.
  - The discrepancies are the countback items, which grew with the 16-cut in Jamby Womens, and the three other corrections.
  - The import report states: "size 16 (format_param decided in precheck): the programme is imported with bracket_size fixed 16".
- **Untouched.** Core and worker were not changed.

### Ruling 1 follow-up: `entry.status_changed` approved; now DONE

**Commits.** Each carries the Opus 5.5 trailer and the session line. Nothing is pushed.

| Commit | Scope | Subject |
|---|---|---|
| `c736003` | core and DB | feat(core,db): legacy import may record entry.status_changed (5c) |
| `5af1c82` | atyrau | feat(atyrau): an unplayed final is imported as both finalists dns (5c) |

**Core and DB (`c736003`).**
- `legacyImportTypes` gains `entry.status_changed`, with a comment giving the reason.
- The catalog is regenerated by `tool/export_sql.dart` into a new migration, `20260929000900_core_catalog_v3.sql`; `catalogMigrationFile` now points to it. The pattern is the one used for v2 (`match.completed`):
  - v3 is a full generated upsert of the catalog;
  - v1 and v2 are not edited;
  - v3 differs from v2 in exactly one row: `entry.status_changed` with `legacy_import_allowed = true` (checked with `diff`).
  - **Deviation:** the ruling asked for a migration that sets that one row only. I kept the generator's full upsert instead, because the generated-files check expects the migration to match the generator's output. The effect is the same: only that one row changes.
- The generated `catalog` and `conformance` pgTAP files are regenerated, with a new conformance case: `entry.status_changed from legacy import`.
- New pgTAP file `supabase/tests/import_status_changed.test.sql` (4 tests):
  - accepted from `nysana_import` in its own import-mode tournament;
  - refused with `rejected:legacy_source_mismatch` in a live tournament, from the import role and from staff;
  - the catalog row reads `legacy_import_allowed = true`.
- Core test (`final_ranking_test`): after both finalists are `dns` on the bracket stage and the final is `void`:
  - the finalists' qualification rows keep status `active`, their totals, and `qualified`;
  - `qualificationTotals` is identical with and without the bracket, for every `dsq_effect`, and includes both finalists;
  - `qualification_total` team points are unchanged.

  This confirms Task 1's rule: only a bracket `dsq` under `annul_all` excludes anyone.
- `coreVersion` stays unchanged.
- Core spec §2.2 lists the type, with the 5c reason.

**atyrau (`5af1c82`).**
- The import sends the event only when the old final has no round scores and no winner, and the core's final already has both finalists. In that case both finalists get `dns` on the bracket stage, with reason `legacy_final_not_played`.
- `legacyStatusPayload` is the only builder of the event and throws for any status other than `dns`; a unit test covers `withdrawn`, `dsq` and `active`.
- `compare` reads the Firestore places by the 5c rule when the final did not take place:
  - 1st place is empty;
  - both finalists are 2nd;
  - the third-place match gives 4th and 5th.
- The synthetic correction `jamby-womens-final-not-held` is removed. Precheck keeps its info item `match_not_played`.
- IT checks:
  - two `dns` events are recorded, both on the Jamby Womens bracket stage;
  - the core leaves the final `void`, with no flag, and the bracket is certified;
  - `proj_final_ranking` gives 2×2, 4 and 5;
  - the finalists are still qualified, with their totals.
- A unit test checks that compare agrees on 5c in all three sources, with no correction.

**Tests.** Unless noted, run after `npx supabase db reset`.
- **pgTAP.** Files=31, Tests=942, **Result: PASS**.
- **RED check for the new file.** With `legacy_import_allowed` set back to false by hand (restored afterwards), `import_status_changed` fails tests 1 and 4.
- **Core.** `dart test -p vm`: **+253**. Chrome is not available in this container, so only the VM run was done.
- **Worker.** Unit + IT: **+144**.
- **atyrau.**
  - `dart test -x it`: **+210**.
  - `dart test -t it`: **+12**.
- **Full synthetic run.** `run --reset` exits 0: 2922 items, 15 discrepancies, 0 undescribed. None of the discrepancies is on the final or the third-place match.
- **Report check.** The import report states "the core leaves it void without a winner".


---

## Fix round 1 (opus review of Tasks 9–10: "Needs fixes")

**Status: DONE.** Nothing is pushed. Each commit carries the Opus 5.5 trailer and the session line.

| Commit | Item | Subject |
|---|---|---|
| `71a646a` | Minor 4 | feat(db): legacy entry.status_changed only as dns on a bracket stage |
| `ab31c0d` | Important 1, Minor 6 (spec), Minor 7 | fix(atyrau): corrections pin the approved values; category must fit the verdict |
| `76559a0` | Minors 1–3 | fix(atyrau): bracket size refusals, bye tests |
| `7c5e64a` | Minor 5 | docs(atyrau): runbook fixes |

### Important 1: corrections now pin their values

**The file format.** Each item is written as
`- {id: …, core: '…', firestore: '…', protocol: '…'}`,
with the values exactly as `compare` prints them:
- `-` means the source has the item but no value;
- `(none)` means the source has no such item.

**When an item counts as described.** The id, all three values and, as a result, the verdict must equal the approved ones.
- Otherwise the item is undescribed and `compare` exits 2.
- The report's undescribed table has a new column, "why undescribed". It shows either `not described` or `described values changed: <entry> approved core …, Firestore …, protocol … (<verdict>)`.

**Category must fit the verdict.** The verdict is derived from the pinned values: by the §7.6 table, and by id for `…/row`, `…/unmatched` and `unreconciled/…`. A category that does not fit it is an error in the file (`CorrectionsFormatException`, exit 1).

| Category | Verdicts it may describe |
|---|---|
| `legacy_rule` | `core_bug`, `manual` |
| `tie_order_protocol` | `firestore_error`, `manual` |
| `boundary_order_firestore` | `protocol_edit`, `manual` |
| `protocol_edit` | `protocol_edit`, `coverage` |
| `data_error` | `firestore_error` |

No category can describe `unreconciled`.

**Deviation from the ruling ("the three §7.6 categories ↔ core_bug / manual").** The table itself implies a different mapping for two of them:
- `tie_order_protocol`: the core took the protocol's order, so core = protocol ≠ Firestore, which is `firestore_error`.
- `boundary_order_firestore`: the core took Firestore's order and the protocol shows none or another, so core = Firestore ≠ protocol, which is `protocol_edit`.

The ruling's mapping would reject every valid entry of these two categories, so I kept the table's mapping. It is documented in spec §4.1 and in the README.

**Other changes.**
- Verdicts moved to `lib/src/verdict.dart`, which both `compare` and the corrections use.
- Synth pins the values of its corrections. The countback items use the core's shared place against the old place.
- The approved values of the transcription error are recorded in the synth manifest case (`total_firestore`, `total_protocol`).
- Spec §4.1 and the README describe the format, the mapping and when coverage can be described.

**RED → GREEN.**
- **RED (behavioural).** The reviewer's probe ran against the committed code from a temporary test file, deleted afterwards. The planted transcription round cell was changed to `14`: `Expected: <2> Actual: <0>`.
- **RED (API).** The new tests did not compile: `undescribedReason` and `PinnedItem` did not exist.
- **GREEN.** `test/compare_test.dart` passes with **+24**, including these new tests:
  - the probe gives exit 2 with "described values changed";
  - a raised core total under the pinned `data_error` item gives exit 2 with the same reason;
  - `data_error` on a `core_bug` item, an item without values, and a correction naming an unreconciled row are all refused.
- **IT.** The probe also runs as an integration test, through the CLI with a valid retyped row (its total and shoot-off follow the retyped round). The report line reads `… | 14 | protocol_edit | described values changed…`.

### Minors

1. **Bye tests and the stale claim.**
   - New unit test: `compareSources` with a hand-built bye (Puta Mens `1_16_1`, slot 2 empty in Firestore, core and protocol). `athlete` is `bye` in all three sources; rounds, total, shoot-off and winner agree.
   - New unit test for the import's bye skip branch, now the helper `isLegacyBye` (four cases).
   - The stale comments at `test/import_test.dart:83` and `test/it/compare_test.dart:194` are fixed. The IT now asserts that no line of `compare_report.md` concerns Jamby Womens.
   - The report's claim is corrected (see the italic note in the Rulings round section).
2. **Non-power-of-two size.** A `bracket_config` size that is not a power of two and is decided `format_param` now stops the import with an `ImportException` (exit 1) that names the config. It no longer falls back to 32 silently. Undecided, the core still seeds 32, with a note. There is a unit test.
3. **Missing `bracket_config`.**
   - Precheck raises a decision item `bracket_config_missing/bracket_config/<D>/<C>` for each imported programme without a config document.
   - The decision names the size: `{decision: format_param, bracket_size: N}`. `precheck_decisions.yaml` gains the optional key `bracket_size`.
   - The import refuses the programme until the item is decided. A size that is not a power of two is an error.
   - Unit tests cover the item, the refusal, the decided size, and the odd size.
4. **DB guard.** A new migration, `20260929001000_legacy_status_guard.sql`, redefines `ingest_content`: the previous body plus a check that exists only in the DB.
   - From `legacy_import`, `entry.status_changed` is accepted only with status `dns` and only on an `elimination` stage.
   - Otherwise it is rejected with `legacy_status_not_dns` or `legacy_status_not_elimination`.
   - pgTAP: 6 tests in `import_status_changed.test.sql`. **RED:** with the previous function restored by hand, tests 2 and 3 fail (the events are accepted). **GREEN** once the migration is re-applied.
   - Core spec §2.2 states this as a DB rule. The generated conformance file still passes.
5. **Runbook.**
   - `backup_firestore.mjs` signs in with `BACKUP_EMAIL` and `BACKUP_PASSWORD`, set for the shell only (see `tools/backup_firestore.mjs:9-14` and `122-133`).
   - `--out` goes to `~/atyrau-work`, outside any repository.
   - The plain `protocols-pdf` copy is deleted after archiving; the transcribers read the PDFs from the temporary decrypted copy.
   - Step 9 now says the local runbook ends at acceptance. Loading into a target database is out of scope (Task 11 or later), and `import_mode` is switched off on that target database after acceptance there.
   - The one-way sentence is now precise: the trigger `import_mode_one_way` refuses `nysana_import` turning the mode back on; only a database superuser could. The root README summary follows.
6. **Spec §4.1.** Coverage items (`…/row`, `…/unmatched`) can be described, for example for a lost protocol page, with the category `protocol_edit` and the same value pinning.
7. **README.** "final places" now reads "final and third-place match places", with the 5c note. The same wording is in the doc comment of `compare.dart`.

### Checked: Firestore duel `shootOff1/2` are shoot-off scores, not priorities

In both judge screens the shoot-off value is typed on the same 0..9 number pad as a round score, and the higher value wins. The evidence in the old code:
- `lib/screens/judge/qalqan_duel_scoring_screen.dart`:
  - `_onNumberPressed` (lines 302–311) writes the pad value into `shootOff1`/`shootOff2` in shoot-off mode;
  - the pad is `itemCount: 10 // 0 до 9 (9 стрел в раунде, 1 балл за попадание)` (line 1077);
  - `_doSave` (lines 449–466) picks `winner = shootOff1! > shootOff2! ? athlete1 : athlete2`, and on a tie clears both and asks "Снова ничья! Введите новые баллы перестрелки.".
- `lib/screens/judge/duel_scoring_screen.dart`:
  - `_inputScore` (lines 325–335) does the same;
  - the winner is `shootOff1! > shootOff2!` (around line 552).

A tied shoot-off is cleared and entered again, so the document keeps only the deciding shoot-off. The values are scores, so the import's shoot-off units and compare's `…/shootoff` item are correct. **No NEEDS_CONTEXT.**

This is the opposite of the qualification's `shootOffScore_*`, which are priorities (the Task 8 ruling, `judge_shootoff_screen.dart`).

### Tests (after `npx supabase db reset`)

- **tools/atyrau.**
  - format: 0 changed.
  - analyze: no issues.
  - `dart test -x it`: **+219**.
  - `dart test -t it`: **+13**.
- **pgTAP.** Files=31, Tests=944, **Result: PASS**.
- **Full synthetic chain.** `synth --seed 1` → `reconcile copy_a copy_b_checked` (exit 0) → `run --reset …` exits 0: 2922 items, 15 discrepancies, 0 undescribed. The corrections file now carries pinned values.
- **Core and worker.** No code change since `c736003`, where core VM gave +253 and worker +144; only the core spec text changed.
