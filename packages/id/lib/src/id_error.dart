import 'package:flutter/foundation.dart';

/// Why a sign-in step or a profile read failed. Carries no message text: the
/// SDK's raw messages never leave this package. The person sees
/// `NysanaIdLocalizations.message(error)`.
enum IdError {
  /// The email address is malformed (checked on the device) or was rejected.
  invalidEmail,

  /// The email code is wrong, or not six digits.
  codeInvalid,

  /// The email code is older than its lifetime.
  codeExpired,

  /// The server limits how often codes are sent or sign-ins are tried.
  rateLimited,

  /// The server could not be reached.
  network,

  /// The person closed the Google sign-in. Not a failure to show.
  cancelled,

  /// Google sign-in is not set up or not supported here.
  googleUnavailable,

  /// The session could not be renewed or was ended elsewhere.
  sessionExpired,

  /// Anything else.
  unknown,
}

/// The outcome of an [IdRepository] command: success, or an [IdError].
@immutable
final class IdResult {
  const IdResult.ok() : error = null;
  const IdResult.failed(IdError this.error);

  /// Null on success.
  final IdError? error;

  bool get isOk => error == null;

  @override
  bool operator ==(Object other) => other is IdResult && other.error == error;

  @override
  int get hashCode => error.hashCode;

  @override
  String toString() => isOk ? 'IdResult.ok()' : 'IdResult.failed($error)';
}
