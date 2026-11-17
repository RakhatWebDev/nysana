// The Google adapters with a fake google_sign_in platform (the owner's real
// client ids are not available yet: real sign-in is checked by hand later).

import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in_platform_interface/google_sign_in_platform_interface.dart';
import 'package:nysana_id/nysana_id.dart';
import 'package:nysana_id/src/error_mapping.dart';

final class FakeGoogleSignInPlatform extends GoogleSignInPlatform {
  final inits = <InitParameters>[];
  Object? initError;
  bool authenticateSupported = true;
  Object? authenticateError;
  String? idToken = 'google-id-token';
  int signOuts = 0;
  final events = StreamController<AuthenticationEvent>.broadcast();

  @override
  Future<void> init(InitParameters params) async {
    inits.add(params);
    if (initError case final e?) throw e;
  }

  @override
  bool supportsAuthenticate() => authenticateSupported;

  @override
  Future<AuthenticationResults> authenticate(
    AuthenticateParameters params,
  ) async {
    if (authenticateError case final e?) throw e;
    return AuthenticationResults(
      user: const GoogleSignInUserData(email: 'alice@id.test', id: 'g-1'),
      authenticationTokens: AuthenticationTokenData(idToken: idToken),
    );
  }

  @override
  Future<AuthenticationResults?>? attemptLightweightAuthentication(
    AttemptLightweightAuthenticationParameters params,
  ) => null;

  @override
  bool authorizationRequiresUserInteraction() => false;

  @override
  Future<ClientAuthorizationTokenData?> clientAuthorizationTokensForScopes(
    ClientAuthorizationTokensForScopesParameters params,
  ) async => null;

  @override
  Future<ServerAuthorizationTokenData?> serverAuthorizationTokensForScopes(
    ServerAuthorizationTokensForScopesParameters params,
  ) async => null;

  @override
  Future<void> signOut(SignOutParams params) async => signOuts++;

  @override
  Future<void> disconnect(DisconnectParams params) async {}

  @override
  Stream<AuthenticationEvent>? get authenticationEvents => events.stream;
}

void main() {
  late FakeGoogleSignInPlatform platform;

  setUp(() {
    platform = FakeGoogleSignInPlatform();
    GoogleSignInPlatform.instance = platform;
  });

  tearDown(() => platform.events.close());

  group('AndroidGoogleAuthAdapter', () {
    AndroidGoogleAuthAdapter adapter() =>
        AndroidGoogleAuthAdapter(serverClientId: 'web-client-id');

    test('authenticate() gives the ID token; initialised once', () async {
      final a = adapter();
      expect(await a.authenticate(), const GoogleIdToken('google-id-token'));
      await a.authenticate();
      expect(platform.inits, hasLength(1));
      expect(platform.inits.single.serverClientId, 'web-client-id');
    });

    test('the person closing the sheet is cancelled', () async {
      platform.authenticateError = const GoogleSignInException(
        code: GoogleSignInExceptionCode.canceled,
      );
      final error = await adapter().authenticate().then<Object?>(
        (_) => null,
        onError: (Object e) => e,
      );
      expect(idErrorOf(error!), IdError.cancelled);
    });

    test('no authenticate() on this platform → googleUnavailable', () async {
      platform.authenticateSupported = false;
      final error = await adapter().authenticate().then<Object?>(
        (_) => null,
        onError: (Object e) => e,
      );
      expect(idErrorOf(error!), IdError.googleUnavailable);
    });

    test('no ID token (wrong client id) → googleUnavailable', () async {
      platform.idToken = null;
      final error = await adapter().authenticate().then<Object?>(
        (_) => null,
        onError: (Object e) => e,
      );
      expect(idErrorOf(error!), IdError.googleUnavailable);
    });

    test('a failed initialisation is retried', () async {
      platform.initError = const GoogleSignInException(
        code: GoogleSignInExceptionCode.providerConfigurationError,
      );
      final a = adapter();
      await expectLater(
        a.authenticate(),
        throwsA(isA<GoogleSignInException>()),
      );
      platform.initError = null;
      expect(await a.authenticate(), isA<GoogleIdToken>());
      expect(platform.inits, hasLength(2));
    });

    test('sign-out reaches Google only after a sign-in started', () async {
      final a = adapter();
      await a.signOut();
      expect(platform.signOuts, 0);
      await a.authenticate();
      await a.signOut();
      expect(platform.signOuts, 1);
    });

    test('no background credentials', () async {
      expect(await adapter().credentials.isEmpty, isTrue);
    });
  });

  group('WebGoogleAuthAdapter', () {
    WebGoogleAuthAdapter adapter() =>
        WebGoogleAuthAdapter(clientId: 'web-client-id');

    test('GIS available after initialising with the client id', () async {
      expect(await adapter().available, isTrue);
      expect(platform.inits.single.clientId, 'web-client-id');
    });

    test('GIS unavailable when it cannot load; retried later', () async {
      platform.initError = StateError('script blocked');
      final a = adapter();
      expect(await a.available, isFalse);
      platform.initError = null;
      expect(await a.available, isTrue);
    });

    test("the app's own button falls back to the redirect", () async {
      expect(await adapter().authenticate(), const GoogleRedirect());
    });

    test('the Google button: an ID token, a cancel, a failure', () async {
      final a = adapter();
      await a.available;
      final seen = <Object>[];
      final sub = a.credentials.listen(seen.add, onError: seen.add);
      addTearDown(sub.cancel);

      platform.events
        ..add(
          const AuthenticationEventSignIn(
            user: GoogleSignInUserData(email: 'alice@id.test', id: 'g-1'),
            authenticationTokens: AuthenticationTokenData(idToken: 'tok'),
          ),
        )
        ..add(
          const AuthenticationEventException(
            GoogleSignInException(code: GoogleSignInExceptionCode.canceled),
          ),
        )
        ..add(
          const AuthenticationEventException(
            GoogleSignInException(code: GoogleSignInExceptionCode.unknownError),
          ),
        );
      await pumpEventQueue();

      expect(seen, hasLength(3));
      expect(seen[0], const GoogleIdToken('tok'));
      expect(idErrorOf(seen[1]), IdError.cancelled);
      expect(seen[2], const GoogleRedirect());
    });

    test('button() builds outside the web too', () {
      expect(adapter().button(locale: 'kk'), isA<Widget>());
    });
  });
}
