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

  /// init waits for this while set: a GIS script that is blocked never
  /// loads, and the real loader has no error handler or time limit.
  Completer<void>? initGate;
  bool authenticateSupported = true;
  Object? authenticateError;
  String? idToken = 'google-id-token';
  int signOuts = 0;
  final events = StreamController<AuthenticationEvent>.broadcast();

  @override
  Future<void> init(InitParameters params) async {
    inits.add(params);
    if (initGate case final gate?) await gate.future;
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

final nonce = GoogleNonce('raw-nonce');

void main() {
  late FakeGoogleSignInPlatform platform;

  setUp(() {
    platform = FakeGoogleSignInPlatform();
    GoogleSignInPlatform.instance = platform;
  });

  tearDown(() => platform.events.close());

  group('MobileGoogleAuthAdapter', () {
    MobileGoogleAuthAdapter adapter() =>
        MobileGoogleAuthAdapter(serverClientId: 'web-client-id', nonce: nonce);

    test('authenticate() gives the ID token; initialised once', () async {
      final a = adapter();
      expect(
        await a.authenticate(),
        const GoogleIdToken('google-id-token', nonce: 'raw-nonce'),
      );
      await a.authenticate();
      expect(platform.inits, hasLength(1));
      expect(platform.inits.single.serverClientId, 'web-client-id');
      expect(platform.inits.single.clientId, isNull);
      // Google gets the hash, Supabase the raw value.
      expect(platform.inits.single.nonce, nonce.hashed);
    });

    test('iOS gives its own client id as well', () async {
      await MobileGoogleAuthAdapter(
        serverClientId: 'web-client-id',
        clientId: 'ios-client-id',
        nonce: nonce,
      ).authenticate();
      expect(platform.inits.single.clientId, 'ios-client-id');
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
    const loadTimeout = Duration(milliseconds: 50);
    WebGoogleAuthAdapter adapter() => WebGoogleAuthAdapter(
      clientId: 'web-client-id',
      loadTimeout: loadTimeout,
      nonce: nonce,
    );

    test('GIS available after initialising with the client id', () async {
      expect(await adapter().available, isTrue);
      expect(platform.inits.single.clientId, 'web-client-id');
      expect(platform.inits.single.nonce, nonce.hashed);
    });

    test('GIS that never loads: unavailable within the timeout, and '
        'sign-out does not wait for it', () async {
      platform.initGate = Completer<void>(); // never completed
      final a = adapter();
      final watch = Stopwatch()..start();
      expect(await a.available.timeout(const Duration(seconds: 2)), isFalse);
      expect(watch.elapsed, lessThan(const Duration(seconds: 1)));
      await a.signOut().timeout(const Duration(seconds: 2));
      expect(platform.signOuts, 0);
    });

    test(
      'GIS that fails to load: unavailable; initialised only once',
      () async {
        platform.initError = StateError('script blocked');
        final a = adapter();
        expect(await a.available, isFalse);
        expect(await a.available, isFalse);
        // google_sign_in_web throws on a second initialize: never call it.
        expect(platform.inits, hasLength(1));
      },
    );

    test('a slow load that finishes later turns available true', () async {
      final gate = platform.initGate = Completer<void>();
      final a = adapter();
      expect(await a.available, isFalse);
      gate.complete();
      expect(await a.available, isTrue);
      expect(platform.inits, hasLength(1));
      await a.signOut();
      expect(platform.signOuts, 1);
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
      expect(seen[0], const GoogleIdToken('tok', nonce: 'raw-nonce'));
      expect(idErrorOf(seen[1]), IdError.cancelled);
      expect(seen[2], const GoogleRedirect());
    });

    test('button() builds outside the web too', () {
      expect(adapter().button(locale: 'kk'), isA<Widget>());
    });
  });

  test(
    'the web adapter is a GoogleRenderedButton; the phone adapter is not',
    () {
      final GoogleAuthAdapter web = WebGoogleAuthAdapter(clientId: 'web-id');
      final GoogleAuthAdapter mobile = MobileGoogleAuthAdapter(
        serverClientId: 'web-id',
      );
      expect(web, isA<GoogleRenderedButton>());
      expect(mobile, isNot(isA<GoogleRenderedButton>()));
    },
  );

  group('GoogleNonce', () {
    test('hashed is the lowercase hex sha256 of raw', () {
      // sha256("abc"), FIPS 180-2 test vector.
      expect(
        GoogleNonce('abc').hashed,
        'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad',
      );
    });

    test('generate: 32 random bytes, base64url without padding, '
        'a new value each time', () {
      final a = GoogleNonce.generate();
      final b = GoogleNonce.generate();
      expect(a.raw, matches(RegExp(r'^[A-Za-z0-9_-]{43}$')));
      expect(a.raw, isNot(b.raw));
      expect(a.toString(), isNot(contains(a.raw)));
    });
  });
}
