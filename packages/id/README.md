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
- `GoogleAuthAdapter`: Google's side. `AndroidGoogleAuthAdapter
  (serverClientId: <web client id>)` uses `google_sign_in` 7 `authenticate()`.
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
    : AndroidGoogleAuthAdapter(serverClientId: webClientId);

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

final id = FakeIdRepository(const GuestSession())
  ..onVerifyEmailCode = (email, code) async {
    id.session = const SignedInSession(userId: 'u1', profile: ProfileNone());
    return const IdResult.ok();
  };
await tester.pumpWidget(ProviderScope(
  overrides: [idRepositoryProvider.overrideWithValue(id)],
  child: const App(),
));
expect(id.calls, ['verifyEmailCode(a@b.kz, 123456)']);
```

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
# from the repository root
npx supabase start -x studio,imgproxy,storage-api,edge-runtime,logflare,vector,postgres-meta
npx supabase db reset

cd packages/id
flutter test -t it --run-skipped
```

The address and keys come from `npx supabase status -o env`, or from
`NYSANA_API_URL`, `NYSANA_ANON_KEY`, `NYSANA_SERVICE_ROLE_KEY` and
`NYSANA_MAILPIT_URL`. Every run uses a fresh synthetic address, so it can be
re-run. Google sign-in is covered by fakes only until the owner's keys
exist; it is checked by hand in the app (tasks 4–5).
