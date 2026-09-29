# Tasks 7 and 8 report: import — structure and registry; events through the ingest trigger

**Status: DONE_WITH_CONCERNS.** Two items extend what subproject 2 gave the import role. Both follow the conventions and are in their own files or commits, so the controller can approve or drop them separately. See "Concerns" 1 and 2.

## Commits (feat/import, not pushed)

Every commit ends with the Opus 5.5 trailer and the session line from the dispatch.

| Commit | Subject |
|---|---|
| `2538bd6` | feat(atyrau): import structure and registry (Task 7) |
| `4181713` | feat(core,db): legacy import may record match.completed (split out of Task 8 so it can be reviewed or reverted on its own) |
| `1c63e6d` | feat(atyrau): import events through the ingest trigger (Task 8) |

## What I implemented

### Task 7: `lib/src/import/{session,structure,registry}.dart`, migration `20260929000600_import_registry.sql`

**The import session (`session.dart`).**
- It connects with the given URL; the login only needs to be a member of `nysana_import` (locally that is `postgres`).
- It sets `request.jwt.claims.sub` to the operator's `app_user`, then runs `SET ROLE nysana_import`. Every later write runs under that role:
  - configuration, through the role's column grants and RLS;
  - people, through `import_person_claim`;
  - results, only through `submit_events` (with retry of transient `retry` answers).
- Nothing touches `event_log` or projections directly.
- Before switching role it makes one read-only check: the operator must have an `app_user` linked to a `person`. Without it the trigger would answer `no_person`.

**Ids.** `ImportIds` gives UUID v5 ids with the namespace `uuid5(URL, "https://nysana.live/import/altyn-orda-atyrau")`.
- Tournament-scoped keys are `"<slug>/<key>"`. The default slug is `altyn-orda-atyrau-2026`; the tests use a unique slug per run.
- The organiser and its discipline rows are global.

**The plan (`planImport`, no database).**
- A programme is one discipline × category, for Puta, Jamby and Qalqan. Orta Azia is not imported.
- An athlete is in a programme only when all of these hold:
  - it is not test data;
  - its category is known;
  - it is registered for the discipline;
  - it has at least one end in that discipline.
- Everything else becomes a report note (ids only):
  - test athletes;
  - results without registration;
  - registration without results;
  - a target that cannot be parsed (the value is masked with `maskValue`).
- A `bracket_config` size other than the preset's 32 is noted.
- The places come from `target_<discipline>`, else from `targetAssignment` (the planted legacy case is covered by a test).
- The tournament dates are the local dates (UTC+5) of the first and last audit times.

**The structure (`createStructure`, `createEntries`).**
- The organisation ALTYN ORDA.
- The tournament:
  - status `draft`, set to `closed` at the end of the import;
  - timezone `Asia/Atyrau`, visibility `private`;
  - `settings.import_mode = true`;
  - `protest_board {roles, quorum: majority}` (the Task 1 note), `certification`, `appeals` disabled.
- Categories `men` / `women`.
- One `discipline` row per preset.
- One `tournament_discipline` per discipline, with `importedParams(d)`: the Task 1 preset with `input: end_total` for the qualification (the ruling) and for the duel rounds (see Concern 3).
- Six competitions.
- Two stages per competition (qualification and elimination), with the preset's `protest_window` (1800 s, `unit_submitted` / `match_completed`).
- Delegations by country.
- Entries with their `entry_member`, and the qualification `target_assignment`.

**Repeat runs.**
- Configuration rows use `insert … on conflict (id) do nothing`.
- Entries and places are written only when missing, and never after `stage.started`: the freeze trigger would raise, so such a row becomes a note instead.
- If the tournament exists with `import_mode` off, the import stops with a clear error.

**The registry (`registry.dart` + migration).**
- `public.import_person_claim(claim, tournament, delegation, family, given, sex, country, link|create, person)` runs one procedure:
  - it inserts a `person_claim` (submitted by `auth.uid()`);
  - it resolves the claim `link` or `create`;
  - it purges the claim's personal fields, as `resolve_person_claim` does.
