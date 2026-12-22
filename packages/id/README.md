# nysana_id

Nysana ID for the apps (platform spec §3): sign-in by a one-time email code
(owner decision B: no passwords) and by Google over Supabase Auth, the
signed-in `Session` (own profile, wards, operator flag, pending claim) and
the Riverpod providers.

## Layers

```
app ──► IdRepository ◄── BackendIdRepository ──► IdBackend ◄── SupabaseIdBackend ──► SupabaseClient
          (interface)      (the state machine)    (thin seam)                      └► GoogleAuthAdapter
```

- `IdRepository`: what the apps use. `current` / `sessions` (the current
  `Session` first, then every change) and the commands `sendEmailCode`,
  `verifyEmailCode`, `signInWithGoogle`, `signOut`, `refresh`. Commands
  never throw: they return `IdResult` (ok, or an `IdError`).
- `BackendIdRepository`: the real one, a state machine over an `IdBackend`.
  It validates input (a malformed email or a code that is not 6 digits never
  reaches the network), maps SDK errors to `IdError` (no SDK message text
  leaves the package), and derives the session. A failed profile read is
  `ProfileFailed`, never `ProfileNone`, so nobody is pushed into registering
  a duplicate.
- `IdBackend`: Supabase Auth calls and the Nysana ID reads (`app_user`,
  `person_full` + `person_name`, `person_manager`, `platform_staff`,
  `profile_request`), authenticated and under RLS.
  `SupabaseIdBackend(client, google)` takes a ready client: the app
  initialises Supabase and reads `--dart-define`, not this package.
- `GoogleAuthAdapter`: Google's side. `MobileGoogleAuthAdapter
  (serverClientId: <web client id>, clientId: <iOS client id, on iOS>)` uses
  `google_sign_in` 7 `authenticate()` on Android and iOS.
  `WebGoogleAuthAdapter(clientId: <web client id>)`: when `available`, show
  its `button()` (Google's own button; sign-ins arrive by themselves).
  `available` is false when Google Identity Services fails to load or has
  not loaded within `loadTimeout` (8 s; a blocked script never reports an
  error). Then show your own button calling `signInWithGoogle()`: that is
  the OAuth redirect fallback. GIS is initialised once. A failure on the
  redirect's return (an error in the URL, a failed code exchange) arrives
  as `GuestSession.reason`; a cancel on Google's page shows nothing. The
  client ids come from the app (owner decision C: in secrets).

### Session

```
SessionRestoring ─► GuestSession(reason?)
                 └► SignedInSession(userId, email, isOperator, wards, profile)
                       profile: ProfileLoading | ProfileNone(pendingClaim?)
                              | ProfileLoaded(Profile) | ProfileFailed(IdError)
```

`SessionRestoring` is the first value, until the stored session is known.
`GuestSession.reason` is `sessionExpired` right after the session could not
be renewed or was ended elsewhere, and is replaced by the next change.
`refresh()` re-reads the profile, wards, operator flag and pending claim
(after `register_self` and the like; the retry of `ProfileFailed`).

User-facing texts: `NysanaIdLocalizations.of(context).message(error)`, in
kk, ru and en (`lib/l10n/id_*.arb`). Add `NysanaIdLocalizations.delegate` to
the app's `localizationsDelegates`.

## Providers

`idRepositoryProvider` throws until the app overrides it. `sessionProvider`
streams the `Session`.

```dart
final google = kIsWeb
    ? WebGoogleAuthAdapter(clientId: webClientId)
    : MobileGoogleAuthAdapter(serverClientId: webClientId);

ProviderScope(
  overrides: [
    idRepositoryProvider.overrideWith((ref) {
      final repo = BackendIdRepository(
        SupabaseIdBackend(Supabase.instance.client, google),
      );
      ref.onDispose(repo.dispose); // also disposes the backend
      return repo;
    }),
  ],
  child: const App(),
);
```

Widget tests script the session with `FakeIdRepository`:

```dart
import 'package:nysana_id/testing.dart';

