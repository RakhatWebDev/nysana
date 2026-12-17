# apps/admin — Nysana Admin

The platform operator's web console (stage 1 plan, task 8). Only a platform
operator (`platform_staff.role = 'operator'`) gets past sign-in; anyone else
sees «Этот аккаунт — не администратор платформы». The server checks the role
again on every call.

- **Заявки** — profile requests: waiting (oldest first) · approved ·
  rejected. A card shows who asks (email), whose profile (Nysana ID, name,
  year), who created and manages it. Approve (optionally ending the current
  managers' access) or reject with a reason.
- **Люди** — search by name (every word, any of the kk/ru/latin forms) or by
  number (`KZ-10001`, `10001`); the operator's card with the birth date,
  account, managers, merges and requests; merge a duplicate into the record
  that stays, and undo a merge; **Скрыть имя** / **Показать имя** when a
  person asks (task T07): tables show «Участник № N» with place and score,
  no personal page; the hide beats both the organizer's basis and the
  person's own consent, covers the whole merge tree, and an optional note
  records who asked.

- **Пилот** — pilot feedback (spec
  `docs/superpowers/specs/2026-12-17-pilot-prep-design.md`, part 1): the
  archers' «Сообщить о проблеме» reports (new first, «Разобрано»,
  screenshot on demand), crashes grouped by error, and the anonymous weekly
  counter (installs that opened the app, finished a training, top screens).
  Server: `supabase/migrations/20261222001400_pilot_feedback.sql`, tested by
  `supabase/tests/pilot_feedback.test.sql`.

Stage 2 adds the tournament builder to this app.

```
lib/main.dart       bootstrap: config, Supabase, Nysana ID, operator API
lib/app/            AdminApp, the router, AdminShell (sign-in / denied / console)
lib/data/           OperatorRepository over the operator_* RPCs, types, errors
lib/features/       auth (sign-in, denied), requests, people
lib/shared/         config, preferences (language), texts, PersonTile
lib/l10n/           app_kk.arb, app_ru.arb, app_en.arb → generated/
```

Server side: `supabase/migrations/20261209000200_operator_console.sql`
(`operator_profile_requests`, `operator_pending_count`,
`operator_find_people`, `operator_person`, guarded `merge_person` /
`unmerge_person`), tested by `supabase/tests/operator_console.test.sql`.
Approval is the existing `resolve_profile_request`. The name hide:
`supabase/migrations/20261211001100_name_hide.sql`
(`operator_set_name_hidden`, `name_hide` on `operator_person`), tested by
`supabase/tests/name_hide.test.sql`.

## Commands

From `apps/admin`:

```sh
flutter pub get
flutter gen-l10n                 # after editing lib/l10n/*.arb; commit generated/
dart format .
flutter analyze --fatal-infos
flutter test
flutter build web --release      # → build/web
```

Configuration is the same `--dart-define` set as `apps/nysana`
(`config/example.json`; real values in the gitignored `config/<name>.json`,
anon key only).

## Locally

Against the local stack (`npx supabase start` at the repo root), on port 3001
(already in the local Auth redirect list):

```sh
flutter run -d web-server --web-hostname 127.0.0.1 --web-port 3001 \
  --dart-define-from-file=config/local.json
```

Sign in with any email: the code arrives in Mailpit (http://127.0.0.1:54324).
The account is not an operator yet; make it one in the local database:

```sql
insert into public.app_user (id)
  select id from auth.users where email = 'you@example.kz'
  on conflict do nothing;
insert into public.platform_staff (user_id, role)
  select id, 'operator' from auth.users where email = 'you@example.kz';
```

Reload the page. Addresses are path URLs (`/requests`, `/people/<id>`), so a
static server for `build/web` needs a fallback to `index.html`.

## CI

`.github/workflows/admin.yml`: generated strings and lock up to date,
format, analyze, tests, web build (unconfigured, no secrets). The
`operator_*` functions run in `db.yml` (pgTAP).
