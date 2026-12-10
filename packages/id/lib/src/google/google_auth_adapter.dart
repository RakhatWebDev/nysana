import 'package:flutter/foundation.dart';

import 'google_nonce.dart';

/// Google's side of Google sign-in. [SupabaseIdBackend] turns its
/// credentials into a Supabase session.
///
/// [AndroidGoogleAuthAdapter] (`google_sign_in` `authenticate()`) and
/// [WebGoogleAuthAdapter] (Google Identity Services, with the OAuth
/// redirect as the fallback). The app picks one and passes in the client ids
/// (owner decision C: keys live in secrets, not in the repository).
abstract interface class GoogleAuthAdapter {
  /// Google sign-in started from the app's own button. Throws the plugin's
  /// raw errors (`GoogleSignInException`; `canceled` when the person closes
  /// Google's sheet).
  Future<GoogleCredential> authenticate();

  /// Credentials that arrive without [authenticate]: on the web, the
  /// Google-rendered button. Stream errors are the plugin's raw errors.
  Stream<GoogleCredential> get credentials;

  Future<void> signOut();
}

/// What Google sign-in produced.
@immutable
sealed class GoogleCredential {
  const GoogleCredential();
}

/// An ID token for `signInWithIdToken(provider: google)`.
final class GoogleIdToken extends GoogleCredential {
  const GoogleIdToken(this.idToken, {this.accessToken, this.nonce});

  final String idToken;
  final String? accessToken;

  /// The raw nonce ([GoogleNonce.raw]) whose hash Google put into
  /// [idToken]; Supabase checks it.
  final String? nonce;

  @override
  bool operator ==(Object other) =>
      other is GoogleIdToken &&
      other.idToken == idToken &&
      other.accessToken == accessToken &&
      other.nonce == nonce;

  @override
  int get hashCode => Object.hash(idToken, accessToken, nonce);

  @override
  String toString() => 'GoogleIdToken(…)';
}

/// Use Supabase's OAuth redirect instead (`signInWithOAuth`).
final class GoogleRedirect extends GoogleCredential {
  const GoogleRedirect();

  @override
  bool operator ==(Object other) => other is GoogleRedirect;

  @override
  int get hashCode => (GoogleRedirect).hashCode;

  @override
  String toString() => 'GoogleRedirect()';
}
