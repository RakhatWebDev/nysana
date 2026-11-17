import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'nysana_ui_localizations_en.dart';
import 'nysana_ui_localizations_kk.dart';
import 'nysana_ui_localizations_ru.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of NysanaUiLocalizations
/// returned by `NysanaUiLocalizations.of(context)`.
///
/// Applications need to include `NysanaUiLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'generated/nysana_ui_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: NysanaUiLocalizations.localizationsDelegates,
///   supportedLocales: NysanaUiLocalizations.supportedLocales,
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
/// be consistent with the languages listed in the NysanaUiLocalizations.supportedLocales
/// property.
abstract class NysanaUiLocalizations {
  NysanaUiLocalizations(String locale)
    : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static NysanaUiLocalizations of(BuildContext context) {
    return Localizations.of<NysanaUiLocalizations>(
      context,
      NysanaUiLocalizations,
    )!;
  }

  static const LocalizationsDelegate<NysanaUiLocalizations> delegate =
      _NysanaUiLocalizationsDelegate();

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

  /// ErrorBanner button that repeats the failed action.
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get retry;

  /// ErrorBanner message when the caller gives none.
  ///
  /// In en, this message translates to:
  /// **'Something went wrong'**
  String get errorGeneric;

  /// OfflineBanner text: the device is offline.
  ///
  /// In en, this message translates to:
  /// **'No connection'**
  String get offline;

  /// Default confirm button of the confirmation sheet.
  ///
  /// In en, this message translates to:
  /// **'Confirm'**
  String get confirm;

  /// Default cancel button of the confirmation sheet.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get cancel;

  /// Screen-reader label of the spinner in a loading button.
  ///
  /// In en, this message translates to:
  /// **'Loading'**
  String get loading;
}

class _NysanaUiLocalizationsDelegate
    extends LocalizationsDelegate<NysanaUiLocalizations> {
  const _NysanaUiLocalizationsDelegate();

  @override
  Future<NysanaUiLocalizations> load(Locale locale) {
    return SynchronousFuture<NysanaUiLocalizations>(
      lookupNysanaUiLocalizations(locale),
    );
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['en', 'kk', 'ru'].contains(locale.languageCode);

  @override
  bool shouldReload(_NysanaUiLocalizationsDelegate old) => false;
}

NysanaUiLocalizations lookupNysanaUiLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'en':
      return NysanaUiLocalizationsEn();
    case 'kk':
      return NysanaUiLocalizationsKk();
    case 'ru':
      return NysanaUiLocalizationsRu();
  }

  throw FlutterError(
    'NysanaUiLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
