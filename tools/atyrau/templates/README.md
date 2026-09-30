# Protocol transcription guide

> **Draft — to be confirmed by the owner against one real protocol page
> before transcription starts.** The layout below was designed without seeing
> a real ALTYN ORDA protocol. If a page shows something this guide does not
> cover, stop and ask; do not improvise a convention.

Two people transcribe the organisers' PDF protocols **independently**, each
into their own copy of the two templates in this folder:

- `protocol_qualification.csv`: one row per athlete per discipline.
- `protocol_bracket.csv`: two rows per match, one per slot.

Then `atyrau reconcile <copy_a> <copy_b>` keeps only the rows both copies
agree on and lists every other row with its line in each copy (report and
`unreconciled.csv`). Check those rows against the PDF, correct the wrong copy,
and run it again until nothing is left.

## General rules

- **Keys only, no names.** Never type a name, not even in a comment or an
  extra column. An extra column is an error.
- **Every cell is filled.** An empty cell is an error. When the protocol shows
  no value in a place, write `-` ("the protocol has no value here"). This way
  a forgotten cell is never mistaken for "no value".
- **Copy what is printed.** Do not compute, correct or complete anything. If
  the printed total looks wrong, copy it as printed: the tool checks the
  totals and reports the row.
- Numbers are digits only (at most 4). Save as CSV (UTF-8, comma-separated).
  Excel's "CSV UTF-8" is fine.
- Row order does not matter.

## Qualification (`protocol_qualification.csv`)

| Column | What to write |
|---|---|
| `discipline` | `Puta`, `Jamby` or `Qalqan` |
| `category` | `Mens` or `Womens` |
| `target`, `position` | The athlete's target number and position letter as printed in the qualification protocol (`12A` → `12`, `A`) |
| `end_1` … `end_7` | Hits per end as printed. **Jamby has 5 ends: `end_6` and `end_7` are always `-`.** If the protocol shows only totals, write `-` in every end |
| `total` | The printed total (for a combined cell such as `1+33`, the part after the last `+`: `33`) |
| `shootoff` | The shoot-off **followed by the total**, see "Shoot-offs" below, e.g. `1+33`; `-` if no shoot-off is printed |
| `place` | The place **exactly as printed**; `-` if no place is printed. Do not work out shared places yourself |

The tool checks each filled total against its ends. It skips the check when
any end is `-`.

## Bracket (`protocol_bracket.csv`)

| Column | What to write |
|---|---|
| `discipline`, `category` | As above |
| `stage` | `1_16`, `1_8`, `1_4`, `1_2`, `final` or `third` (the match for 3rd place) |
| `match` | Matches are numbered **top to bottom within each stage, as printed on the bracket sheet**, starting at 1. `final` and `third` are match `1` |
| `slot` | `1` for the **upper** name of the match on the sheet, `2` for the lower |
| `target`, `position` | The bracket sheet shows only name, seed and total. **Look the name up in the qualification protocol** of the same discipline and category and write that athlete's target and position. The name itself is never written |
| `round_1` … `round_3` | Hits per round as printed; `-` when not printed |
| `shootoff` | The shoot-off **followed by the match total**, see "Shoot-offs" below, e.g. `1+14`; `-` if none |
| `total` | The printed match total; `-` when not printed |
| `winner` | `1` for the athlete who won the match, `0` for the other: in the earlier stages the winner is the one who went on, **in the `final` and `third` rows it is the one who won that match** (1st and 3rd place). `-` for both when the match did not take place |
| `place` | Only on `final` and `third` rows: the final place as printed; `-` on every other row |

**Byes.** When a slot is empty (a bye), write `BYE` in `target` and `-` in
`position`, and `-` in every round, `shootoff` and `total`. The other athlete
is the winner (`1`), and the bye row has `0`.

The tool checks the following in the bracket file:

- every match has both slots;
- a played match (any total or winner shown) has exactly one `1` and one `0`;
- each filled total equals round_1 + round_2 + round_3 (skipped when a round is `-`);
- `shootoff` ends with the total (the rule below, "Shoot-offs");
- `place` is filled only on final and third-place rows.

## Shoot-offs (one rule for both files)

The column is called `shootoff` in both files. Some protocols print the
shoot-off and the total in one cell, e.g. `1+33` (a shoot-off of 1 on a total
of 33). The rule:

- `shootoff` holds the shoot-off **and then the total**, joined by `+`,
  exactly like the combined cell: `1+33`. A shoot-off over several arrows or
  phases printed as `9+1+33` is written like that.
- `total` holds the total alone: `33`.
- When the protocol prints the shoot-off in its own place (not combined with
  the total), write it the same way: shoot-off, `+`, total (`1+33`).
- No shoot-off printed: `-`.

The tool checks that the last part of `shootoff` equals `total` and stops
with the file and line otherwise. The shoot-off score is the sum of the parts
before the total (`1+33` → 1, `9+1+33` → 10).

## Before starting

Decide with the owner, on one real page:

1. that the qualification and bracket sheets carry the columns above;
2. how the printed shoot-off looks, and that the rule "shoot-off, `+`,
   total" (`1+33`) reads it right;
3. whether places are printed for every athlete.

Then update this guide and the synthetic protocols (`lib/src/synth.dart`),
which follow the same conventions.
