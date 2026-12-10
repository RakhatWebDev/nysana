import 'package:google_sign_in/google_sign_in.dart';

import 'google_auth_adapter.dart';
import 'google_nonce.dart';

/// Google sign-in on Android: `google_sign_in` 7 `authenticate()`
/// (Credential Manager) gives an ID token for Supabase.
final class AndroidGoogleAuthAdapter implements GoogleAuthAdapter {
  /// [serverClientId] is the *web* OAuth client id (Google Cloud): Google
  /// issues the ID token for it, and Supabase's Google provider checks it.
  /// [nonce] defaults to a fresh [GoogleNonce.generate].
  AndroidGoogleAuthAdapter({
    required this.serverClientId,
    GoogleSignIn? signIn,
    GoogleNonce? nonce,
  }) : _signIn = signIn ?? GoogleSignIn.instance,
       _nonce = nonce ?? GoogleNonce.generate();

  final String serverClientId;
  final GoogleSignIn _signIn;
  final GoogleNonce _nonce;
  Future<void>? _ready;

  /// `google_sign_in` must be initialised once before anything else; a
  /// failed attempt is retried on the next call.
  Future<void> _init() => _ready ??= () async {
    try {
      await _signIn.initialize(
        serverClientId: serverClientId,
        nonce: _nonce.hashed,
      );
    } catch (_) {
      _ready = null;
      rethrow;
    }
  }();

  @override
  Future<GoogleCredential> authenticate() async {
    await _init();
    if (!_signIn.supportsAuthenticate()) {
      throw const GoogleSignInException(
        code: GoogleSignInExceptionCode.uiUnavailable,
        description: 'authenticate() is not supported on this platform',
      );
    }
    final account = await _signIn.authenticate();
    final idToken = account.authentication.idToken;
    if (idToken == null) {
      throw const GoogleSignInException(
        code: GoogleSignInExceptionCode.providerConfigurationError,
        description: 'no ID token: serverClientId must be the web client id',
      );
    }
    return GoogleIdToken(idToken, nonce: _nonce.raw);
  }

  @override
  Stream<GoogleCredential> get credentials => const Stream.empty();

  @override
  Future<void> signOut() async {
    final ready = _ready;
    if (ready == null) return;
    await ready;
    await _signIn.signOut();
  }
}
