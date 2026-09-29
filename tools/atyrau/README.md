# tools/atyrau

Import and acceptance tool for ALTYN ORDA Atyrau (subproject 5).
Design: `docs/superpowers/specs/2026-09-29-nysana-import-design.md`.

Commands: `synth`, `precheck`, `reconcile`, `import`, `recompute`,
`compare`. Exit codes: 0 success, 1 error, 2 undescribed discrepancies or
unresolved precheck items.

```
dart run bin/atyrau.dart help
```

## Synthetic export

```
dart run bin/atyrau.dart synth --seed 1 --out /tmp/synth
```

writes `export/` (the exact layout and manifest of `backup_firestore.mjs
--full`), `protocols/copy_a` and `protocols/copy_b` (two transcriptions of the
protocols, keys only), `protocols/copy_b_checked` (copy B after the second
look at the PDF: reconciled with copy A it leaves nothing unreconciled),
`precheck_decisions.yaml` and `known_corrections.yaml` (the synthetic owner's
decisions and described discrepancies — for the synthetic run only, never an
owner's approval) and `synth_manifest.json` (every planted case). The same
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

## Import

```
dart run bin/atyrau.dart import <export> --db <url> --operator <app_user id> \
    [--decisions precheck_decisions.yaml] [--registry registry_decisions.yaml] \
    [--expected <dir>] [--slug altyn-orda-atyrau-2026] [--report import_report.md]
```

Structure, registry (`person_claim`, decisions kept in
`registry_decisions.yaml`) and events through `submit_events` as
`nysana_import` (`source: legacy_import`). Refuses to start while an in-scope
unknown value or a resolved protest lacks a decision. A repeat run gives
`duplicate` only. Exit 2 when an event is not accepted or a stage has core
flags (all listed in `import_report.md`).

## Recompute

```
dart run bin/atyrau.dart recompute --db <url>
```

Runs the real worker (`nysana_worker`: `WorkerLoop` and `RecomputeQueue`) in
the process, like its main loop, until the recompute queue is empty and every
tournament's cursor is at the horizon. It folds **every** tournament with
pending work in the database, not only the imported one: use it on a clean
local stack. Exit 1 when a recompute job failed.

## Compare

```
dart run bin/atyrau.dart compare <export> <expected> --db <url> \
    [--corrections known_corrections.yaml] [--slug …] [--report compare_report.md]
```

Compares three sources item by item (core spec §7.6): the core (the
projections after `recompute`), the Firestore export and the reconciled
protocols in `<expected>`. Items, named by target and position (never by
name):

| item id | what |
|---|---|
| `qualification/<D>/<C>/<12A>/place`, `…/total` | qualification place and total of every entry |
| `bracket/<D>/<C>/size` | bracket size: the core's structure, `bracket_config`, the protocol's first stage |
| `bracket/<D>/<C>/<stage>/<n>/slot<k>/athlete` | the pairs, round by round, with positions (`bye` for an empty first-round slot) |
| `…/round_1` … `round_3`, `…/shootoff`, `…/total`, `…/winner` | the score and the winner of every match |
| `bracket/<D>/<C>/final/1/slot<k>/place`, `…/third/1/…/place` | final places |
| `…/row`, `…/unmatched` | coverage: an entry or match slot without a protocol row; a protocol row that matches nothing imported |
| `unreconciled/<file>/<key>` | a row of `<expected>/unreconciled.csv`: the copies disagree |

Each discrepancy gets the verdict of the §7.6 table: `core_bug` (core ≠
Firestore = protocol), `protocol_edit` (core = Firestore ≠ protocol: a hand
edit of the protocol or a transcription error), `firestore_error` (core =
protocol ≠ Firestore: an error of the old data), `manual` (all differ, or
core ≠ Firestore without a protocol row), `coverage`, `unreconciled`.

A discrepancy is described only by a `known_corrections.yaml` entry that
names its item id exactly:

```yaml
corrections:
  - id: countback-below-the-cut
    category: legacy_rule   # tie_order_protocol | boundary_order_firestore |
                            # legacy_rule | protocol_edit | data_error
    what: Equal totals below the cut have distinct places in the old app.
    why: The old app orders them by countback, then by name.
    approved_by: <who approved, and when>
    items:
      - qualification/Jamby/Mens/7C/place
```

Every field is required; an item belongs to one entry. The first three
categories are those of core spec §7.6; `protocol_edit` is the §7.6 verdict
"ручная правка протокола или ошибка переноса" confirmed against the PDF;
`data_error` is an old-data error decided in precheck. Unreconciled rows
cannot be described: check the PDF and reconcile again. Exit 2 while any
discrepancy is undescribed; `compare_report.md` lists each one (item, the
three values, verdict), the described ones with their entry, correction items
that match nothing, and the protocol coverage. The report prints the entry id
and category only, never its free text.
