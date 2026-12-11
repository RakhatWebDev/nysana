# tools/atyrau

Import and acceptance tool for ALTYN ORDA Atyrau (subproject 5).
Design: `docs/superpowers/specs/2026-09-29-nysana-import-design.md`.

Commands: `synth`, `precheck`, `reconcile`, `import`, `recompute`,
`compare`, and `run` (the four steps in one command). Exit codes: 0 success,
1 error, 2 undescribed discrepancies or unresolved precheck items.

**The owner's runbook for the real run is at the end: [Owner's runbook](#owners-runbook-the-real-run).**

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
entered as end totals; `format_param/bracket_size/<D>/<C>` for a programme
whose `bracket_config` size is not the preset's 32 — decided `format_param`,
the import gives that programme a bracket of that size, fixed, in its own
tournament discipline, and compare checks against it; a size that is not a
power of two is refused with an error; a programme without a
`bracket_config` document gets `bracket_config_missing/bracket_config/<D>/<C>`
and the import refuses it until it is decided
`{decision: format_param, bracket_size: N}` — any other decision there, or
`bracket_size` on any other id, is an error of the decisions file, exit 1);
`fix` = corrected before
import. Info findings (stale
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
flags (all listed in `import_report.md`). A final that did not take place (no
round scores and no winner after the semifinals) is imported as both
finalists `dns` on the bracket stage — the only `entry.status_changed` the
import sends: the core makes the final void (owner answer 5c: no 1st place,
both finalists 2nd, the bronze match 4th and 5th); their qualification is
untouched.

## Announce and live transfer (a tournament run on ALTYN ORDA)

Design: `docs/superpowers/specs/2026-12-11-january-tournament-announce-and-live-transfer-design.md`
(system map T04, T03).

```
dart run bin/atyrau.dart announce --tournament tournament.yaml \
    --registration registration.csv --db <url> --operator <app_user id>
```

Creates the tournament ahead of time (`entries_open`: «Скоро» in the app),
its programmes and one entry per listed person and programme, linked by
Nysana ID. `registration.csv` is the ALTYN ORDA CSV import format plus a
column: `FullName,Country,Category,Disciplines,NysanaId` (the same file goes
into ALTYN ORDA). Rerun after list changes or to change visibility
(`tournament.yaml: visibility: public`); it adds what is missing and never
deletes. Unknown or removed Nysana IDs stop it before writing.

On the tournament day:

```
dart run bin/atyrau.dart import <export> --live --registration registration.csv \
    --slug <slug of tournament.yaml> --db <url> --operator <app_user id> [--final]
```

or `scripts/live_sync.ps1` (export → import → delete the export, every 15
minutes or `-Once`). `--live` links ALTYN ORDA athletes to the announced
people (the athlete's `nysanaId` field, which ALTYN ORDA's CSV import fills
from the `NysanaId` column, else exactly one registration row
with the same FullName, Country and Category), resends known events with
their journal time (an unchanged result is a `duplicate`; a
`duplicate_mismatch` is a result changed in ALTYN ORDA after the transfer and
keeps its stage uncertified), and certifies only what is over: a
qualification when every athlete has all ends or ALTYN ORDA already built the
bracket, a bracket when all its matches are finished. The tournament is
`running` until `--final`, which applies the unplayed-final rule (5c) and
closes it. Exit 2 when something needs the operator (see the report).

## Recompute

```
dart run bin/atyrau.dart recompute --db <url> [--force]
```

Runs the real worker (`nysana_worker`: `WorkerLoop` and `RecomputeQueue`) in
the process, like its main loop, until the recompute queue is empty and every
tournament's cursor is at the horizon. It folds **every** tournament with
pending work in the database, not only the imported one, so it has the same
guard as `run`: a local database URL only (always), and it refuses a database
holding a tournament that is not an import one (`import_owned = false`)
unless `--force`. Exit 1 when refused or when a recompute job failed.

## Compare

```
dart run bin/atyrau.dart compare <export> <expected> --db <url> \
    [--corrections known_corrections.yaml] [--slug …] [--report compare_report.md]
```

Compares three sources item by item (core spec §7.6): the core (the
projections after `recompute`), the Firestore export and the reconciled
protocols in `<expected>`. `<expected>/unreconciled.csv` (written by
`reconcile` with the protocols) must be there, else compare refuses with
exit 1. Items, named by target and position (never by
name):

| item id | what |
|---|---|
| `qualification/<D>/<C>/<12A>/place`, `…/total` | qualification place and total of every entry |
| `bracket/<D>/<C>/size` | bracket size: the core's structure, `bracket_config`, the protocol's first stage |
| `bracket/<D>/<C>/<stage>/<n>/slot<k>/athlete` | the pairs, round by round, with positions (`bye` for an empty first-round slot) |
| `…/round_1` … `round_3`, `…/shootoff`, `…/total`, `…/winner` | the score and the winner of every match |
| `bracket/<D>/<C>/final/1/slot<k>/place`, `…/third/1/…/place` | final and third-place match places (5c: an unplayed final gives no 1st, both finalists 2nd, the bronze match 4th and 5th) |
| `…/row`, `…/unmatched` | coverage: an entry or match slot without a protocol row; a protocol row that matches nothing imported |
| `unreconciled/<file>/<key>` | a row of `<expected>/unreconciled.csv`: the copies disagree |

Each discrepancy gets the verdict of the §7.6 table: `core_bug` (core ≠
Firestore = protocol), `protocol_edit` (core = Firestore ≠ protocol: a hand
edit of the protocol or a transcription error), `firestore_error` (core =
protocol ≠ Firestore: an error of the old data), `manual` (all differ, or
core ≠ Firestore without a protocol row), `coverage`, `unreconciled`.

A discrepancy is described only by a `known_corrections.yaml` entry that
names its item id **and pins the approved values** exactly as compare prints
them (`-` = no value, `(none)` = no such item):

```yaml
corrections:
  - id: countback-below-the-cut
    category: legacy_rule
    what: Equal totals below the cut have distinct places in the old app.
    why: The old app orders them by countback, then by name.
    approved_by: <who approved, and when>
    items:
      - {id: qualification/Jamby/Mens/7C/place, core: '33', firestore: '34', protocol: '34'}
```

Every field is required; an item belongs to one entry. When any of the three
values (and so the verdict) differs from the approved ones — a retyped
protocol cell, a changed core result — the item is undescribed again, with
the reason "described values changed" (exit 2).

The category must fit the verdict of the pinned values, else the file is
refused (exit 1):

| category | describes |
|---|---|
| `legacy_rule` (§7.6) | `core_bug` (the core applies the regulation, the old app its own rule, e.g. countback), `manual` |
| `tie_order_protocol` (§7.6) | `firestore_error` (the core took the protocol's order), `manual` |
| `boundary_order_firestore` (§7.6) | `protocol_edit` (the core took Firestore's order, the protocol shows none or another), `manual` |
| `protocol_edit` | `protocol_edit` (a hand edit or a transcription error, checked against the PDF), `coverage` (e.g. a lost protocol page) |
| `data_error` | `firestore_error` (an old-data error decided in precheck), `manual` |

`protocol_edit`, `data_error` and the verdict `firestore_error` are the
accepted addition to §7.6 (subproject 5 spec §4.1). Unreconciled rows cannot
be described: check the PDF and reconcile again. Exit 2 while any
discrepancy is undescribed; `compare_report.md` lists each one (item, the
three values, verdict, why it is undescribed), the described ones with their
entry, correction items that match nothing, and the protocol coverage. The
report prints the entry id and category only, never its free text; an approved value is
printed as it is only when it looks like a value compare prints (a number,
`-`, `(none)`, a target key such as `12A`, `bye`, a coverage word), else
masked (`value #<hash8> (N chars)`).

## Run: the whole acceptance in one command

```
dart run bin/atyrau.dart run --export <export dir> --expected <expected dir> \
    [--decisions precheck_decisions.yaml] [--corrections known_corrections.yaml] \
    [--registry <out>/registry_decisions.yaml] [--operator <app_user id>] \
    [--out <reports dir>] [--slug altyn-orda-atyrau-2026] [--reset]
```

`precheck → import → recompute → compare`, stopping at the first step that
exits non-zero (the run's exit code is that step's). Before anything is
touched it checks its input paths (the export and its `manifest.json`, the
expected folder and its protocol files, the folder of `--registry`): exit 1
with one line per missing path. A missing `--decisions` or `--corrections`
file is not an error (the first run has none): the run says so, and
precheck / compare take an empty set. The four reports go to
`--out`. The run is for a **clean local Supabase stack only**:

- the database URL must be local (127.0.0.1 / localhost), else exit 1;
- `--reset` runs `npx supabase db reset` first (in the nearest directory
  above with `supabase/config.toml`, or `--supabase-dir`). This deletes
  everything in the local database;
- without `--reset`, the run refuses a database that holds any tournament
  other than the imported one (the in-process worker folds every tournament
  with pending work);
- without `--operator`, the run creates (when missing) a local operator
  account: an `app_user` linked to a `person` with the code `OPERATOR` (no
  name). All imported events and registry claims are authored by it.

On the synthetic data (what CI runs, `.github/workflows/atyrau.yml`):

```
dart run bin/atyrau.dart synth --seed 1 --out /tmp/synth
dart run bin/atyrau.dart reconcile /tmp/synth/protocols/copy_a \
    /tmp/synth/protocols/copy_b_checked --out /tmp/synth/expected
dart run bin/atyrau.dart run --reset --export /tmp/synth/export \
    --expected /tmp/synth/expected \
    --decisions /tmp/synth/precheck_decisions.yaml \
    --corrections /tmp/synth/known_corrections.yaml --out /tmp/synth/reports
```

exits 0.

## Owner's runbook (the real run)

The real export and the protocol PDFs contain personal data. They never go
into the repository or the cloud; they live in an encrypted archive on the
owner's disk (spec §6, owner answer 8). Everything below runs on the owner's
computer.

Three folders, used by absolute path throughout (each step says where it
runs):

- `~/atyrau-work` — the owner's work folder, outside every repository: it
  holds only the encrypted archive `~/atyrau-work/atyrau-2026.7z`;
- `$WORK` — a temporary decrypted copy, created in step 3 and deleted in
  step 8 of every session;
- `<repo>` — your checkout of this repository (for example `~/nysana`);
  the tool runs in `<repo>/tools/atyrau`.

Do every step of one session in the same terminal: `$WORK` is a shell
variable. In a new terminal set it again (`WORK=<the folder step 3
printed>`).

### 0. Once (in `<repo>`)

- This repository, Dart 3.10, Node 22 (`npm ci` in `<repo>`), Docker.
- A **clean local** Supabase stack, in `<repo>`: `npx supabase start -x
  studio,imgproxy,storage-api,edge-runtime,logflare,vector,mailpit,postgres-meta`.
  Never point the tool at a shared or production database: `recompute` (and
  `run`) fold every tournament in the database, and `run --reset` wipes it.
- 7-Zip (`7z`) or `age` for the archive.
- `mkdir -p ~/atyrau-work`

### 1. Export Firestore (in the old repository, read only)

```
cd ~/asia_championsip            # your checkout of the old app
# The script signs in with BACKUP_EMAIL / BACKUP_PASSWORD (or a
# tools/backup_credentials.json, git-ignored). Prefer the variables, for this
# shell only, and write the export OUTSIDE any repository:
export BACKUP_EMAIL='<admin e-mail>'
read -rs BACKUP_PASSWORD && export BACKUP_PASSWORD
node tools/backup_firestore.mjs --full --out ~/atyrau-work/atyrau-export
unset BACKUP_EMAIL BACKUP_PASSWORD
```

All collections and subcollections with a SHA-256 manifest. `--out` must not
be inside this repository or the old one (a stray `git add` would publish
personal data).

### 2. Encrypt at once, delete the plain copy (in `~/atyrau-work`)

Put the export folder and the organisers' protocol PDFs (copied to
`~/atyrau-work/protocols-pdf`) into one archive, then delete both plain
copies:

```
cd ~/atyrau-work
7z a -p -mhe=on ~/atyrau-work/atyrau-2026.7z atyrau-export protocols-pdf   # AES-256; -mhe=on hides the file names too
# or: tar czf - atyrau-export protocols-pdf | age -p > ~/atyrau-work/atyrau-2026.tar.gz.age
rm -rf atyrau-export protocols-pdf
```

Keep `~/atyrau-work/atyrau-2026.7z` (and its password) only on the owner's
disk and its backup. Steps 1–2 run once; every later session starts at
step 3.

### 3. Decrypt into a temporary folder (in `~/atyrau-work`)

```
cd ~/atyrau-work
WORK=$(mktemp -d) && echo "$WORK"
7z x -o"$WORK" ~/atyrau-work/atyrau-2026.7z
# or: age -d ~/atyrau-work/atyrau-2026.tar.gz.age | tar xzf - -C "$WORK"
```

`$WORK` now holds `atyrau-export/`, `protocols-pdf/` and, from the second
session on, what step 8 saved: the protocol copies `copy_a/`, `copy_b/`, the
decision files `precheck_decisions.yaml` (your precheck decisions) and
`registry_decisions.yaml` (which person each athlete became), and
`reports/`. The decision files hold ids only, but they are tied to the real
export; they go back into the archive at the end of every session (step 8).

### 4. Protocols: two copies, reconciled (in `<repo>/tools/atyrau`)

Two people transcribe the PDFs in `$WORK/protocols-pdf` independently into
copies of the templates, `$WORK/copy_a/` and `$WORK/copy_b/` (keys only, no
names; `templates/README.md`, confirm it on one real page first):

First session only — later sessions already have the transcriptions restored
from the archive in step 3, and copying the templates again would overwrite
them. `cp -n` never overwrites an existing file, so the block is safe to run
anyway:

```
mkdir -p "$WORK/copy_a" "$WORK/copy_b" "$WORK/reports"
cp -n <repo>/tools/atyrau/templates/protocol_*.csv "$WORK/copy_a/"
cp -n <repo>/tools/atyrau/templates/protocol_*.csv "$WORK/copy_b/"
```

Then:

```
cd <repo>/tools/atyrau
dart run bin/atyrau.dart reconcile "$WORK/copy_a" "$WORK/copy_b" \
    --out <repo>/acceptance/atyrau/expected \
    --report "$WORK/reports/reconcile_report.md"
```

Repeat after correcting the wrong copy against the PDF until the command
exits 0 and `<repo>/acceptance/atyrau/expected/unreconciled.csv` has no rows
(`compare` fails on every unreconciled row, and refuses to run without that
file). The expected files hold keys and numbers only and belong in the
repository.

### 5. Run (in `<repo>/tools/atyrau`)

```
cd <repo>/tools/atyrau
dart run bin/atyrau.dart run --reset \
    --export "$WORK/atyrau-export" \
    --expected <repo>/acceptance/atyrau/expected \
    --decisions "$WORK/precheck_decisions.yaml" \
    --registry "$WORK/registry_decisions.yaml" \
    --corrections <repo>/acceptance/atyrau/known_corrections.yaml \
    --out "$WORK/reports"
```

Before it touches the database the run checks that the export and expected
folders exist (exit 1 with a message otherwise). The decision and
corrections files may be missing: on the first run there are none yet, the
run says so and goes on with none — precheck lists every item to decide,
compare lists every discrepancy to describe.

The operator. By default the run creates a local operator account after the
reset (an `app_user` linked to a `person` coded `OPERATOR`) and imports as
it. To import under a specific operator account instead: reset by hand, then
create or link that operator's `app_user` (it must be linked to a `person`,
else every event is refused with `no_person`), and run without `--reset`:

```
cd <repo>
npx supabase db reset
psql postgres://postgres:postgres@127.0.0.1:54322/postgres <<'SQL'
insert into auth.users (id, email, aud, role)
  values ('<uuid>', '<operator e-mail>', 'authenticated', 'authenticated');
insert into public.person (id, family_name, given_name)
  values ('<person uuid>', 'OPERATOR', '<code, no real name needed>');
insert into public.app_user (id, person_id) values ('<uuid>', '<person uuid>');
SQL
cd <repo>/tools/atyrau
dart run bin/atyrau.dart run --operator <uuid> --export … (as above, without --reset)
```

### 6. Decide on the reports

The run stops at the first step that does not exit 0. Its report is in
`$WORK/reports`:

- `precheck_report.md` (exit 2): decide every item in
  `$WORK/precheck_decisions.yaml` — `data_error` (an error of the old data,
  imported with a mark), `format_param` (a format parameter), `fix`
  (corrected before import) — and give every resolved protest its outcome
  (`protest_outcomes`: upheld or rejected).
- `import_report.md` (exit 2): events not accepted, core flags, core
  projection problems, uncertified stages, bracket divergence. Winners
  without a score, inferred times, byes, unplayed matches and archives are
  information.
- `compare_report.md` (exit 2): for every undescribed discrepancy, either
  remove its cause (a transcription error: correct the copy against the PDF
  and reconcile again, step 4; an old-data error: decide it in precheck) or
  describe it in `<repo>/acceptance/atyrau/known_corrections.yaml` (see
  "Compare": what, why, who approved, category, the exact item ids). How to
  read the verdict:
  `core_bug` (core ≠ Firestore = protocol) — report it, unless it is a rule
  of the old app (`legacy_rule`, e.g. countback below the cut) or a tie order
  taken from the protocol (`tie_order_protocol`); `protocol_edit` (core =
  Firestore ≠ protocol) — check the PDF: a transcription error is fixed in
  the copies, a hand edit by the organisers is described with category
  `protocol_edit`; `firestore_error` (core = protocol ≠ Firestore) — an
  error of the old data, category `data_error` (it matches a precheck
  `data_error` decision); `manual` — look at all three. No names in that file — it
  goes into the repository; for `approved_by` write a role and a date.

### 7. Repeat

Run step 5 again (always with `--reset`, or on the same clean stack) until
the run exits 0: zero undescribed discrepancies. Then the owner approves
`known_corrections.yaml` (commit it with the approval) — core spec §7.6.

### 8. Clean up after every session (in `~/atyrau-work`)

```
cd ~/atyrau-work
ARCHIVE=~/atyrau-work/atyrau-2026.7z
(cd "$WORK" && 7z u -p -mhe=on "$ARCHIVE" copy_a copy_b precheck_decisions.yaml registry_decisions.yaml reports)
# with age: tar the whole "$WORK" again and encrypt it into a new
# ~/atyrau-work/atyrau-2026.tar.gz.age
7z l -p "$ARCHIVE"   # check the decision files are in the archive BEFORE deleting
rm -rf "$WORK"
cd <repo> && git status   # nothing from the export may appear in the repository
```

### Windows notes (from the first real run, 2026-12)

The real run was done on Windows 11 with Docker Desktop and PowerShell.
What differed from the bash steps above:

- **Ports.** Windows (Hyper-V / WSL) can reserve whole port ranges, and the
  reserved ranges can change after a Docker reset or a reboot. The stack's
  default ports (544xx, database 54322) then fail to bind and
  `supabase start` / `db reset` fail. See the reserved ranges with
  `netsh int ipv4 show excludedportrange protocol=tcp` and move the local
  ports in your local `supabase/config.toml` (`[api] port`, `[db] port`,
  `shadow_port`, `[db.pooler] port`) outside them, without committing the
  change. Pass the matching `--db postgres://postgres:postgres@127.0.0.1:<db
  port>/postgres` to the tool: any 127.0.0.1 port counts as local.
- **Docker Desktop fails at start** with `sailor-ingest.sock: … The file
  cannot be accessed by the system`: a stale socket file in
  `%LOCALAPPDATA%\Docker\run`. Quit Docker Desktop, stop its processes,
  rename or remove that folder (after a reboot if Windows still holds it),
  start Docker Desktop once. Never start a second copy while the first is
  starting, and do not use "Reset to factory defaults": it deletes every
  container and volume on the machine, other projects' local databases too.
- **Export credentials in PowerShell** (instead of `read -rs`), for this
  shell only:

  ```powershell
  $env:BACKUP_EMAIL = Read-Host 'E-mail'
  $env:BACKUP_PASSWORD = [Runtime.InteropServices.Marshal]::PtrToStringBSTR(
    [Runtime.InteropServices.Marshal]::SecureStringToBSTR((Read-Host 'Password' -AsSecureString)))
  node backup_firestore.mjs --full --out "$env:USERPROFILE\atyrau-work\atyrau-export"
  Remove-Item Env:BACKUP_EMAIL, Env:BACKUP_PASSWORD
  ```

- **7-Zip password in PowerShell.** `7z a -p` asks for the password once,
  without a confirmation, and pasting into the console can send an extra
  Enter (an empty password to the next prompt). Read it twice, compare, pass
  it to 7-Zip and test the archive in the same command (or use the 7-Zip
  window, which has two password fields):

  ```powershell
  $s1 = Read-Host 'Password' -AsSecureString; $s2 = Read-Host 'Repeat' -AsSecureString
  $u = { param($s) [Runtime.InteropServices.Marshal]::PtrToStringBSTR([Runtime.InteropServices.Marshal]::SecureStringToBSTR($s)) }
  $p1 = & $u $s1; $p2 = & $u $s2
  if ($p1 -ceq $p2 -and $p1) {
    & "C:\Program Files\7-Zip\7z.exe" a "-p$p1" -mhe=on atyrau-2026.7z atyrau-work
    & "C:\Program Files\7-Zip\7z.exe" t "-p$p1" atyrau-2026.7z   # must say Everything is Ok
  } else { 'Passwords differ' }
  Remove-Variable s1, s2, p1, p2
  ```

  Delete the plain folder only after the test says `Everything is Ok` with
  the expected file count.
- Node 24 works as well as Node 22.

### Pseudonyms and where their table lives

The tool never writes a name: reports, `expected/` and `known_corrections.yaml`
name athletes by target and position (`12A`) or by Firestore document id, and
the synthetic data uses pseudonyms (`Synth M07 …`). The link from these keys
to real people exists only in the export itself and in
`registry_decisions.yaml` (athlete id → person id): **the table "pseudonym →
person" is kept only in the encrypted archive**, never in the repository.
Imported people get `consent_status = unknown` and are hidden on public pages
(owner answer 5b).

### 9. After acceptance

The local runbook ends at acceptance: the run exits 0 and the owner has
approved `known_corrections.yaml`. The local stack is only the acceptance
bench.

- Loading the accepted import into a target database (production) is out of
  scope for this subproject; it is decided with plan Task 11 or later.
- On **that target database**, once the import is loaded there and
  accepted, switch the tournament's import mode off. Until then keep it on:
  a repeat import needs it (with it off, a repeat answers
  `legacy_source_mismatch` instead of `duplicate`).

  ```sql
  update public.tournament
     set settings = jsonb_set(settings, '{import_mode}', 'false')
   where slug = 'altyn-orda-atyrau-2026';
  ```

  The switch is one way for the import role: the database refuses
  `nysana_import` turning `import_mode` back on (`import_mode_one_way`), so
  the import can no longer write to the tournament. Only a database
  operator (a superuser, outside the tool) could turn it on again. The
  tournament stays `closed`.
- Then freeze the ALTYN ORDA presets @1 (`frozen: true`) with the owner's
  precheck decisions — plan Task 11, the last step.
