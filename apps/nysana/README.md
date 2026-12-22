# apps/nysana — Nysana Live

The one Nysana Live app for Android, iPhone and the web (platform spec §4.1): five
tabs (Главная · Турниры · Лига · Тренировки · Профиль), each section a module
under `lib/features/`. Built on `packages/ui` (theme, components) and
`packages/id` (Nysana ID). Android application id and iOS bundle id:
`kz.nysana.live`.

```
lib/main.dart       bootstrap: config, preferences, Supabase, Nysana ID
lib/app/            NysanaApp, the router and the tab shell
lib/shared/         config.dart (defines), preferences.dart (language, theme)
lib/l10n/           app_kk.arb, app_ru.arb, app_en.arb → generated/
lib/features/       home, tournaments, league, training, judge, profile
```

A module never imports another module, `lib/app` or `main.dart`
(`test/module_boundaries_test.dart`). Colours and sizes come only from
`packages/ui` (`test/no_color_literals_test.dart`). Every text is in the
three ARB files.

## Commands

From `apps/nysana`:

```sh
flutter pub get
flutter gen-l10n                 # after editing lib/l10n/*.arb; commit generated/
dart format .
flutter analyze --fatal-infos
flutter test

flutter build web --release      # → build/web
flutter build apk --release      # → build/app/outputs/flutter-apk/app-release.apk
```

Release APKs are signed with the local debug key for now (no upload key
yet).

The iPhone app builds only on a Mac: `.github/workflows/ios.yml` does it
without signing and takes screens on a simulator. What works there, Google
sign-in on iOS and the way to TestFlight: [docs/deploy/ios.md](../../docs/deploy/ios.md).

## Configuration (`--dart-define`)

| Define | What | Empty means |
|---|---|---|
| `NYSANA_API_URL` | Supabase project URL | not configured |
| `NYSANA_ANON_KEY` | the anon (publishable) key | not configured |
| `NYSANA_GOOGLE_WEB_CLIENT_ID` | web OAuth client id (also the phones' server client id) | no Google sign-in |
| `NYSANA_GOOGLE_IOS_CLIENT_ID` | iOS OAuth client id | no Google sign-in on iPhone, the email code only |
| `NYSANA_OAUTH_REDIRECT_URL` | where Google's page returns to on the web | the app's own origin |
| `NYSANA_PUBLIC_URL` | the web address profile links and QR codes point to (`…/p/KZ-10001`) | the web app's own origin; no link on a phone |
| `NYSANA_PILOT` | `false`: no pilot counter or crash records (automatic runs) | on |

`config/example.json` lists them. Put real values in `config/<name>.json`
(gitignored; only `example.json` is committed) and pass
`--dart-define-from-file=config/<name>.json`. Only ever the anon key: never a
service-role key, secret key or JWT secret, and never the output of
`supabase status -o env`.

Without `NYSANA_API_URL` and `NYSANA_ANON_KEY` the app runs unconfigured: a
guest-only shell that never contacts a server, and `/sign-in` says the build
is not connected. CI builds this way. Google sign-in shows only when
`NYSANA_GOOGLE_WEB_CLIENT_ID` is set.

### Sign-in and the registry

`/sign-in` is Google and an email code (`IdSignInPanel`, packages/id). A
person signed in without a profile goes on to `/me/find`: name and year of
birth → similar records; «Это я» on a record without an owner sends a
request to the platform administrator; «Меня здесь нет» → a short form →
`register_self` → the new Nysana ID number. Profile offers the same step
(«Найти себя») and shows a pending request.

### The local stack

`config/local.json`, from the repo root's `npx supabase status` (the anon key
only):

```json
{
  "NYSANA_API_URL": "http://127.0.0.1:54321",
  "NYSANA_ANON_KEY": "<local anon key>",
  "NYSANA_GOOGLE_WEB_CLIENT_ID": "",
  "NYSANA_OAUTH_REDIRECT_URL": "",
  "NYSANA_PUBLIC_URL": ""
}
```

## Running

Web, on the port the local Auth site URL expects (`http://127.0.0.1:3000`):

```sh
flutter run -d web-server --web-hostname 127.0.0.1 --web-port 3000 \
  --dart-define-from-file=config/local.json
```

Addresses are path URLs (`/p/KZ-10001`, no `#`). Check reloads with
`flutter run -d web-server`, which falls back to `index.html`; serving
`build/web` with a plain static server needs an SPA fallback to `index.html`.

A phone over USB, against the local stack: the debug build may use
cleartext HTTP (debug manifest only), and `adb reverse` maps the phone's
`127.0.0.1:54321` to this machine, so `config/local.json` works unchanged
(there is no emulator URL):

```sh
adb reverse tcp:54321 tcp:54321
flutter build apk --debug --dart-define-from-file=config/local.json
adb install -r build/app/outputs/flutter-apk/app-debug.apk
```

## Google sign-in keys

The Android OAuth client needs the SHA-1 of the signing key. For the local
debug key:

```sh
keytool -list -v -keystore "$USERPROFILE/.android/debug.keystore" \
  -alias androiddebugkey -storepass android -keypass android
```

(`~/.android/debug.keystore` outside Windows.) CI makes a fresh debug key per
run, so Android Google sign-in is checked on a locally built APK.

The machine's debug key may already be registered for `kz.nysana.live` in
another Google Cloud project (Google refuses the same package and SHA-1
twice). The app then signs with its own development key: create
`android/key.properties` (never committed; `.gitignore` covers it and every
keystore) with

```properties
devStoreFile=C:/Users/<you>/.android/nysana-dev.keystore
devStorePassword=…
devKeyAlias=nysana-dev
devKeyPassword=…
```

and a keystore made by `keytool -genkeypair -v -keystore <path> -alias
nysana-dev -keyalg RSA -keysize 2048 -validity 10000`. Debug and release
builds use it when the file exists; register its SHA-1 as the Android OAuth
client. Without the file the builds fall back to the debug key.

## CI

`.github/workflows/app.yml`: generated strings and `pubspec.lock` up to date,
format, analyze, tests and the web build; then the release APK, uploaded as
the artifact `nysana-apk` (kept 7 days). No secrets and no defines: both
builds are unconfigured.