final id = FakeIdRepository(const GuestSession());
id.onVerifyEmailCode = (email, code) async {
  id.session = const SignedInSession(userId: 'u1', profile: ProfileNone());
  return const IdResult.ok();
};
await tester.pumpWidget(ProviderScope(
  overrides: [idRepositoryProvider.overrideWithValue(id)],
  child: const App(),
));
expect(id.calls, ['verifyEmailCode(a@b.kz, 123456)']);
```

## Registry

`RegistryRepository` is the signed-in person's registry (spec §3.2), over
the Nysana ID RPCs:

- `findCandidates(names, birthYear:, languageCode:)`:
  `find_person_candidates`, at most 10 `PersonCandidate`s by number.
- `registerSelf(names:, birthDate:, sex:, country:, confirmNew:,
  languageCode:)`: `register_self`, `Registered` (with the Nysana ID
  number) or, when `confirmNew` is false and similar records exist,
  `CandidatesFound`. Only the birth date's year, month and day are sent.
  `isMinorToday(birthDate)` is the server's under-18 rule on the device.
- `requestProfile(personId, note:)`: `request_profile` («Это я»), the
  request's id. A platform administrator reviews it.
- `setLocale(languageCode)`: writes `app_user.locale`.

`PersonNamesInput` holds the kk, ru and latin forms (`toJson()` is the
RPCs' `p_names`). Commands never throw: they return `RegistryResult`,
`RegistryOk(value)` or `RegistryFailed(RegistryError)`, and the person sees
`NysanaIdLocalizations.of(context).registryMessage(error)`.

The locale: `find_person_candidates` names the candidates in the caller's
`app_user.locale`, so `findCandidates` and `registerSelf` first write the
UI language (kk, ru, en) there, but only when it differs from the last
value written for the signed-in user. A failed write is that call's
failure, and the RPC is not sent. `requestProfile` writes none;
`setLocale` always writes.

`SupabaseRegistryRepository(client, onError:)` is the real one, over the
same client as `SupabaseIdBackend`; `registryRepositoryProvider` throws
until the app overrides it. Widget tests use `FakeRegistryRepository`
(`package:nysana_id/testing.dart`): `on…` handlers, set each in its own
statement, and `calls` such as `setLocale(ru)`,
`findCandidates({"latin":{…}}, 1990)`, `registerSelf(confirmNew: false)`
and `requestProfile(p1)`.

A build without server settings (CI, no defines) uses
`UnconfiguredIdRepository` (always a guest) and
`UnconfiguredRegistryRepository` (every call fails with `unknown`).

Google in the UI: `googleAuthAdapterProvider` is null (no Google UI) until
the app overrides it with the one adapter it gives `SupabaseIdBackend`.
A `GoogleRenderedButton` (`WebGoogleAuthAdapter`) shows Google's own
`button()` while `available` is true; otherwise the app's own button calls
`signInWithGoogle()`.

## UI

Shared by apps/nysana and apps/admin (texts in `id_*.arb`, widgets from
`nysana_ui`):

- `IdSignInPanel`: Google (by `googleAuthAdapterProvider`, as above), then
  a 6-digit code by email (send, verify, resend, another address). A wrong
  address or code shows under its field; any other failure in an
  `ErrorBanner` whose «Повторить» repeats the step; a closed Google sheet
  shows nothing. It never navigates: the app follows `sessionProvider`.
- `IdNoticeListener`: shows `GuestSession.reason` once per new value as a
  SnackBar. Put it in `MaterialApp.builder`.

## Commands

From `packages/id`:

```sh
flutter pub get                  # also runs gen-l10n
flutter gen-l10n                 # after editing lib/l10n/*.arb
dart format .
flutter analyze --fatal-infos
flutter test                     # unit tests; the integration test is skipped
```

The web-only half of `WebGoogleAuthAdapter` (Google's button,
`google_sign_in_web`) sits behind a conditional import. The VM tests compile
its stub; an app's `flutter build web` compiles the real one.

### Integration test (email sign-in on local Supabase)

`test/it/` (tag `it`) signs in with a real email code. GoTrue sends it
through the local mail server, so the stack must run **with Mailpit**.
Without it, sending the code fails with HTTP 500 (`unexpected_failure`,
"Error sending magic link email").
`supabase/templates/magic_link.html` puts the 6-digit code into the email.

```sh
# from the repository root; start the stack WITH Mailpit (it is not in -x).
# A stack started earlier with `-x …,mailpit,…` must be stopped first:
#   npx supabase stop
npx supabase start -x studio,imgproxy,storage-api,edge-runtime,logflare,vector,postgres-meta
npx supabase db reset

cd packages/id
flutter test -t it --run-skipped   # both files: email_sign_in_test.dart, registry_test.dart
```

The address and keys come from `npx supabase status -o env`, or from
`NYSANA_API_URL`, `NYSANA_ANON_KEY`, `NYSANA_SERVICE_ROLE_KEY` and
`NYSANA_MAILPIT_URL`. Every run uses a fresh synthetic address, so it can be
re-run. Google sign-in is covered by fakes only until the owner's keys
exist; it is checked by hand in the app (tasks 4–5).
