import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'showcase_localizations_en.dart';
import 'showcase_localizations_kk.dart';
import 'showcase_localizations_ru.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of ShowcaseLocalizations
/// returned by `ShowcaseLocalizations.of(context)`.
///
/// Applications need to include `ShowcaseLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'generated/showcase_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: ShowcaseLocalizations.localizationsDelegates,
///   supportedLocales: ShowcaseLocalizations.supportedLocales,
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
/// be consistent with the languages listed in the ShowcaseLocalizations.supportedLocales
/// property.
abstract class ShowcaseLocalizations {
  ShowcaseLocalizations(String locale)
    : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static ShowcaseLocalizations of(BuildContext context) {
    return Localizations.of<ShowcaseLocalizations>(
      context,
      ShowcaseLocalizations,
    )!;
  }

  static const LocalizationsDelegate<ShowcaseLocalizations> delegate =
      _ShowcaseLocalizationsDelegate();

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

  /// Browser tab and app bar title of the showcase.
  ///
  /// In en, this message translates to:
  /// **'Nysana UI'**
  String get appTitle;

  /// No description provided for @darkTheme.
  ///
  /// In en, this message translates to:
  /// **'Dark theme'**
  String get darkTheme;

  /// Kazakh, written in Kazakh in every language.
  ///
  /// In en, this message translates to:
  /// **'Қазақша'**
  String get languageKk;

  /// Russian, written in Russian in every language.
  ///
  /// In en, this message translates to:
  /// **'Русский'**
  String get languageRu;

  /// English, written in English in every language.
  ///
  /// In en, this message translates to:
  /// **'English'**
  String get languageEn;

  /// No description provided for @sectionTypography.
  ///
  /// In en, this message translates to:
  /// **'Typography'**
  String get sectionTypography;

  /// No description provided for @sectionButtons.
  ///
  /// In en, this message translates to:
  /// **'Buttons'**
  String get sectionButtons;

  /// No description provided for @sectionTextField.
  ///
  /// In en, this message translates to:
  /// **'Text field'**
  String get sectionTextField;

  /// No description provided for @sectionCard.
  ///
  /// In en, this message translates to:
  /// **'Card'**
  String get sectionCard;

  /// No description provided for @sectionStatusChips.
  ///
  /// In en, this message translates to:
  /// **'Status chips'**
  String get sectionStatusChips;

  /// No description provided for @sectionEmptyState.
  ///
  /// In en, this message translates to:
  /// **'Empty state'**
  String get sectionEmptyState;

  /// No description provided for @sectionBanners.
  ///
  /// In en, this message translates to:
  /// **'Banners'**
  String get sectionBanners;

  /// No description provided for @sectionConfirmSheet.
  ///
  /// In en, this message translates to:
  /// **'Confirmation sheet'**
  String get sectionConfirmSheet;

  /// No description provided for @sectionBottomBar.
  ///
  /// In en, this message translates to:
  /// **'Bottom bar'**
  String get sectionBottomBar;

  /// No description provided for @typographyHeadline.
  ///
  /// In en, this message translates to:
  /// **'Archery in Kazakhstan'**
  String get typographyHeadline;

  /// No description provided for @typographyBody.
  ///
  /// In en, this message translates to:
  /// **'Results in Kazakh, Russian and English.'**
  String get typographyBody;

  /// Glyph sample: the 18 Kazakh letters. Same in every language.
  ///
  /// In en, this message translates to:
  /// **'Әә Ғғ Ққ Ңң Өө Ұұ Үү Һһ Іі'**
  String get kazakhLetters;

  /// Demo primary button; tapping shows the loading state.
  ///
  /// In en, this message translates to:
  /// **'Register'**
  String get buttonPrimary;

  /// No description provided for @buttonAdd.
  ///
  /// In en, this message translates to:
  /// **'Add'**
  String get buttonAdd;

  /// No description provided for @buttonSecondary.
  ///
  /// In en, this message translates to:
  /// **'Edit'**
  String get buttonSecondary;

  /// No description provided for @buttonText.
  ///
  /// In en, this message translates to:
  /// **'Later'**
  String get buttonText;

  /// No description provided for @buttonLoading.
  ///
  /// In en, this message translates to:
  /// **'Saving'**
  String get buttonLoading;

  /// No description provided for @buttonDisabled.
  ///
  /// In en, this message translates to:
  /// **'Send'**
  String get buttonDisabled;

  /// No description provided for @fieldNameLabel.
  ///
  /// In en, this message translates to:
  /// **'Full name'**
  String get fieldNameLabel;

