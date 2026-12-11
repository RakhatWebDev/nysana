# January tournament: announced ahead, results carried over stage by stage (design)

Date: 2026-12-11. System map tasks **T04** (create the January tournament and
its programmes in Nysana ahead of time) and **T03** (repeatable per-stage
transfer of results from ALTYN ORDA on the tournament day). Direction:
`nysana-2027-direction` — the January tournament runs on the old ALTYN ORDA
system; Nysana shows it («Скоро», «я в турнире», results during the day).

Both are commands of `tools/atyrau` (the ALTYN ORDA import tool): they write
through the same `nysana_import` role, the same deterministic ids and the
same structure code as the Atyrau import, so one tournament is first
announced and later filled by the import without a second copy.

## The chain

```
participant list (Excel) ──admin console──▶ Nysana IDs, QR cards, CSV with IDs
                                                    │
                    registration.csv  ◀─────────────┘  (+ Category, Disciplines, Country)
                       │          │
         atyrau announce          └──▶ ALTYN ORDA «Импорт CSV» (same file)
         (T04, once + on changes)
                       │
   Nysana: tournament «Скоро», programmes, entries ─▶ «Мои турниры» in the app
                                                    │
 tournament day: ALTYN ORDA Firestore ─export─▶ atyrau import --live (T03, every 15 min / after each stage)
                                                    │
   Nysana: «Идёт», qualification ends, ties, brackets round by round ─▶ app
                                                    │
 end of the day: atyrau import --live --final ─▶ «Завершён», 5c rule for an unplayed final
```

## T04: `atyrau announce`

```
dart run bin/atyrau.dart announce --tournament tournament.yaml \
    --registration registration.csv --db <url> --operator <app_user id> \
    [--report announce_report.md]
```

`tournament.yaml` (no personal data, can live in the repository):

```yaml
slug: altyn-orda-2027-01          # every id derives from it; never change it later
name: {kk: "...", ru: "...", en: "..."}
starts_on: 2027-01-28
ends_on: 2027-01-30
venue: Алматы
timezone: Asia/Almaty
visibility: private               # private (default) | unlisted | public
programs:                         # ALTYN ORDA disciplines × categories
  - {discipline: Puta, category: Mens}
  - {discipline: Jamby, category: Womens, bracket_size: 16}   # default 32
```

`registration.csv` is the ALTYN ORDA CSV import format plus one column, so the
same file goes into ALTYN ORDA unchanged (its parser ignores unknown
columns): `FullName,Country,Category,Disciplines,NysanaId` — category
`Mens`/`Womens` (also `муж`/`жен`, `м`/`ж`), disciplines `Puta|Jamby|Qalqan`,
Nysana ID `KZ-10004` (or `10004`). Comma separated, as ALTYN ORDA reads it,
so no commas inside names. It holds names: it stays on the operator's computer
like the Firestore export.

What it does (idempotent, a repeat run adds only what is missing):

- the organiser ALTYN ORDA, the tournament with `status = entries_open`
  («Скоро» in the app), `import_mode = true`, the visibility from the file;
  name, dates, venue and visibility are updated on a repeat run while no
  stage has started;
- categories, disciplines (ALTYN ORDA presets, input `end_total` as in the
  Atyrau import), a competition with a qualification and a bracket stage per
  programme, delegations by country;
- one entry per person and programme, linked to the person by Nysana ID
  (`entry_member`), id `entry/<discipline>/nysana/<KZ-…>`. The person is
  looked up by `nysana_no` and followed through `merged_into`; an unknown or
  removed ID stops the command before anything is written.

People see it at once: `person_competition_entries` already returns entries in
public tournaments, and the Competitions tab already lists `entries_open`
tournaments as «Скоро» and own ones under «Мои». Keep `visibility: private`
until the organizer agrees, then rerun with `public`.

Removed rows are reported (`in Nysana, not in the file`), never deleted: an
entry dropped before the start is withdrawn by an operator (later: admin
console). Rows added later are added on the next run while the programme has
not started.

## T03: `atyrau import --live`

Who: the operator (Rakhat or an assistant) with the ALTYN ORDA admin login and
the Nysana database URL. Where: the operator's laptop at the venue — the
export holds names and never leaves it (as for Atyrau). How often: after each
stage (a programme's qualification, each bracket round) and, to look live, on a
timer every 15 minutes (`tools/atyrau/scripts/live_sync.ps1`). A full export
of a tournament of ~200 athletes is ~1–2 thousand Firestore reads; 40 runs a
day stay near the free quota (pennies on Blaze).

```
node tools/backup_firestore.mjs --full --out $WORK/export     # old repo, read only
dart run bin/atyrau.dart import $WORK/export --live \
    --registration registration.csv --slug altyn-orda-2027-01 \
    --db <url> --operator <app_user id> [--final]
```

`--live` changes the Atyrau import (built for a finished tournament) in five
places:

1. **Link to the announced entries.** An ALTYN ORDA athlete is the announced
   person when its document has a `nysanaId` field (if ALTYN ORDA gets one —
   T02) or when exactly one row of `registration.csv` has the same
   (normalised) FullName, Country and Category. Linked athletes go to the
   registry as `link` (kept in `registry_decisions.yaml`) and use the announced
   entry. Others (late registrations) are created as in Atyrau and reported;
   a wrong link is fixed in `registry_decisions.yaml` before the stage starts.
2. **Stable event times.** Every event already in the journal is resent with
   its journal time, so an unchanged result is a `duplicate` (the time is part
   of the event hash, and ALTYN ORDA's `lastEnteredAt` moves with every end).
   A `duplicate_mismatch` therefore means *the result changed in ALTYN ORDA
   after it was carried over*: it is reported (`changed_after_transfer`), and
   the stage is not certified. Corrections are not sent automatically in this
   version.
3. **The qualification field** is every registered athlete of the programme
   with a target place, not only those who already shot; the stage starts on
   the first run that sees an end.
4. **Nothing is closed early.** Ties, `stage.legacy_certified` and the bracket
   start only when the qualification is over: every athlete has all ends, or
   ALTYN ORDA already has bracket matches for the programme (then an athlete
   without a single end is `dns`, `legacy_did_not_start`). A bracket is
   certified only when all its matches are finished. The unplayed-final rule
   (5c) and closing the tournament happen only with `--final`.
5. **Status.** The first live run sets the tournament `running` («Идёт»);
   `--final` sets `closed`.

Each run folds its own tournament with the in-process worker (as the Atyrau
cloud import did), so no always-on worker is needed for January.

## Not in this version

- Sending `score.corrected` for results changed after transfer (reported
  instead; the operator decides).
- Withdrawing announced entries from the console.
- A server-side scheduler: the timer runs on the operator's laptop.
