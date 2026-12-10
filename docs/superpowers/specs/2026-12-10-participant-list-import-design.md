# Participant list from Excel → Nysana ID and QR (design)

Date: 2026-12-10. Owner's direction: `nysana-2027-direction` (path A). First
use: the tournament at the end of January 2027 (run on ALTYN ORDA).

## Flow

1. The organizer collects lists from the regions' head coaches (WhatsApp,
   Excel) and sends one file. The operator uploads it in the console
   (`apps/admin`, «Списки» → «Загрузить список»).
2. The console reads the file (.xlsx or .csv), shows rows it cannot take
   (with the reason) and the rest.
3. «Сверить с реестром»: each row is compared with the registry (same family
   and given name in any stored form; birth year marked). A row with no
   look-alike becomes a new profile; with exactly one look-alike born the same
   year it is linked to that person; otherwise the operator chooses.
4. «Создать ID и коды»: one transaction. New people get a Nysana ID
   (KZ-NNNNN); every free profile gets a one-time claim code.
5. The list page gives the **QR sheet** (A4 PDF, 8 cut-out cards, kk+ru, by
   region and team) and a **CSV with Nysana IDs** for ALTYN ORDA and the
   organizer, so results coming back from ALTYN ORDA carry the ID.
6. At accreditation the archer gets the card and signs the paper consent.
   The operator marks consent per person on the list page (or it came in the
   file).
7. The archer scans the QR → `/c/<code>` in the archers' app → signs in
   (Google or an email code) → «Да, это я» → the profile is theirs. A child's
   card is taken by a parent or coach («Я родитель» / «Я тренер»): the
   profile becomes their ward.

## The file

Headers in kk, ru or en, any order, a title above the table is fine. The
console offers a template (`Шаблон Excel`).

| Column | Required | Notes |
|---|---|---|
| № | no | ignored |
| Фамилия / Имя / Отчество, or one «ФИО» | yes | ALL CAPS is fixed to Title Case. A Kazakh letter → kk form, Latin → latin form, else ru |
| Латиница | no | «Testov Arman» → latin form |
| Дата рождения or год рождения | yes | `05.03.1990`, `1990-03-05`, an Excel date, or a year alone |
| Пол | no | м/ж, ер/әйел, m/f |
| Регион, Команда | no | stored on the list row, not on the person |
| Согласие на публикацию имени | no | да/нет, иә/жоқ, yes/no, +/-; empty = not collected yet |
| Страна | no | default KZ |

Rows held back: no name, no or bad birth date, bad sex or consent value, the
same name and birth year twice in the file. They are listed; the operator
fixes the file and uploads them later as another list.

## Decisions taken here (owner may change)

- **Birth year only** is accepted: the person gets no invented birth date
  (`birth_date` stays empty); the year is kept on the list row and used for
  matching. A person who may be under 18 this year is created as a **child
  profile** (`is_minor_profile`), so the child protections apply.
- **Child profiles from a list**: the guardian-consent mark is recorded by
  the operator — the list comes from the team's representative, as with
  `create_managed_person`.
- **Claim by code needs no operator review**: holding the card's code is the
  proof (unlike «Это я» requests, which go to the queue). A code works once;
  the operator can issue a new one (the old stops working). An adult takes
  their own profile only; a child's profile is taken only as parent/coach.
- **Code**: 10 characters without look-alikes (`ABCDE-FGHJK`, ~49 bits),
  typed in any case with or without the dash. Stored in the private schema
  (the sheet can be printed again). A code of a record later merged into
  another leads to the surviving record.
- **Paper consent** is `consent_source = paper_form`, recorded by the
  operator; «нет» removes `results_publication` (names stay hidden). Without
  consent public pages show «Участник № N» as before.
- An account that already has its own profile cannot take a second one by
  code: the screen tells them it is a duplicate for the operator to merge.

## Server (migration `20261210000200_participant_lists.sql`, schema 4.5)

Private tables `participant_list`, `participant_list_row`, `claim_code`.
Operator functions: `operator_match_participants`,
`operator_import_participants` (idempotent by the list id the console
generates: a repeated send answers `list_exists`), `operator_participant_lists`,
`operator_participant_list`, `operator_reissue_claim_code`,
`operator_record_consent`. Archer functions: `claim_code_preview`,
`claim_profile_with_code`. Tests: `supabase/tests/participant_lists.test.sql`.

## Deployment

- Apply the migration to the cloud project; the worker expects schema 4.5.
- Build the console with `NYSANA_PUBLIC_URL` = the archers' web app address
  (the QR opens `<address>/c/<code>`); without it the QR sheet is off.
- Old `.xls` files are not read: save as `.xlsx` in Excel.

## Open

- Whether the January regulations add columns (category, discipline, coach).
- Bibs: ALTYN ORDA assigns them; the CSV carries the ID so the results
  transfer can match by it.
