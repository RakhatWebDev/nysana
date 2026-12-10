import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'nysana_id_localizations_en.dart';
import 'nysana_id_localizations_kk.dart';
import 'nysana_id_localizations_ru.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of NysanaIdLocalizations
/// returned by `NysanaIdLocalizations.of(context)`.
///
/// Applications need to include `NysanaIdLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'generated/nysana_id_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: NysanaIdLocalizations.localizationsDelegates,
///   supportedLocales: NysanaIdLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the NysanaIdLocalizations.supportedLocales
/// property.
abstract class NysanaIdLocalizations {
  NysanaIdLocalizations(String locale)
    : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static NysanaIdLocalizations of(BuildContext context) {
    return Localizations.of<NysanaIdLocalizations>(
      context,
      NysanaIdLocalizations,
    )!;
  }

  static const LocalizationsDelegate<NysanaIdLocalizations> delegate =
      _NysanaIdLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegate, GlobalCupertinoLocalizations.delegate,
  /// and GlobalWidgetsLocalizations.delegate.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
        delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('kk'),
    Locale('ru'),
    Locale('en'),
  ];

  /// IdError.invalidEmail: the email is malformed (checked on the device) or the server rejected it.
  ///
  /// In en, this message translates to:
  /// **'This email address looks wrong. Check it and try again.'**
  String get errorInvalidEmail;

  /// IdError.codeInvalid: the 6-digit email code is wrong or not 6 digits.
  ///
  /// In en, this message translates to:
  /// **'The code is wrong. Check it and try again.'**
  String get errorCodeInvalid;

  /// IdError.codeExpired: the email code is older than its lifetime.
  ///
  /// In en, this message translates to:
  /// **'The code has expired. Request a new one.'**
  String get errorCodeExpired;

  /// IdError.rateLimited: the server limits how often codes are sent or sign-ins are tried.
  ///
  /// In en, this message translates to:
  /// **'Too many attempts. Wait a minute and try again.'**
  String get errorRateLimited;

  /// IdError.network: the server could not be reached.
  ///
  /// In en, this message translates to:
  /// **'No connection. Check the internet and try again.'**
  String get errorNetwork;

  /// IdError.cancelled: the person closed the Google sign-in. Usually not shown as an error.
  ///
  /// In en, this message translates to:
  /// **'Sign-in cancelled.'**
  String get errorCancelled;

  /// IdError.googleUnavailable: Google sign-in is not set up or not supported on this device.
  ///
  /// In en, this message translates to:
  /// **'Google sign-in is not available right now. Sign in with email.'**
  String get errorGoogleUnavailable;

  /// IdError.sessionExpired: the session could not be renewed or was ended elsewhere.
  ///
  /// In en, this message translates to:
  /// **'Your session has ended. Sign in again.'**
  String get errorSessionExpired;

  /// IdError.unknown: any other failure.
  ///
  /// In en, this message translates to:
  /// **'Something went wrong. Try again.'**
  String get errorUnknown;

  /// RegistryError.namesRequired: no name form has both a family and a given name (server: names_required).
  ///
  /// In en, this message translates to:
  /// **'Enter a family name and a given name in at least one language.'**
  String get registryErrorNamesRequired;

  /// RegistryError.namesInvalid: a name is malformed (server: names_invalid).
  ///
  /// In en, this message translates to:
  /// **'The name is written incorrectly. Check it and try again.'**
  String get registryErrorNamesInvalid;

  /// RegistryError.birthDateRequired: the date of birth is missing (server: birth_date_required).
  ///
  /// In en, this message translates to:
  /// **'Enter the date of birth.'**
  String get registryErrorBirthDateRequired;

  /// RegistryError.alreadyRegistered: the signed-in account already has its own profile (server: already_registered).
  ///
  /// In en, this message translates to:
  /// **'You already have a Nysana ID profile.'**
  String get registryErrorAlreadyRegistered;

  /// RegistryError.minorRequiresGuardian: a person under 18 cannot register themselves; a parent or guardian creates the profile and the child claims it later with the «This is me» button (server: minor_requires_guardian).
  ///
  /// In en, this message translates to:
  /// **'A child\'s profile is created by a parent or guardian; later the child can take it over with “This is me”'**
  String get registryErrorMinorRequiresGuardian;

  /// RegistryError.profileOwned: the record already belongs to another account (server: profile_owned).
  ///
  /// In en, this message translates to:
  /// **'The profile is already linked to another account'**
  String get registryErrorProfileOwned;

  /// RegistryError.requestPending: a request for this profile is already waiting for review (server: request_pending).
  ///
  /// In en, this message translates to:
  /// **'A request for this profile has already been sent.'**
  String get registryErrorRequestPending;

  /// RegistryError.unknownPerson: the record is no longer in the registry, e.g. merged (server: unknown_person).
  ///
  /// In en, this message translates to:
  /// **'This record is no longer in the registry. Search for yourself again.'**
  String get registryErrorUnknownPerson;

  /// RegistryError.guardianConsentRequired: a child's profile needs the parent's or guardian's consent mark (server: guardian_consent_required).
  ///
  /// In en, this message translates to:
  /// **'A child\'s profile needs the consent of a parent or guardian.'**
  String get registryErrorGuardianConsentRequired;

  /// RegistryError.relationInvalid: the relation to the managed person is missing or not one of the allowed values (server: relation_invalid).
  ///
  /// In en, this message translates to:
  /// **'Say how you are related to this person.'**
  String get registryErrorRelationInvalid;

  /// RegistryError.minorBirthDateLocked: only a platform administrator may change the birth date in a child's profile (server: minor_birth_date_locked).
  ///
  /// In en, this message translates to:
  /// **'Only a platform administrator can change the date of birth in a child\'s profile.'**
  String get registryErrorMinorBirthDateLocked;

  /// RegistryError.notAuthorized: not signed in or not allowed (server: not_authorized, SQLSTATE 42501).
  ///
  /// In en, this message translates to:
  /// **'You are not allowed to do this. Sign in again and retry.'**
  String get registryErrorNotAuthorized;

  /// RegistryError.network: the server could not be reached during a registry call.
  ///
  /// In en, this message translates to:
  /// **'No connection. Check the internet and try again.'**
  String get registryErrorNetwork;

  /// RegistryError.unknown: any other failure of a registry call, including an unexpected response.
  ///
  /// In en, this message translates to:
  /// **'Something went wrong. Try again.'**
  String get registryErrorUnknown;

  /// No description provided for @signInGoogle.
  ///
  /// In en, this message translates to:
  /// **'Sign in with Google'**
  String get signInGoogle;

  /// No description provided for @signInOr.
  ///
  /// In en, this message translates to:
  /// **'or by email'**
  String get signInOr;

  /// No description provided for @signInEmailLabel.
  ///
  /// In en, this message translates to:
  /// **'Email'**
  String get signInEmailLabel;

  /// No description provided for @signInEmailSend.
  ///
  /// In en, this message translates to:
  /// **'Get a code'**
  String get signInEmailSend;

  /// No description provided for @signInCodeSent.
  ///
  /// In en, this message translates to:
  /// **'We sent a 6-digit code to {email}. It may take a minute; check your spam folder too.'**
  String signInCodeSent(String email);

  /// No description provided for @signInCodeLabel.
  ///
  /// In en, this message translates to:
  /// **'Code from the email'**
  String get signInCodeLabel;

  /// No description provided for @signInVerify.
  ///
  /// In en, this message translates to:
  /// **'Sign in'**
  String get signInVerify;

  /// No description provided for @signInResend.
  ///
  /// In en, this message translates to:
  /// **'Send the code again'**
  String get signInResend;

  /// No description provided for @signInResent.
  ///
  /// In en, this message translates to:
  /// **'We sent a new code.'**
  String get signInResent;

  /// No description provided for @signInChangeEmail.
  ///
  /// In en, this message translates to:
  /// **'Use another email'**
  String get signInChangeEmail;

  /// No description provided for @registryErrorClaimCodeInvalid.
  ///
  /// In en, this message translates to:
  /// **'This code does not work. Check it on the card, or ask the accreditation desk for a new one.'**
  String get registryErrorClaimCodeInvalid;

  /// No description provided for @registryErrorClaimCodeUsed.
  ///
  /// In en, this message translates to:
  /// **'This code has already been used. If it was not you, ask the accreditation desk for a new one.'**
  String get registryErrorClaimCodeUsed;

  /// No description provided for @registryErrorAdultClaimsSelf.
  ///
  /// In en, this message translates to:
  /// **'An adult\'s profile is taken only by the person themselves, from their own account.'**
  String get registryErrorAdultClaimsSelf;
}

class _NysanaIdLocalizationsDelegate
    extends LocalizationsDelegate<NysanaIdLocalizations> {
  const _NysanaIdLocalizationsDelegate();

  @override
  Future<NysanaIdLocalizations> load(Locale locale) {
    return SynchronousFuture<NysanaIdLocalizations>(
      lookupNysanaIdLocalizations(locale),
    );
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['en', 'kk', 'ru'].contains(locale.languageCode);

  @override
  bool shouldReload(_NysanaIdLocalizationsDelegate old) => false;
}

NysanaIdLocalizations lookupNysanaIdLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'en':
      return NysanaIdLocalizationsEn();
    case 'kk':
      return NysanaIdLocalizationsKk();
    case 'ru':
      return NysanaIdLocalizationsRu();
  }

  throw FlutterError(
    'NysanaIdLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
