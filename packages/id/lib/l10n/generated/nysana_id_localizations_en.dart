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

  @override
  String get registryErrorNamesRequired =>
      'Enter a family name and a given name in at least one language.';

  @override
  String get registryErrorNamesInvalid =>
      'The name is written incorrectly. Check it and try again.';

  @override
  String get registryErrorBirthDateRequired => 'Enter the date of birth.';

  @override
  String get registryErrorAlreadyRegistered =>
      'You already have a Nysana ID profile.';

  @override
  String get registryErrorMinorRequiresGuardian =>
      'A child\'s profile is created by a parent or guardian; later the child can take it over with “This is me”';

  @override
  String get registryErrorProfileOwned =>
      'The profile is already linked to another account';

  @override
  String get registryErrorRequestPending =>
      'A request for this profile has already been sent.';

  @override
  String get registryErrorUnknownPerson =>
      'This record is no longer in the registry. Search for yourself again.';

  @override
  String get registryErrorGuardianConsentRequired =>
      'A child\'s profile needs the consent of a parent or guardian.';

  @override
  String get registryErrorRelationInvalid =>
      'Say how you are related to this person.';

  @override
  String get registryErrorMinorBirthDateLocked =>
      'Only a platform administrator can change the date of birth in a child\'s profile.';

  @override
  String get registryErrorNotAuthorized =>
      'You are not allowed to do this. Sign in again and retry.';

  @override
  String get registryErrorNetwork =>
      'No connection. Check the internet and try again.';

  @override
  String get registryErrorUnknown => 'Something went wrong. Try again.';

  @override
  String get signInGoogle => 'Sign in with Google';

  @override
  String get signInOr => 'or by email';

  @override
  String get signInEmailLabel => 'Email';

  @override
  String get signInEmailSend => 'Get a code';

  @override
  String signInCodeSent(String email) {
    return 'We sent a 6-digit code to $email. It may take a minute; check your spam folder too.';
  }

  @override
  String get signInCodeLabel => 'Code from the email';

  @override
  String get signInVerify => 'Sign in';

  @override
  String get signInResend => 'Send the code again';

  @override
  String get signInResent => 'We sent a new code.';

  @override
  String get signInChangeEmail => 'Use another email';

  @override
  String get registryErrorClaimCodeInvalid =>
      'This code does not work. Check it on the card, or ask the accreditation desk for a new one.';

  @override
  String get registryErrorClaimCodeUsed =>
      'This code has already been used. If it was not you, ask the accreditation desk for a new one.';

  @override
  String get registryErrorAdultClaimsSelf =>
      'An adult\'s profile is taken only by the person themselves, from their own account.';
}
