# tools/atyrau

Import and acceptance tool for ALTYN ORDA Atyrau (subproject 5).
Design: `docs/superpowers/specs/2026-09-29-nysana-import-design.md`.

Implemented so far: `synth`, `precheck`, `reconcile` (commands without an implementation say so and
exit 1). Exit codes: 0 success, 1 error, 2 undescribed
discrepancies or unresolved precheck items.

```
dart run bin/atyrau.dart help
```

## Synthetic export

```
dart run bin/atyrau.dart synth --seed 1 --out /tmp/synth
```

writes `export/` (the exact layout and manifest of `backup_firestore.mjs
--full`), `protocols/copy_a` and `protocols/copy_b` (two transcriptions of the
protocols, keys only) and `synth_manifest.json` (every planted case). The same
seed gives byte-identical files; all names are pseudonyms.

## Precheck

```
dart run bin/atyrau.dart precheck <export> [--report precheck_report.md] \
    [--decisions precheck_decisions.yaml]
```

Verifies the manifest (SHA-256, counts), runs the checks of core spec 7.2
and writes `precheck_report.md` (no names: ids, numbers, enum values). Every
finding has a stable id `<check>/<document path>[/<detail>]`. Exit 2 while
any finding lacks a decision:

```yaml
decisions:
  "shots_sum/matches/qalqan_mens_final_1/round_2/athlete_2": data_error
  "total_mismatch/athletes/<id>/Jamby": {decision: fix, note: "..."}
protest_outcomes:
  <protest id>: upheld   # or rejected; every resolved protest needs one
```

Unknown values are masked everywhere (`value #<hash8> (N chars)`): they may
be free text. `--reveal-values` prints them in clear to stderr only.

`data_error` = an error of the old data, imported with a mark;
`format_param` = a format parameter of the tournament (e.g. qualification
entered as end totals); `fix` = corrected before import. Info findings (stale
arrows after a reopen, a winner without a score, a bye, a final not played,
archives, the unreadable `athletes/*/results`) need nothing.

## Protocols: template and two-copy reconciliation

Two people transfer the protocols independently into copies of
`templates/protocol_qualification.csv` and `templates/protocol_bracket.csv`
(keys only: discipline, category, target, position, stage/match/slot, sums,
place; no names). Then:

```
dart run bin/atyrau.dart reconcile <copy_a dir> <copy_b dir> \
    [--out acceptance/atyrau/expected] [--report reconcile_report.md]
```

Rows both copies agree on (in any row order) go to `--out`; every other row
is listed in the report with its line in each copy, and in
`<out>/unreconciled.csv` (keys, lines and column names only). Exit 2 while the
copies disagree. Parsing is strict and stops with the file and line: an
unknown, missing or duplicate column, an empty cell (`-` is the explicit "no
value"), a non-numeric or over-long number, a quote inside a cell, a key seen
twice, Jamby ends 6–7 filled, a total that is not the sum of its ends or
rounds, a played match without exactly one winner, a place outside the final
and third-place rows. How to fill the templates (bracket target lookup, match
and slot numbering, places, shoot-offs, byes as `BYE` / `-`):
`templates/README.md`, a draft to confirm against a real protocol page.
