// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'nysana_app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class NysanaAppLocalizationsEn extends NysanaAppLocalizations {
  NysanaAppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get appTitle => 'Nysana Live';

  @override
  String get shellTabHome => 'Home';

  @override
  String get shellTabTournaments => 'Tournaments';

  @override
  String get shellTabLeague => 'League';

  @override
  String get shellTabTraining => 'Training';

  @override
  String get shellTabProfile => 'Profile';

  @override
  String get shellNotFound => 'There is no such page';

  @override
  String get shellNotFoundAction => 'Go to Home';

  @override
  String get homeTagline =>
      'Archery tournaments, league and training in one app';

  @override
  String get tournamentsEmpty =>
      'Official events will appear here: entries, brackets, judging, results and protocols';

  @override
  String get leagueEmpty =>
      'Regular round-robin league tournaments will appear here: rounds and tables';

  @override
  String get trainingEmpty =>
      'Your training diary will appear here, with analytics and a link to your coach';

  @override
  String get profileGuestInvite =>
      'Sign in to keep your profile and get a Nysana ID number';

  @override
  String get profileSignIn => 'Sign in';

  @override
  String get profilePlaceholder => 'Your Nysana ID profile will be here';

  @override
  String get profileSignOut => 'Sign out';

  @override
  String get profileSignInTitle => 'Sign in';

  @override
  String get profileSignInPlaceholder =>
      'Sign-in by email and with Google will be here';

  @override
  String get profileSignInUnavailable =>
      'This build is not connected to a server, so sign-in is unavailable';

  @override
  String get profilePublicPlaceholder =>
      'The athlete\'s public page will appear here';

  @override
  String get profilePublicNotFound => 'Athlete page not found';

  @override
  String get settingsLanguage => 'Language';

  @override
  String get settingsLanguageKk => 'Қазақша';

  @override
  String get settingsLanguageRu => 'Русский';

  @override
  String get settingsLanguageEn => 'English';

  @override
  String get settingsTheme => 'Theme';

  @override
  String get settingsThemeSystem => 'System default';

  @override
  String get settingsThemeLight => 'Light';

  @override
  String get settingsThemeDark => 'Dark';
}
