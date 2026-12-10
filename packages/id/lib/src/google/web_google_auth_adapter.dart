import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:google_sign_in/google_sign_in.dart';

import 'gis_button_stub.dart'
    if (dart.library.js_interop) 'gis_button_web.dart'
    as gis;
import 'google_auth_adapter.dart';
import 'google_nonce.dart';
import 'google_rendered_button.dart';

/// Google sign-in on the web (task 3, R3.4): Google Identity Services, «the
/// popup», with Supabase's OAuth redirect as «the fallback».
///
/// * When [available] is true, the app shows [button] (Google's own button:
///   GIS opens its popup only from it). Its ID tokens arrive on
///   [credentials]; a non-cancel failure there turns into [GoogleRedirect].
/// * When GIS fails to load, or has not loaded within the load timeout
///   (blocked, offline, misconfigured), [available] is false and the app
///   shows its own button, which calls [authenticate]: always
///   [GoogleRedirect].
///
/// Never call `attemptLightweightAuthentication` (One Tap). The plugin
/// feeds One Tap dismissals into `authenticationEvents`, which this adapter
/// turns into [GoogleRedirect], so a dismissed card would navigate to
/// Google without a click (`test/one_tap_guard_test.dart` checks `lib/`).
final class WebGoogleAuthAdapter
    implements GoogleAuthAdapter, GoogleRenderedButton {
  /// [clientId] is the web OAuth client id (Google Cloud). [loadTimeout]
  /// bounds the wait for the GIS script. [nonce] defaults to a fresh
  /// [GoogleNonce.generate].
  WebGoogleAuthAdapter({
    required this.clientId,
    GoogleSignIn? signIn,
    Duration loadTimeout = const Duration(seconds: 8),
    GoogleNonce? nonce,
  }) : _signIn = signIn ?? GoogleSignIn.instance,
       _loadTimeout = loadTimeout,
       _nonce = nonce ?? GoogleNonce.generate();

  final String clientId;
  final GoogleSignIn _signIn;
  final Duration _loadTimeout;
  final GoogleNonce _nonce;
  Future<void>? _load;
  bool _loaded = false;

  /// GIS is initialised once: google_sign_in_web throws on a second
  /// `initialize`, even after a failed one.
  Future<void> _start() => _load ??= _signIn
      .initialize(clientId: clientId, nonce: _nonce.hashed)
      .then((_) => _loaded = true);

  /// Whether GIS has loaded and [button] can be shown. False when the load
  /// failed or has not finished within the load timeout: the GIS loader has
  /// no error handler or time limit of its own, so a blocked script would
  /// leave it pending forever. A later call waits for the same load again,
  /// so a slow load that finishes after all turns this true.
  @override
  Future<bool> get available async {
    try {
      await _start().timeout(_loadTimeout);
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Google's sign-in button (web only; an empty box elsewhere). Show it only
  /// after [available] is true. [locale] is kk, ru or en.
  @override
  Widget button({String? locale}) => gis.renderButton(locale: locale);

  /// GIS cannot be opened from the app's own button: the redirect.
  @override
  Future<GoogleCredential> authenticate() async => const GoogleRedirect();

  @override
  Stream<GoogleCredential> get credentials =>
      _signIn.authenticationEvents.transform(
        StreamTransformer<
          GoogleSignInAuthenticationEvent,
          GoogleCredential
        >.fromHandlers(
          handleData: (event, sink) {
            if (event is GoogleSignInAuthenticationEventSignIn) {
              final idToken = event.user.authentication.idToken;
              sink.add(
                idToken == null
                    ? const GoogleRedirect()
                    : GoogleIdToken(idToken, nonce: _nonce.raw),
              );
            }
          },
          handleError: (error, stackTrace, sink) {
            if (error is GoogleSignInException &&
                error.code == GoogleSignInExceptionCode.canceled) {
              sink.addError(error, stackTrace);
            } else {
              sink.add(const GoogleRedirect());
            }
          },
        ),
      );

  /// Reaches Google only once GIS has loaded; never waits for a pending
  /// load.
  @override
  Future<void> signOut() async {
    if (_loaded) await _signIn.signOut();
  }
}
