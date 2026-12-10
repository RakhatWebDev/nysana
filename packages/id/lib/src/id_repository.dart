import 'id_error.dart';
import 'session.dart';

/// Nysana ID for the apps: the current [Session] and the sign-in commands.
///
/// [BackendIdRepository] is the real one; `package:nysana_id/testing.dart`
/// has [FakeIdRepository] for widget tests. Commands never throw: they
/// return [IdResult], and the session itself changes through [sessions].
abstract interface class IdRepository {
  /// The session now. [SessionRestoring] until the stored session is known.
  Session get current;

  /// [current] on listen, then every change.
  Stream<Session> get sessions;

  /// Sends a 6-digit sign-in code to [email] (owner decision B: no
  /// passwords). The session does not change. A malformed address fails
  /// with [IdError.invalidEmail] without a network call.
  Future<IdResult> sendEmailCode(String email);

  /// Signs in with the code sent to [email]. On success the session is
  /// signed in and its profile read has finished (loaded, none or failed).
  /// A code that is not six digits fails with [IdError.codeInvalid] without
  /// a network call.
  Future<IdResult> verifyEmailCode(String email, String code);

  /// Google sign-in from the app's own button. On the web this leaves for
  /// Google's page (the redirect fallback); the Google-rendered button signs
  /// in without this call (see `WebGoogleAuthAdapter`). The person closing
  /// Google's sheet is [IdError.cancelled], not a failure to show.
  Future<IdResult> signInWithGoogle();

  /// Signs out of Supabase and Google. Always ends as a guest.
  Future<IdResult> signOut();

  /// Reads the profile, wards, operator flag and pending claim again (after
  /// `register_self`, `request_profile`, …; the retry of [ProfileFailed]).
  /// A no-op for a guest.
  Future<IdResult> refresh();

  Future<void> dispose();
}