- A new person gets `consent_status` unknown (the default) and `consent_source = legacy`.
- Access:
  - execute is granted to `nysana_import` only, and revoked from public, anon and authenticated (authenticated would otherwise get it through Supabase's default grants);
  - it works only in the role's own tournaments in import mode (`import_tournament`).
- A repeat call with the same decision returns the same person. A different decision on an already resolved claim fails with `claim_already_resolved`.
- `registry_decisions.yaml` is `athletes: {"<athlete doc id>": {decision, person_id}}`:
  - parsing is strict;
  - the file is written back sorted;
  - it holds ids only.
- An athlete without a decision gets `create` with `person_id = v5(slug/person/<athlete id>)`. A saved `link` is reused.
- The old `fullName` is passed whole as `family_name`, with `given_name` left empty. I did not guess which part is the surname; the claim copy is purged right away.
- Judges are not imported. Their documents have no names, their accounts are not transferred (§7.3), and nobody can write staff assignments.

### Core change for Task 8: `4181713`

- `legacyImportTypes` gains `match.completed`, with a comment giving the reason.
- The catalog is regenerated by `tool/export_sql.dart` into a **new** migration, `20260929000700_core_catalog_v2.sql`:
  - it is a full upsert of the catalog;
  - `catalogMigrationFile` now points to it;
  - v1 is not edited;
  - the only row that differs is `match.completed`, whose `legacy_import_allowed` is now true.
- The generated `catalog.test.sql` and `conformance.test.sql` are regenerated, with a new conformance case "match.completed from legacy import".
- `validate_event_test` has a new assertion.
- `coreVersion` stays 1.2.0: no fold result changes (see the `version.dart` rule).

### Task 8: `lib/src/import/{events,command}.dart`, `lib/src/recompute.dart`, CLI

**`recompute.dart` (a minimal helper pulled forward from Task 9).**
- `InProcessWorker` runs the real `WorkerLoop` over `PgStore` as `nysana_worker`, under the worker `Lease` (advisory lock plus epoch).
- It loops until the tournament's `worker_cursor` reaches its last admitted event.
- If another worker instance holds the lease, it waits for that one instead.
- Its `nysana_worker` connection is also how the tool reads the projections. The import role has no grant on them.
- `server/worker` has no public library, so the file has `// ignore_for_file: implementation_imports`, with the reason in a comment.

**Order of the event import (`importEvents`).**

1. **Qualification.** `stage.started` with the entries and their places. Then, per end: `score.entered {kind: total}` → `score.submitted` → `confirmation.recorded(accepted)`. A protested unit gets no confirmation; its legacy decision confirms it.
2. **Fold.** Then `tie.resolved` for every tie group the core reports in `proj_standing` whose start is at or above 32:
   - Inside the top 32: `method: protocol`, ordered by the printed place from `--expected`. If some member has no protocol place, `method: other`, `reason_code: legacy_firestore_order`, and a note.
   - At the boundary: `method: shootoff`, ordered by the old comparator (total, **legacy priority**, count of full ends, name — in memory only). The priority goes into `order` only.
   - `shootoff_scores` come only from the protocol's `shootoff` column, as a `total` without `arrows`, and only when every member has one. `1+33` gives 1: the last part is dropped when it equals the row total. This rule is provisional until Task 9 settles it.
3. **Fold.** Then the qualification protests (`protest.filed` + `protest.legacy_decided` with the outcome from `precheck_decisions.yaml`; the old note is never carried over). Then `stage.legacy_certified` when the stage has no core flags.
   - If a boundary `tie.resolved` was refused (`invalid_value:<event_id>`), the report names the event and the `boundaryShootoffScoreError` reason codes.
   - A stage with flags is not certified and its bracket is not started (a note; exit 2).
4. **Brackets.**
   - `stage.started` with `seeds` read from `proj_standing.seed` (the core's seeding, never the Firestore `rank`), the seeded entries, and the full match structure (31 main matches + third place, ids v5).
   - Old match ids (`<disc>_<cat>_<stage>_<n>`) map to (kind, round, position); `1_16` in a bracket of 32 is round 1.
   - Round by round: fold, read `proj_match` entry1/entry2, and send on the core's side for each old slot. A mismatch is noted as `bracket_divergence` and sent on the old slot's side.
   - `roundScores` → round units (entered/submitted/confirmed). If the rounds tie and `shootOff1/2` are set → shoot-off phase 1 units. Then `match.completed`.
   - A winner without scores → `match.legacy_result` (reported).
   - Scores that do not decide the match → scores + `match.legacy_result` + `match.completed` (reported).
   - An unfinished match without a winner → nothing (reported).
5. **Match protests.** Filed on the protested round's unit. Then fold and `stage.legacy_certified`.
6. **Close.** Tournament `closed`, a final fold, and the core flags of every stage go to the report.

**Event keys and times.**
- `event_id` = v5 of a source key such as `end/Puta/<athlete id>/3/entered` or `match/<old match id>/round/2/1/submitted`.
- `client_recorded_at` comes from the audit fields:
  - athletes: `lastEnteredAt`;
  - matches: `lastEnteredAt`, else `openedAt`;
  - protests: `createdAt` / `resolvedAt`.
- When a time is missing, the nearest related document is used and the report lists it under `time_inferred`:
  - an athlete takes the latest audit time of its programme;
  - a match takes the nearest audited match of its bracket, in play order, earlier matches first.
- Stage events take the first or last time of the stage's events.

**The command (`command.dart`).**
- Usage: `atyrau import <export> --db <url> --operator <app_user uuid> [--decisions precheck_decisions.yaml] [--registry registry_decisions.yaml] [--expected <dir>] [--slug …] [--report import_report.md]`.
- It **refuses** (exit 2, nothing written) in two cases:
  - an `ExportIssue` on an in-scope document (athletes, matches, protests, bracket_config of the imported disciplines) has no decision;
  - a resolved in-scope protest has no outcome.
- Issues outside the scope, such as archives, do not block.
- It writes back `registry_decisions.yaml` and writes `import_report.md`. The report has:
  - counts per status;
  - a table of every event whose status is not `accepted`/`duplicate`, with its key, type, status and reason;
  - the core flags;
  - winners without a score, inferred times, ties, divergences, unplayed matches, uncertified stages, protests not imported, places, bracket configuration, not-imported documents;
  - the archives with their result counts.
- The report holds no names and no raw values.
- Exit 0 when every event was accepted or a duplicate and no stage has flags; otherwise 2.

## On the synthetic export (seed 1)

- **Events.** 7995 accepted:
  - 12 `stage.started`;
  - 2586 `score.entered`, 2586 `score.submitted`, 2584 `confirmation.recorded`;
  - 20 `tie.resolved`: 19 `protocol` and the planted boundary as `shootoff` with scores;
  - 190 `match.completed` and 1 `match.legacy_result`;
  - 2 protest pairs;
  - 12 `stage.legacy_certified`.
- **Core flags.** No stage has any flag. All 191 played matches are decided by the core; the unplayed Jamby Womens final stays pending (reported). There is no bracket divergence.
- **Report contents.**
  - The planted `jamby_mens_1_16_5` is listed as a winner without a score and as `time_inferred`.
  - The test archive is listed.
- **Timing.** One import takes about 30 s on the local stack; a repeat (only duplicates) takes a few seconds.

## Tests and results

- **`tools/atyrau`.**
  - `dart format --set-exit-if-changed`: 0 changed.
  - `dart analyze --fatal-infos`: no issues.
  - `dart test -x it`: **+168 passed**.
  - `dart test -t it`: **+5 passed**:
    - `test/it/import_structure_test.dart`, 2 tests;
    - `test/it/import_events_test.dart`, 3 tests.
- **`packages/core`.** VM + Chrome: **+494 passed**. Format and analyze are clean.
- **`server/worker`.** Unit + IT: **+144 passed**.
- **`packages/sync`.** Unit: **+140 passed**.
- **`server/db_it`.** **+14 passed**.
- **pgTAP.** `npx supabase db reset && npx supabase test db` → **Files=30, Tests=932, Result: PASS**. The new file is `import_registry.test.sql` (14 tests); the generated conformance file has +1 case.

**New tests.**
- **Task 7 IT (`import_structure_test.dart`), first test.** The structure is created on the presets:
  - tournament: `import_owned`, `import_mode`, quorum `majority`, timezone;
  - counts: 2 categories, 3 disciplines, 6 competitions, 12 stages; the qualification window is from answer 5a;
  - `input: end_total` in the qualification and duel params;
  - delegations, entries, members and places, including the legacy `targetAssignment`;
  - one person per athlete, all with `consent_status = unknown`, and claims that are `created` and purged;
  - a repeat run leaves every structure row and id identical and returns the same persons.
- **Task 7 IT, second test.** A saved `link` decision is applied:
  - the member is the existing person;
  - no person is created with the derived id;
  - the claim is `linked`;
  - the file written back has every athlete, keeps the link and contains no names;
  - changing a resolved decision is refused with `claim_already_resolved`, naming the athlete id.
- **Task 8 IT (`import_events_test.dart`), refusal test.**
  - The refusal names the undecided in-scope issue and both protests without an outcome, and does not name the archive issue.
  - No tournament row is written.
- **Task 8 IT, boundary test.** A boundary shoot-off the core refuses (the printed Qalqan Womens shoot-offs made 11 and 12, above the 10 the phases allow):
  - the trigger accepts the event;
  - the report shows `invalid_value`, `shootoff_total_exceeds_phases` and "not certified";
  - the run is not `clean`.
- **Task 8 IT, main test.**
  - Every event is accepted.
  - Every `event_log` row is `legacy_import`, with no lease and no device, and `effective_at = client_recorded_at`.
  - All the expected event types occur.
  - The planted winner without a score and its `time_inferred` are in the report.
  - The archive is listed.
  - **Every** imported unit side has a deadline, and every deadline is in the past (the windows expired).
  - The tournament is `closed` and all 12 stages are certified.
  - No core flags; the two protests are decided.
  - No bracket divergence.
  - The ties are resolved by `protocol` plus one `shootoff` with scores.
  - The report contains no names.
  - A repeat import through the CLI returns exit 0, the report shows only `duplicate` (the same count), `event_log` is unchanged, and the registry file is unchanged.
- **Unit (`test/import_test.dart`, 11 tests).**
  - ids;
  - the plan (programmes, test data, the unknown-value athlete, countries, dates);
  - parsing of targets;
  - scope;
  - the imported params parse with the core;
  - refusals (blocked, and cleared by decisions);
  - old match ids;
  - the printed shoot-off total;
  - registry decisions (round trip and 7 malformed inputs).
- **CLI tests.** New import options: operator required and a uuid, slug validated, defaults.

## TDD evidence

- **Registry migration, RED.** The first `import_registry.test.sql` run failed: the function did not exist (the migration had a plpgsql parse error: a `CASE … THEN` inside `IF … THEN`). Every test in the file aborted. GREEN: 14/14 ok.
- **Task 7 IT, RED.** With `import_person_claim` dropped from the database, both IT tests failed with `registry: athletes/08O8MU65SfEudCMPlag9 (create …) failed: ServerException`. This was expected: the import role has no other path to `person`. GREEN after restoring the function: `+2: All tests passed!`
- **Core, RED.** With the committed `validate_event.dart` and the new test, the run failed with `Expected: <Instance of 'EventOk'> Actual: <Instance of 'EventInvalid'>`. GREEN: core VM +252; after regeneration the generated-files tests pass.
- **Task 8, RED.**
  - With `legacy_import_allowed = false` for `match.completed` (catalog v1 behaviour, set by hand and restored afterwards), the main IT test failed with `Expected: empty Actual: ['match/puta_mens_1_16_1/completed rejected not_allowed_for_legacy_import', …]`. GREEN with catalog v2.
  - CLI: the new tests failed to load first (`ImportArgs` had no `operator` and the other new fields); GREEN +29.
- Honest note: the unit and IT tests for the event import were written together with the implementation, not strictly before it. The RED runs above were produced by removing the enabling piece afterwards.

## Files changed

- **New.**
  - `supabase/migrations/20260929000600_import_registry.sql`
  - `supabase/migrations/20260929000700_core_catalog_v2.sql`
  - `supabase/tests/import_registry.test.sql`
  - `tools/atyrau/lib/src/import/{session,structure,registry,events,command}.dart`
  - `tools/atyrau/lib/src/recompute.dart`
  - `tools/atyrau/test/import_test.dart`
  - `tools/atyrau/test/it/{support,import_structure_test,import_events_test}.dart`
  - `tools/atyrau/dart_test.yaml`
- **Changed.**
  - `packages/core/lib/src/validate_event.dart`
  - `packages/core/lib/src/export/{catalog_sql,conformance_sql}.dart`
  - `packages/core/test/validate_event_test.dart`
  - `supabase/tests/generated/{catalog,conformance}.test.sql`
  - `tools/atyrau/lib/src/{cli,commands}.dart`
  - `tools/atyrau/test/cli_test.dart`
  - `.github/workflows/atyrau.yml` (`dart test -x it`)
  - `.github/workflows/db.yml` (new `atyrau_it` step: `dart test -t it` on the Supabase stack)

## Deviations from the briefs

1. **New migration for the registry.** It is Concern 1; nothing is bypassed.
2. **Core + DB change for `match.completed`, as a third commit.** It is Concern 2. The brief asks for one commit per task, but I split it so it can be reviewed or reverted on its own.
3. **Duel input `end_total`.** This departs from the ruling "дуэли — стрелы из arrowsByRound, иначе итог"; it is Concern 3.
4. **Extra files.**
   - `session.dart` and `command.dart` hold the session, the ids, the command and the report.
   - `recompute.dart` was pulled forward from Task 9, as the dispatch allowed.
5. **New import CLI options.**
   - `--operator` (required): the author of the events. The trigger requires an `app_user` with a person, and nothing in the database provides one for the role.
   - `--decisions`, `--registry`, `--expected` (the source of the protocol order), `--slug`.
   - Exit 2 when the run is not clean.
6. **`import_mode` stays on after the import.** Membership (step 4 of the trigger) comes before duplicate detection (step 5). With the mode off, a repeat import would get `legacy_source_mismatch` instead of `duplicate`. The operator switches it off after acceptance; only the operator can reopen it.
7. **Integration tests tagged `it`, with `concurrency: 1`.** The atyrau CI job runs `-x it`; `db.yml` runs them against Supabase.

## Concerns (for the controller)

1. **`import_person_claim` (new function for `nysana_import`).**
   - `nysana_import` can neither read nor write `person`/`person_claim`, and cannot call `submit_/resolve_person_claim`: those check `has_perm` by `auth.uid()`, and the first staff assignment of a new tournament cannot be created by anyone (it needs `staff.manage`).
   - `20260924002200_roles_worker.sql` explicitly defers "заявки на людей (person_claim) … процедура реестра — подпроект 5", and §2.2 lists "заявки" among the role's configuration.
   - The function is the same claim → decision → purge procedure, narrowly scoped: granted only to the role, only in its own tournament in import mode.
   - If the controller prefers a real secretary account resolving the claims, the registry step would need an operator bootstrap for the first assignment, which does not exist today.
2. **`match.completed` from `legacy_import` (core `legacyImportTypes` + catalog v2).**
   - §2.2's type list omits it. Without it, every match decided by score or shoot-off carries `match_completion_missing`.
   - Bracket units (anchor `match_completed`) would also never get a protest deadline. Their windows would stay "open", which contradicts §7.5 ("к моменту импорта все они давно истекли") and the Task 8 test.
   - The change is one set member plus a regenerated catalog, and it is in its own commit. Please confirm it, and update the §2.2 list in the core spec if you agree.
3. **Duel rounds imported as totals.**
   - The core accepts one input form per discipline. `per_arrow` rejects totals and `end_total` rejects arrows (`input_mode_mismatch` → `invalid_value`).
   - Only the finals have `arrowsByRound`. Mixing arrows and totals would therefore break either the finals or every other round.
   - I set the imported tournament's match `input: end_total` for all three disciplines (as the qualification ruling does) and send `roundScores`, which is what the old app decides by.
   - `arrowsByRound` is not imported; precheck already checks it against the round totals. The presets for new tournaments are unchanged.
   - If arrows are wanted in the finals, the core would need a per-round input form.
4. **Printed shoot-off parsing (`1+33` → 1) is provisional.** Task 9 must settle the rule. The synthetic protocols currently print the legacy priority in the `shootoff` column, so the synthetic boundary scores equal the priorities (valid and consistent with the order).
5. **Old `lastEnteredAt` is one time per athlete document.** It is the last write across disciplines, so all qualification ends of an athlete carry the same time, and it can be later than when the ends were actually shot. It is not flagged as inferred, because it is a real audit field.
6. **Protest units.** The old protests name no end or round. A qualification protest is filed on the athlete's last end; a match protest on the last round, on the side of the disputing athlete. Pending protests are not imported (noted).
7. **Registry name.** The whole `fullName` goes into `person.family_name`, with an empty `given_name`; it is not split. The owner may want to fix names in the registry later. Nothing leaves the database: files and reports hold ids only.
8. **The in-process worker.** Its `iterate()` folds every tournament with work in the database, not only the imported one. Harmless, but on a shared database it also advances other tournaments.

## Self-review

- Every write goes through the `nysana_import` role. There is no insert into `event_log` or `proj_*`; projections are read through the worker role.
- Every status other than `accepted`/`duplicate` is listed in the report, and the exit code reflects it.
- Idempotency: the same ids and payloads on a repeat run; checked end to end through the CLI.
- No names in code, tests, reports or files. The registry file, the report and the refusal messages carry ids only. Raw target values are masked; the database error reason is reduced to a known code or SQLSTATE, so no row data is echoed.
- One scratch file was written to `/tmp/claude-0` during the core RED check and deleted right after. Nothing in `/home/user/nysana` was touched.

---

## Fix round 1 (review "Needs fixes", deviations approved)

**Status: DONE.** Not pushed. Commits (Opus 5.5 trailer + session line):
- `d568444` fix(db): import_person_claim only for nysana_import, more refusal cases (items 3, 4)
- `cd7691c` fix(atyrau): certify imported stages only when clean; report fixes (items 1, 2, 5–10)

### Changes
1. **Qualification certified from a fresh fold.** After the qualification protests: `worker.catchUp`, then flags; seeds are read after that (bracket start). New `_Ctx.certifiable(stage, …)`: certify only if every `protest.*` event sent on that stage is `accepted`/`duplicate` and the stage has no core flags; otherwise a `not_certified` note `protest events not accepted: <key> <status> <reason>; core flags …; not certified, bracket not started`.
2. **Brackets.** After the match protests and the fold, `flagsOf(b.stage)` and the same check; a flagged or protest-failed bracket is not certified (note). **5c:** after the last fold the report states the core's state of every unplayed old match. On the synthetic export the unplayed Jamby Womens final stays `pending` without a winner and **without a flag**, so that bracket is certified (all 12 stages certified). The main IT test asserts the line `the core leaves it pending without a winner` and that nothing is in "Stages not certified".
3. **pgTAP** (`import_registry.test.sql`, 14 → 19): import-owned tournament with `import_mode` off → `not_authorized`; claim id existing in another tournament → `not_authorized` (and that claim untouched); delegation of another tournament → 23503 (composite FK); service_role → 42501.
4. **service_role.** New migration `20260929000800_import_registry_service_role.sql` revokes EXECUTE from `service_role` (nothing uses it); the comment of the committed migration is now true. RED: the new pgTAP case `service_role cannot call it` failed (`caught: no exception, wanted: 42501`) before the migration; GREEN after.
5. **Report: "Unknown values decided in precheck"** — each in-scope issue id with its decision; `data_error` reads "imported with a mark: the document is imported without the unknown value, marked here as a data error of the old system"; `fix` reads "fixed before the import".
6. **Dates** — only the imported athletes' audit times and the matches of the imported programmes (`parseMatchId` moved to `structure.dart`). Qualification times are kept: dates from matches alone would start the tournament on the bracket day.
7. **Report: "How the results were carried over"** — times of `stage.started`, `stage.legacy_certified`, `tie.resolved` and qualification ends are approximate; one `lastEnteredAt` per athlete document covers all its ends in every discipline.
8. **`shootoffTotalOf(ProtocolRow)`** — a malformed cell throws `ImportException` naming `protocol_qualification.csv line N (<key>)`, cell masked. (Parsed protocols can't reach it: `parseProtocol` already enforces the cell shape.)
9. **arrowsByRound** — the same report section says it is not imported (duels use totals) and is cross-checked by precheck. Confirmed in `precheck.dart` `duelItems`: `shots_value`, `shots_length`, `shots_sum` (arrows vs the current `roundScores` total) and `stale_arrows` (no current round score / reopened); nothing added.
10. **Core spec §2.2** — `match.completed` added to the import role's event types, with the reason (sub-bullet).

### TDD evidence
- **Items 1–2, RED.** New IT test `a stage is certified only when its protests went in and the core reports no flag on it`: both protest ids of the run pre-exist (a `protest_case` fixture in an earlier imported tournament → `protest.filed` rejected `protest_exists`), and Puta Mens `1_16_2` is played in slot 1 by an athlete of match 1 (in-memory export copy → core `bracket_conflict`). Before the fix: `Expected: 'open' Actual: 'certified'` (Qalqan Mens qualification certified despite its rejected protest). With item 1 fixed and the bracket check disabled: again `Expected: 'open' Actual: 'certified'` on the bracket assertions. **GREEN:** Qalqan Mens qualification open and its bracket not started, Puta Womens bracket open (protest), Puta Mens bracket open (`core flags … bracket_conflict …`), 8 stages certified, the three `not_certified` lines in the report, `clean` false.
- Items 3–4: see above. Item 8: new unit test (malformed cell names the row, raw cell not printed).

### Test runs (after `npx supabase db reset`)
- pgTAP: **Files=30, Tests=937, Result: PASS**
- tools/atyrau: format 0 changed, analyze clean, `dart test -x it` **+169**, `dart test -t it` **+6** (events file now 4 tests)
- core VM + Chrome **+494**, worker **+144**, sync unit **+140**, db_it **+14**
