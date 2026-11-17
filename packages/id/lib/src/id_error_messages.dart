import '../l10n/generated/nysana_id_localizations.dart';
import 'id_error.dart';

/// The text the person sees for an [IdError], in kk, ru or en.
extension IdErrorMessages on NysanaIdLocalizations {
  String message(IdError error) => switch (error) {
    IdError.invalidEmail => errorInvalidEmail,
    IdError.codeInvalid => errorCodeInvalid,
    IdError.codeExpired => errorCodeExpired,
    IdError.rateLimited => errorRateLimited,
    IdError.network => errorNetwork,
    IdError.cancelled => errorCancelled,
    IdError.googleUnavailable => errorGoogleUnavailable,
    IdError.sessionExpired => errorSessionExpired,
    IdError.unknown => errorUnknown,
  };
}
