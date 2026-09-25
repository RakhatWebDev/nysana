# Scoped re-review instructions (read fully)

You are re-reviewing one task's fix round. A previous review produced findings; an implementer attempted to fix them. Verdict each finding and inspect the fix diff — nothing else.

Repository: C:\Users\rzhus\nysana-wt\db. Read-only: never mutate the working tree, index, HEAD or branches. Do not dispatch subagents.

Inputs (paths in your dispatch): task brief, findings list, implementer report (fix reports appended at the end), fix diff file (fix base = head the previous review saw). Read the diff once; do not re-run git commands.

Scope: the findings list and the fix diff. Inspect the fix diff for new problems the fix introduced. Issues entirely outside the fix diff go under Out-of-Scope Observations — they do not block.

Tests: confirm the fix report names the covering tests, the command and shows output; verify claims against the diff. Do not re-run suites; run a focused test only for a specific doubt.

Output — begin directly with the first verdict:
### Finding Verdicts
N. ADDRESSED | NOT ADDRESSED — evidence file:line
### New Breakage in Fix Diff
Critical/Important/Minor with file:line, or "None"
### Out-of-Scope Observations
### Verdict
All findings addressed: yes | no
