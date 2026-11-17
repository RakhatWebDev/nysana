import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:google_sign_in/google_sign_in.dart';

import 'gis_button_stub.dart'
    if (dart.library.js_interop) 'gis_button_web.dart'
    as gis;
import 'google_auth_adapter.dart';

/// Google sign-in on the web (task 3, R3.4): Google Identity Services, «the
/// popup», with Supabase's OAuth redirect as «the fallback».
///
/// * When [available] is true, the app shows [button] (Google's own button:
///   GIS opens its popup only from it). Its ID tokens arrive on
///   [credentials]; a non-cancel failure there turns into [GoogleRedirect].
/// * When GIS cannot load (blocked, offline, misconfigured), the app shows
///   its own button, which calls [authenticate]: always [GoogleRedirect].
final class WebGoogleAuthAdapter implements GoogleAuthAdapter {
  /// [clientId] is the web OAuth client id (Google Cloud).
  WebGoogleAuthAdapter({required this.clientId, GoogleSignIn? signIn})
    : _signIn = signIn ?? GoogleSignIn.instance;

  final String clientId;
  final GoogleSignIn _signIn;
  Future<bool>? _available;

  /// Whether GIS loaded and [button] can be shown. A failure is retried on
  /// the next call.
  Future<bool> get available => _available ??= () async {
    try {
      await _signIn.initialize(clientId: clientId);
      return true;
    } catch (_) {
      _available = null;
      return false;
    }
  }();

  /// Google's sign-in button (web only; an empty box elsewhere). Show it only
  /// after [available] is true. [locale] is kk, ru or en.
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
                    : GoogleIdToken(idToken),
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

  @override
  Future<void> signOut() async {
    final available = _available;
    if (available == null || !await available) return;
    await _signIn.signOut();
  }
}
