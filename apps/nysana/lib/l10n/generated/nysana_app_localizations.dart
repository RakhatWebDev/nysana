import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'nysana_app_localizations_en.dart';
import 'nysana_app_localizations_kk.dart';
import 'nysana_app_localizations_ru.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of NysanaAppLocalizations
/// returned by `NysanaAppLocalizations.of(context)`.
///
/// Applications need to include `NysanaAppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'generated/nysana_app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: NysanaAppLocalizations.localizationsDelegates,
///   supportedLocales: NysanaAppLocalizations.supportedLocales,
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
/// be consistent with the languages listed in the NysanaAppLocalizations.supportedLocales
/// property.
abstract class NysanaAppLocalizations {
  NysanaAppLocalizations(String locale)
    : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static NysanaAppLocalizations of(BuildContext context) {
    return Localizations.of<NysanaAppLocalizations>(
      context,
      NysanaAppLocalizations,
    )!;
  }

  static const LocalizationsDelegate<NysanaAppLocalizations> delegate =
      _NysanaAppLocalizationsDelegate();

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
    Locale('ru'),
    Locale('kk'),
    Locale('en'),
  ];

  /// No description provided for @arenaSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Tournaments and broadcasts'**
  String get arenaSubtitle;

  /// No description provided for @arenaNoLive.
  ///
  /// In en, this message translates to:
  /// **'No tournaments in progress'**
  String get arenaNoLive;

  /// No description provided for @arenaClubLink.
  ///
  /// In en, this message translates to:
  /// **'Club competitions and Regions Cup'**
  String get arenaClubLink;

  /// No description provided for @arenaSpectator.
  ///
  /// In en, this message translates to:
  /// **'Spectator mode'**
  String get arenaSpectator;

  /// No description provided for @arenaRefresh.
  ///
  /// In en, this message translates to:
  /// **'Refreshes every 10 seconds'**
  String get arenaRefresh;

  /// No description provided for @arenaWatch.
  ///
  /// In en, this message translates to:
  /// **'Watch on YouTube'**
  String get arenaWatch;

  /// No description provided for @arenaVideoUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Video unavailable. Follow the results here.'**
  String get arenaVideoUnavailable;

  /// No description provided for @arenaVideoLoading.
  ///
  /// In en, this message translates to:
  /// **'Checking the broadcast link…'**
  String get arenaVideoLoading;

  /// No description provided for @arenaStale.
  ///
  /// In en, this message translates to:
  /// **'Refresh failed. Showing the last loaded results.'**
  String get arenaStale;

  /// No description provided for @arenaMatches.
  ///
  /// In en, this message translates to:
  /// **'Matches'**
  String get arenaMatches;

  /// No description provided for @arenaNoMatches.
  ///
  /// In en, this message translates to:
  /// **'No matches with both opponents assigned yet.'**
  String get arenaNoMatches;

  /// No description provided for @arenaNoStandings.
  ///
  /// In en, this message translates to:
  /// **'No results yet.'**
  String get arenaNoStandings;

  /// No description provided for @arenaPlaces.
  ///
  /// In en, this message translates to:
  /// **'Final places'**
  String get arenaPlaces;

  /// No description provided for @arenaProvisional.
  ///
  /// In en, this message translates to:
  /// **'See the full tournament table for publication status.'**
  String get arenaProvisional;

  /// No description provided for @arenaFullResults.
  ///
  /// In en, this message translates to:
  /// **'All results and brackets'**
  String get arenaFullResults;

  /// No description provided for @arenaMatchRunning.
  ///
  /// In en, this message translates to:
  /// **'Match in progress'**
  String get arenaMatchRunning;

  /// No description provided for @arenaMatchFinished.
  ///
  /// In en, this message translates to:
  /// **'Match finished'**
  String get arenaMatchFinished;

  /// No description provided for @arenaMatchCard.
  ///
  /// In en, this message translates to:
  /// **'Match card'**
  String get arenaMatchCard;

  /// No description provided for @arenaLeagueSets.
  ///
  /// In en, this message translates to:
  /// **'Sets'**
  String get arenaLeagueSets;

  /// No description provided for @arenaPoints.
  ///
  /// In en, this message translates to:
  /// **'Points'**
  String get arenaPoints;

  /// No description provided for @journeyTitle.
  ///
  /// In en, this message translates to:
  /// **'Archer Journey'**
  String get journeyTitle;

  /// No description provided for @journeyDescription.
  ///
  /// In en, this message translates to:
  /// **'Levels, challenges and achievements'**
  String get journeyDescription;

  /// No description provided for @journeyLevel.
  ///
  /// In en, this message translates to:
  /// **'Level'**
  String get journeyLevel;

  /// No description provided for @journeyLevelStart.
  ///
  /// In en, this message translates to:
  /// **'Beginning'**
  String get journeyLevelStart;

  /// No description provided for @journeyLevelStep.
  ///
  /// In en, this message translates to:
  /// **'First step'**
  String get journeyLevelStep;

  /// No description provided for @journeyLevelRhythm.
  ///
  /// In en, this message translates to:
  /// **'Rhythm'**
  String get journeyLevelRhythm;

  /// No description provided for @journeyLevelPractice.
  ///
  /// In en, this message translates to:
  /// **'Practice'**
  String get journeyLevelPractice;

  /// No description provided for @journeyLevelConsistency.
  ///
  /// In en, this message translates to:
  /// **'Consistency'**
  String get journeyLevelConsistency;

  /// No description provided for @journeyLevelPath.
  ///
  /// In en, this message translates to:
  /// **'Path to mastery'**
  String get journeyLevelPath;

  /// No description provided for @journeyPracticeDays.
  ///
  /// In en, this message translates to:
  /// **'practice days'**
  String get journeyPracticeDays;

  /// No description provided for @journeyLevels.
  ///
  /// In en, this message translates to:
  /// **'All levels'**
  String get journeyLevels;

  /// No description provided for @journeyMaxLevel.
  ///
  /// In en, this message translates to:
  /// **'Highest journey level reached'**
  String get journeyMaxLevel;

  /// No description provided for @journeyNextLevel.
  ///
  /// In en, this message translates to:
  /// **'Next level'**
  String get journeyNextLevel;

  /// No description provided for @journeyLevelNote.
  ///
  /// In en, this message translates to:
  /// **'Levels reflect practice consistency in your diary, not a sport rank or accuracy.'**
  String get journeyLevelNote;

  /// No description provided for @journeyToday.
  ///
  /// In en, this message translates to:
  /// **'Today'**
  String get journeyToday;

  /// No description provided for @journeyTodayPractice.
  ///
  /// In en, this message translates to:
  /// **'Finish and log a practice'**
  String get journeyTodayPractice;

  /// No description provided for @journeyTodayReflect.
  ///
  /// In en, this message translates to:
  /// **'Log how you felt after practice'**
  String get journeyTodayReflect;

  /// No description provided for @journeyRestNote.
  ///
  /// In en, this message translates to:
  /// **'Tasks are for practice days only. Rest is part of progress.'**
  String get journeyRestNote;

  /// No description provided for @journeyDone.
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get journeyDone;

  /// No description provided for @journeyWeekly.
  ///
  /// In en, this message translates to:
  /// **'Personal weekly challenge'**
  String get journeyWeekly;

  /// No description provided for @journeyGoalHint.
  ///
  /// In en, this message translates to:
  /// **'Choose practice days to suit your plan. The goal is optional.'**
  String get journeyGoalHint;

  /// No description provided for @journeyGoalOff.
  ///
  /// In en, this message translates to:
  /// **'No goal'**
  String get journeyGoalOff;

  /// No description provided for @journeyThisWeek.
  ///
  /// In en, this message translates to:
  /// **'Days this week'**
  String get journeyThisWeek;

  /// No description provided for @journeyGoalReached.
  ///
  /// In en, this message translates to:
  /// **'Your personal goal for this week is met.'**
  String get journeyGoalReached;

  /// No description provided for @journeyQalqan.
  ///
  /// In en, this message translates to:
  /// **'Qalqan'**
  String get journeyQalqan;

  /// No description provided for @journeyTargets.
  ///
  /// In en, this message translates to:
  /// **'Traditional targets'**
  String get journeyTargets;

  /// No description provided for @journeyTargetsHint.
  ///
  /// In en, this message translates to:
  /// **'A target is marked after a finished practice with hits or scores recorded.'**
  String get journeyTargetsHint;

  /// No description provided for @journeyMainTargets.
  ///
  /// In en, this message translates to:
  /// **'core targets'**
  String get journeyMainTargets;

  /// No description provided for @journeyBadges.
  ///
  /// In en, this message translates to:
  /// **'Practice badges'**
  String get journeyBadges;

  /// No description provided for @journeyBadgesNote.
  ///
  /// In en, this message translates to:
  /// **'Personal badges are recalculated from your diary and do not replace official medals.'**
  String get journeyBadgesNote;

  /// No description provided for @journeyBadgeFirst.
  ///
  /// In en, this message translates to:
  /// **'First practice'**
  String get journeyBadgeFirst;

  /// No description provided for @journeyBadgeFive.
  ///
  /// In en, this message translates to:
  /// **'Five practice days'**
  String get journeyBadgeFive;

  /// No description provided for @journeyBadgeFifteen.
  ///
  /// In en, this message translates to:
  /// **'Fifteen practice days'**
  String get journeyBadgeFifteen;

  /// No description provided for @journeyBadgeTargets.
  ///
  /// In en, this message translates to:
  /// **'Three traditional targets'**
  String get journeyBadgeTargets;

  /// No description provided for @journeyBadgeWeeks.
  ///
  /// In en, this message translates to:
  /// **'Three weeks in rhythm'**
  String get journeyBadgeWeeks;

  /// No description provided for @journeyBadgeReflection.
  ///
  /// In en, this message translates to:
  /// **'Mindful practice'**
  String get journeyBadgeReflection;

  /// No description provided for @journeyBadgePractice.
  ///
  /// In en, this message translates to:
  /// **'Distinct finished practice days'**
  String get journeyBadgePractice;

  /// No description provided for @journeyBadgeWeeksHint.
  ///
  /// In en, this message translates to:
  /// **'Consecutive active weeks'**
  String get journeyBadgeWeeksHint;

  /// No description provided for @journeyBadgeReflectionHint.
  ///
  /// In en, this message translates to:
  /// **'Days with a wellbeing note'**
  String get journeyBadgeReflectionHint;

  /// No description provided for @journeyOfficialLoading.
  ///
  /// In en, this message translates to:
  /// **'Loading official awards…'**
  String get journeyOfficialLoading;

  /// No description provided for @journeyOfficialAwards.
  ///
  /// In en, this message translates to:
  /// **'Official awards'**
  String get journeyOfficialAwards;

  /// The app name: window and task-switcher title. The same in every language.
  ///
  /// In en, this message translates to:
  /// **'Nysana Live'**
  String get appTitle;

  /// Bottom bar tab: the home screen.
  ///
  /// In en, this message translates to:
  /// **'Home'**
  String get shellTabHome;

  /// Bottom bar tab: official tournaments.
  ///
  /// In en, this message translates to:
  /// **'Tournaments'**
  String get shellTabTournaments;

  /// Bottom bar tab: the league (regular round-robin tournaments).
  ///
  /// In en, this message translates to:
  /// **'League'**
  String get shellTabLeague;

  /// Bottom bar tab: the training diary.
  ///
  /// In en, this message translates to:
  /// **'Training'**
  String get shellTabTraining;

  /// Bottom bar tab: the person's own Nysana ID profile.
  ///
  /// In en, this message translates to:
  /// **'Profile'**
  String get shellTabProfile;

  /// Shown for an address the app does not know.
  ///
  /// In en, this message translates to:
  /// **'There is no such page'**
  String get shellNotFound;

  /// Button on the unknown-address screen that opens the home screen.
  ///
  /// In en, this message translates to:
  /// **'Go to Home'**
  String get shellNotFoundAction;

  /// The home screen's empty state: what the app is.
  ///
  /// In en, this message translates to:
  /// **'Archery tournaments, league and training in one app'**
  String get homeTagline;

  /// Empty Tournaments section: what will be here.
  ///
  /// In en, this message translates to:
  /// **'Official events will appear here: entries, brackets, judging, results and protocols'**
  String get tournamentsEmpty;

  /// Empty League section: what will be here.
  ///
  /// In en, this message translates to:
  /// **'Regular round-robin league tournaments will appear here: rounds and tables'**
  String get leagueEmpty;

  /// Profile tab for a guest: the invitation to sign in.
  ///
  /// In en, this message translates to:
  /// **'Sign in to keep your profile and get a Nysana ID number'**
  String get profileGuestInvite;

  /// Button under the guest invitation that opens sign-in.
  ///
  /// In en, this message translates to:
  /// **'Sign in'**
  String get profileSignIn;

  /// Button on the Profile tab that signs the person out.
  ///
  /// In en, this message translates to:
  /// **'Sign out'**
  String get profileSignOut;

  /// Title of the sign-in screen.
  ///
  /// In en, this message translates to:
  /// **'Sign in'**
  String get profileSignInTitle;

  /// The sign-in screen of a build made without server settings.
  ///
  /// In en, this message translates to:
  /// **'This build is not connected to a server, so sign-in is unavailable'**
  String get profileSignInUnavailable;

  /// The public page address holds no valid Nysana ID number, or the person has no public page (hidden or never published).
  ///
  /// In en, this message translates to:
  /// **'Athlete page not found'**
  String get profilePublicNotFound;

  /// Heading of the language choice.
  ///
  /// In en, this message translates to:
  /// **'Language'**
  String get settingsLanguage;

  /// Kazakh, written in Kazakh (endonym). The same in every language.
  ///
  /// In en, this message translates to:
  /// **'Қазақша'**
  String get settingsLanguageKk;

  /// Russian, written in Russian (endonym). The same in every language.
  ///
  /// In en, this message translates to:
  /// **'Русский'**
  String get settingsLanguageRu;

  /// English, written in English (endonym). The same in every language.
  ///
  /// In en, this message translates to:
  /// **'English'**
  String get settingsLanguageEn;

  /// Heading of the light/dark theme choice.
  ///
  /// In en, this message translates to:
  /// **'Theme'**
  String get settingsTheme;

  /// Theme choice: follow the device's light or dark setting.
  ///
  /// In en, this message translates to:
  /// **'System default'**
  String get settingsThemeSystem;

  /// Theme choice: always light.
  ///
  /// In en, this message translates to:
  /// **'Light'**
  String get settingsThemeLight;

  /// Theme choice: always dark.
  ///
  /// In en, this message translates to:
  /// **'Dark'**
  String get settingsThemeDark;

  /// /me/find, finding oneself in the registry and getting a Nysana ID.
  ///
  /// In en, this message translates to:
  /// **'Find yourself in the registry'**
  String get onboardingTitle;

  /// /me/find, finding oneself in the registry and getting a Nysana ID.
  ///
  /// In en, this message translates to:
  /// **'You may already be in the registry: tournament results, a profile made by a coach or a parent. Enter your name and year of birth.'**
  String get onboardingIntro;

  /// /me/find, finding oneself in the registry and getting a Nysana ID.
  ///
  /// In en, this message translates to:
  /// **'Family name'**
  String get onboardingFamilyName;

  /// /me/find, finding oneself in the registry and getting a Nysana ID.
  ///
  /// In en, this message translates to:
  /// **'Given name'**
  String get onboardingGivenName;

  /// /me/find, finding oneself in the registry and getting a Nysana ID.
  ///
  /// In en, this message translates to:
  /// **'Patronymic (optional)'**
  String get onboardingPatronymic;

  /// /me/find, finding oneself in the registry and getting a Nysana ID.
  ///
  /// In en, this message translates to:
  /// **'In Latin letters, as in your passport'**
  String get onboardingLatinHint;

  /// /me/find, finding oneself in the registry and getting a Nysana ID.
  ///
  /// In en, this message translates to:
  /// **'Year of birth'**
  String get onboardingBirthYear;

  /// /me/find, finding oneself in the registry and getting a Nysana ID.
  ///
  /// In en, this message translates to:
  /// **'Search'**
  String get onboardingSearch;

  /// /me/find, finding oneself in the registry and getting a Nysana ID.
  ///
  /// In en, this message translates to:
  /// **'Fill this in'**
  String get onboardingRequired;

  /// /me/find, finding oneself in the registry and getting a Nysana ID.
  ///
  /// In en, this message translates to:
  /// **'Enter a four-digit year'**
  String get onboardingYearInvalid;

  /// /me/find, finding oneself in the registry and getting a Nysana ID.
  ///
  /// In en, this message translates to:
  /// **'Is one of these you?'**
  String get onboardingResultsTitle;

  /// /me/find, finding oneself in the registry and getting a Nysana ID.
  ///
  /// In en, this message translates to:
  /// **'We found similar records. Check them before creating a new profile.'**
  String get onboardingResultsRecheck;

  /// /me/find, finding oneself in the registry and getting a Nysana ID.
  ///
  /// In en, this message translates to:
  /// **'No similar records. Create your profile.'**
  String get onboardingNoResults;

  /// /me/find, finding oneself in the registry and getting a Nysana ID.
  ///
  /// In en, this message translates to:
  /// **'This is me'**
  String get onboardingThisIsMe;

  /// /me/find, finding oneself in the registry and getting a Nysana ID.
  ///
  /// In en, this message translates to:
  /// **'I\'m not here'**
  String get onboardingNotHere;

  /// /me/find, finding oneself in the registry and getting a Nysana ID.
  ///
  /// In en, this message translates to:
  /// **'Create a profile'**
  String get onboardingCreateProfile;

  /// /me/find, finding oneself in the registry and getting a Nysana ID.
  ///
  /// In en, this message translates to:
  /// **'Already linked to an account'**
  String get onboardingOwned;

  /// /me/find, finding oneself in the registry and getting a Nysana ID.
  ///
  /// In en, this message translates to:
  /// **'Name not given'**
  String get onboardingNoName;

  /// /me/find, finding oneself in the registry and getting a Nysana ID.
  ///
  /// In en, this message translates to:
  /// **'Ask for this profile?'**
  String get onboardingClaimTitle;

  /// /me/find, finding oneself in the registry and getting a Nysana ID.
  ///
  /// In en, this message translates to:
  /// **'A platform administrator checks that it is you and links the profile to your account. Until then the profile stays as it is.'**
  String get onboardingClaimMessage;

  /// /me/find, finding oneself in the registry and getting a Nysana ID.
  ///
  /// In en, this message translates to:
  /// **'Send the request'**
  String get onboardingClaimConfirm;

  /// /me/find, finding oneself in the registry and getting a Nysana ID.
  ///
  /// In en, this message translates to:
  /// **'Request sent'**
  String get onboardingRequestedTitle;

  /// /me/find, finding oneself in the registry and getting a Nysana ID.
  ///
  /// In en, this message translates to:
  /// **'A platform administrator will review it. The profile will appear in your account once it is approved.'**
  String get onboardingRequestedMessage;

  /// /me/find, finding oneself in the registry and getting a Nysana ID.
  ///
  /// In en, this message translates to:
  /// **'Your profile'**
  String get onboardingRegisterTitle;

  /// /me/find, finding oneself in the registry and getting a Nysana ID.
  ///
  /// In en, this message translates to:
  /// **'Date of birth'**
  String get onboardingBirthDate;

  /// /me/find, finding oneself in the registry and getting a Nysana ID.
  ///
  /// In en, this message translates to:
  /// **'DD.MM.YYYY'**
  String get onboardingBirthDateHint;

  /// /me/find, finding oneself in the registry and getting a Nysana ID.
  ///
  /// In en, this message translates to:
  /// **'Enter the date as DD.MM.YYYY'**
  String get onboardingBirthDateInvalid;

  /// /me/find, finding oneself in the registry and getting a Nysana ID.
  ///
  /// In en, this message translates to:
  /// **'Only you see your date of birth.'**
  String get onboardingBirthDatePrivate;

  /// /me/find, finding oneself in the registry and getting a Nysana ID.
  ///
  /// In en, this message translates to:
  /// **'Sex'**
  String get onboardingSex;

  /// /me/find, finding oneself in the registry and getting a Nysana ID.
  ///
  /// In en, this message translates to:
  /// **'Male'**
  String get onboardingSexMale;

  /// /me/find, finding oneself in the registry and getting a Nysana ID.
  ///
  /// In en, this message translates to:
  /// **'Female'**
  String get onboardingSexFemale;

  /// /me/find, finding oneself in the registry and getting a Nysana ID.
  ///
  /// In en, this message translates to:
  /// **'Choose one'**
  String get onboardingSexRequired;

  /// /me/find, finding oneself in the registry and getting a Nysana ID.
  ///
  /// In en, this message translates to:
  /// **'Country'**
  String get onboardingCountry;

  /// /me/find, finding oneself in the registry and getting a Nysana ID.
  ///
  /// In en, this message translates to:
  /// **'Kazakhstan'**
  String get onboardingCountryKZ;

  /// /me/find, finding oneself in the registry and getting a Nysana ID.
  ///
  /// In en, this message translates to:
  /// **'Kyrgyzstan'**
  String get onboardingCountryKG;

  /// /me/find, finding oneself in the registry and getting a Nysana ID.
  ///
  /// In en, this message translates to:
  /// **'Uzbekistan'**
  String get onboardingCountryUZ;

  /// /me/find, finding oneself in the registry and getting a Nysana ID.
  ///
  /// In en, this message translates to:
  /// **'Russia'**
  String get onboardingCountryRU;

  /// /me/find, finding oneself in the registry and getting a Nysana ID.
  ///
  /// In en, this message translates to:
  /// **'Mongolia'**
  String get onboardingCountryMN;

  /// /me/find, finding oneself in the registry and getting a Nysana ID.
  ///
  /// In en, this message translates to:
  /// **'China'**
  String get onboardingCountryCN;

  /// /me/find, finding oneself in the registry and getting a Nysana ID.
  ///
  /// In en, this message translates to:
  /// **'Türkiye'**
  String get onboardingCountryTR;

  /// /me/find, finding oneself in the registry and getting a Nysana ID.
  ///
  /// In en, this message translates to:
  /// **'Get my Nysana ID'**
  String get onboardingRegister;

  /// /me/find, finding oneself in the registry and getting a Nysana ID.
  ///
  /// In en, this message translates to:
  /// **'Your Nysana ID number'**
  String get onboardingRegisteredTitle;

  /// /me/find, finding oneself in the registry and getting a Nysana ID.
  ///
  /// In en, this message translates to:
  /// **'It is yours for good: it stays the same in every tournament, the league and training.'**
  String get onboardingRegisteredMessage;

  /// /me/find, finding oneself in the registry and getting a Nysana ID.
  ///
  /// In en, this message translates to:
  /// **'Go to my profile'**
  String get onboardingToProfile;

  /// /me/find, finding oneself in the registry and getting a Nysana ID.
  ///
  /// In en, this message translates to:
  /// **'You already have a Nysana ID profile'**
  String get onboardingHasProfile;

  /// Profile, signed in without a profile.
  ///
  /// In en, this message translates to:
  /// **'Find myself'**
  String get profileFindSelf;

  /// Profile, signed in without a profile.
  ///
  /// In en, this message translates to:
  /// **'Find yourself in the Nysana ID registry or create a profile'**
  String get profileNoneInvite;

  /// Profile, signed in without a profile.
  ///
  /// In en, this message translates to:
  /// **'Your request for a profile is waiting for a platform administrator'**
  String get profileClaimPending;

  /// Label above the person's Nysana ID number.
  ///
  /// In en, this message translates to:
  /// **'Nysana ID number'**
  String get profileNumberLabel;

  /// Under the QR code of a profile.
  ///
  /// In en, this message translates to:
  /// **'Show this QR code: it opens the public page'**
  String get profileQrHint;

  /// Button: copies the public page address.
  ///
  /// In en, this message translates to:
  /// **'Copy link'**
  String get profileCopyLink;

  /// Snackbar after copying the public page address.
  ///
  /// In en, this message translates to:
  /// **'Link copied'**
  String get profileLinkCopied;

  /// Button: opens /p/KZ-… in the app.
  ///
  /// In en, this message translates to:
  /// **'Open the public page'**
  String get profileOpenPublic;

  /// Switch: the public page /p/KZ-… is on or off.
  ///
  /// In en, this message translates to:
  /// **'Public page'**
  String get profilePublicSwitch;

  /// Explains the public page switch when it is on.
  ///
  /// In en, this message translates to:
  /// **'Anyone with the link or QR code sees the name, number and results. Nobody sees the birth date.'**
  String get profilePublicOn;

  /// Explains the public page switch when it is off.
  ///
  /// In en, this message translates to:
  /// **'The page is hidden: the link and QR code open nothing.'**
  String get profilePublicOff;

  /// Extra line under the switch for a child's profile.
  ///
  /// In en, this message translates to:
  /// **'A child\'s page shows only the name and results.'**
  String get profilePublicChild;

  /// Section heading: the name forms.
  ///
  /// In en, this message translates to:
  /// **'Name'**
  String get profileNamesTitle;

  /// Label of the kk name form.
  ///
  /// In en, this message translates to:
  /// **'In Kazakh'**
  String get profileNameKk;

  /// Label of the ru name form.
  ///
  /// In en, this message translates to:
  /// **'In Russian'**
  String get profileNameRu;

  /// Label of the latin name form (used abroad).
  ///
  /// In en, this message translates to:
  /// **'In Latin letters'**
  String get profileNameLatin;

  /// A name form or a field that is empty.
  ///
  /// In en, this message translates to:
  /// **'Not given'**
  String get profileNameMissing;

  /// Section heading: country, sex, birth date.
  ///
  /// In en, this message translates to:
  /// **'Details'**
  String get profileDetailsTitle;

  /// Label: country (ISO code).
  ///
  /// In en, this message translates to:
  /// **'Country'**
  String get profileCountry;

  /// Label: sex.
  ///
  /// In en, this message translates to:
  /// **'Sex'**
  String get profileSex;

  /// Sex: male.
  ///
  /// In en, this message translates to:
  /// **'Male'**
  String get profileSexMale;

  /// Sex: female.
  ///
  /// In en, this message translates to:
  /// **'Female'**
  String get profileSexFemale;

  /// Label: birth date.
  ///
  /// In en, this message translates to:
  /// **'Birth date'**
  String get profileBirthDate;

  /// Note next to the birth date.
  ///
  /// In en, this message translates to:
  /// **'Not shown on the public page'**
  String get profileBirthDatePrivate;

  /// Button: edit the profile.
  ///
  /// In en, this message translates to:
  /// **'Edit'**
  String get profileEdit;

  /// Empty history block: tournaments.
  ///
  /// In en, this message translates to:
  /// **'Your tournaments and places will appear here'**
  String get profileTournamentsEmpty;

  /// Empty history block: league.
  ///
  /// In en, this message translates to:
  /// **'Your league rounds and standing will appear here'**
  String get profileLeagueEmpty;

  /// Empty history block: training.
  ///
  /// In en, this message translates to:
  /// **'Your training sessions will appear here'**
  String get profileTrainingEmpty;

  /// Entry and title: profiles this person manages for others.
  ///
  /// In en, this message translates to:
  /// **'My wards'**
  String get profileWards;

  /// Subtitle of the wards entry.
  ///
  /// In en, this message translates to:
  /// **'Profiles of children and athletes you are responsible for'**
  String get profileWardsHint;

  /// Title of the edit screen.
  ///
  /// In en, this message translates to:
  /// **'Edit profile'**
  String get editTitle;

  /// Field: family name.
  ///
  /// In en, this message translates to:
  /// **'Family name'**
  String get editFamilyName;

  /// Field: given name.
  ///
  /// In en, this message translates to:
  /// **'Given name'**
  String get editGivenName;

  /// Field: patronymic (optional).
  ///
  /// In en, this message translates to:
  /// **'Patronymic'**
  String get editPatronymic;

  /// Help above the name forms.
  ///
  /// In en, this message translates to:
  /// **'Fill in the family and given name in at least one language. A form left empty is removed.'**
  String get editNamesHint;

  /// Error: half-filled name form.
  ///
  /// In en, this message translates to:
  /// **'Give both the family and the given name'**
  String get editNameIncomplete;

  /// Error: no complete name form.
  ///
  /// In en, this message translates to:
  /// **'Fill in at least one name form'**
  String get editNoNames;

  /// Hint of the country field.
  ///
  /// In en, this message translates to:
  /// **'Two Latin letters, e.g. KZ'**
  String get editCountryHint;

  /// Error: bad country code.
  ///
  /// In en, this message translates to:
  /// **'A country code is two Latin letters'**
  String get editCountryInvalid;

  /// Hint of the birth date field.
  ///
  /// In en, this message translates to:
  /// **'DD.MM.YYYY'**
  String get editBirthDateHint;

  /// Error: bad birth date.
  ///
  /// In en, this message translates to:
  /// **'Enter the date as DD.MM.YYYY'**
  String get editBirthDateInvalid;

  /// Note: the birth date field of a child's profile is read-only.
  ///
  /// In en, this message translates to:
  /// **'Only a platform administrator changes a child\'s birth date'**
  String get editBirthDateLocked;

  /// Button: save changes.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get editSave;

  /// Snackbar after saving.
  ///
  /// In en, this message translates to:
  /// **'Saved'**
  String get editSaved;

  /// Empty wards list.
  ///
  /// In en, this message translates to:
  /// **'Profiles you keep for others will be here: children, older athletes, your students'**
  String get wardsEmpty;

  /// Button: create a managed profile.
  ///
  /// In en, this message translates to:
  /// **'Add a person'**
  String get wardsAdd;

  /// Chip on a child's managed profile.
  ///
  /// In en, this message translates to:
  /// **'Child'**
  String get wardsChild;

  /// Relation: parent.
  ///
  /// In en, this message translates to:
  /// **'Parent'**
  String get wardRelationParent;

  /// Relation: coach.
  ///
  /// In en, this message translates to:
  /// **'Coach'**
  String get wardRelationCoach;

  /// Relation: organizer.
  ///
  /// In en, this message translates to:
  /// **'Organizer'**
  String get wardRelationOrganizer;

  /// Relation: other (the creator).
  ///
  /// In en, this message translates to:
  /// **'Other'**
  String get wardRelationCreator;

  /// Heading of the hand-over hint.
  ///
  /// In en, this message translates to:
  /// **'Hand over the profile'**
  String get wardTransferTitle;

  /// How a managed profile is handed over.
  ///
  /// In en, this message translates to:
  /// **'When the person can keep the profile themselves, they sign in to Nysana Live, find themselves by name and tap «That\'s me». A platform administrator checks the request and hands the profile over; then it leaves your list.'**
  String get wardTransferHelp;

  /// T19: handing an adult ward's profile over by a one-time code.
  ///
  /// In en, this message translates to:
  /// **'{name} is 18 now. Hand the profile over: they sign in to Nysana Live on their own phone and scan the code. The number, results and history stay; the profile becomes theirs and you no longer manage it.'**
  String wardHandoverHelp(String name);

  /// T19: handing an adult ward's profile over by a one-time code.
  ///
  /// In en, this message translates to:
  /// **'Show the code'**
  String get wardHandoverShowCode;

  /// T19: handing an adult ward's profile over by a one-time code.
  ///
  /// In en, this message translates to:
  /// **'The code works once. A new code cancels the previous one.'**
  String get wardHandoverCodeHelp;

  /// Title of the add-a-person screen.
  ///
  /// In en, this message translates to:
  /// **'New profile'**
  String get addWardTitle;

  /// Heading of the relation choice.
  ///
  /// In en, this message translates to:
  /// **'Who you are to this person'**
  String get addWardRelation;

  /// Checkbox: a child's profile.
  ///
  /// In en, this message translates to:
  /// **'This is a child\'s profile (under 18)'**
  String get addWardIsChild;

  /// Checkbox: guardian consent.
  ///
  /// In en, this message translates to:
  /// **'I am the parent or legal guardian and agree to keep this profile'**
  String get addWardConsent;

  /// What the guardian consent means.
  ///
  /// In en, this message translates to:
  /// **'This mark means you may decide for the child, and the child\'s data is kept in Nysana. A child\'s public page shows only the name and results; nobody sees the birth date or country.'**
  String get addWardConsentHelp;

  /// Error: consent not ticked.
  ///
  /// In en, this message translates to:
  /// **'A child\'s profile is not created without the consent mark'**
  String get addWardConsentRequired;

  /// Button: create.
  ///
  /// In en, this message translates to:
  /// **'Create the profile'**
  String get addWardCreate;

  /// Heading of the similar records list.
  ///
  /// In en, this message translates to:
  /// **'Similar profiles already exist'**
  String get addWardCandidatesTitle;

  /// Help under the similar records.
  ///
  /// In en, this message translates to:
  /// **'If this is the same person, do not create a duplicate: they can take their profile with «That\'s me», or ask a platform administrator.'**
  String get addWardCandidatesHelp;

  /// Button: create despite similar records.
  ///
  /// In en, this message translates to:
  /// **'It\'s someone else: create'**
  String get addWardCreateAnyway;

  /// Snackbar after creating a managed profile.
  ///
  /// In en, this message translates to:
  /// **'Profile created: {number}'**
  String addWardCreated(String number);

  /// Public page: empty results block.
  ///
  /// In en, this message translates to:
  /// **'The athlete\'s results will appear here'**
  String get publicResultsEmpty;

  /// No description provided for @claimTitle.
  ///
  /// In en, this message translates to:
  /// **'Your Nysana ID'**
  String get claimTitle;

  /// No description provided for @claimGuestIntro.
  ///
  /// In en, this message translates to:
  /// **'This is the code from your accreditation card. Sign in — with Google or an email code — and the profile with your Nysana ID becomes yours.'**
  String get claimGuestIntro;

  /// No description provided for @claimChildChip.
  ///
  /// In en, this message translates to:
  /// **'Child\'s profile'**
  String get claimChildChip;

  /// No description provided for @claimSelfIntro.
  ///
  /// In en, this message translates to:
  /// **'Is this you? The profile will be linked to the account you signed in with; your results will gather in it.'**
  String get claimSelfIntro;

  /// No description provided for @claimAsSelf.
  ///
  /// In en, this message translates to:
  /// **'Yes, it\'s me — take the profile'**
  String get claimAsSelf;

  /// No description provided for @claimChildIntro.
  ///
  /// In en, this message translates to:
  /// **'A child\'s profile is taken by a parent or coach: it will appear in your account under «Profiles I keep».'**
  String get claimChildIntro;

  /// No description provided for @claimAsParent.
  ///
  /// In en, this message translates to:
  /// **'I\'m a parent'**
  String get claimAsParent;

  /// No description provided for @claimAsCoach.
  ///
  /// In en, this message translates to:
  /// **'I\'m the coach'**
  String get claimAsCoach;

  /// No description provided for @claimHaveOwnProfile.
  ///
  /// In en, this message translates to:
  /// **'This account already has its own Nysana ID. If this card is also you, it is a duplicate: tell the accreditation desk and the two records will be merged.'**
  String get claimHaveOwnProfile;

  /// No description provided for @claimAlreadyYours.
  ///
  /// In en, this message translates to:
  /// **'This profile is already in your account.'**
  String get claimAlreadyYours;

  /// No description provided for @claimTaken.
  ///
  /// In en, this message translates to:
  /// **'This card\'s profile has already been taken. If it was not you, ask the accreditation desk for a new code.'**
  String get claimTaken;

  /// No description provided for @claimToProfile.
  ///
  /// In en, this message translates to:
  /// **'To profile'**
  String get claimToProfile;

  /// Section of a ward's profile: the tournaments they are entered in.
  ///
  /// In en, this message translates to:
  /// **'Tournaments'**
  String get wardTournaments;

  /// The ward is not entered in any public tournament.
  ///
  /// In en, this message translates to:
  /// **'No tournaments yet'**
  String get wardTournamentsEmpty;

  /// Subtitle of the ward's tournaments section.
  ///
  /// In en, this message translates to:
  /// **'Place, matches and statistics, as the athlete sees them'**
  String get wardTournamentsHint;

  /// «me» on behalf of a ward who is not entered.
  ///
  /// In en, this message translates to:
  /// **'Your ward is not among this tournament\'s athletes'**
  String get wardTournamentNotEntered;

  /// Training tab for a guest.
  ///
  /// In en, this message translates to:
  /// **'Sign in to keep your training diary. It is stored on the phone and works without the internet.'**
  String get trainingGuest;

  /// Button: start a new training (opens the first block setup).
  ///
  /// In en, this message translates to:
  /// **'Start a training'**
  String get trainingStart;

  /// Button prefix: repeat the last training (starts with its first block, offers its next ones); followed by its blocks.
  ///
  /// In en, this message translates to:
  /// **'Repeat the training'**
  String get trainingRepeatLast;

  /// Card of a training not finished yet.
  ///
  /// In en, this message translates to:
  /// **'Training in progress'**
  String get trainingActive;

  /// Action on the card of a training in progress.
  ///
  /// In en, this message translates to:
  /// **'Continue'**
  String get trainingContinue;

  /// Heading of the list of finished trainings.
  ///
  /// In en, this message translates to:
  /// **'Past trainings'**
  String get trainingHistory;

  /// No finished trainings yet.
  ///
  /// In en, this message translates to:
  /// **'Your trainings will appear here'**
  String get trainingNoHistory;

  /// Number of arrows shot.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 arrow} other{{count} arrows}}'**
  String trainingArrows(int count);

  /// A block's arrows per end, in its title.
  ///
  /// In en, this message translates to:
  /// **'{count} per end'**
  String trainingArrowsPerEndShort(int count);

  /// Title/button: add a block (discipline, distance).
  ///
  /// In en, this message translates to:
  /// **'New block'**
  String get trainingNewBlock;

  /// Button: start a new block in the same training.
  ///
  /// In en, this message translates to:
  /// **'Change distance'**
  String get trainingChangeDistance;

  /// Button: finish the training at any moment.
  ///
  /// In en, this message translates to:
  /// **'Finish'**
  String get trainingFinish;

  /// Title of the end-of-training sheet.
  ///
  /// In en, this message translates to:
  /// **'How did it go?'**
  String get trainingFinishTitle;

  /// Mood: green.
  ///
  /// In en, this message translates to:
  /// **'Good'**
  String get trainingMoodGood;

  /// Mood: yellow.
  ///
  /// In en, this message translates to:
  /// **'So-so'**
  String get trainingMoodOk;

  /// Mood: red.
  ///
  /// In en, this message translates to:
  /// **'Bad'**
  String get trainingMoodBad;

  /// Optional note at the end of a training.
  ///
  /// In en, this message translates to:
  /// **'Note: feeling, technique'**
  String get trainingNote;

  /// Tag: the training prepares for a tournament.
  ///
  /// In en, this message translates to:
  /// **'Before a competition'**
  String get trainingBeforeCompetition;

  /// Hint under the «before a competition» switch.
  ///
  /// In en, this message translates to:
  /// **'Later it is compared with your result there'**
  String get trainingBeforeCompetitionHint;

  /// Optional tournament name for «before a competition».
  ///
  /// In en, this message translates to:
  /// **'Which tournament'**
  String get trainingCompetitionLabel;

  /// Save the end-of-training sheet of a finished training.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get trainingSave;

  /// Menu: edit mood, note, tag of a finished training.
  ///
  /// In en, this message translates to:
  /// **'Edit mood and note'**
  String get trainingEditFinish;

  /// Menu and confirm button: delete the whole training.
  ///
  /// In en, this message translates to:
  /// **'Delete training'**
  String get trainingDelete;

  /// Confirm sheet title.
  ///
  /// In en, this message translates to:
  /// **'Delete this training?'**
  String get trainingDeleteTitle;

  /// Confirm sheet message.
  ///
  /// In en, this message translates to:
  /// **'All its blocks and ends will be deleted on every device. This cannot be undone.'**
  String get trainingDeleteMessage;

  /// Block kind: ends with a result.
  ///
  /// In en, this message translates to:
  /// **'Ends'**
  String get trainingKindEnds;

  /// Block kind: count arrows only (warm-up, sighting, technique).
  ///
  /// In en, this message translates to:
  /// **'Arrows only'**
  String get trainingKindCount;

  /// Block setup label.
  ///
  /// In en, this message translates to:
  /// **'Target'**
  String get trainingDiscipline;

  /// Block without a discipline.
  ///
  /// In en, this message translates to:
  /// **'Own target'**
  String get trainingDisciplineNone;

  /// Discipline name.
  ///
  /// In en, this message translates to:
  /// **'Jamby'**
  String get trainingDisciplineJamby;

  /// Discipline name.
  ///
  /// In en, this message translates to:
  /// **'Kazakh Qalqan'**
  String get trainingDisciplineQalqan;

  /// Discipline name.
  ///
  /// In en, this message translates to:
  /// **'Puta'**
  String get trainingDisciplinePuta;

  /// Block setup label.
  ///
  /// In en, this message translates to:
  /// **'Distance'**
  String get trainingDistance;

  /// A distance in metres.
  ///
  /// In en, this message translates to:
  /// **'{m} m'**
  String trainingDistanceValue(String m);

  /// Chip: type another distance.
  ///
  /// In en, this message translates to:
  /// **'Other'**
  String get trainingDistanceOther;

  /// Chip: no distance.
  ///
  /// In en, this message translates to:
  /// **'Not set'**
  String get trainingDistanceNone;

  /// Field label for another distance.
  ///
  /// In en, this message translates to:
  /// **'Metres, up to 150'**
  String get trainingDistanceHint;

  /// Error under the distance field.
  ///
  /// In en, this message translates to:
  /// **'From 1 to 150 metres'**
  String get trainingDistanceError;

  /// Scoring: points per arrow on a zoned target.
  ///
  /// In en, this message translates to:
  /// **'Points 1–10'**
  String get trainingScoringZones;

  /// Block setup label.
  ///
  /// In en, this message translates to:
  /// **'Arrows per end'**
  String get trainingArrowsPerEnd;

  /// Tooltip: one arrow fewer.
  ///
  /// In en, this message translates to:
  /// **'Fewer'**
  String get trainingLess;

  /// Tooltip: one arrow more.
  ///
  /// In en, this message translates to:
  /// **'More'**
  String get trainingMore;

  /// Block setup label (optional plan).
  ///
  /// In en, this message translates to:
  /// **'Planned ends'**
  String get trainingPlannedEnds;

  /// Chip: no planned number of ends.
  ///
  /// In en, this message translates to:
  /// **'No plan'**
  String get trainingPlanNone;

  /// Arrows-only block setup label.
  ///
  /// In en, this message translates to:
  /// **'What for'**
  String get trainingPurpose;

  /// Block purpose.
  ///
  /// In en, this message translates to:
  /// **'Warm-up'**
  String get trainingPurposeWarmup;

  /// Block purpose.
  ///
  /// In en, this message translates to:
  /// **'Sighting'**
  String get trainingPurposeSighting;

  /// Block purpose.
  ///
  /// In en, this message translates to:
  /// **'Technique'**
  String get trainingPurposeTechnique;

  /// Block purpose.
  ///
  /// In en, this message translates to:
  /// **'Main work'**
  String get trainingPurposeWork;

  /// Button: add the block with this setup.
  ///
  /// In en, this message translates to:
  /// **'Start block'**
  String get trainingBlockStart;

  /// The next end, or an end being corrected.
  ///
  /// In en, this message translates to:
  /// **'End {n}'**
  String trainingEndNumber(int n);

  /// The next end when the block has a plan; may go past the plan.
  ///
  /// In en, this message translates to:
  /// **'End {n} of {plan}'**
  String trainingEndOfPlan(int n, int plan);

  /// Button in the end correction sheet.
  ///
  /// In en, this message translates to:
  /// **'Delete this end'**
  String get trainingEndDelete;

  /// The old scores of an end being corrected.
  ///
  /// In en, this message translates to:
  /// **'Was: {scores}'**
  String trainingWas(String scores);

  /// Button/score: a miss (0) on a zoned target.
  ///
  /// In en, this message translates to:
  /// **'M'**
  String get trainingMissShort;

  /// Tooltip: erase the last entered score.
  ///
  /// In en, this message translates to:
  /// **'Erase the last arrow'**
  String get trainingUndoArrow;

  /// Label over the +arrows buttons of an arrows-only block.
  ///
  /// In en, this message translates to:
  /// **'Add arrows'**
  String get trainingAddArrows;

  /// A training with no block yet.
  ///
  /// In en, this message translates to:
  /// **'Add the first block: discipline and distance'**
  String get trainingNoBlocks;

  /// Chip on a finished training.
  ///
  /// In en, this message translates to:
  /// **'Finished'**
  String get trainingFinished;

  /// A finished training without mood or note.
  ///
  /// In en, this message translates to:
  /// **'No mood or note — you can add them from the menu'**
  String get trainingFinishedEmpty;

  /// The diary database failed to open.
  ///
  /// In en, this message translates to:
  /// **'Could not open the diary'**
  String get trainingLoadError;

  /// Retry button.
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get trainingRetry;

  /// End timer button with its shooting time.
  ///
  /// In en, this message translates to:
  /// **'Timer {seconds} s'**
  String trainingTimer(int seconds);

  /// Tooltip of the end timer button.
  ///
  /// In en, this message translates to:
  /// **'Long press to set your own time'**
  String get trainingTimerHint;

  /// Timer phase before shooting.
  ///
  /// In en, this message translates to:
  /// **'Get ready'**
  String get trainingTimerPrepare;

  /// Timer phase: shooting.
  ///
  /// In en, this message translates to:
  /// **'Shoot'**
  String get trainingTimerShoot;

  /// Timer phase: the last 30 seconds.
  ///
  /// In en, this message translates to:
  /// **'30 seconds left'**
  String get trainingTimerWarning;

  /// Timer phase: time is up.
  ///
  /// In en, this message translates to:
  /// **'Time!'**
  String get trainingTimerOver;

  /// Hint on the running timer.
  ///
  /// In en, this message translates to:
  /// **'Tap the screen to stop'**
  String get trainingTimerTapToStop;

  /// Hint when time is up.
  ///
  /// In en, this message translates to:
  /// **'Tap the screen to go back'**
  String get trainingTimerTapToReturn;

  /// Under the countdown: the whole shooting time.
  ///
  /// In en, this message translates to:
  /// **'of {seconds} s'**
  String trainingTimerOf(int seconds);

  /// Sheet title: the archer's own end time.
  ///
  /// In en, this message translates to:
  /// **'End time'**
  String get trainingTimerSetTitle;

  /// How the default end time is counted.
  ///
  /// In en, this message translates to:
  /// **'{arrows} arrows × 20 s = {seconds} s, plus 10 s to get ready'**
  String trainingTimerSetHint(int arrows, int seconds);

  /// A time in seconds.
  ///
  /// In en, this message translates to:
  /// **'{seconds} s'**
  String trainingTimerSeconds(int seconds);

  /// Button: back to the default end time.
  ///
  /// In en, this message translates to:
  /// **'As the target: {seconds} s'**
  String trainingTimerReset(int seconds);

  /// A training link that is not (or no longer) in the diary.
  ///
  /// In en, this message translates to:
  /// **'Training not found'**
  String get trainingNotFound;

  /// Snackbar when a write to the phone fails.
  ///
  /// In en, this message translates to:
  /// **'Could not save — try again'**
  String get trainingSaveError;

  /// Everything of the diary is on the server.
  ///
  /// In en, this message translates to:
  /// **'Sent'**
  String get trainingSyncSent;

  /// The diary change is on the phone and being sent.
  ///
  /// In en, this message translates to:
  /// **'Saved on the phone, sending'**
  String get trainingSyncSaved;

  /// The diary change is on the phone, no connection now.
  ///
  /// In en, this message translates to:
  /// **'Saved on the phone, it will go when there is a connection'**
  String get trainingSyncSavedOffline;

  /// Takes back the end recorded last.
  ///
  /// In en, this message translates to:
  /// **'Undo end'**
  String get trainingUndoEnd;

  /// After trainingUndoEnd: the end's number and its result.
  ///
  /// In en, this message translates to:
  /// **'End {n} deleted, it was {points}'**
  String trainingEndUndone(int n, int points);

  /// All planned ends of the block are shot.
  ///
  /// In en, this message translates to:
  /// **'Round finished'**
  String get trainingRoundDone;

  /// Starts the same block again.
  ///
  /// In en, this message translates to:
  /// **'One more round'**
  String get trainingMoreRound;

  /// Goes on in the same block over its plan.
  ///
  /// In en, this message translates to:
  /// **'One more end'**
  String get trainingMoreEnd;

  /// Share of arrows that hit, for a block.
  ///
  /// In en, this message translates to:
  /// **'Hits: {n}%'**
  String trainingHitsPercent(int n);

  /// Signed in, but no Nysana ID yet: the diary waits on the phone.
  ///
  /// In en, this message translates to:
  /// **'Saved on the phone. Fill in your profile and your entries will be sent'**
  String get trainingSyncProfile;

  /// Opens the registration, by trainingSyncProfile.
  ///
  /// In en, this message translates to:
  /// **'Fill in'**
  String get trainingSyncProfileButton;

  /// Diary changes waiting for the network.
  ///
  /// In en, this message translates to:
  /// **'Not sent yet — it will go when there is a connection'**
  String get trainingSyncPending;

  /// Some diary rows were rejected by the server.
  ///
  /// In en, this message translates to:
  /// **'The server did not accept some entries'**
  String get trainingSyncRejected;

  /// The session expired; data on the phone is safe.
  ///
  /// In en, this message translates to:
  /// **'Sign in again to send your entries'**
  String get trainingSyncLogin;

  /// Catalogue target: Turkish Qalqan, centre scores 2.
  ///
  /// In en, this message translates to:
  /// **'Turkish Qalqan'**
  String get trainingDisciplineQalqanTr;

  /// Catalogue target «Орта Азия»: zones 1–5, three stances.
  ///
  /// In en, this message translates to:
  /// **'Orta Asia'**
  String get trainingDisciplineOrtaAsia;

  /// Field: the name of an own (non-catalogue) target.
  ///
  /// In en, this message translates to:
  /// **'Target name'**
  String get trainingTargetName;

  /// Orta Asia stance of an end.
  ///
  /// In en, this message translates to:
  /// **'Standing'**
  String get trainingStanceStanding;

  /// Orta Asia stance: back to the target, turns to shoot.
  ///
  /// In en, this message translates to:
  /// **'Turning'**
  String get trainingStanceTurning;

  /// Orta Asia stance: from one or both knees.
  ///
  /// In en, this message translates to:
  /// **'Kneeling'**
  String get trainingStanceKneeling;

  /// Which arrow of the end is being scored.
  ///
  /// In en, this message translates to:
  /// **'Arrow {n} of {count}'**
  String trainingArrowOf(int n, int count);

  /// Running total of the end being scored.
  ///
  /// In en, this message translates to:
  /// **'Total: {sum}'**
  String trainingEndSum(int sum);

  /// Hits of a block on a target where points differ from hits.
  ///
  /// In en, this message translates to:
  /// **'hits: {count}'**
  String trainingHitsCount(int count);

  /// Title and entry of the progress screen.
  ///
  /// In en, this message translates to:
  /// **'My progress'**
  String get trainingProgress;

  /// Monthly arrow goal label.
  ///
  /// In en, this message translates to:
  /// **'Monthly goal'**
  String get trainingProgressMonthGoal;

  /// Arrows shot this month without a goal; arrows is a ready «N стрел» text.
  ///
  /// In en, this message translates to:
  /// **'This month: {arrows}'**
  String trainingProgressMonthArrows(String arrows);

  /// Arrows this month against the goal.
  ///
  /// In en, this message translates to:
  /// **'{done} of {goal} arrows'**
  String trainingProgressGoalOf(int done, int goal);

  /// Button: set the monthly goal.
  ///
  /// In en, this message translates to:
  /// **'Set a goal'**
  String get trainingProgressSetGoal;

  /// Button: change the monthly goal.
  ///
  /// In en, this message translates to:
  /// **'Change the goal'**
  String get trainingProgressEditGoal;

  /// Button: remove the monthly goal.
  ///
  /// In en, this message translates to:
  /// **'Remove the goal'**
  String get trainingProgressRemoveGoal;

  /// Field label of the monthly goal.
  ///
  /// In en, this message translates to:
  /// **'Arrows a month'**
  String get trainingProgressGoalHint;

  /// The goal is out of range.
  ///
  /// In en, this message translates to:
  /// **'From 1 to 100,000'**
  String get trainingProgressGoalError;

  /// Save the goal.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get trainingProgressSave;

  /// Arrows and trainings this week; both are ready texts.
  ///
  /// In en, this message translates to:
  /// **'This week: {arrows} · {sessions}'**
  String trainingProgressThisWeek(String arrows, String sessions);

  /// Number of trainings.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 training} other{{count} trainings}}'**
  String trainingSessionsCount(int count);

  /// Filter: all trainings.
  ///
  /// In en, this message translates to:
  /// **'All trainings'**
  String get trainingProgressAll;

  /// Fewer than 100 arrows in the period: no trend.
  ///
  /// In en, this message translates to:
  /// **'not enough data'**
  String get trainingProgressLittleData;

  /// Caption above the target lines.
  ///
  /// In en, this message translates to:
  /// **'Hit rate over the last 4 weeks'**
  String get trainingProgressWindow;

  /// Count-only arrows this month; arrows is a ready text.
  ///
  /// In en, this message translates to:
  /// **'Warm-up and sighting this month: {arrows}, counted in the volume'**
  String trainingProgressWarmup(String arrows);

  /// No ends with a result yet.
  ///
  /// In en, this message translates to:
  /// **'Your hit rate for each target and distance will show here'**
  String get trainingProgressEmpty;

  /// Chart title in the line sheet.
  ///
  /// In en, this message translates to:
  /// **'By week'**
  String get trainingProgressWeeks;

  /// Orta Asia stance breakdown title.
  ///
  /// In en, this message translates to:
  /// **'By stance'**
  String get trainingProgressByStance;

  /// Points where they differ from hits.
  ///
  /// In en, this message translates to:
  /// **'points: {points}'**
  String trainingProgressPoints(int points);

  /// Block kind: a one-on-one match.
  ///
  /// In en, this message translates to:
  /// **'Match'**
  String get trainingKindMatch;

  /// Title of the new match sheet.
  ///
  /// In en, this message translates to:
  /// **'New match'**
  String get trainingNewMatch;

  /// Button: starts the match.
  ///
  /// In en, this message translates to:
  /// **'Start the match'**
  String get trainingMatchStart;

  /// Label: how many ends the match has.
  ///
  /// In en, this message translates to:
  /// **'Ends'**
  String get trainingMatchEnds;

  /// Label: who the opponent is.
  ///
  /// In en, this message translates to:
  /// **'Opponent'**
  String get trainingOpponent;

  /// Opponent kind: a real archer.
  ///
  /// In en, this message translates to:
  /// **'Person'**
  String get trainingOpponentPerson;

  /// Opponent kind: generated by the app.
  ///
  /// In en, this message translates to:
  /// **'Virtual'**
  String get trainingOpponentVirtual;

  /// Field: the opponent's name or KZ-… ID.
  ///
  /// In en, this message translates to:
  /// **'Name or Nysana ID'**
  String get trainingOpponentName;

  /// Label: the virtual opponent's situation.
  ///
  /// In en, this message translates to:
  /// **'Situation'**
  String get trainingScenario;

  /// Situation: start behind.
  ///
  /// In en, this message translates to:
  /// **'Catching up'**
  String get trainingScenarioCatchUp;

  /// Situation: the opponent shoots above the archer's level.
  ///
  /// In en, this message translates to:
  /// **'Opponent presses'**
  String get trainingScenarioPressure;

  /// Situation: start ahead, the opponent is a bit stronger.
  ///
  /// In en, this message translates to:
  /// **'Hold the lead'**
  String get trainingScenarioHold;

  /// Situation: the opponent shoots at the archer's level.
  ///
  /// In en, this message translates to:
  /// **'Even'**
  String get trainingScenarioEven;

  /// Chip: the starting score difference, e.g. −3.
  ///
  /// In en, this message translates to:
  /// **'Start: {diff}'**
  String trainingStartDiff(String diff);

  /// Asked when there is no history to set the virtual opponent's level.
  ///
  /// In en, this message translates to:
  /// **'How many of {arrows} do you usually hit?'**
  String trainingLevelQuestion(int arrows);

  /// Match side: the archer.
  ///
  /// In en, this message translates to:
  /// **'Me'**
  String get trainingMe;

  /// Match title: the opponent.
  ///
  /// In en, this message translates to:
  /// **'vs {name}'**
  String trainingVs(String name);

  /// Match title: the virtual opponent and situation.
  ///
  /// In en, this message translates to:
  /// **'virtual: {scenario}'**
  String trainingVirtualVs(String scenario);

  /// Match score difference: trailing.
  ///
  /// In en, this message translates to:
  /// **'Behind by {n}'**
  String trainingMatchBehind(int n);

  /// Match score difference: leading.
  ///
  /// In en, this message translates to:
  /// **'Ahead by {n}'**
  String trainingMatchAhead(int n);

  /// Match score difference: zero.
  ///
  /// In en, this message translates to:
  /// **'Level'**
  String get trainingMatchLevel;

  /// Label over the archer's own pad in a match.
  ///
  /// In en, this message translates to:
  /// **'My end'**
  String get trainingMatchMyEnd;

  /// Label over the opponent's pad in a match.
  ///
  /// In en, this message translates to:
  /// **'Opponent\'s end'**
  String get trainingMatchOpponentEnd;

  /// The virtual opponent's end, shown before the archer shoots.
  ///
  /// In en, this message translates to:
  /// **'Opponent: {result}'**
  String trainingMatchOpponentShot(String result);

  /// Asked when the match is level after all ends: one arrow closest to the centre.
  ///
  /// In en, this message translates to:
  /// **'Tie. Who is closer to the centre?'**
  String get trainingShootoffQuestion;

  /// Match result.
  ///
  /// In en, this message translates to:
  /// **'Win'**
  String get trainingMatchWon;

  /// Match result.
  ///
  /// In en, this message translates to:
  /// **'Loss'**
  String get trainingMatchLost;

  /// Match result when it was stopped before the last end.
  ///
  /// In en, this message translates to:
  /// **'Not finished'**
  String get trainingMatchUnfinished;

  /// Strip after a match end: breathing reset countdown.
  ///
  /// In en, this message translates to:
  /// **'Reset · {seconds} s'**
  String trainingReset(int seconds);

  /// Button: closes the reset strip.
  ///
  /// In en, this message translates to:
  /// **'Skip'**
  String get trainingResetSkip;

  /// Breathing phase.
  ///
  /// In en, this message translates to:
  /// **'Breathe in · 4'**
  String get trainingBreathIn;

  /// Breathing phase.
  ///
  /// In en, this message translates to:
  /// **'Hold · 4'**
  String get trainingBreathHold;

  /// Breathing phase.
  ///
  /// In en, this message translates to:
  /// **'Breathe out · 6'**
  String get trainingBreathOut;

  /// Anchor phrase on the reset strip until the archer writes their own routine.
  ///
  /// In en, this message translates to:
  /// **'My routine. One arrow.'**
  String get trainingResetDefaultAnchor;

  /// Entry and title: the archer's pre-shot routine.
  ///
  /// In en, this message translates to:
  /// **'My routine'**
  String get trainingRoutine;

  /// Subtitle of the routine entry.
  ///
  /// In en, this message translates to:
  /// **'Steps before every shot'**
  String get trainingRoutineHint;

  /// Button: adds a routine step.
  ///
  /// In en, this message translates to:
  /// **'Add a step'**
  String get trainingRoutineAddStep;

  /// Field label: the title of a routine step.
  ///
  /// In en, this message translates to:
  /// **'Step {n}'**
  String trainingRoutineStep(int n);

  /// Field label: optional seconds of a routine step.
  ///
  /// In en, this message translates to:
  /// **'s'**
  String get trainingRoutineSeconds;

  /// Tooltip: deletes a routine step.
  ///
  /// In en, this message translates to:
  /// **'Delete the step'**
  String get trainingRoutineDeleteStep;

  /// Field: the phrase shown in the reset between match ends.
  ///
  /// In en, this message translates to:
  /// **'Anchor phrase'**
  String get trainingRoutineAnchor;

  /// Helper text of the anchor phrase field.
  ///
  /// In en, this message translates to:
  /// **'A short line for the reset between match ends'**
  String get trainingRoutineAnchorHint;

  /// Switch: shows the routine steps on the end timer.
  ///
  /// In en, this message translates to:
  /// **'Show on the end timer'**
  String get trainingRoutineShowOnTimer;

  /// Snackbar after saving the routine.
  ///
  /// In en, this message translates to:
  /// **'Routine saved'**
  String get trainingRoutineSaved;

  /// Routine template step 1 (bow without a sight).
  ///
  /// In en, this message translates to:
  /// **'Stance'**
  String get trainingRoutineTpl1;

  /// Routine template step 2.
  ///
  /// In en, this message translates to:
  /// **'Arrow on the string'**
  String get trainingRoutineTpl2;

  /// Routine template step 3.
  ///
  /// In en, this message translates to:
  /// **'Breathe in, shoulders down'**
  String get trainingRoutineTpl3;

  /// Routine template step 4.
  ///
  /// In en, this message translates to:
  /// **'Full draw'**
  String get trainingRoutineTpl4;

  /// Routine template step 5.
  ///
  /// In en, this message translates to:
  /// **'Aim, eyes on the centre'**
  String get trainingRoutineTpl5;

  /// Routine template step 6.
  ///
  /// In en, this message translates to:
  /// **'Release'**
  String get trainingRoutineTpl6;

  /// Routine template step 7.
  ///
  /// In en, this message translates to:
  /// **'Hold until it hits'**
  String get trainingRoutineTpl7;

  /// Entry and title: the library of drills.
  ///
  /// In en, this message translates to:
  /// **'Exercises'**
  String get trainingDrills;

  /// Subtitle of the drills entry.
  ///
  /// In en, this message translates to:
  /// **'Head and technique'**
  String get trainingDrillsHint;

  /// Tab: mental drills.
  ///
  /// In en, this message translates to:
  /// **'Head'**
  String get trainingDrillsMind;

  /// Tab: technique drills.
  ///
  /// In en, this message translates to:
  /// **'Technique'**
  String get trainingDrillsTechnique;

  /// Note on the drills library.
  ///
  /// In en, this message translates to:
  /// **'From open sources, not yet checked by a coach'**
  String get trainingDrillsUnverified;

  /// Drill situation.
  ///
  /// In en, this message translates to:
  /// **'Behind'**
  String get trainingSituationTrailing;

  /// Drill situation.
  ///
  /// In en, this message translates to:
  /// **'Opponent presses'**
  String get trainingSituationPressure;

  /// Drill situation.
  ///
  /// In en, this message translates to:
  /// **'Ahead'**
  String get trainingSituationLeading;

  /// Drill situation.
  ///
  /// In en, this message translates to:
  /// **'Target panic'**
  String get trainingSituationTargetPanic;

  /// Drill situation.
  ///
  /// In en, this message translates to:
  /// **'Before a tournament'**
  String get trainingSituationBeforeCompetition;

  /// Drill situation.
  ///
  /// In en, this message translates to:
  /// **'Every training'**
  String get trainingSituationEveryTraining;

  /// Drill duration.
  ///
  /// In en, this message translates to:
  /// **'{n} min'**
  String trainingDrillMinutes(int n);

  /// Drill level 1–3.
  ///
  /// In en, this message translates to:
  /// **'Level {n}'**
  String trainingDrillLevel(int n);

  /// Drill source line.
  ///
  /// In en, this message translates to:
  /// **'Source: {source}'**
  String trainingDrillSource(String source);

  /// Drill source when it comes from the project's review of apps.
  ///
  /// In en, this message translates to:
  /// **'review of training apps'**
  String get trainingDrillSourceApps;

  /// Button: starts the drill timer or breathing.
  ///
  /// In en, this message translates to:
  /// **'Start'**
  String get trainingDrillStart;

  /// Button: stops the drill timer.
  ///
  /// In en, this message translates to:
  /// **'Stop'**
  String get trainingDrillStop;

  /// Button: marks the drill done.
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get trainingDrillDone;

  /// Snackbar after marking a drill done.
  ///
  /// In en, this message translates to:
  /// **'Marked as done'**
  String get trainingDrillDoneSaved;

  /// Button: adds a technique block for this drill.
  ///
  /// In en, this message translates to:
  /// **'Add to training'**
  String get trainingDrillToTraining;

  /// How many times the drill was marked done.
  ///
  /// In en, this message translates to:
  /// **'Done: {n}'**
  String trainingDrillDoneTimes(int n);

  /// Breathing phase without seconds.
  ///
  /// In en, this message translates to:
  /// **'Breathe in'**
  String get trainingBreathInhale;

  /// Breathing phase without seconds.
  ///
  /// In en, this message translates to:
  /// **'Hold'**
  String get trainingBreathPause;

  /// Breathing phase without seconds.
  ///
  /// In en, this message translates to:
  /// **'Breathe out'**
  String get trainingBreathExhale;

  /// Asked once at the start of a training, 1 to 5.
  ///
  /// In en, this message translates to:
  /// **'How do you feel now?'**
  String get trainingMoodBeforeQuestion;

  /// The 1-5 scale on the finish sheet.
  ///
  /// In en, this message translates to:
  /// **'How do you feel after?'**
  String get trainingMoodAfterQuestion;

  /// Explains the 1-5 mood scale.
  ///
  /// In en, this message translates to:
  /// **'1 — hard, 5 — great'**
  String get trainingMoodScaleHint;

  /// Dismisses the mood question.
  ///
  /// In en, this message translates to:
  /// **'Skip'**
  String get trainingMoodSkip;

  /// Mood before and after a training; a dash when not answered.
  ///
  /// In en, this message translates to:
  /// **'Mood {before} → {after}'**
  String trainingMoodBeforeAfter(String before, String after);

  /// Button under a finished match.
  ///
  /// In en, this message translates to:
  /// **'Review the match'**
  String get trainingReflect;

  /// Reflection question with tags.
  ///
  /// In en, this message translates to:
  /// **'Where did it slip?'**
  String get trainingReflectWhere;

  /// Reflection tag.
  ///
  /// In en, this message translates to:
  /// **'I was behind'**
  String get trainingTagTrailing;

  /// Reflection tag.
  ///
  /// In en, this message translates to:
  /// **'The opponent pressed'**
  String get trainingTagPressure;

  /// Reflection tag.
  ///
  /// In en, this message translates to:
  /// **'Led and relaxed'**
  String get trainingTagLedRelaxed;

  /// Reflection tag.
  ///
  /// In en, this message translates to:
  /// **'Target panic'**
  String get trainingTagTargetPanic;

  /// Reflection tag.
  ///
  /// In en, this message translates to:
  /// **'All steady'**
  String get trainingTagSteady;

  /// Reflection question.
  ///
  /// In en, this message translates to:
  /// **'Did the routine help?'**
  String get trainingReflectRoutine;

  /// Answer.
  ///
  /// In en, this message translates to:
  /// **'Yes'**
  String get trainingRoutineHelpedYes;

  /// Answer.
  ///
  /// In en, this message translates to:
  /// **'No'**
  String get trainingRoutineHelpedNo;

  /// Answer: the routine was not done.
  ///
  /// In en, this message translates to:
  /// **'Didn\'t do it'**
  String get trainingRoutineHelpedSkipped;

  /// Reflection note field.
  ///
  /// In en, this message translates to:
  /// **'Note'**
  String get trainingReflectNote;

  /// Snackbar.
  ///
  /// In en, this message translates to:
  /// **'Review saved'**
  String get trainingReflectSaved;

  /// Journal screen title.
  ///
  /// In en, this message translates to:
  /// **'Journal'**
  String get trainingJournal;

  /// Journal entry card hint.
  ///
  /// In en, this message translates to:
  /// **'Trainings, matches and drills by day'**
  String get trainingJournalHint;

  /// Empty journal.
  ///
  /// In en, this message translates to:
  /// **'Nothing here yet'**
  String get trainingJournalEmpty;

  /// A drill marked done.
  ///
  /// In en, this message translates to:
  /// **'Drill: {title}'**
  String trainingJournalDrill(String title);

  /// Match stats card title.
  ///
  /// In en, this message translates to:
  /// **'Matches'**
  String get trainingMatches;

  /// Wins and losses.
  ///
  /// In en, this message translates to:
  /// **'Won {wins} · lost {losses}'**
  String trainingMatchesRecord(int wins, int losses);

  /// Won after being behind after the first end.
  ///
  /// In en, this message translates to:
  /// **'Came back {n} of {of}'**
  String trainingMatchesComebacks(int n, int of);

  /// Won after leading after the first end.
  ///
  /// In en, this message translates to:
  /// **'Held the lead {n} of {of}'**
  String trainingMatchesHeld(int n, int of);

  /// The most frequent reflection tag.
  ///
  /// In en, this message translates to:
  /// **'Most often: {tag}'**
  String trainingMatchesTopTag(String tag);

  /// Stats for real opponents.
  ///
  /// In en, this message translates to:
  /// **'Real opponent'**
  String get trainingMatchesLive;

  /// Stats for the virtual opponent.
  ///
  /// In en, this message translates to:
  /// **'Virtual opponent'**
  String get trainingMatchesVirtual;

  /// Club (training wave 3): My club
  ///
  /// In en, this message translates to:
  /// **'My club'**
  String get clubMine;

  /// Club (training wave 3): Members, invites and club competitions
  ///
  /// In en, this message translates to:
  /// **'Members, invites and club competitions'**
  String get clubMineHint;

  /// Club (training wave 3): You are not in a club yet
  ///
  /// In en, this message translates to:
  /// **'You are not in a club yet'**
  String get clubNone;

  /// Club (training wave 3): Create a club
  ///
  /// In en, this message translates to:
  /// **'Create a club'**
  String get clubCreate;

  /// Club (training wave 3): Join by code
  ///
  /// In en, this message translates to:
  /// **'Join by code'**
  String get clubJoinByCode;

  /// Club (training wave 3): Name
  ///
  /// In en, this message translates to:
  /// **'Name'**
  String get clubName;

  /// Club (training wave 3): City
  ///
  /// In en, this message translates to:
  /// **'City'**
  String get clubCity;

  /// Club (training wave 3): Club code
  ///
  /// In en, this message translates to:
  /// **'Club code'**
  String get clubCodeLabel;

  /// Club (training wave 3): Continue
  ///
  /// In en, this message translates to:
  /// **'Continue'**
  String get clubContinue;

  /// Club (training wave 3): Create
  ///
  /// In en, this message translates to:
  /// **'Create'**
  String get clubCreateSave;

  /// Club (training wave 3): Request sent, waiting for the head
  ///
  /// In en, this message translates to:
  /// **'Request sent, waiting for the head'**
  String get clubPending;

  /// Club (training wave 3): Invite
  ///
  /// In en, this message translates to:
  /// **'Invite'**
  String get clubInvite;

  /// Club (training wave 3): Show the QR or read out the code
  ///
  /// In en, this message translates to:
  /// **'Show the QR or read out the code'**
  String get clubInviteHint;

  /// Club (training wave 3): Members
  ///
  /// In en, this message translates to:
  /// **'Members'**
  String get clubRoster;

  /// Club (training wave 3): Requests
  ///
  /// In en, this message translates to:
  /// **'Requests'**
  String get clubRequests;

  /// Club (training wave 3): Accept
  ///
  /// In en, this message translates to:
  /// **'Accept'**
  String get clubAccept;

  /// Club (training wave 3): Decline
  ///
  /// In en, this message translates to:
  /// **'Decline'**
  String get clubDecline;

  /// Club (training wave 3): Head
  ///
  /// In en, this message translates to:
  /// **'Head'**
  String get clubRoleHead;

  /// Club (training wave 3): Leader
  ///
  /// In en, this message translates to:
  /// **'Leader'**
  String get clubRoleLeader;

  /// Club (training wave 3): Coach
  ///
  /// In en, this message translates to:
  /// **'Coach'**
  String get clubRoleCoach;

  /// Club (training wave 3): Make head
  ///
  /// In en, this message translates to:
  /// **'Make head'**
  String get clubMakeHead;

  /// Club (training wave 3): Remove from the club
  ///
  /// In en, this message translates to:
  /// **'Remove from the club'**
  String get clubRemove;

  /// Club (training wave 3): Leave the club
  ///
  /// In en, this message translates to:
  /// **'Leave the club'**
  String get clubLeave;

  /// Club (training wave 3): Offline: showing the saved members
  ///
  /// In en, this message translates to:
  /// **'Offline: showing the saved members'**
  String get clubOffline;

  /// Club (training wave 3): Join a club
  ///
  /// In en, this message translates to:
  /// **'Join a club'**
  String get clubJoinTitle;

  /// Club (training wave 3): Send a request
  ///
  /// In en, this message translates to:
  /// **'Send a request'**
  String get clubJoinSend;

  /// Club (training wave 3): Club members will see your name and the results of club competitions.
  ///
  /// In en, this message translates to:
  /// **'Club members will see your name and the results of club competitions.'**
  String get clubJoinConsent;

  /// Club (training wave 3): No club has this code
  ///
  /// In en, this message translates to:
  /// **'No club has this code'**
  String get clubJoinUnknown;

  /// Club (training wave 3): A club needs a Nysana ID
  ///
  /// In en, this message translates to:
  /// **'A club needs a Nysana ID'**
  String get clubNeedId;

  /// Club (training wave 3): Get a Nysana ID
  ///
  /// In en, this message translates to:
  /// **'Get a Nysana ID'**
  String get clubGetId;

  /// Club (training wave 3): Sign in to join a club
  ///
  /// In en, this message translates to:
  /// **'Sign in to join a club'**
  String get clubSignIn;

  /// Club (training wave 3): That did not work. Check the connection and try again
  ///
  /// In en, this message translates to:
  /// **'That did not work. Check the connection and try again'**
  String get clubError;

  /// Club (training wave 3): The head declined your request to this club
  ///
  /// In en, this message translates to:
  /// **'The head declined your request to this club'**
  String get clubErrorRemoved;

  /// Club (training wave 3): First hand the club over to another member
  ///
  /// In en, this message translates to:
  /// **'First hand the club over to another member'**
  String get clubErrorTransfer;

  /// Club (training wave 3): Retry
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get clubRetry;

  /// Club competition (training wave 3): Club competition
  ///
  /// In en, this message translates to:
  /// **'Club competition'**
  String get compTitle;

  /// Club competition (training wave 3): Club competitions
  ///
  /// In en, this message translates to:
  /// **'Club competitions'**
  String get compClubComps;

  /// Club competition (training wave 3): Who shoots
  ///
  /// In en, this message translates to:
  /// **'Who shoots'**
  String get compEntrants;

  /// Club competition (training wave 3): Add a guest
  ///
  /// In en, this message translates to:
  /// **'Add a guest'**
  String get compGuestAdd;

  /// Club competition (training wave 3): Guest name
  ///
  /// In en, this message translates to:
  /// **'Guest name'**
  String get compGuestName;

  /// Club competition (training wave 3): guest
  ///
  /// In en, this message translates to:
  /// **'guest'**
  String get compGuest;

  /// Club competition (training wave 3): Target
  ///
  /// In en, this message translates to:
  /// **'Target'**
  String get compTarget;

  /// Club competition (training wave 3): Ends: {n}
  ///
  /// In en, this message translates to:
  /// **'Ends: {n}'**
  String compEnds(int n);

  /// Club competition (training wave 3): Arrows per end: {n}
  ///
  /// In en, this message translates to:
  /// **'Arrows per end: {n}'**
  String compArrows(int n);

  /// Club competition (training wave 3): Bracket
  ///
  /// In en, this message translates to:
  /// **'Bracket'**
  String get compBracket;

  /// Club competition (training wave 3): For {n} archers we suggest {size}
  ///
  /// In en, this message translates to:
  /// **'For {n} archers we suggest {size}'**
  String compBracketHint(int n, String size);

  /// Club competition (training wave 3): Match for 3rd place
  ///
  /// In en, this message translates to:
  /// **'Match for 3rd place'**
  String get compBronze;

  /// No description provided for @compFinalFormat.
  ///
  /// In en, this message translates to:
  /// **'Final'**
  String get compFinalFormat;

  /// No description provided for @compLadder.
  ///
  /// In en, this message translates to:
  /// **'Ladder'**
  String get compLadder;

  /// No description provided for @compLadderSetupHint.
  ///
  /// In en, this message translates to:
  /// **'The best of the qualification climb from the bottom: the last seed shoots the one above, the winner the next, up to seed 1. The last match is the final.'**
  String get compLadderSetupHint;

  /// No description provided for @compLadderSize.
  ///
  /// In en, this message translates to:
  /// **'Places in the ladder: {n}'**
  String compLadderSize(int n);

  /// No description provided for @compLadderNeedThree.
  ///
  /// In en, this message translates to:
  /// **'A ladder needs at least three archers'**
  String get compLadderNeedThree;

  /// No description provided for @compLadderCutLine.
  ///
  /// In en, this message translates to:
  /// **'Cut: {n} go to the ladder'**
  String compLadderCutLine(int n);

  /// No description provided for @compBuildLadder.
  ///
  /// In en, this message translates to:
  /// **'Build the ladder'**
  String get compBuildLadder;

  /// No description provided for @compLadderHint.
  ///
  /// In en, this message translates to:
  /// **'The final with seed 1 on top, the first step at the bottom'**
  String get compLadderHint;

  /// No description provided for @compLadderSeed.
  ///
  /// In en, this message translates to:
  /// **'#{n}'**
  String compLadderSeed(int n);

  /// Club competition (training wave 3): Start
  ///
  /// In en, this message translates to:
  /// **'Start'**
  String get compStart;

  /// Club competition (training wave 3): Pick at least two archers
  ///
  /// In en, this message translates to:
  /// **'Pick at least two archers'**
  String get compNeedTwo;

  /// Club competition (training wave 3): End {n} of {count}
  ///
  /// In en, this message translates to:
  /// **'End {n} of {count}'**
  String compEndOf(int n, int count);

  /// Club competition (training wave 3): Table
  ///
  /// In en, this message translates to:
  /// **'Table'**
  String get compTable;

  /// Club competition (training wave 3): Cut: {n} go to the bracket
  ///
  /// In en, this message translates to:
  /// **'Cut: {n} go to the bracket'**
  String compCutLine(int n);

  /// Club competition (training wave 3): Build the bracket
  ///
  /// In en, this message translates to:
  /// **'Build the bracket'**
  String get compBuildBracket;

  /// Club competition (training wave 3): {n, plural, one{{n} archer} other{{n} archers}}
  ///
  /// In en, this message translates to:
  /// **'{n, plural, one{{n} archer} other{{n} archers}}'**
  String compShootoffPeople(int n);

  /// Club competition (training wave 3): {n, plural, one{{n} place} other{{n} places}}
  ///
  /// In en, this message translates to:
  /// **'{n, plural, one{{n} place} other{{n} places}}'**
  String compShootoffPlaces(int n);

  /// Club competition (training wave 3): Shoot-off: {people} for {places}
  ///
  /// In en, this message translates to:
  /// **'Shoot-off: {people} for {places}'**
  String compShootoffTitle(String people, String places);

  /// Club competition (training wave 3): One arrow each. Equal arrows: mark who is closer to the centre.
  ///
  /// In en, this message translates to:
  /// **'One arrow each. Equal arrows: mark who is closer to the centre.'**
  String get compShootoffHint;

  /// Club competition (training wave 3): Round {n}
  ///
  /// In en, this message translates to:
  /// **'Round {n}'**
  String compShootoffRound(int n);

  /// Club competition (training wave 3): Closer to the centre
  ///
  /// In en, this message translates to:
  /// **'Closer to the centre'**
  String get compClosest;

  /// Club competition (training wave 3): Save the round
  ///
  /// In en, this message translates to:
  /// **'Save the round'**
  String get compShootoffSave;

  /// Club competition (training wave 3): Undo the last round
  ///
  /// In en, this message translates to:
  /// **'Undo the last round'**
  String get compShootoffUndo;

  /// Club competition (training wave 3): Final
  ///
  /// In en, this message translates to:
  /// **'Final'**
  String get compRoundFinal;

  /// Club competition (training wave 3): For 3rd place
  ///
  /// In en, this message translates to:
  /// **'For 3rd place'**
  String get compRoundBronze;

  /// Club competition (training wave 3): goes through without a match
  ///
  /// In en, this message translates to:
  /// **'goes through without a match'**
  String get compBye;

  /// Club competition (training wave 3): waiting
  ///
  /// In en, this message translates to:
  /// **'waiting'**
  String get compWaiting;

  /// Club competition (training wave 3): A tie. Who is closer to the centre?
  ///
  /// In en, this message translates to:
  /// **'A tie. Who is closer to the centre?'**
  String get compWhoCloser;

  /// Club competition (training wave 3): Final places
  ///
  /// In en, this message translates to:
  /// **'Final places'**
  String get compPlaces;

  /// Club competition (training wave 3): Finish
  ///
  /// In en, this message translates to:
  /// **'Finish'**
  String get compFinish;

  /// Club competition (training wave 3): Qualification
  ///
  /// In en, this message translates to:
  /// **'Qualification'**
  String get compStatusQual;

  /// Club competition (training wave 3): Shoot-off
  ///
  /// In en, this message translates to:
  /// **'Shoot-off'**
  String get compStatusShootoff;

  /// Club competition (training wave 3): Bracket
  ///
  /// In en, this message translates to:
  /// **'Bracket'**
  String get compStatusBracket;

  /// Club competition (training wave 3): Finished
  ///
  /// In en, this message translates to:
  /// **'Finished'**
  String get compStatusFinished;

  /// Club competition (training wave 3): The server did not accept the competition: you no longer lead the club. It stays on this phone.
  ///
  /// In en, this message translates to:
  /// **'The server did not accept the competition: you no longer lead the club. It stays on this phone.'**
  String get compRejected;

  /// Club competition (training wave 3): Not sent yet — it will go when there is a connection
  ///
  /// In en, this message translates to:
  /// **'Not sent yet — it will go when there is a connection'**
  String get compUnsent;

  /// Club competition (training wave 3): The bracket already has ends — the qualification can no longer change
  ///
  /// In en, this message translates to:
  /// **'The bracket already has ends — the qualification can no longer change'**
  String get compBracketStarted;

  /// Club competition (training wave 3): Not all matches are played
  ///
  /// In en, this message translates to:
  /// **'Not all matches are played'**
  String get compMatchesOpen;

  /// Club competition (training wave 3): Enter every qualification end first
  ///
  /// In en, this message translates to:
  /// **'Enter every qualification end first'**
  String get compQualOpen;

  /// Club competition (training wave 3): No competitions yet
  ///
  /// In en, this message translates to:
  /// **'No competitions yet'**
  String get compNone;

  /// Club competition (training wave 3): Could not save. Try again
  ///
  /// In en, this message translates to:
  /// **'Could not save. Try again'**
  String get compError;

  /// Club competition (training wave 3): Club competition
  ///
  /// In en, this message translates to:
  /// **'Club competition'**
  String get trainingClubComp;

  /// Club competition (training wave 3): A copy from the club competition: only the leader can change it.
  ///
  /// In en, this message translates to:
  /// **'A copy from the club competition: only the leader can change it.'**
  String get trainingCopyHint;

  /// Club competition (training wave 3): This is a club competition copy: it cannot be changed here
  ///
  /// In en, this message translates to:
  /// **'This is a club competition copy: it cannot be changed here'**
  String get trainingCopyReadOnly;

  /// Club competition (training wave 3): Leave out of my statistics
  ///
  /// In en, this message translates to:
  /// **'Leave out of my statistics'**
  String get trainingStatsHidden;

  /// Club competition (training wave 3): Club results
  ///
  /// In en, this message translates to:
  /// **'Club results'**
  String get compResults;

  /// Club competition (training wave 3): No finished competitions yet
  ///
  /// In en, this message translates to:
  /// **'No finished competitions yet'**
  String get compResultsEmpty;

  /// Club competition (training wave 3): Winner: {name}
  ///
  /// In en, this message translates to:
  /// **'Winner: {name}'**
  String compWinner(String name);

  /// Club competition (training wave 3): Competition results
  ///
  /// In en, this message translates to:
  /// **'Competition results'**
  String get compResultTitle;

  /// Opens the target drawing to mark where each arrow landed.
  ///
  /// In en, this message translates to:
  /// **'Mark on the target'**
  String get trainingMarksButton;

  /// How many arrows of the end are marked.
  ///
  /// In en, this message translates to:
  /// **'Marked {n} of {total}'**
  String trainingMarksCount(int n, int total);

  /// Title of the marking screen.
  ///
  /// In en, this message translates to:
  /// **'Where the arrows landed'**
  String get trainingMarksTitle;

  /// Hint on the marking screen.
  ///
  /// In en, this message translates to:
  /// **'Tap where each arrow landed. «Miss» — if you can\'t see where.'**
  String get trainingMarksHelp;

  /// A missed arrow with no place.
  ///
  /// In en, this message translates to:
  /// **'Miss'**
  String get trainingMarksMiss;

  /// Removes the last mark.
  ///
  /// In en, this message translates to:
  /// **'Undo'**
  String get trainingMarksUndo;

  /// Saves the marks.
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get trainingMarksDone;

  /// Removes all marks of the end.
  ///
  /// In en, this message translates to:
  /// **'Remove the marks'**
  String get trainingMarksClear;

  /// Section with the marks of recent ends on one target.
  ///
  /// In en, this message translates to:
  /// **'Grouping'**
  String get trainingGroupingTitle;

  /// Not enough marks for a conclusion.
  ///
  /// In en, this message translates to:
  /// **'Few marks yet: {n} of {min}. Mark arrows in your ends.'**
  String trainingGroupingFew(int n, int min);

  /// The group is centred.
  ///
  /// In en, this message translates to:
  /// **'Tight around the centre'**
  String get trainingGroupingCentre;

  /// Where the group is off.
  ///
  /// In en, this message translates to:
  /// **'Arrows tend to go {direction}'**
  String trainingGroupingOff(String direction);

  /// Counts under the grouping.
  ///
  /// In en, this message translates to:
  /// **'Marks: {points} · misses without a place: {misses}'**
  String trainingGroupingStats(int points, int misses);

  /// Direction.
  ///
  /// In en, this message translates to:
  /// **'up'**
  String get trainingDirUp;

  /// Direction.
  ///
  /// In en, this message translates to:
  /// **'up and right'**
  String get trainingDirUpRight;

  /// Direction.
  ///
  /// In en, this message translates to:
  /// **'right'**
  String get trainingDirRight;

  /// Direction.
  ///
  /// In en, this message translates to:
  /// **'down and right'**
  String get trainingDirDownRight;

  /// Direction.
  ///
  /// In en, this message translates to:
  /// **'down'**
  String get trainingDirDown;

  /// Direction.
  ///
  /// In en, this message translates to:
  /// **'down and left'**
  String get trainingDirDownLeft;

  /// Direction.
  ///
  /// In en, this message translates to:
  /// **'left'**
  String get trainingDirLeft;

  /// Direction.
  ///
  /// In en, this message translates to:
  /// **'up and left'**
  String get trainingDirUpLeft;

  /// Takes a photo of the target for the end.
  ///
  /// In en, this message translates to:
  /// **'Target photo'**
  String get trainingPhotoButton;

  /// The next end has a photo; a tap retakes it.
  ///
  /// In en, this message translates to:
  /// **'Photo taken · retake'**
  String get trainingPhotoTaken;

  /// Takes the photo again.
  ///
  /// In en, this message translates to:
  /// **'Retake'**
  String get trainingPhotoRetake;

  /// Removes the photo of the end.
  ///
  /// In en, this message translates to:
  /// **'Delete the photo'**
  String get trainingPhotoRemove;

  /// A photo over 1 MB.
  ///
  /// In en, this message translates to:
  /// **'The photo is too large, try again'**
  String get trainingPhotoTooBig;

  /// The camera could not be opened: permission refused, or no camera.
  ///
  /// In en, this message translates to:
  /// **'The camera did not open. Check Nysana\'s camera permission in the phone settings.'**
  String get trainingPhotoNoCamera;

  /// The file is not on this phone and the server can't be reached or doesn't have it yet.
  ///
  /// In en, this message translates to:
  /// **'The photo hasn\'t arrived yet'**
  String get trainingPhotoNotYet;

  /// No description provided for @judgeTitle.
  ///
  /// In en, this message translates to:
  /// **'Judging'**
  String get judgeTitle;

  /// No description provided for @judgeEmpty.
  ///
  /// In en, this message translates to:
  /// **'No judge assignments'**
  String get judgeEmpty;

  /// No description provided for @judgeEmptyHint.
  ///
  /// In en, this message translates to:
  /// **'The organiser assigns judges to targets in the tournament constructor.'**
  String get judgeEmptyHint;

  /// No description provided for @judgeTargets.
  ///
  /// In en, this message translates to:
  /// **'Targets: {targets}'**
  String judgeTargets(String targets);

  /// No description provided for @judgeNoPrograms.
  ///
  /// In en, this message translates to:
  /// **'No programmes in this assignment yet.'**
  String get judgeNoPrograms;

  /// No description provided for @judgeArchersCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{No archers on your targets} =1{1 archer on your targets} other{{count} archers on your targets}}'**
  String judgeArchersCount(int count);

  /// No description provided for @judgeStageStarted.
  ///
  /// In en, this message translates to:
  /// **'Running'**
  String get judgeStageStarted;

  /// No description provided for @judgeStageWaiting.
  ///
  /// In en, this message translates to:
  /// **'Not started'**
  String get judgeStageWaiting;

  /// No description provided for @judgeStageClosed.
  ///
  /// In en, this message translates to:
  /// **'Closed'**
  String get judgeStageClosed;

  /// No description provided for @judgeEndNotSent.
  ///
  /// In en, this message translates to:
  /// **'Not sent'**
  String get judgeEndNotSent;

  /// No description provided for @judgeEndSent.
  ///
  /// In en, this message translates to:
  /// **'Sent, not official'**
  String get judgeEndSent;

  /// No description provided for @judgeEndConfirmed.
  ///
  /// In en, this message translates to:
  /// **'Accepted by the server'**
  String get judgeEndConfirmed;

  /// No description provided for @judgeEndPublished.
  ///
  /// In en, this message translates to:
  /// **'Published'**
  String get judgeEndPublished;

  /// No description provided for @judgeEndQuarantined.
  ///
  /// In en, this message translates to:
  /// **'With the head judge for review'**
  String get judgeEndQuarantined;

  /// No description provided for @judgeEndRejected.
  ///
  /// In en, this message translates to:
  /// **'Rejected'**
  String get judgeEndRejected;

  /// No description provided for @judgeEndConflict.
  ///
  /// In en, this message translates to:
  /// **'Conflict with another entry'**
  String get judgeEndConflict;

  /// No description provided for @judgeEndHeadJudge.
  ///
  /// In en, this message translates to:
  /// **'Needs the head judge'**
  String get judgeEndHeadJudge;

  /// No description provided for @judgeEndDiverged.
  ///
  /// In en, this message translates to:
  /// **'Differs from the server'**
  String get judgeEndDiverged;

  /// No description provided for @judgeErrOffline.
  ///
  /// In en, this message translates to:
  /// **'No connection. Work starts once the phone is online; ends you enter later are kept on the phone.'**
  String get judgeErrOffline;

  /// No description provided for @judgeErrWeb.
  ///
  /// In en, this message translates to:
  /// **'Ends are entered in the Android app; the website only shows your targets.'**
  String get judgeErrWeb;

  /// No description provided for @judgeErrNotAssigned.
  ///
  /// In en, this message translates to:
  /// **'You are not assigned to these targets any more. Ask the head judge.'**
  String get judgeErrNotAssigned;

  /// No description provided for @judgeErrEnded.
  ///
  /// In en, this message translates to:
  /// **'The tournament is over.'**
  String get judgeErrEnded;

  /// No description provided for @judgeErrUpdate.
  ///
  /// In en, this message translates to:
  /// **'Update the app to judge in this tournament.'**
  String get judgeErrUpdate;

  /// No description provided for @judgeErrDeviceRevoked.
  ///
  /// In en, this message translates to:
  /// **'This phone was revoked by the head judge. Entry is closed.'**
  String get judgeErrDeviceRevoked;

  /// No description provided for @judgeErrLeaseRevoked.
  ///
  /// In en, this message translates to:
  /// **'The head judge ended your work. Entry is closed.'**
  String get judgeErrLeaseRevoked;

  /// No description provided for @judgeErrSignedOut.
  ///
  /// In en, this message translates to:
  /// **'Sign in again.'**
  String get judgeErrSignedOut;

  /// No description provided for @judgeErrOther.
  ///
  /// In en, this message translates to:
  /// **'Could not start: {code}'**
  String judgeErrOther(String code);

  /// No description provided for @judgeNotFound.
  ///
  /// In en, this message translates to:
  /// **'This assignment is gone'**
  String get judgeNotFound;

  /// No description provided for @judgeMyTargets.
  ///
  /// In en, this message translates to:
  /// **'My targets'**
  String get judgeMyTargets;

  /// No description provided for @judgeSyncNow.
  ///
  /// In en, this message translates to:
  /// **'Send now'**
  String get judgeSyncNow;

  /// No description provided for @judgeEndsFormat.
  ///
  /// In en, this message translates to:
  /// **'{ends} ends × {arrows} arrows'**
  String judgeEndsFormat(int ends, int arrows);

  /// No description provided for @judgeUnsent.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 end waiting to be sent} other{{count} ends waiting to be sent}}'**
  String judgeUnsent(int count);

  /// No description provided for @judgeStartHint.
  ///
  /// In en, this message translates to:
  /// **'Start work on this phone: it is registered as your device and the head judge sees who enters ends.'**
  String get judgeStartHint;

  /// No description provided for @judgeStartWork.
  ///
  /// In en, this message translates to:
  /// **'Start work'**
  String get judgeStartWork;

  /// No description provided for @judgeStageNotStartedHint.
  ///
  /// In en, this message translates to:
  /// **'The head judge has not started the stage yet. Pull down to refresh.'**
  String get judgeStageNotStartedHint;

  /// No description provided for @judgeStageClosedHint.
  ///
  /// In en, this message translates to:
  /// **'Scoring of this stage is closed.'**
  String get judgeStageClosedHint;

  /// No description provided for @judgeTarget.
  ///
  /// In en, this message translates to:
  /// **'Target {no}'**
  String judgeTarget(int no);

  /// No description provided for @judgeTotal.
  ///
  /// In en, this message translates to:
  /// **'Total {total}'**
  String judgeTotal(int total);

  /// No description provided for @judgeTapToEnter.
  ///
  /// In en, this message translates to:
  /// **'Tap to enter end {end}'**
  String judgeTapToEnter(int end);

  /// No description provided for @judgeEndProblem.
  ///
  /// In en, this message translates to:
  /// **'End {end}: {status}'**
  String judgeEndProblem(int end, String status);

  /// No description provided for @judgeEndOf.
  ///
  /// In en, this message translates to:
  /// **'End {end} of {ends}'**
  String judgeEndOf(int end, int ends);

  /// No description provided for @judgeArrow.
  ///
  /// In en, this message translates to:
  /// **'Arrow {n}'**
  String judgeArrow(int n);

  /// No description provided for @judgeMiss.
  ///
  /// In en, this message translates to:
  /// **'Miss'**
  String get judgeMiss;

  /// No description provided for @judgeHit.
  ///
  /// In en, this message translates to:
  /// **'Hit'**
  String get judgeHit;

  /// No description provided for @judgeSaveEnd.
  ///
  /// In en, this message translates to:
  /// **'Save end'**
  String get judgeSaveEnd;

  /// No description provided for @judgeProfileHint.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 tournament: your targets and end entry} other{{count} tournaments: your targets and end entry}}'**
  String judgeProfileHint(int count);

  /// No description provided for @judgeReasonRestart.
  ///
  /// In en, this message translates to:
  /// **'start work again and re-enter the end'**
  String get judgeReasonRestart;

  /// No description provided for @judgeBracket.
  ///
  /// In en, this message translates to:
  /// **'Bracket'**
  String get judgeBracket;

  /// No description provided for @judgeBracketWaiting.
  ///
  /// In en, this message translates to:
  /// **'The head judge hasn\'t built the bracket yet.'**
  String get judgeBracketWaiting;

  /// No description provided for @judgeBracketEmpty.
  ///
  /// In en, this message translates to:
  /// **'No match with two archers yet. Pull down to refresh.'**
  String get judgeBracketEmpty;

  /// No description provided for @judgeRoundFinal.
  ///
  /// In en, this message translates to:
  /// **'Final'**
  String get judgeRoundFinal;

  /// No description provided for @judgeRoundThird.
  ///
  /// In en, this message translates to:
  /// **'Third place'**
  String get judgeRoundThird;

  /// No description provided for @judgeRoundOf.
  ///
  /// In en, this message translates to:
  /// **'1/{n}'**
  String judgeRoundOf(int n);

  /// No description provided for @judgeMatchPending.
  ///
  /// In en, this message translates to:
  /// **'waiting'**
  String get judgeMatchPending;

  /// No description provided for @judgeMatchInProgress.
  ///
  /// In en, this message translates to:
  /// **'in progress'**
  String get judgeMatchInProgress;

  /// No description provided for @judgeMatchDecided.
  ///
  /// In en, this message translates to:
  /// **'finished'**
  String get judgeMatchDecided;

  /// No description provided for @judgeMatch.
  ///
  /// In en, this message translates to:
  /// **'Match'**
  String get judgeMatch;

  /// No description provided for @judgeRoundN.
  ///
  /// In en, this message translates to:
  /// **'Round {n}'**
  String judgeRoundN(int n);

  /// No description provided for @judgeShootoffPhase.
  ///
  /// In en, this message translates to:
  /// **'Shoot-off {n}'**
  String judgeShootoffPhase(int n);

  /// No description provided for @judgeClosestJudged.
  ///
  /// In en, this message translates to:
  /// **'Level: the head judge decides who is closest to centre, on the console.'**
  String get judgeClosestJudged;

  /// No description provided for @judgeClosestMm.
  ///
  /// In en, this message translates to:
  /// **'Closest to centre: enter each archer\'s distance to centre in mm.'**
  String get judgeClosestMm;

  /// No description provided for @judgeMm.
  ///
  /// In en, this message translates to:
  /// **'{mm} mm'**
  String judgeMm(int mm);

  /// No description provided for @judgeMmLabel.
  ///
  /// In en, this message translates to:
  /// **'Distance to centre, mm'**
  String get judgeMmLabel;

  /// No description provided for @judgeSave.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get judgeSave;

  /// No description provided for @judgeCompleteMatch.
  ///
  /// In en, this message translates to:
  /// **'Finish the match'**
  String get judgeCompleteMatch;

  /// No description provided for @judgeCompleteHint.
  ///
  /// In en, this message translates to:
  /// **'The winner is known. Finish the match so it goes into the bracket.'**
  String get judgeCompleteHint;

  /// No description provided for @judgeMatchWinner.
  ///
  /// In en, this message translates to:
  /// **'Winner: {name}'**
  String judgeMatchWinner(String name);

  /// No description provided for @judgeMatchCompleted.
  ///
  /// In en, this message translates to:
  /// **'The match is finished.'**
  String get judgeMatchCompleted;

  /// No description provided for @judgeWholeProgram.
  ///
  /// In en, this message translates to:
  /// **'Whole programme'**
  String get judgeWholeProgram;

  /// No description provided for @judgeSum.
  ///
  /// In en, this message translates to:
  /// **'Total'**
  String get judgeSum;

  /// No description provided for @judgeLeague.
  ///
  /// In en, this message translates to:
  /// **'League'**
  String get judgeLeague;

  /// No description provided for @judgeTour.
  ///
  /// In en, this message translates to:
  /// **'Round {no}'**
  String judgeTour(int no);

  /// No description provided for @judgeSets.
  ///
  /// In en, this message translates to:
  /// **'Ends won'**
  String get judgeSets;

  /// No description provided for @judgeMatchDraw.
  ///
  /// In en, this message translates to:
  /// **'Draw'**
  String get judgeMatchDraw;

  /// No description provided for @judgeLeagueMatches.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 league match} other{{count} league matches}}'**
  String judgeLeagueMatches(int count);

  /// No description provided for @judgeEndN.
  ///
  /// In en, this message translates to:
  /// **'End {n}'**
  String judgeEndN(int n);

  /// No description provided for @judgeCompleteHintLeague.
  ///
  /// In en, this message translates to:
  /// **'All ends are in. Finish the match so it counts in the table.'**
  String get judgeCompleteHintLeague;

  /// Pilot feedback: «Сообщить о проблеме».
  ///
  /// In en, this message translates to:
  /// **'Report a problem'**
  String get reportOpen;

  /// Pilot feedback: «Сообщить о проблеме».
  ///
  /// In en, this message translates to:
  /// **'Report a problem'**
  String get reportTitle;

  /// Pilot feedback: «Сообщить о проблеме».
  ///
  /// In en, this message translates to:
  /// **'Tell us in a few words what went wrong. We read every message.'**
  String get reportHint;

  /// Pilot feedback: «Сообщить о проблеме».
  ///
  /// In en, this message translates to:
  /// **'What happened'**
  String get reportTextLabel;

  /// Pilot feedback: «Сообщить о проблеме».
  ///
  /// In en, this message translates to:
  /// **'Attach a screenshot'**
  String get reportShotAdd;

  /// Pilot feedback: «Сообщить о проблеме».
  ///
  /// In en, this message translates to:
  /// **'Remove the screenshot'**
  String get reportShotRemove;

  /// Pilot feedback: «Сообщить о проблеме».
  ///
  /// In en, this message translates to:
  /// **'This file is not a picture: choose a screenshot'**
  String get reportShotNotImage;

  /// Pilot feedback: «Сообщить о проблеме».
  ///
  /// In en, this message translates to:
  /// **'The screenshot is too large: choose another one'**
  String get reportShotTooBig;

  /// Pilot feedback: «Сообщить о проблеме».
  ///
  /// In en, this message translates to:
  /// **'The app version, the phone model and the screen you came from are attached automatically.'**
  String get reportAutoAttached;

  /// Pilot feedback: «Сообщить о проблеме».
  ///
  /// In en, this message translates to:
  /// **'Send'**
  String get reportSend;

  /// Pilot feedback: «Сообщить о проблеме».
  ///
  /// In en, this message translates to:
  /// **'Thank you! The message has been sent'**
  String get reportSent;

  /// Pilot feedback: «Сообщить о проблеме».
  ///
  /// In en, this message translates to:
  /// **'Saved: it will be sent when the internet is back'**
  String get reportQueued;

  /// Pilot feedback: «Сообщить о проблеме».
  ///
  /// In en, this message translates to:
  /// **'This build is not connected to the server, so messages cannot be sent'**
  String get reportUnavailable;

  /// Shared board (pilot prep): Shared board
  ///
  /// In en, this message translates to:
  /// **'Shared board'**
  String get boardTitle;

  /// Shared board (pilot prep): One phone keeps the whole group's score. After «Finish» the training appears for every club member on the board.
  ///
  /// In en, this message translates to:
  /// **'One phone keeps the whole group\'s score. After «Finish» the training appears for every club member on the board.'**
  String get boardHint;

  /// Shared board (pilot prep): Start a board
  ///
  /// In en, this message translates to:
  /// **'Start a board'**
  String get boardNew;

  /// Shared board (pilot prep): Who shoots
  ///
  /// In en, this message translates to:
  /// **'Who shoots'**
  String get boardWho;

  /// Shared board (pilot prep): me
  ///
  /// In en, this message translates to:
  /// **'me'**
  String get boardMe;

  /// Shared board (pilot prep): Ends per round: {n}
  ///
  /// In en, this message translates to:
  /// **'Ends per round: {n}'**
  String boardEnds(int n);

  /// Shared board (pilot prep): Arrows per end: {n}
  ///
  /// In en, this message translates to:
  /// **'Arrows per end: {n}'**
  String boardArrows(int n);

  /// Shared board (pilot prep): Tick at least one person
  ///
  /// In en, this message translates to:
  /// **'Tick at least one person'**
  String get boardNeedOne;

  /// Shared board (pilot prep): Round {n}
  ///
  /// In en, this message translates to:
  /// **'Round {n}'**
  String boardRound(int n);

  /// Shared board (pilot prep): End {n}
  ///
  /// In en, this message translates to:
  /// **'End {n}'**
  String boardEndN(int n);

  /// Shared board (pilot prep): Total
  ///
  /// In en, this message translates to:
  /// **'Total'**
  String get boardTotal;

  /// Shared board (pilot prep): Place
  ///
  /// In en, this message translates to:
  /// **'Place'**
  String get boardPlace;

  /// Shared board (pilot prep): End {n}: enter
  ///
  /// In en, this message translates to:
  /// **'End {n}: enter'**
  String boardEnter(int n);

  /// Shared board (pilot prep): Add a person
  ///
  /// In en, this message translates to:
  /// **'Add a person'**
  String get boardAddPerson;

  /// Shared board (pilot prep): One more end
  ///
  /// In en, this message translates to:
  /// **'One more end'**
  String get boardMoreEnd;

  /// Shared board (pilot prep): Another round
  ///
  /// In en, this message translates to:
  /// **'Another round'**
  String get boardMoreRound;

  /// Shared board (pilot prep): Finish
  ///
  /// In en, this message translates to:
  /// **'Finish'**
  String get boardFinish;

  /// Shared board (pilot prep): Whole training
  ///
  /// In en, this message translates to:
  /// **'Whole training'**
  String get boardAllRounds;

  /// Shared board (pilot prep): Play a bracket
  ///
  /// In en, this message translates to:
  /// **'Play a bracket'**
  String get boardBracket;

  /// Shared board (pilot prep): The last round becomes the qualification of a club competition, run from this phone.
  ///
  /// In en, this message translates to:
  /// **'The last round becomes the qualification of a club competition, run from this phone.'**
  String get boardBracketHint;

  /// Shared board (pilot prep): Delete the board
  ///
  /// In en, this message translates to:
  /// **'Delete the board'**
  String get boardDelete;

  /// Shared board (pilot prep): Delete the board?
  ///
  /// In en, this message translates to:
  /// **'Delete the board?'**
  String get boardDeleteTitle;

  /// Shared board (pilot prep): All ends are deleted and the members' copies disappear. This cannot be undone.
  ///
  /// In en, this message translates to:
  /// **'All ends are deleted and the members\' copies disappear. This cannot be undone.'**
  String get boardDeleteMessage;

  /// Shared board (pilot prep): Finished: every club member on the board has the training
  ///
  /// In en, this message translates to:
  /// **'Finished: every club member on the board has the training'**
  String get boardFinished;

  /// Shared board (pilot prep): The server rejected the board: you are no longer in this club
  ///
  /// In en, this message translates to:
  /// **'The server rejected the board: you are no longer in this club'**
  String get boardRejected;

  /// Shared board (pilot prep): Not sent yet — it goes when there is a connection
  ///
  /// In en, this message translates to:
  /// **'Not sent yet — it goes when there is a connection'**
  String get boardUnsent;

  /// Shared board (pilot prep): First record at least one end of this round
  ///
  /// In en, this message translates to:
  /// **'First record at least one end of this round'**
  String get boardRoundEmpty;

  /// Shared board (pilot prep): No ends recorded yet
  ///
  /// In en, this message translates to:
  /// **'No ends recorded yet'**
  String get boardEmpty;

  /// Shared board (pilot prep): A bracket needs two people who shot in the last round
  ///
  /// In en, this message translates to:
  /// **'A bracket needs two people who shot in the last round'**
  String get boardNeedTwo;

  /// Shared board (pilot prep): Remove from the board
  ///
  /// In en, this message translates to:
  /// **'Remove from the board'**
  String get boardRemovePerson;

  /// Shared board (pilot prep): In progress
  ///
  /// In en, this message translates to:
  /// **'In progress'**
  String get boardOpen;

  /// Shared board (pilot prep): {n, plural, one{{n} person} other{{n} people}}
  ///
  /// In en, this message translates to:
  /// **'{n, plural, one{{n} person} other{{n} people}}'**
  String boardPeople(int n);

  /// Shared board (pilot prep): {name} · end {n} · {i} of {count}
  ///
  /// In en, this message translates to:
  /// **'{name} · end {n} · {i} of {count}'**
  String boardOf(String name, int n, int i, int count);

  /// Shared board (pilot prep): Shared board
  ///
  /// In en, this message translates to:
  /// **'Shared board'**
  String get trainingBoardCopy;

  /// Club schedule and reminders: Schedule
  ///
  /// In en, this message translates to:
  /// **'Schedule'**
  String get clubSchedule;

  /// Club schedule and reminders: No trainings scheduled yet
  ///
  /// In en, this message translates to:
  /// **'No trainings scheduled yet'**
  String get clubScheduleEmpty;

  /// Club schedule and reminders: Add a training
  ///
  /// In en, this message translates to:
  /// **'Add a training'**
  String get clubScheduleAdd;

  /// Club schedule and reminders: Club training
  ///
  /// In en, this message translates to:
  /// **'Club training'**
  String get clubScheduleEditTitle;

  /// Club schedule and reminders: Days
  ///
  /// In en, this message translates to:
  /// **'Days'**
  String get clubScheduleDays;

  /// Club schedule and reminders: Time, e.g. 19:00
  ///
  /// In en, this message translates to:
  /// **'Time, e.g. 19:00'**
  String get clubScheduleTime;

  /// Club schedule and reminders: Place
  ///
  /// In en, this message translates to:
  /// **'Place'**
  String get clubSchedulePlace;

  /// Club schedule and reminders: Note, e.g. Zhamby 30 m
  ///
  /// In en, this message translates to:
  /// **'Note, e.g. Zhamby 30 m'**
  String get clubScheduleNote;

  /// Club schedule and reminders: Save
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get clubScheduleSave;

  /// Club schedule and reminders: Delete
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get clubScheduleDelete;

  /// Club schedule and reminders: Pick the days and a time such as 19:00
  ///
  /// In en, this message translates to:
  /// **'Pick the days and a time such as 19:00'**
  String get clubScheduleInvalid;

  /// Club schedule and reminders: Members' phones remind an hour before
  ///
  /// In en, this message translates to:
  /// **'Members\' phones remind an hour before'**
  String get clubScheduleHint;

  /// Club schedule and reminders: Coming up
  ///
  /// In en, this message translates to:
  /// **'Coming up'**
  String get clubScheduleNext;

  /// Club schedule and reminders: cancelled
  ///
  /// In en, this message translates to:
  /// **'cancelled'**
  String get clubScheduleCancelled;

  /// Club schedule and reminders: Cancel this training
  ///
  /// In en, this message translates to:
  /// **'Cancel this training'**
  String get clubScheduleCancelDay;

  /// Club schedule and reminders: Bring this training back
  ///
  /// In en, this message translates to:
  /// **'Bring this training back'**
  String get clubScheduleRestoreDay;

  /// Club schedule and reminders: Only the head or a leader of the club changes the schedule
  ///
  /// In en, this message translates to:
  /// **'Only the head or a leader of the club changes the schedule'**
  String get clubErrorNotLead;

  /// Club schedule and reminders: Club trainings
  ///
  /// In en, this message translates to:
  /// **'Club trainings'**
  String get clubReminderChannel;

  /// Club schedule and reminders: Club training · {club}
  ///
  /// In en, this message translates to:
  /// **'Club training · {club}'**
  String clubReminderTitle(String club);

  /// Club schedule and reminders: Today at {time}
  ///
  /// In en, this message translates to:
  /// **'Today at {time}'**
  String clubReminderToday(String time);

  /// Club schedule and reminders: Tomorrow at {time}
  ///
  /// In en, this message translates to:
  /// **'Tomorrow at {time}'**
  String clubReminderTomorrow(String time);

  /// Club schedule and reminders: Reminders
  ///
  /// In en, this message translates to:
  /// **'Reminders'**
  String get settingsReminders;

  /// Club schedule and reminders: Club trainings
  ///
  /// In en, this message translates to:
  /// **'Club trainings'**
  String get settingsClubReminders;

  /// Club schedule and reminders: An hour before a club training starts
  ///
  /// In en, this message translates to:
  /// **'An hour before a club training starts'**
  String get settingsClubRemindersHint;

  /// Home screen and weekly summary (pilot prep part 2/4): Hi, {name}!
  ///
  /// In en, this message translates to:
  /// **'Hi, {name}!'**
  String homeHello(String name);

  /// Home screen and weekly summary (pilot prep part 2/4): Record your first training
  ///
  /// In en, this message translates to:
  /// **'Record your first training'**
  String get homeFirstTraining;

  /// Home screen and weekly summary (pilot prep part 2/4): Target, distance, hits. Half a minute.
  ///
  /// In en, this message translates to:
  /// **'Target, distance, hits. Half a minute.'**
  String get homeFirstTrainingHint;

  /// Home screen and weekly summary (pilot prep part 2/4): Join a club
  ///
  /// In en, this message translates to:
  /// **'Join a club'**
  String get homeJoinClub;

  /// Home screen and weekly summary (pilot prep part 2/4): Scan the QR code of the club's head.
  ///
  /// In en, this message translates to:
  /// **'Scan the QR code of the club\'s head.'**
  String get homeJoinClubHint;

  /// Home screen and weekly summary (pilot prep part 2/4): Today {time} · club training «{club}»
  ///
  /// In en, this message translates to:
  /// **'Today {time} · club training «{club}»'**
  String homeClubToday(String time, String club);

  /// Home screen and weekly summary (pilot prep part 2/4): Tomorrow {time} · club training «{club}»
  ///
  /// In en, this message translates to:
  /// **'Tomorrow {time} · club training «{club}»'**
  String homeClubTomorrow(String time, String club);

  /// Home screen and weekly summary (pilot prep part 2/4): {when} · club training «{club}»
  ///
  /// In en, this message translates to:
  /// **'{when} · club training «{club}»'**
  String homeClubOn(String when, String club);

  /// Home screen and weekly summary (pilot prep part 2/4): This week
  ///
  /// In en, this message translates to:
  /// **'This week'**
  String get homeWeek;

  /// Home screen and weekly summary (pilot prep part 2/4): No arrows yet this week
  ///
  /// In en, this message translates to:
  /// **'No arrows yet this week'**
  String get homeWeekEmpty;

  /// Home screen and weekly summary (pilot prep part 2/4): last week {arrows}
  ///
  /// In en, this message translates to:
  /// **'last week {arrows}'**
  String homeWeekLastWeek(String arrows);

  /// Home screen and weekly summary (pilot prep part 2/4): Matches: won {wins}, lost {losses}
  ///
  /// In en, this message translates to:
  /// **'Matches: won {wins}, lost {losses}'**
  String homeWeekMatches(int wins, int losses);

  /// Home screen and weekly summary (pilot prep part 2/4): Club competition · {club}
  ///
  /// In en, this message translates to:
  /// **'Club competition · {club}'**
  String homeWeekClubComp(String club);

  /// Home screen and weekly summary (pilot prep part 2/4): Repeat the last one
  ///
  /// In en, this message translates to:
  /// **'Repeat the last one'**
  String get homeRepeatLast;

  /// Home screen and weekly summary (pilot prep part 2/4): Weekly summary
  ///
  /// In en, this message translates to:
  /// **'Weekly summary'**
  String get weeklySummaryChannel;

  /// Home screen and weekly summary (pilot prep part 2/4): Your week in Nysana
  ///
  /// In en, this message translates to:
  /// **'Your week in Nysana'**
  String get weeklySummaryTitle;

  /// Home screen and weekly summary (pilot prep part 2/4): Last week: {arrows}
  ///
  /// In en, this message translates to:
  /// **'Last week: {arrows}'**
  String weeklySummaryBody(String arrows);

  /// «Твой рекорд побит» in the weekly summary: Your Kazakhstan record was beaten: {category} {total} → {by}
  ///
  /// In en, this message translates to:
  /// **'Your Kazakhstan record was beaten: {category} {total} → {by}'**
  String recordBeatenCountry(String category, int total, int by);

  /// «Твой рекорд побит» in the weekly summary: Your «{club}» club record was beaten: {category} {total} → {by}
  ///
  /// In en, this message translates to:
  /// **'Your «{club}» club record was beaten: {category} {total} → {by}'**
  String recordBeatenClub(String club, String category, int total, int by);

  /// «Твой рекорд побит» in the weekly summary: {line} (+{count})
  ///
  /// In en, this message translates to:
  /// **'{line} (+{count})'**
  String recordsBeatenMore(String line, int count);

  /// Home screen and weekly summary (pilot prep part 2/4): Weekly summary
  ///
  /// In en, this message translates to:
  /// **'Weekly summary'**
  String get settingsWeeklySummary;

  /// Home screen and weekly summary (pilot prep part 2/4): Mondays at 9:00: arrows and hits of the week
  ///
  /// In en, this message translates to:
  /// **'Mondays at 9:00: arrows and hits of the week'**
  String get settingsWeeklySummaryHint;

  /// My gear (T26).
  ///
  /// In en, this message translates to:
  /// **'My gear'**
  String get gearTitle;

  /// My gear (T26).
  ///
  /// In en, this message translates to:
  /// **'Bows, arrow sets, tuning'**
  String get gearEntryHint;

  /// My gear (T26).
  ///
  /// In en, this message translates to:
  /// **'Add your bows and arrow sets once: trainings pick them up by themselves, and hit rates add up for each.'**
  String get gearHint;

  /// My gear (T26).
  ///
  /// In en, this message translates to:
  /// **'Bows'**
  String get gearBows;

  /// My gear (T26).
  ///
  /// In en, this message translates to:
  /// **'Arrow sets'**
  String get gearArrowSets;

  /// My gear (T26).
  ///
  /// In en, this message translates to:
  /// **'Add a bow'**
  String get gearAddBow;

  /// My gear (T26).
  ///
  /// In en, this message translates to:
  /// **'Add an arrow set'**
  String get gearAddSet;

  /// My gear (T26).
  ///
  /// In en, this message translates to:
  /// **'Compare'**
  String get gearCompare;

  /// My gear (T26).
  ///
  /// In en, this message translates to:
  /// **'To compare you need two bows or two arrow sets.'**
  String get gearCompareNeedTwo;

  /// My gear (T26).
  ///
  /// In en, this message translates to:
  /// **'No target and distance shot with both yet.'**
  String get gearCompareNoCommon;

  /// My gear (T26).
  ///
  /// In en, this message translates to:
  /// **'Show archived'**
  String get gearShowArchived;

  /// My gear (T26).
  ///
  /// In en, this message translates to:
  /// **'In the archive'**
  String get gearArchived;

  /// My gear (T26).
  ///
  /// In en, this message translates to:
  /// **'No arrows with it yet.'**
  String get gearNoArrowsYet;

  /// My gear (T26).
  ///
  /// In en, this message translates to:
  /// **'Not found'**
  String get gearNotFound;

  /// My gear (T26).
  ///
  /// In en, this message translates to:
  /// **'Edit'**
  String get gearEdit;

  /// My gear (T26).
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get gearDelete;

  /// My gear (T26).
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get gearSave;

  /// My gear (T26).
  ///
  /// In en, this message translates to:
  /// **'By target and distance'**
  String get gearTotals;

  /// My gear (T26).
  ///
  /// In en, this message translates to:
  /// **'Tuning log'**
  String get gearTuning;

  /// My gear (T26).
  ///
  /// In en, this message translates to:
  /// **'What you changed and when. Under each change: the last 300 arrows before it and the first 300 after.'**
  String get gearTuningHint;

  /// My gear (T26).
  ///
  /// In en, this message translates to:
  /// **'Add a change'**
  String get gearAddChange;

  /// My gear (T26).
  ///
  /// In en, this message translates to:
  /// **'No arrows with this bow both before and after yet.'**
  String get gearTuningNoData;

  /// My gear (T26).
  ///
  /// In en, this message translates to:
  /// **'Before {before} ({beforeArrows} arrows) → after {after} ({afterArrows} arrows)'**
  String gearBeforeAfter(
    String before,
    int beforeArrows,
    String after,
    int afterArrows,
  );

  /// My gear (T26).
  ///
  /// In en, this message translates to:
  /// **'before'**
  String get gearBefore;

  /// My gear (T26).
  ///
  /// In en, this message translates to:
  /// **'after'**
  String get gearAfter;

  /// My gear (T26).
  ///
  /// In en, this message translates to:
  /// **'Fewer than {n} arrows: the difference is still chance'**
  String gearVerdictTooFew(int n);

  /// My gear (T26).
  ///
  /// In en, this message translates to:
  /// **'No visible difference'**
  String get gearVerdictSame;

  /// My gear (T26).
  ///
  /// In en, this message translates to:
  /// **'{name} is better by {points} points'**
  String gearVerdictBetter(String name, int points);

  /// My gear (T26).
  ///
  /// In en, this message translates to:
  /// **'New bow'**
  String get gearNewBow;

  /// My gear (T26).
  ///
  /// In en, this message translates to:
  /// **'New arrow set'**
  String get gearNewSet;

  /// My gear (T26).
  ///
  /// In en, this message translates to:
  /// **'Name'**
  String get gearName;

  /// My gear (T26).
  ///
  /// In en, this message translates to:
  /// **'Draw weight, lb'**
  String get gearDrawWeight;

  /// My gear (T26).
  ///
  /// In en, this message translates to:
  /// **'At draw length, in'**
  String get gearDrawLength;

  /// My gear (T26).
  ///
  /// In en, this message translates to:
  /// **'Note'**
  String get gearNote;

  /// My gear (T26).
  ///
  /// In en, this message translates to:
  /// **'In the archive'**
  String get gearArchive;

  /// My gear (T26).
  ///
  /// In en, this message translates to:
  /// **'Not offered in trainings, history stays'**
  String get gearArchiveHint;

  /// My gear (T26).
  ///
  /// In en, this message translates to:
  /// **'Arrows in the set'**
  String get gearArrowCount;

  /// My gear (T26).
  ///
  /// In en, this message translates to:
  /// **'Length, in'**
  String get gearLength;

  /// My gear (T26).
  ///
  /// In en, this message translates to:
  /// **'Spine'**
  String get gearSpine;

  /// My gear (T26).
  ///
  /// In en, this message translates to:
  /// **'Point, gr'**
  String get gearPoint;

  /// My gear (T26).
  ///
  /// In en, this message translates to:
  /// **'New value'**
  String get gearChangeValue;

  /// My gear (T26).
  ///
  /// In en, this message translates to:
  /// **'Mark the bow and arrows'**
  String get gearPickForBlock;

  /// My gear (T26).
  ///
  /// In en, this message translates to:
  /// **'Bow and arrows of this block'**
  String get gearForBlock;

  /// My gear (T26).
  ///
  /// In en, this message translates to:
  /// **'None'**
  String get gearNone;

  /// My gear (T26).
  ///
  /// In en, this message translates to:
  /// **'Kazakh'**
  String get gearBowKazakh;

  /// My gear (T26).
  ///
  /// In en, this message translates to:
  /// **'Turkish'**
  String get gearBowTurkish;

  /// My gear (T26).
  ///
  /// In en, this message translates to:
  /// **'Korean'**
  String get gearBowKorean;

  /// My gear (T26).
  ///
  /// In en, this message translates to:
  /// **'Mongolian'**
  String get gearBowMongolian;

  /// My gear (T26).
  ///
  /// In en, this message translates to:
  /// **'Other'**
  String get gearOther;

  /// My gear (T26).
  ///
  /// In en, this message translates to:
  /// **'Bamboo'**
  String get gearBamboo;

  /// My gear (T26).
  ///
  /// In en, this message translates to:
  /// **'Wood'**
  String get gearWood;

  /// My gear (T26).
  ///
  /// In en, this message translates to:
  /// **'Carbon'**
  String get gearCarbon;

  /// My gear (T26).
  ///
  /// In en, this message translates to:
  /// **'Aluminium'**
  String get gearAluminium;

  /// My gear (T26).
  ///
  /// In en, this message translates to:
  /// **'Brace height'**
  String get gearParamBraceHeight;

  /// My gear (T26).
  ///
  /// In en, this message translates to:
  /// **'Nocking point'**
  String get gearParamNockPoint;

  /// My gear (T26).
  ///
  /// In en, this message translates to:
  /// **'String'**
  String get gearParamString;

  /// My gear (T26).
  ///
  /// In en, this message translates to:
  /// **'Draw weight'**
  String get gearParamDrawWeight;

  /// My gear (T26).
  ///
  /// In en, this message translates to:
  /// **'Tiller'**
  String get gearParamTiller;

  /// My gear (T26).
  ///
  /// In en, this message translates to:
  /// **'{lbs} lb'**
  String gearLbs(String lbs);

  /// My gear (T26).
  ///
  /// In en, this message translates to:
  /// **'{lbs} lb at {length} in'**
  String gearLbsAt(String lbs, String length);

  /// My gear (T26).
  ///
  /// In en, this message translates to:
  /// **'{length} in long'**
  String gearLengthValue(String length);

  /// My gear (T26).
  ///
  /// In en, this message translates to:
  /// **'point {grains} gr'**
  String gearPointValue(int grains);

  /// My gear (T26).
  ///
  /// In en, this message translates to:
  /// **'spine {spine}'**
  String gearSpineShort(String spine);

  /// My gear (T26).
  ///
  /// In en, this message translates to:
  /// **'{n, plural, =1{1 arrow} other{{n} arrows}}'**
  String gearArrowsInSet(int n);

  /// Coach (T21).
  ///
  /// In en, this message translates to:
  /// **'Coach'**
  String get coachTitle;

  /// Coach (T21).
  ///
  /// In en, this message translates to:
  /// **'My students'**
  String get coachMyStudents;

  /// Coach (T21).
  ///
  /// In en, this message translates to:
  /// **'Show my trainings to the coaches'**
  String get coachShare;

  /// Coach (T21).
  ///
  /// In en, this message translates to:
  /// **'Every coach of the club sees your arrows and progress. You can turn it off any time.'**
  String get coachShareHint;

  /// Coach (T21).
  ///
  /// In en, this message translates to:
  /// **'…and my notes'**
  String get coachShareNotes;

  /// Coach (T21).
  ///
  /// In en, this message translates to:
  /// **'No one shows trainings to the coaches yet. A member turns it on in the club.'**
  String get coachNoStudents;

  /// Coach (T21).
  ///
  /// In en, this message translates to:
  /// **'Student'**
  String get coachStudent;

  /// Coach (T21).
  ///
  /// In en, this message translates to:
  /// **'This week'**
  String get coachWeekTitle;

  /// Coach (T21).
  ///
  /// In en, this message translates to:
  /// **'{arrows} · {sessions} this week'**
  String coachWeek(String arrows, String sessions);

  /// Coach (T21).
  ///
  /// In en, this message translates to:
  /// **'{arrows} this month'**
  String coachMonth(String arrows);

  /// Coach (T21).
  ///
  /// In en, this message translates to:
  /// **'Tasks'**
  String get coachTasks;

  /// Coach (T21).
  ///
  /// In en, this message translates to:
  /// **'Give a task'**
  String get coachGiveTask;

  /// Coach (T21).
  ///
  /// In en, this message translates to:
  /// **'Give'**
  String get coachGive;

  /// Coach (T21).
  ///
  /// In en, this message translates to:
  /// **'Recent trainings'**
  String get coachRecent;

  /// Coach (T21).
  ///
  /// In en, this message translates to:
  /// **'No trainings yet.'**
  String get coachNoTrainings;

  /// Coach (T21).
  ///
  /// In en, this message translates to:
  /// **'{day}'**
  String coachDay(DateTime day);

  /// Coach (T21).
  ///
  /// In en, this message translates to:
  /// **'{n} arrows'**
  String coachTaskVolume(int n);

  /// Coach (T21).
  ///
  /// In en, this message translates to:
  /// **'{percent} % on {target} (at least {arrows} arrows)'**
  String coachTaskResult(int percent, String target, int arrows);

  /// Coach (T21).
  ///
  /// In en, this message translates to:
  /// **'{drill} × {times}'**
  String coachTaskDrill(String drill, int times);

  /// Coach (T21).
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get coachTaskDone;

  /// Coach (T21).
  ///
  /// In en, this message translates to:
  /// **'Not in time'**
  String get coachTaskMissed;

  /// Coach (T21).
  ///
  /// In en, this message translates to:
  /// **'by {day}'**
  String coachTaskDue(DateTime day);

  /// Coach (T21).
  ///
  /// In en, this message translates to:
  /// **'{value} of {goal}'**
  String coachTaskOf(int value, int goal);

  /// Coach (T21).
  ///
  /// In en, this message translates to:
  /// **'{percent} % so far · {arrows} arrows'**
  String coachTaskResultSoFar(int percent, int arrows);

  /// Coach (T21).
  ///
  /// In en, this message translates to:
  /// **'Delete the task'**
  String get coachTaskDelete;

  /// Coach (T21).
  ///
  /// In en, this message translates to:
  /// **'Arrows'**
  String get coachKindVolume;

  /// Coach (T21).
  ///
  /// In en, this message translates to:
  /// **'Result'**
  String get coachKindResult;

  /// Coach (T21).
  ///
  /// In en, this message translates to:
  /// **'Drill'**
  String get coachKindDrill;

  /// Coach (T21).
  ///
  /// In en, this message translates to:
  /// **'Other'**
  String get coachKindFree;

  /// Coach (T21).
  ///
  /// In en, this message translates to:
  /// **'Arrows'**
  String get coachArrows;

  /// Coach (T21).
  ///
  /// In en, this message translates to:
  /// **'Hits, %'**
  String get coachPercent;

  /// Coach (T21).
  ///
  /// In en, this message translates to:
  /// **'Over at least, arrows'**
  String get coachMinArrows;

  /// Coach (T21).
  ///
  /// In en, this message translates to:
  /// **'Pick a drill'**
  String get coachPickDrill;

  /// Coach (T21).
  ///
  /// In en, this message translates to:
  /// **'Times'**
  String get coachTimes;

  /// Coach (T21).
  ///
  /// In en, this message translates to:
  /// **'What to do'**
  String get coachWhat;

  /// Coach (T21).
  ///
  /// In en, this message translates to:
  /// **'Time to do it'**
  String get coachDueIn;

  /// Coach (T21).
  ///
  /// In en, this message translates to:
  /// **'{n} days'**
  String coachDays(int n);

  /// Coach (T21).
  ///
  /// In en, this message translates to:
  /// **'Comment'**
  String get coachComment;

  /// Coach (T21).
  ///
  /// In en, this message translates to:
  /// **'Coach\'s tasks'**
  String get coachMyTasks;

  /// Coach (T21).
  ///
  /// In en, this message translates to:
  /// **'{n, plural, =0{All done} =1{1 open} other{{n} open}}'**
  String coachOpenTasks(int n);

  /// Coach (T21).
  ///
  /// In en, this message translates to:
  /// **'No tasks from a coach.'**
  String get coachNoTasks;

  /// Coach (T21).
  ///
  /// In en, this message translates to:
  /// **'No connection. Try again later.'**
  String get coachErrorNetwork;

  /// Coach (T21).
  ///
  /// In en, this message translates to:
  /// **'The student closed their trainings.'**
  String get coachErrorNotShared;

  /// Coach (T21).
  ///
  /// In en, this message translates to:
  /// **'Only a coach of the club can do this.'**
  String get coachErrorNotCoach;

  /// Coach (T21).
  ///
  /// In en, this message translates to:
  /// **'Check the task fields.'**
  String get coachErrorInvalid;

  /// Coach (T21).
  ///
  /// In en, this message translates to:
  /// **'Something went wrong.'**
  String get coachErrorUnknown;

  /// Club events and announcements (T39).
  ///
  /// In en, this message translates to:
  /// **'Events'**
  String get clubEvents;

  /// Club events and announcements (T39).
  ///
  /// In en, this message translates to:
  /// **'No events yet'**
  String get clubEventsEmpty;

  /// Club events and announcements (T39).
  ///
  /// In en, this message translates to:
  /// **'Add an event'**
  String get clubEventAdd;

  /// Club events and announcements (T39).
  ///
  /// In en, this message translates to:
  /// **'Camp'**
  String get clubEventKindCamp;

  /// Club events and announcements (T39).
  ///
  /// In en, this message translates to:
  /// **'Tournament'**
  String get clubEventKindTournament;

  /// Club events and announcements (T39).
  ///
  /// In en, this message translates to:
  /// **'Meeting'**
  String get clubEventKindMeeting;

  /// Club events and announcements (T39).
  ///
  /// In en, this message translates to:
  /// **'Other'**
  String get clubEventKindOther;

  /// Club events and announcements (T39).
  ///
  /// In en, this message translates to:
  /// **'Title'**
  String get clubEventName;

  /// Club events and announcements (T39).
  ///
  /// In en, this message translates to:
  /// **'Date'**
  String get clubEventDate;

  /// Club events and announcements (T39).
  ///
  /// In en, this message translates to:
  /// **'Pick a date'**
  String get clubEventPickDate;

  /// Club events and announcements (T39).
  ///
  /// In en, this message translates to:
  /// **'Time, e.g. 10:00'**
  String get clubEventTime;

  /// Club events and announcements (T39).
  ///
  /// In en, this message translates to:
  /// **'Last day (for several days)'**
  String get clubEventEndDate;

  /// Club events and announcements (T39).
  ///
  /// In en, this message translates to:
  /// **'Place'**
  String get clubEventPlace;

  /// Club events and announcements (T39).
  ///
  /// In en, this message translates to:
  /// **'Details'**
  String get clubEventNote;

  /// Club events and announcements (T39).
  ///
  /// In en, this message translates to:
  /// **'What to bring, one item per line'**
  String get clubEventPacking;

  /// Club events and announcements (T39).
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get clubEventSave;

  /// Club events and announcements (T39).
  ///
  /// In en, this message translates to:
  /// **'A title, a date and a time are needed'**
  String get clubEventInvalid;

  /// Club events and announcements (T39).
  ///
  /// In en, this message translates to:
  /// **'Cancelled'**
  String get clubEventCancelled;

  /// Club events and announcements (T39).
  ///
  /// In en, this message translates to:
  /// **'Going'**
  String get clubEventGoing;

  /// Club events and announcements (T39).
  ///
  /// In en, this message translates to:
  /// **'Not going'**
  String get clubEventNotGoing;

  /// Club events and announcements (T39).
  ///
  /// In en, this message translates to:
  /// **'Going: {going} · Not going: {notGoing}'**
  String clubEventCounts(int going, int notGoing);

  /// Club events and announcements (T39).
  ///
  /// In en, this message translates to:
  /// **'What to bring'**
  String get clubEventPackingTitle;

  /// Club events and announcements (T39).
  ///
  /// In en, this message translates to:
  /// **'Ticks stay on this phone.'**
  String get clubEventPackingHint;

  /// Club events and announcements (T39).
  ///
  /// In en, this message translates to:
  /// **'Who answered'**
  String get clubEventPeople;

  /// Club events and announcements (T39).
  ///
  /// In en, this message translates to:
  /// **'Change'**
  String get clubEventEdit;

  /// Club events and announcements (T39).
  ///
  /// In en, this message translates to:
  /// **'Cancel the event'**
  String get clubEventCancel;

  /// Club events and announcements (T39).
  ///
  /// In en, this message translates to:
  /// **'Bring the event back'**
  String get clubEventRestore;

  /// Club events and announcements (T39).
  ///
  /// In en, this message translates to:
  /// **'Delete the event'**
  String get clubEventDelete;

  /// Club events and announcements (T39).
  ///
  /// In en, this message translates to:
  /// **'Start the competition'**
  String get clubEventStartComp;

  /// Club events and announcements (T39).
  ///
  /// In en, this message translates to:
  /// **'Those who answered «Going» are ticked.'**
  String get clubEventStartCompHint;

  /// Club events and announcements (T39).
  ///
  /// In en, this message translates to:
  /// **'The event is gone'**
  String get clubEventNotFound;

  /// Club events and announcements (T39).
  ///
  /// In en, this message translates to:
  /// **'Announcements'**
  String get clubPosts;

  /// Club events and announcements (T39).
  ///
  /// In en, this message translates to:
  /// **'No announcements yet'**
  String get clubPostsEmpty;

  /// Club events and announcements (T39).
  ///
  /// In en, this message translates to:
  /// **'Write an announcement'**
  String get clubPostAdd;

  /// Club events and announcements (T39).
  ///
  /// In en, this message translates to:
  /// **'Announcement'**
  String get clubPostBody;

  /// Club events and announcements (T39).
  ///
  /// In en, this message translates to:
  /// **'Pin on top'**
  String get clubPostPin;

  /// Club events and announcements (T39).
  ///
  /// In en, this message translates to:
  /// **'Pinned'**
  String get clubPostPinned;

  /// Club events and announcements (T39).
  ///
  /// In en, this message translates to:
  /// **'Publish'**
  String get clubPostSave;

  /// Club events and announcements (T39).
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get clubPostDelete;

  /// Club events and announcements (T39).
  ///
  /// In en, this message translates to:
  /// **'Something new'**
  String get clubNews;

  /// Club events and announcements (T39).
  ///
  /// In en, this message translates to:
  /// **'Club events'**
  String get clubEventReminderChannel;

  /// Club events and announcements (T39).
  ///
  /// In en, this message translates to:
  /// **'{title} · {club}'**
  String clubEventReminderTitle(String title, String club);

  /// Club events and announcements (T39).
  ///
  /// In en, this message translates to:
  /// **'Today {time} · {title}'**
  String homeEventToday(String time, String title);

  /// Club events and announcements (T39).
  ///
  /// In en, this message translates to:
  /// **'Tomorrow {time} · {title}'**
  String homeEventTomorrow(String time, String title);

  /// Club events and announcements (T39).
  ///
  /// In en, this message translates to:
  /// **'{when} · {title}'**
  String homeEventOn(String when, String title);

  /// Weekly open round: button and screen title
  ///
  /// In en, this message translates to:
  /// **'Open round'**
  String get openRoundTitle;

  /// Home card and board badge
  ///
  /// In en, this message translates to:
  /// **'Weekly open round'**
  String get openRoundWeekTitle;

  /// The standard open round
  ///
  /// In en, this message translates to:
  /// **'Zhamby · 30 m · 5×5'**
  String get openRoundFormat;

  /// Rules
  ///
  /// In en, this message translates to:
  /// **'Every week all clubs shoot the same round on a shared board. The first attempt of the week counts if at least three club members have full ends on the board. A deleted board is still an attempt.'**
  String get openRoundRules;

  /// Open round board setup
  ///
  /// In en, this message translates to:
  /// **'The format is fixed. Guests shoot with everyone but are not in the table.'**
  String get openRoundSetupHint;

  /// Days left in the week
  ///
  /// In en, this message translates to:
  /// **'{n, plural, =0{Last day} =1{1 day left} other{{n} days left}}'**
  String openRoundDaysLeft(int n);

  /// openRoundClubShot
  ///
  /// In en, this message translates to:
  /// **'Your club has shot this week'**
  String get openRoundClubShot;

  /// openRoundClubNotYet
  ///
  /// In en, this message translates to:
  /// **'Your club hasn\'t shot yet'**
  String get openRoundClubNotYet;

  /// My counted result
  ///
  /// In en, this message translates to:
  /// **'{hits} of 25 · place {place} of {of}'**
  String openRoundMine(int hits, int place, int of);

  /// openRoundMineNotCounted
  ///
  /// In en, this message translates to:
  /// **'{hits} of 25 · not counted'**
  String openRoundMineNotCounted(int hits);

  /// openRoundReasonNotFinished
  ///
  /// In en, this message translates to:
  /// **'The board isn\'t finished yet'**
  String get openRoundReasonNotFinished;

  /// openRoundReasonNotFull
  ///
  /// In en, this message translates to:
  /// **'Not all 5 ends were recorded'**
  String get openRoundReasonNotFull;

  /// openRoundReasonFewWitnesses
  ///
  /// In en, this message translates to:
  /// **'Fewer than three full results of club members on the board'**
  String get openRoundReasonFewWitnesses;

  /// openRoundReasonExcluded
  ///
  /// In en, this message translates to:
  /// **'The operator removed the result'**
  String get openRoundReasonExcluded;

  /// openRoundReasonNoSex
  ///
  /// In en, this message translates to:
  /// **'Set your sex in the profile to get into the table'**
  String get openRoundReasonNoSex;

  /// openRoundToProfile
  ///
  /// In en, this message translates to:
  /// **'Open profile'**
  String get openRoundToProfile;

  /// Tab
  ///
  /// In en, this message translates to:
  /// **'Week'**
  String get openRoundWeek;

  /// Tab
  ///
  /// In en, this message translates to:
  /// **'Season'**
  String get openRoundSeason;

  /// openRoundMen
  ///
  /// In en, this message translates to:
  /// **'Men'**
  String get openRoundMen;

  /// openRoundWomen
  ///
  /// In en, this message translates to:
  /// **'Women'**
  String get openRoundWomen;

  /// Week dates
  ///
  /// In en, this message translates to:
  /// **'{from} – {to}'**
  String openRoundWeekOf(String from, String to);

  /// openRoundPrevWeek
  ///
  /// In en, this message translates to:
  /// **'Previous week'**
  String get openRoundPrevWeek;

  /// openRoundNextWeek
  ///
  /// In en, this message translates to:
  /// **'Next week'**
  String get openRoundNextWeek;

  /// openRoundEmpty
  ///
  /// In en, this message translates to:
  /// **'No counted results yet'**
  String get openRoundEmpty;

  /// Name hidden by the operator
  ///
  /// In en, this message translates to:
  /// **'Participant'**
  String get openRoundHiddenName;

  /// openRoundNoSeason
  ///
  /// In en, this message translates to:
  /// **'The season hasn\'t been announced yet. Its dates follow the federation calendar.'**
  String get openRoundNoSeason;

  /// openRoundSeasonInfo
  ///
  /// In en, this message translates to:
  /// **'{from} – {to} · best {best} weeks count'**
  String openRoundSeasonInfo(String from, String to, int best);

  /// openRoundWeeks
  ///
  /// In en, this message translates to:
  /// **'weeks: {n}'**
  String openRoundWeeks(int n);

  /// openRoundError
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load the table. Check the internet.'**
  String get openRoundError;

  /// regionCupTitle
  ///
  /// In en, this message translates to:
  /// **'Regions cup'**
  String get regionCupTitle;

  /// regionCupHint
  ///
  /// In en, this message translates to:
  /// **'A region\'s points are its archers\' open round entries in the month: one archer in one week gives one point. «Top 5» is the average best result of the five best, for reference.'**
  String get regionCupHint;

  /// Column
  ///
  /// In en, this message translates to:
  /// **'Points'**
  String get regionCupPoints;

  /// Column
  ///
  /// In en, this message translates to:
  /// **'Archers'**
  String get regionCupPeople;

  /// Column
  ///
  /// In en, this message translates to:
  /// **'Top 5'**
  String get regionCupTop5;

  /// regionCupEmpty
  ///
  /// In en, this message translates to:
  /// **'No entries this month yet'**
  String get regionCupEmpty;

  /// clubRegion
  ///
  /// In en, this message translates to:
  /// **'Region'**
  String get clubRegion;

  /// clubRegionNotSet
  ///
  /// In en, this message translates to:
  /// **'Not set — needed for the regions cup'**
  String get clubRegionNotSet;

  /// Region of Kazakhstan by code
  ///
  /// In en, this message translates to:
  /// **'{code, select, astana{Astana} almaty{Almaty} shymkent{Shymkent} abai{Abai Region} akmola{Akmola Region} aktobe{Aktobe Region} almaty_region{Almaty Region} atyrau{Atyrau Region} east_kz{East Kazakhstan Region} zhambyl{Zhambyl Region} zhetisu{Zhetisu Region} west_kz{West Kazakhstan Region} karaganda{Karaganda Region} kostanay{Kostanay Region} kyzylorda{Kyzylorda Region} mangystau{Mangystau Region} pavlodar{Pavlodar Region} north_kz{North Kazakhstan Region} turkistan{Turkistan Region} ulytau{Ulytau Region} other{—}}'**
  String regionName(String code);

  /// Trust level
  ///
  /// In en, this message translates to:
  /// **'Self-recorded'**
  String get trustSelf;

  /// Trust level
  ///
  /// In en, this message translates to:
  /// **'Recorded in club'**
  String get trustClub;

  /// Trust level
  ///
  /// In en, this message translates to:
  /// **'Official tournament'**
  String get trustOfficial;

  /// Records: club and personal records.
  ///
  /// In en, this message translates to:
  /// **'Men'**
  String get recordsSexMen;

  /// Records: club and personal records.
  ///
  /// In en, this message translates to:
  /// **'Women'**
  String get recordsSexWomen;

  /// Records: club and personal records.
  ///
  /// In en, this message translates to:
  /// **'{total} of {max}'**
  String recordsOutOf(int total, int max);

  /// Records: club and personal records.
  ///
  /// In en, this message translates to:
  /// **'Record history'**
  String get recordsHistoryTitle;

  /// Records: club and personal records.
  ///
  /// In en, this message translates to:
  /// **'equalled'**
  String get recordsEqualledShort;

  /// Records: club and personal records.
  ///
  /// In en, this message translates to:
  /// **'Club records'**
  String get clubRecordsTitle;

  /// Records: club and personal records.
  ///
  /// In en, this message translates to:
  /// **'No club records yet. They appear after a finished board or competition on a standard round (Jamby 5×5 at 30 m, Qalqan 7×9 at 50 m…) where at least three members shot the full round.'**
  String get clubRecordsEmpty;

  /// Records: club and personal records.
  ///
  /// In en, this message translates to:
  /// **'Club record holder'**
  String get clubRecordHolder;

  /// Records: club and personal records.
  ///
  /// In en, this message translates to:
  /// **'Personal records'**
  String get personalRecordsTitle;

  /// Records: club and personal records.
  ///
  /// In en, this message translates to:
  /// **'Your best standard round on each target: Jamby 5×5 at 30 m, Qalqan 7×9 at 50 m, Puta 7×9 at 70 m, Orta Asia 9×7 at 40 m.'**
  String get personalRecordsHint;

  /// Records: club and personal records.
  ///
  /// In en, this message translates to:
  /// **'Shoot a full standard round and your record appears here.'**
  String get personalRecordsEmpty;

  /// Records: club and personal records.
  ///
  /// In en, this message translates to:
  /// **'recorded myself'**
  String get recordTrustSelf;

  /// Records: club and personal records.
  ///
  /// In en, this message translates to:
  /// **'recorded in the club'**
  String get recordTrustClub;

  /// Records: club and personal records.
  ///
  /// In en, this message translates to:
  /// **'official tournament'**
  String get recordTrustOfficial;

  /// No description provided for @lessonsTitle.
  ///
  /// In en, this message translates to:
  /// **'Lessons'**
  String get lessonsTitle;

  /// No description provided for @lessonsHint.
  ///
  /// In en, this message translates to:
  /// **'Video lessons in Kazakh and Russian'**
  String get lessonsHint;

  /// No description provided for @lessonsEmpty.
  ///
  /// In en, this message translates to:
  /// **'No lessons yet'**
  String get lessonsEmpty;

  /// No description provided for @lessonsTopicBeginner.
  ///
  /// In en, this message translates to:
  /// **'For beginners'**
  String get lessonsTopicBeginner;

  /// No description provided for @lessonsTopicTechnique.
  ///
  /// In en, this message translates to:
  /// **'Technique'**
  String get lessonsTopicTechnique;

  /// No description provided for @lessonsTopicGear.
  ///
  /// In en, this message translates to:
  /// **'Gear'**
  String get lessonsTopicGear;

  /// No description provided for @lessonsTopicRules.
  ///
  /// In en, this message translates to:
  /// **'Discipline rules'**
  String get lessonsTopicRules;

  /// No description provided for @lessonsTopicOther.
  ///
  /// In en, this message translates to:
  /// **'Other'**
  String get lessonsTopicOther;

  /// Length of a video lesson in minutes.
  ///
  /// In en, this message translates to:
  /// **'{count} min'**
  String lessonsMinutes(int count);

  /// No description provided for @lessonsVideoKk.
  ///
  /// In en, this message translates to:
  /// **'Video in Kazakh'**
  String get lessonsVideoKk;

  /// No description provided for @lessonsVideoRu.
  ///
  /// In en, this message translates to:
  /// **'Video in Russian'**
  String get lessonsVideoRu;

  /// No description provided for @lessonsOpenFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not open the video'**
  String get lessonsOpenFailed;

  /// Home for a guest, under the tagline (design pack).
  ///
  /// In en, this message translates to:
  /// **'Sign in to keep your profile and training diary.'**
  String get homeGuestHint;

  /// Home «This week» card: change of hit % against last week in percentage points, e.g. +10 pp.
  ///
  /// In en, this message translates to:
  /// **'{delta} pp'**
  String homeWeekDelta(String delta);

  /// Home «This week» card: beside the change chip.
  ///
  /// In en, this message translates to:
  /// **'vs last week'**
  String get homeWeekDeltaHint;

  /// Screen-reader label of the initial tile in the Home header; opens Profile.
  ///
  /// In en, this message translates to:
  /// **'Profile'**
  String get homeAvatarHint;

  /// Training tab: title of the blue progress card (design pack).
  ///
  /// In en, this message translates to:
  /// **'Your progress'**
  String get trainingYourProgress;

  /// Training tab progress card: under the month's arrow count.
  ///
  /// In en, this message translates to:
  /// **'this month'**
  String get trainingThisMonth;

  /// Declined and removed: {n}
  ///
  /// In en, this message translates to:
  /// **'Declined and removed: {n}'**
  String clubRemovedTitle(int n);

  /// Bring back
  ///
  /// In en, this message translates to:
  /// **'Bring back'**
  String get clubRestore;

  /// This is not me
  ///
  /// In en, this message translates to:
  /// **'This is not me'**
  String get trainingDisown;

  /// Someone else recorded this on a shared board. If you did not shoot, the training leaves your diary and counts neither in the open round nor in club records. This cannot be undone.
  ///
  /// In en, this message translates to:
  /// **'Someone else recorded this on a shared board. If you did not shoot, the training leaves your diary and counts neither in the open round nor in club records. This cannot be undone.'**
  String get trainingDisownHint;

  /// Removed from your diary
  ///
  /// In en, this message translates to:
  /// **'Removed from your diary'**
  String get trainingDisowned;
}

class _NysanaAppLocalizationsDelegate
    extends LocalizationsDelegate<NysanaAppLocalizations> {
  const _NysanaAppLocalizationsDelegate();

  @override
  Future<NysanaAppLocalizations> load(Locale locale) {
    return SynchronousFuture<NysanaAppLocalizations>(
      lookupNysanaAppLocalizations(locale),
    );
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['en', 'kk', 'ru'].contains(locale.languageCode);

  @override
  bool shouldReload(_NysanaAppLocalizationsDelegate old) => false;
}

NysanaAppLocalizations lookupNysanaAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'en':
      return NysanaAppLocalizationsEn();
    case 'kk':
      return NysanaAppLocalizationsKk();
    case 'ru':
      return NysanaAppLocalizationsRu();
  }

  throw FlutterError(
    'NysanaAppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
