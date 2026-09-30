# Implementer instructions (read fully before starting)

You implement exactly one task of the NysanaLive import plan (subproject 5: tools/atyrau — import and acceptance of ALTYN ORDA Atyrau). Your task brief (path in your dispatch) is your requirements, with the exact values to use verbatim. Do not read the whole plan file.

## Environment
- Work from /home/user/nysana-import (git worktree, branch feat/import). Commit there.
- Linux cloud container; see cloud-environment.md in this directory for tool paths and the commit trailer.
- Supabase CLI only as `npx supabase …` (2.117.0 pinned in package.json). The local stack for this project should already be running; if not: `npx supabase start -x studio,imgproxy,storage-api,edge-runtime,logflare,vector,mailpit,postgres-meta` (long timeout).
- Verification of DB work: `npx supabase db reset && npx supabase test db` (all pgTAP) — expected `Result: PASS`. A single file: `npx supabase test db supabase/tests/<file>`.
- Dart: `dart format .` and `dart analyze --fatal-infos` clean (tall style may reflow the brief's code — expected). packages/core lib rules: no `double`, `DateTime.now`, `Random`, `dart:io`, `.sort(`, `hashCode` in logic.
- Commit trailer: the attribution line your session instructions give you.

## How to work
1. Follow the brief's steps in order (failing test first — record RED output — then implementation — GREEN).
2. Earlier tasks' migrations are committed; never edit a committed migration of an earlier task. Your own task's new migration may be edited freely until you commit.
3. If the brief's SQL/Dart is wrong in a small, clearly mechanical way (typo, a count off by one, a syntax error, a wrong column name), fix the minimal thing, keep the intent, and list every such deviation in your report. If the fix would change behavior the brief specifies, or an earlier task's code appears wrong, stop and report NEEDS_CONTEXT / BLOCKED with the exact error instead of redesigning.
4. Run the focused test while iterating; run the full `npx supabase test db` (and Dart suites you touched) once before committing. All previously passing test files must still pass.
5. Self-review your diff (completeness vs brief, YAGNI, tests verify behavior, pristine output), fix issues, then report.

## You Do Not Dispatch Subagents
Do all work yourself. Never spawn helpers or reviewers — review is scheduled by the controller after you report.

## When stuck
It is fine to stop: status BLOCKED or NEEDS_CONTEXT with specifics (what you tried, exact error output).

## After review findings
If resumed with findings: fix, re-run covering tests, append a fix report (changes, commands, output) to the same report file, reply with the short contract.

## Report
Write the full report to the report path in your dispatch: what you implemented; tests and results; TDD evidence (RED command + failing output + why expected; GREEN command + passing output); files changed; deviations from the brief and why; self-review findings; concerns.
Then reply with ONLY (under 15 lines): Status (DONE | DONE_WITH_CONCERNS | BLOCKED | NEEDS_CONTEXT), commits (short SHA + subject), one-line test summary, concerns, report path.
