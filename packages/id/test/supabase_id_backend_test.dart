// Compile-level smoke test of the Supabase wiring (no server: the email
// flow against a real one is test/it/email_sign_in_test.dart).

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:nysana_id/nysana_id.dart';
import 'package:supabase_flutter/supabase_flutter.dart'
    show AuthClientOptions, SupabaseClient;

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
}
