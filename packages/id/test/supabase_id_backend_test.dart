// Smoke test of the Supabase wiring without a server (the email flow
// against a real one is test/it/email_sign_in_test.dart).
//
// notifyException is how supabase_flutter reports a failed web redirect
// return (an error in the URL, a failed PKCE exchange); it is marked
// @internal, so the tests that raise it say so.
// ignore_for_file: invalid_use_of_internal_member

import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nysana_id/nysana_id.dart';
import 'package:supabase_flutter/supabase_flutter.dart'
    show
        AuthClientOptions,
        AuthException,
        AuthRetryableFetchException,
        PostgrestException,
        SupabaseClient;

final class FakeGoogle implements GoogleAuthAdapter {
  final background = StreamController<GoogleCredential>.broadcast();
  int signOuts = 0;

  /// signOut never completes while set (an adapter stuck on Google).
  bool signOutHangs = false;

  @override
  Future<GoogleCredential> authenticate() async =>
      const GoogleIdToken('t', nonce: 'raw-nonce');

  @override
  Stream<GoogleCredential> get credentials => background.stream;

  @override
  Future<void> signOut() {
    signOuts++;
    return signOutHangs ? Completer<void>().future : Future.value();
  }
}

void main() {
  late SupabaseClient client;
  late FakeGoogle google;
  late SupabaseIdBackend backend;

  setUp(() {
    client = SupabaseClient(
      'http://127.0.0.1:9',
      'anon-key',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
    );
    google = FakeGoogle();
    backend = SupabaseIdBackend(client, google);
  });

  tearDown(() async {
    await backend.dispose();
    await google.background.close();
    await client.dispose();
  });

  test('a guest without a stored session', () {
    expect(backend.currentUser, isNull);
  });

  test('authChanges fires once on listen', () async {
    final events = <void>[];
    final sub = backend.authChanges.listen(events.add);
    addTearDown(sub.cancel);
    await pumpEventQueue();
    expect(events, isNotEmpty);
  });

  test('Google button failures surface as background errors', () async {
    final errors = <Object>[];
    final sub = backend.backgroundSignInErrors.listen(errors.add);
    addTearDown(sub.cancel);
    const cancel = GoogleSignInException(
      code: GoogleSignInExceptionCode.canceled,
    );
    google.background.addError(cancel);
    await pumpEventQueue();
    expect(errors, [cancel]);
  });

  test('a repository over it starts restoring and becomes a guest', () async {
    final repo = BackendIdRepository(SupabaseIdBackend(client, google));
    addTearDown(repo.dispose);
    expect(repo.current, const SessionRestoring());
    await pumpEventQueue();
    expect(repo.current, const GuestSession());
  });

  test('the Google ID token goes to Supabase with the raw nonce', () async {
    Map<String, dynamic>? body;
    final mock = MockClient((request) async {
      if (request.url.path.endsWith('/token')) {
        body = jsonDecode(request.body) as Map<String, dynamic>;
      }
      return http.Response('{"error":"stop"}', 400);
    });
    final c = SupabaseClient(
      'http://127.0.0.1:9',
      'anon-key',
      httpClient: mock,
      authOptions: const AuthClientOptions(autoRefreshToken: false),
    );
    addTearDown(c.dispose);
    final b = SupabaseIdBackend(c, google);
    addTearDown(b.dispose);
    await expectLater(b.signInWithGoogle(), throwsA(anything));
    expect(body?['id_token'], 't');
    expect(body?['nonce'], 'raw-nonce');
  });

  test('a Google sign-out that never ends cannot block sign-out', () async {
    google.signOutHangs = true;
    final bounded = SupabaseIdBackend(
      client,
      google,
      googleSignOutTimeout: const Duration(milliseconds: 50),
    );
    addTearDown(bounded.dispose);
    await bounded.signOut().timeout(const Duration(seconds: 2));
    expect(google.signOuts, 1);
    expect(bounded.currentUser, isNull);
  });

  group('errors on the auth stream (the web redirect return)', () {
    const secret = 'RAW-REDIRECT-ERROR-91c2';

    Future<void> settle() async {
      for (var i = 0; i < 20; i++) {
        await Future<void>.delayed(Duration.zero);
      }
    }

    test('reach the session as a guest reason, once, and onError', () async {
      final observed = <Object>[];
      final repoBackend = SupabaseIdBackend(client, google);
      final repo = BackendIdRepository(
        repoBackend,
        onError: (e, _) => observed.add(e),
      );
      addTearDown(repo.dispose);
      final background = <Object>[];
      final seen = <Session>[];
      final subs = [
        repoBackend.backgroundSignInErrors.listen(background.add),
        repo.sessions.listen(seen.add),
      ];
      addTearDown(() => Future.wait([for (final s in subs) s.cancel()]));
      await settle();
      expect(repo.current, const GuestSession());

      client.auth.notifyException(
        const AuthException(secret, code: 'server_error'),
      );
      await settle();

      expect(background, hasLength(1));
      expect(repo.current, const GuestSession(reason: IdError.unknown));
      expect(observed.single, isA<AuthException>());
      expect([repo.current, ...seen].join(' | '), isNot(contains(secret)));
    });

    test('raised before the backend existed: shown to the first '
        'repository only', () async {
      // Supabase.initialize handles the redirect return before the app
      // builds the repository; the stream replays its latest event.
      client.auth.notifyException(
        const AuthException(secret, code: 'server_error'),
      );
      final first = BackendIdRepository(SupabaseIdBackend(client, google));
      await settle();
      expect(first.current, const GuestSession(reason: IdError.unknown));
      await first.dispose();

      // A re-created repository gets the same replayed error: stale.
      final again = BackendIdRepository(SupabaseIdBackend(client, google));
      addTearDown(again.dispose);
      await settle();
      expect(again.current, const GuestSession());
    });

    test("a cancel on Google's page shows no banner", () async {
      final repo = BackendIdRepository(SupabaseIdBackend(client, google));
      addTearDown(repo.dispose);
      await settle();
      client.auth.notifyException(
        const AuthException('The user denied access', code: 'access_denied'),
      );
      await settle();
      expect(repo.current, const GuestSession());
    });

    test("the SDK's own refresh retries are not forwarded", () async {
      final repoBackend = SupabaseIdBackend(client, google);
      final repo = BackendIdRepository(repoBackend);
      addTearDown(repo.dispose);
      final background = <Object>[];
      final sub = repoBackend.backgroundSignInErrors.listen(background.add);
      addTearDown(sub.cancel);
      await settle();
      client.auth.notifyException(AuthRetryableFetchException());
      await settle();
      expect(background, isEmpty);
      expect(repo.current, const GuestSession());
    });
  });

  group('PostgREST "JWT issued at future" (PGRST303)', () {
    // Seen on the local stack: of three parallel reads with one fresh
    // token, PostgREST rejected one as issued in the future; the same
    // request a moment later passes.
    http.Response issuedAtFuture(http.Request request) => http.Response(
      jsonEncode({
        'code': 'PGRST303',
        'details': 'Unauthorized',
        'hint': null,
        'message': 'JWT issued at future',
      }),
      401,
      request: request,
      headers: {'content-type': 'application/json'},
    );

    SupabaseIdBackend over(http.Client http) => SupabaseIdBackend(
      SupabaseClient(
        'http://127.0.0.1:9',
        'anon-key',
        httpClient: http,
        authOptions: const AuthClientOptions(autoRefreshToken: false),
      ),
      google,
    );

    test('a read is retried once', () async {
      var calls = 0;
      final retried = over(
        MockClient((request) async {
          calls++;
          return calls == 1
              ? issuedAtFuture(request)
              : http.Response(
                  jsonEncode([
                    {'person_id': 'p-1'},
                  ]),
                  200,
                  request: request,
                  headers: {'content-type': 'application/json'},
                );
        }),
      );
      addTearDown(retried.dispose);
      expect(await retried.ownPersonId('u-1'), 'p-1');
      expect(calls, 2);
    });

    test('a second rejection is the error', () async {
      var calls = 0;
      final rejected = over(
        MockClient((request) async {
          calls++;
          return issuedAtFuture(request);
        }),
      );
      addTearDown(rejected.dispose);
      await expectLater(
        rejected.isOperator('u-1'),
        throwsA(isA<PostgrestException>()),
      );
      expect(calls, 2);
    });
  });
}