  /// No description provided for @fieldNameHint.
  ///
  /// In en, this message translates to:
  /// **'As in your ID'**
  String get fieldNameHint;

  /// No description provided for @fieldEmailLabel.
  ///
  /// In en, this message translates to:
  /// **'Email'**
  String get fieldEmailLabel;

  /// No description provided for @fieldEmailError.
  ///
  /// In en, this message translates to:
  /// **'Check the address'**
  String get fieldEmailError;

  /// No description provided for @cardTitle.
  ///
  /// In en, this message translates to:
  /// **'Atyrau Cup'**
  String get cardTitle;

  /// No description provided for @cardSubtitle.
  ///
  /// In en, this message translates to:
  /// **'January 2027 · Puta, Qalqan'**
  String get cardSubtitle;

  /// No description provided for @chipOpen.
  ///
  /// In en, this message translates to:
  /// **'Registration open'**
  String get chipOpen;

  /// No description provided for @chipDraft.
  ///
  /// In en, this message translates to:
  /// **'Draft'**
  String get chipDraft;

  /// No description provided for @chipConfirmed.
  ///
  /// In en, this message translates to:
  /// **'Confirmed'**
  String get chipConfirmed;

  /// No description provided for @chipPending.
  ///
  /// In en, this message translates to:
  /// **'Pending'**
  String get chipPending;

  /// No description provided for @chipRejected.
  ///
  /// In en, this message translates to:
  /// **'Rejected'**
  String get chipRejected;

  /// No description provided for @chipNew.
  ///
  /// In en, this message translates to:
  /// **'New'**
  String get chipNew;

  /// No description provided for @emptyTitle.
  ///
  /// In en, this message translates to:
  /// **'No tournaments yet'**
  String get emptyTitle;

  /// No description provided for @emptyMessage.
  ///
  /// In en, this message translates to:
  /// **'New tournaments will appear here.'**
  String get emptyMessage;

  /// No description provided for @emptyAction.
  ///
  /// In en, this message translates to:
  /// **'Create a tournament'**
  String get emptyAction;

  /// No description provided for @errorMessage.
  ///
  /// In en, this message translates to:
  /// **'Results did not load'**
  String get errorMessage;

  /// No description provided for @sheetOpen.
  ///
  /// In en, this message translates to:
  /// **'Leave the team'**
  String get sheetOpen;

  /// No description provided for @sheetTitle.
  ///
  /// In en, this message translates to:
  /// **'Leave the team?'**
  String get sheetTitle;

  /// No description provided for @sheetMessage.
  ///
  /// In en, this message translates to:
  /// **'You can join again later.'**
  String get sheetMessage;

  /// No description provided for @sheetConfirm.
  ///
  /// In en, this message translates to:
  /// **'Leave'**
  String get sheetConfirm;

  /// No description provided for @sheetAnswerYes.
  ///
  /// In en, this message translates to:
  /// **'Answer: confirmed'**
  String get sheetAnswerYes;

  /// No description provided for @sheetAnswerNo.
  ///
  /// In en, this message translates to:
  /// **'Answer: cancelled'**
  String get sheetAnswerNo;

  /// No description provided for @tabHome.
  ///
  /// In en, this message translates to:
  /// **'Home'**
  String get tabHome;

  /// No description provided for @tabTournaments.
  ///
  /// In en, this message translates to:
  /// **'Tournaments'**
  String get tabTournaments;

  /// No description provided for @tabLeague.
  ///
  /// In en, this message translates to:
  /// **'League'**
  String get tabLeague;

  /// No description provided for @tabTraining.
  ///
  /// In en, this message translates to:
  /// **'Training'**
  String get tabTraining;

  /// No description provided for @tabProfile.
  ///
  /// In en, this message translates to:
  /// **'Profile'**
  String get tabProfile;
}

class _ShowcaseLocalizationsDelegate
    extends LocalizationsDelegate<ShowcaseLocalizations> {
  const _ShowcaseLocalizationsDelegate();

  @override
  Future<ShowcaseLocalizations> load(Locale locale) {
    return SynchronousFuture<ShowcaseLocalizations>(
      lookupShowcaseLocalizations(locale),
    );
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['en', 'kk', 'ru'].contains(locale.languageCode);

  @override
  bool shouldReload(_ShowcaseLocalizationsDelegate old) => false;
}

ShowcaseLocalizations lookupShowcaseLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'en':
      return ShowcaseLocalizationsEn();
    case 'kk':
      return ShowcaseLocalizationsKk();
    case 'ru':
      return ShowcaseLocalizationsRu();
  }

  throw FlutterError(
    'ShowcaseLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
