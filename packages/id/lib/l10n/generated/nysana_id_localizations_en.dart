// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'nysana_id_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class NysanaIdLocalizationsEn extends NysanaIdLocalizations {
  NysanaIdLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get errorInvalidEmail =>
      'This email address looks wrong. Check it and try again.';

  @override
  String get errorCodeInvalid => 'The code is wrong. Check it and try again.';

  @override
  String get errorCodeExpired => 'The code has expired. Request a new one.';

  @override
  String get errorRateLimited =>
      'Too many attempts. Wait a minute and try again.';

  @override
  String get errorNetwork => 'No connection. Check the internet and try again.';

  @override
  String get errorCancelled => 'Sign-in cancelled.';

  @override
  String get errorGoogleUnavailable =>
      'Google sign-in is not available right now. Sign in with email.';

  @override
  String get errorSessionExpired => 'Your session has ended. Sign in again.';

  @override
  String get errorUnknown => 'Something went wrong. Try again.';
}
