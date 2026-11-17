// Smoke test of the Supabase wiring without a server (the email flow
// against a real one is test/it/email_sign_in_test.dart).

import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nysana_id/nysana_id.dart';
import 'package:supabase_flutter/supabase_flutter.dart'
    show AuthClientOptions, PostgrestException, SupabaseClient;

final class FakeGoogle implements GoogleAuthAdapter {
  final background = StreamController<GoogleCredential>.broadcast();
  int signOuts = 0;

  @override
  Future<GoogleCredential> authenticate() async => const GoogleIdToken('t');

  @override
  Stream<GoogleCredential> get credentials => background.stream;

  @override
  Future<void> signOut() async => signOuts++;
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
