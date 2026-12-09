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

  @override
  String get profileNumberLabel => 'Nysana ID number';

  @override
  String get profileQrHint => 'Show this QR code: it opens the public page';

  @override
  String get profileCopyLink => 'Copy link';

  @override
  String get profileLinkCopied => 'Link copied';

  @override
  String get profileOpenPublic => 'Open the public page';

  @override
  String get profilePublicSwitch => 'Public page';

  @override
  String get profilePublicOn =>
      'Anyone with the link or QR code sees the name, number and results. Nobody sees the birth date.';

  @override
  String get profilePublicOff =>
      'The page is hidden: the link and QR code open nothing.';

  @override
  String get profilePublicChild =>
      'A child\'s page shows only the name and results.';

  @override
  String get profileNamesTitle => 'Name';

  @override
  String get profileNameKk => 'In Kazakh';

  @override
  String get profileNameRu => 'In Russian';

  @override
  String get profileNameLatin => 'In Latin letters';

  @override
  String get profileNameMissing => 'Not given';

  @override
  String get profileDetailsTitle => 'Details';

  @override
  String get profileCountry => 'Country';

  @override
  String get profileSex => 'Sex';

  @override
  String get profileSexMale => 'Male';

  @override
  String get profileSexFemale => 'Female';

  @override
  String get profileBirthDate => 'Birth date';

  @override
  String get profileBirthDatePrivate => 'Not shown on the public page';

  @override
  String get profileEdit => 'Edit';

  @override
  String get profileTournamentsEmpty =>
      'Your tournaments and places will appear here';

  @override
  String get profileLeagueEmpty =>
      'Your league rounds and standing will appear here';

  @override
  String get profileTrainingEmpty => 'Your training sessions will appear here';

  @override
  String get profileWards => 'My wards';

  @override
  String get profileWardsHint =>
      'Profiles of children and athletes you are responsible for';

  @override
  String get editTitle => 'Edit profile';

  @override
  String get editFamilyName => 'Family name';

  @override
  String get editGivenName => 'Given name';

  @override
  String get editPatronymic => 'Patronymic';

  @override
  String get editNamesHint =>
      'Fill in the family and given name in at least one language. A form left empty is removed.';

  @override
  String get editNameIncomplete => 'Give both the family and the given name';

  @override
  String get editNoNames => 'Fill in at least one name form';

  @override
  String get editCountryHint => 'Two Latin letters, e.g. KZ';

  @override
  String get editCountryInvalid => 'A country code is two Latin letters';

  @override
  String get editBirthDateHint => 'DD.MM.YYYY';

  @override
  String get editBirthDateInvalid => 'Enter the date as DD.MM.YYYY';

  @override
  String get editBirthDateLocked =>
      'Only a platform administrator changes a child\'s birth date';

  @override
  String get editSave => 'Save';

  @override
  String get editSaved => 'Saved';

  @override
  String get wardsEmpty =>
      'Profiles you keep for others will be here: children, older athletes, your students';

  @override
  String get wardsAdd => 'Add a person';

  @override
  String get wardsChild => 'Child';

  @override
  String get wardRelationParent => 'Parent';

  @override
  String get wardRelationCoach => 'Coach';

  @override
  String get wardRelationOrganizer => 'Organizer';

  @override
  String get wardRelationCreator => 'Other';

  @override
  String get wardTransferTitle => 'Hand over the profile';

  @override
  String get wardTransferHelp =>
      'When the person can keep the profile themselves, they sign in to Nysana Live, find themselves by name and tap «That\'s me». A platform administrator checks the request and hands the profile over; then it leaves your list.';

  @override
  String get addWardTitle => 'New profile';

  @override
  String get addWardRelation => 'Who you are to this person';

  @override
  String get addWardIsChild => 'This is a child\'s profile (under 18)';

  @override
  String get addWardConsent =>
      'I am the parent or legal guardian and agree to keep this profile';

  @override
  String get addWardConsentHelp =>
      'This mark means you may decide for the child, and the child\'s data is kept in Nysana. A child\'s public page shows only the name and results; nobody sees the birth date or country.';

  @override
  String get addWardConsentRequired =>
      'A child\'s profile is not created without the consent mark';

  @override
  String get addWardCreate => 'Create the profile';

  @override
  String get addWardCandidatesTitle => 'Similar profiles already exist';

  @override
  String get addWardCandidatesHelp =>
      'If this is the same person, do not create a duplicate: they can take their profile with «That\'s me», or ask a platform administrator.';

  @override
  String get addWardCreateAnyway => 'It\'s someone else: create';

  @override
  String addWardCreated(String number) {
    return 'Profile created: $number';
  }

  @override
  String get publicResultsEmpty => 'The athlete\'s results will appear here';
}
