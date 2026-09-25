# Task 2 Report: Права и правила типов событий в ядре; `reason_code` в фильтре карантина

## What was done

Per brief `task-2-brief.md`, implemented in `packages/core`:

1. **Created** `packages/core/lib/src/access/permissions.dart`:
   - `enum Permission` — 28 values with `wire` field, exactly the §2.2 order given in the brief.
   - `enum LockClass { unit, matchUnits, stageExclusive, disciplineRow, disciplineStages, quarantine, timer, byTarget }` with the specified `wire` values.
   - `enum EventLevel { unit, match, stage, tournament, byTarget }` with the specified `wire` values.
   - `final class EventTypeRule { Permission? permission; Permission? altPermission; LockClass lock; EventLevel level; }`.
   - `const Map<String, EventTypeRule> eventTypeRules` — one entry per `eventCatalog` key, copied verbatim from the brief (score.entered/submitted/corrected/voided, match.completed, shootoff.measured/judged, confirmation.recorded, protest.filed/decision_signed, appeal.filed/decided, tie.resolved, entry.status_changed, target.reassigned, seed.swapped, bracket.override, stage.started/scoring_closed/validated/certified/published, certification.revoked, stage.protest_window_changed, rules.approve, rules.reapproval_signed, quarantine.resolved, timer.started/paused/stopped, and the three legacy-only types with `permission: null`).

2. **Modified** `packages/core/lib/nysana_core.dart` — added `export 'src/access/permissions.dart';` after the `validate_event.dart` export line.

3. **Modified** `packages/core/lib/src/events/payloads.dart` (line 235 in the pre-format brief numbering, inside the `quarantine.resolved` filter's `optional` block) — renamed `'reason': reasonCodeSpec,` → `'reason_code': reasonCodeSpec,`.

4. **Regenerated** `packages/core/test/golden/event_payload_schemas.json` via `dart run tool/export_schemas.dart test/golden`.

5. **Created** `packages/core/test/access/permissions_test.dart` exactly as given in the brief (Step 1).

## TDD RED/GREEN evidence

**RED** — before implementing `permissions.dart` (only the test file existed):
```
$ dart test test/access/permissions_test.dart
Error: Undefined name 'eventTypeRules'.
Error: Undefined name 'EventLevel'.
Error: Undefined name 'LockClass'.
Error: Compilation failed.
Some tests failed.
```
(Compile-time undefined-name errors for `Permission`/`EventLevel`/`LockClass`/`eventTypeRules`, matching the brief's expected failure mode.)

**GREEN** — after implementing `permissions.dart`, updating the export, and renaming the payload key:
```
$ dart test test/access/permissions_test.dart
00:00 +5: [VM, Kernel] ... all 5 tests passed
00:05 +10: [Chrome, Dart2Js] ... all 5 tests passed (10 total across vm+chrome)
All tests passed!
```

## Full verification run (Step 4)

```
cd packages/core
dart run tool/export_schemas.dart test/golden   → "schemas written to test/golden"
dart format .                                    → 64 files, 2 changed (permissions.dart, permissions_test.dart reflowed to tall style)
dart analyze --fatal-infos                        → "No issues found!"
dart test -p vm,chrome                            → 322 tests, "All tests passed!" (includes test/determinism/source_rules_test.dart)
```

### Golden diff check

`git diff --stat test/golden` → only `event_payload_schemas.json` changed (1 line, since the file is single-line JSON). `test/golden/digests.g.dart` is **unchanged** (`git diff` empty) — schema version correctly stayed at 1, per subproject-1 Task 14 ruling (pre-release, not yet published).

Extracted and diffed the `quarantine.resolved` section old vs new directly:
- Old: `..."lease_id":{...},"reason":{"maxLength":64,"minLength":1,"pattern":"^[a-z0-9_]{1,64}$","type":"string"}}...`
- New: `..."lease_id":{...},"reason_code":{"maxLength":64,"minLength":1,"pattern":"^[a-z0-9_]{1,64}$","type":"string"}}...`

Confirmed the **only** content change across the whole golden file is `"reason"` → `"reason_code"` as the property key inside `quarantine.resolved.filter`; nothing else in the JSON differs.

## Files changed

- `packages/core/lib/src/access/permissions.dart` (new)
- `packages/core/test/access/permissions_test.dart` (new)
- `packages/core/lib/nysana_core.dart` (modified — added export)
- `packages/core/lib/src/events/payloads.dart` (modified — `reason` → `reason_code`)
- `packages/core/test/golden/event_payload_schemas.json` (regenerated)

## Commit

```
25db1f6 feat(core): permission enum, event type rules; quarantine filter uses reason_code
```
Committed with `git add packages/core` scoping (not `-A`), trailer per session instructions:
`Co-Authored-By: Claude Sonnet 5 <noreply@anthropic.com>`
(Note: the brief's own Step 5 example used a different trailer — "Claude Opus 5.5" — but the session's attribution instructions explicitly say they override any conflicting guidance, so I used the session-provided trailer instead.)

## Self-review

- Verified `eventTypeRules.keys.toSet() == eventCatalog.keys.toSet()` via the test (all catalog types covered, none extra) — passed.
- Verified legacy-only vs. permission-required invariant holds for every catalog entry — passed (test 3).
- Verified the exact §2.2 table rows the brief calls out (score.entered/voided, match.completed, shootoff.judged, target.reassigned, stage.scoring_closed, stage.certified, quarantine.resolved level, lock classes for score.voided/match.completed/tie.resolved) — passed (test 4).
- Verified `reason_code` filter key validates and the old `reason` key no longer does — passed (test 5).
- Confirmed `dart analyze --fatal-infos` is clean (no lint/type issues, no core-rules violations — the file uses no `double`, `DateTime.now`, `Random`, `dart:io`, `.sort(`, or `hashCode`).
- Confirmed `dart format .` only reflowed the two new files (tall style wrapping long `expect(...)` calls and enum constructor calls); no semantic change.
- Confirmed golden regeneration touched only the intended key rename, and `digests.g.dart` (schema version tracking) is untouched — schema version correctly stays 1.
- Git status after staging showed exactly the expected 5 files (2 new, 3 modified) — no stray changes swept in.

## Concerns / deviations

None. Implementation matches the brief verbatim (enum values, wire strings, rule table, export line, payload key rename). Only expected deviation is the commit trailer identity (Claude Sonnet 5 vs. the brief's placeholder "Claude Opus 5.5"), per explicit session-level override instructions, and cosmetic `dart format` reflow of the brief's provided code samples into this project's tall style (also called out as expected in the task instructions).
