import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'admin_localizations_en.dart';
import 'admin_localizations_kk.dart';
import 'admin_localizations_ru.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AdminLocalizations
/// returned by `AdminLocalizations.of(context)`.
///
/// Applications need to include `AdminLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'generated/admin_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AdminLocalizations.localizationsDelegates,
///   supportedLocales: AdminLocalizations.supportedLocales,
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
/// be consistent with the languages listed in the AdminLocalizations.supportedLocales
/// property.
abstract class AdminLocalizations {
  AdminLocalizations(String locale)
    : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AdminLocalizations of(BuildContext context) {
    return Localizations.of<AdminLocalizations>(context, AdminLocalizations)!;
  }

  static const LocalizationsDelegate<AdminLocalizations> delegate =
      _AdminLocalizationsDelegate();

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

  /// No description provided for @arenaBroadcast.
  ///
  /// In en, this message translates to:
  /// **'Video broadcast'**
  String get arenaBroadcast;

  /// No description provided for @arenaBroadcastHint.
  ///
  /// In en, this message translates to:
  /// **'The link is visible only during a running public tournament. It neither starts the stream nor contains a stream key.'**
  String get arenaBroadcastHint;

  /// No description provided for @arenaVideoUrl.
  ///
  /// In en, this message translates to:
  /// **'Public YouTube URL'**
  String get arenaVideoUrl;

  /// No description provided for @arenaPermission.
  ///
  /// In en, this message translates to:
  /// **'I confirm permission to publish the video and the required participant consents.'**
  String get arenaPermission;

  /// No description provided for @arenaInvalidUrl.
  ///
  /// In en, this message translates to:
  /// **'Enter a public YouTube URL without extra parameters.'**
  String get arenaInvalidUrl;

  /// No description provided for @arenaSaved.
  ///
  /// In en, this message translates to:
  /// **'Broadcast setting saved'**
  String get arenaSaved;

  /// No description provided for @arenaSaveLink.
  ///
  /// In en, this message translates to:
  /// **'Save link'**
  String get arenaSaveLink;

  /// No description provided for @arenaRemoveLink.
  ///
  /// In en, this message translates to:
  /// **'Remove link'**
  String get arenaRemoveLink;

  /// No description provided for @arenaNoLink.
  ///
  /// In en, this message translates to:
  /// **'No link configured'**
  String get arenaNoLink;

  /// No description provided for @arenaLinkConfigured.
  ///
  /// In en, this message translates to:
  /// **'Link configured'**
  String get arenaLinkConfigured;

  /// No description provided for @appTitle.
  ///
  /// In en, this message translates to:
  /// **'Nysana Admin'**
  String get appTitle;

  /// No description provided for @navRequests.
  ///
  /// In en, this message translates to:
  /// **'Requests'**
  String get navRequests;

  /// No description provided for @navPeople.
  ///
  /// In en, this message translates to:
  /// **'People'**
  String get navPeople;

  /// No description provided for @refresh.
  ///
  /// In en, this message translates to:
  /// **'Refresh'**
  String get refresh;

  /// No description provided for @language.
  ///
  /// In en, this message translates to:
  /// **'Language'**
  String get language;

  /// No description provided for @languageKk.
  ///
  /// In en, this message translates to:
  /// **'Қазақша'**
  String get languageKk;

  /// No description provided for @languageRu.
  ///
  /// In en, this message translates to:
  /// **'Русский'**
  String get languageRu;

  /// No description provided for @languageEn.
  ///
  /// In en, this message translates to:
  /// **'English'**
  String get languageEn;

  /// No description provided for @signOut.
  ///
  /// In en, this message translates to:
  /// **'Sign out'**
  String get signOut;

  /// No description provided for @cancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get cancel;

  /// No description provided for @signedInAs.
  ///
  /// In en, this message translates to:
  /// **'Signed in as {email}'**
  String signedInAs(String email);

  /// No description provided for @signInTitle.
  ///
  /// In en, this message translates to:
  /// **'Operator sign-in'**
  String get signInTitle;

  /// No description provided for @signInSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Only platform operators can use this console.'**
  String get signInSubtitle;

  /// No description provided for @signInUnavailable.
  ///
  /// In en, this message translates to:
  /// **'This build is not connected to a server.'**
  String get signInUnavailable;

  /// No description provided for @deniedTitle.
  ///
  /// In en, this message translates to:
  /// **'This account is not a platform operator'**
  String get deniedTitle;

  /// No description provided for @deniedMessage.
  ///
  /// In en, this message translates to:
  /// **'Sign in with the operator account. Operators are assigned on the server.'**
  String get deniedMessage;

  /// No description provided for @statusPending.
  ///
  /// In en, this message translates to:
  /// **'Waiting'**
  String get statusPending;

  /// No description provided for @statusApproved.
  ///
  /// In en, this message translates to:
  /// **'Approved'**
  String get statusApproved;

  /// No description provided for @statusRejected.
  ///
  /// In en, this message translates to:
  /// **'Rejected'**
  String get statusRejected;

  /// No description provided for @requestsEmptyPending.
  ///
  /// In en, this message translates to:
  /// **'No requests are waiting'**
  String get requestsEmptyPending;

  /// No description provided for @requestsEmpty.
  ///
  /// In en, this message translates to:
  /// **'Nothing here yet'**
  String get requestsEmpty;

  /// No description provided for @requestKindClaim.
  ///
  /// In en, this message translates to:
  /// **'Profile hand-over'**
  String get requestKindClaim;

  /// No description provided for @requestKindMerge.
  ///
  /// In en, this message translates to:
  /// **'Merge duplicates'**
  String get requestKindMerge;

  /// No description provided for @requestKindNumberDispute.
  ///
  /// In en, this message translates to:
  /// **'Disputed number'**
  String get requestKindNumberDispute;

  /// No description provided for @requestFrom.
  ///
  /// In en, this message translates to:
  /// **'From {email}'**
  String requestFrom(String email);

  /// No description provided for @requestFromUnknown.
  ///
  /// In en, this message translates to:
  /// **'an account without email'**
  String get requestFromUnknown;

  /// No description provided for @requestSubmitted.
  ///
  /// In en, this message translates to:
  /// **'Submitted {date}'**
  String requestSubmitted(String date);

  /// No description provided for @requestNote.
  ///
  /// In en, this message translates to:
  /// **'Note: {note}'**
  String requestNote(String note);

  /// No description provided for @requestManagersTitle.
  ///
  /// In en, this message translates to:
  /// **'Who created and manages the profile'**
  String get requestManagersTitle;

  /// No description provided for @requestNoManagers.
  ///
  /// In en, this message translates to:
  /// **'No one manages this profile'**
  String get requestNoManagers;

  /// No description provided for @relationCreator.
  ///
  /// In en, this message translates to:
  /// **'created it'**
  String get relationCreator;

  /// No description provided for @relationParent.
  ///
  /// In en, this message translates to:
  /// **'parent'**
  String get relationParent;

  /// No description provided for @relationCoach.
  ///
  /// In en, this message translates to:
  /// **'coach'**
  String get relationCoach;

  /// No description provided for @relationOrganizer.
  ///
  /// In en, this message translates to:
  /// **'organizer'**
  String get relationOrganizer;

  /// No description provided for @managerSince.
  ///
  /// In en, this message translates to:
  /// **'since {date}'**
  String managerSince(String date);

  /// No description provided for @managerEnded.
  ///
  /// In en, this message translates to:
  /// **'until {date}'**
  String managerEnded(String date);

  /// No description provided for @requestResolved.
  ///
  /// In en, this message translates to:
  /// **'Resolved by {email}, {date}'**
  String requestResolved(String email, String date);

  /// No description provided for @requestReason.
  ///
  /// In en, this message translates to:
  /// **'Reason: {reason}'**
  String requestReason(String reason);

  /// No description provided for @requestApprove.
  ///
  /// In en, this message translates to:
  /// **'Approve'**
  String get requestApprove;

  /// No description provided for @requestReject.
  ///
  /// In en, this message translates to:
  /// **'Reject'**
  String get requestReject;

  /// No description provided for @requestOwnedWarning.
  ///
  /// In en, this message translates to:
  /// **'This profile already belongs to an account: approval will fail.'**
  String get requestOwnedWarning;

  /// No description provided for @requestRequesterHasProfile.
  ///
  /// In en, this message translates to:
  /// **'The requester already has their own profile: approval will fail.'**
  String get requestRequesterHasProfile;

  /// No description provided for @approveTitle.
  ///
  /// In en, this message translates to:
  /// **'Hand {name} ({number}) over to {email}?'**
  String approveTitle(String name, String number, String email);

  /// No description provided for @approveMessage.
  ///
  /// In en, this message translates to:
  /// **'The account becomes this person\'s own profile. It shows up in their app without a restart.'**
  String get approveMessage;

  /// No description provided for @approveEndManagers.
  ///
  /// In en, this message translates to:
  /// **'End the current managers\' access'**
  String get approveEndManagers;

  /// No description provided for @approveConfirm.
  ///
  /// In en, this message translates to:
  /// **'Approve'**
  String get approveConfirm;

  /// No description provided for @rejectTitle.
  ///
  /// In en, this message translates to:
  /// **'Reject the request from {email}?'**
  String rejectTitle(String email);

  /// No description provided for @rejectReasonLabel.
  ///
  /// In en, this message translates to:
  /// **'Reason (the requester sees it)'**
  String get rejectReasonLabel;

  /// No description provided for @rejectConfirm.
  ///
  /// In en, this message translates to:
  /// **'Reject'**
  String get rejectConfirm;

  /// No description provided for @approvedToast.
  ///
  /// In en, this message translates to:
  /// **'Request approved'**
  String get approvedToast;

  /// No description provided for @rejectedToast.
  ///
  /// In en, this message translates to:
  /// **'Request rejected'**
  String get rejectedToast;

  /// No description provided for @peopleSearchLabel.
  ///
  /// In en, this message translates to:
  /// **'Name or Nysana ID'**
  String get peopleSearchLabel;

  /// No description provided for @peopleSearchHint.
  ///
  /// In en, this message translates to:
  /// **'e.g. Testov Alpha or KZ-10001'**
  String get peopleSearchHint;

  /// No description provided for @peopleStart.
  ///
  /// In en, this message translates to:
  /// **'Type at least two letters of a name, or a number'**
  String get peopleStart;

  /// No description provided for @peopleNotFound.
  ///
  /// In en, this message translates to:
  /// **'No one found'**
  String get peopleNotFound;

  /// No description provided for @chipMerged.
  ///
  /// In en, this message translates to:
  /// **'Merged'**
  String get chipMerged;

  /// No description provided for @chipOwned.
  ///
  /// In en, this message translates to:
  /// **'Has an account'**
  String get chipOwned;

  /// No description provided for @chipMinor.
  ///
  /// In en, this message translates to:
  /// **'Child'**
  String get chipMinor;

  /// No description provided for @chipAnonymized.
  ///
  /// In en, this message translates to:
  /// **'Anonymized'**
  String get chipAnonymized;

  /// No description provided for @bornIn.
  ///
  /// In en, this message translates to:
  /// **'born {year}'**
  String bornIn(String year);

  /// No description provided for @personTitle.
  ///
  /// In en, this message translates to:
  /// **'Person'**
  String get personTitle;

  /// No description provided for @personNames.
  ///
  /// In en, this message translates to:
  /// **'Names'**
  String get personNames;

  /// No description provided for @personBaseName.
  ///
  /// In en, this message translates to:
  /// **'Registry name'**
  String get personBaseName;

  /// No description provided for @personLatin.
  ///
  /// In en, this message translates to:
  /// **'Latin'**
  String get personLatin;

  /// No description provided for @personBirthDate.
  ///
  /// In en, this message translates to:
  /// **'Date of birth'**
  String get personBirthDate;

  /// No description provided for @personSex.
  ///
  /// In en, this message translates to:
  /// **'Sex'**
  String get personSex;

  /// No description provided for @sexMale.
  ///
  /// In en, this message translates to:
  /// **'m'**
  String get sexMale;

  /// No description provided for @sexFemale.
  ///
  /// In en, this message translates to:
  /// **'f'**
  String get sexFemale;

  /// No description provided for @personCountry.
  ///
  /// In en, this message translates to:
  /// **'Country'**
  String get personCountry;

  /// No description provided for @personOwner.
  ///
  /// In en, this message translates to:
  /// **'Account'**
  String get personOwner;

  /// No description provided for @personNoOwner.
  ///
  /// In en, this message translates to:
  /// **'No account linked'**
  String get personNoOwner;

  /// No description provided for @personCreated.
  ///
  /// In en, this message translates to:
  /// **'In the registry since'**
  String get personCreated;

  /// No description provided for @personManagers.
  ///
  /// In en, this message translates to:
  /// **'Managers'**
  String get personManagers;

  /// No description provided for @personMergedInto.
  ///
  /// In en, this message translates to:
  /// **'Merged into'**
  String get personMergedInto;

  /// No description provided for @personMergedFrom.
  ///
  /// In en, this message translates to:
  /// **'Duplicates merged into this record'**
  String get personMergedFrom;

  /// No description provided for @personRequests.
  ///
  /// In en, this message translates to:
  /// **'Requests'**
  String get personRequests;

  /// No description provided for @personMerge.
  ///
  /// In en, this message translates to:
  /// **'Merge into another record…'**
  String get personMerge;

  /// No description provided for @personUnmerge.
  ///
  /// In en, this message translates to:
  /// **'Undo the merge'**
  String get personUnmerge;

  /// No description provided for @mergePickTitle.
  ///
  /// In en, this message translates to:
  /// **'Which record stays?'**
  String get mergePickTitle;

  /// No description provided for @mergePickHint.
  ///
  /// In en, this message translates to:
  /// **'{number} will be merged into the record you choose; that record keeps its number.'**
  String mergePickHint(String number);

  /// No description provided for @mergeConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Merge {from} into {into}?'**
  String mergeConfirmTitle(String from, String into);

  /// No description provided for @mergeConfirmMessage.
  ///
  /// In en, this message translates to:
  /// **'{from} disappears from search and public pages; {into} keeps its number and results. You can undo this.'**
  String mergeConfirmMessage(String from, String into);

  /// No description provided for @mergeConfirm.
  ///
  /// In en, this message translates to:
  /// **'Merge'**
  String get mergeConfirm;

  /// No description provided for @mergedToast.
  ///
  /// In en, this message translates to:
  /// **'Records merged'**
  String get mergedToast;

  /// No description provided for @unmergeConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Undo the merge of {number}?'**
  String unmergeConfirmTitle(String number);

  /// No description provided for @unmergeConfirmMessage.
  ///
  /// In en, this message translates to:
  /// **'The record becomes separate again and returns to search.'**
  String get unmergeConfirmMessage;

  /// No description provided for @unmergedToast.
  ///
  /// In en, this message translates to:
  /// **'Merge undone'**
  String get unmergedToast;

  /// No description provided for @opErrorNetwork.
  ///
  /// In en, this message translates to:
  /// **'No connection to the server. Try again.'**
  String get opErrorNetwork;

  /// No description provided for @opErrorNotAuthorized.
  ///
  /// In en, this message translates to:
  /// **'Only a platform operator can do this.'**
  String get opErrorNotAuthorized;

  /// No description provided for @opErrorUnknownPerson.
  ///
  /// In en, this message translates to:
  /// **'This person is not in the registry.'**
  String get opErrorUnknownPerson;

  /// No description provided for @opErrorUnknownRequest.
  ///
  /// In en, this message translates to:
  /// **'This request no longer exists.'**
  String get opErrorUnknownRequest;

  /// No description provided for @opErrorRequestNotPending.
  ///
  /// In en, this message translates to:
  /// **'This request has already been resolved.'**
  String get opErrorRequestNotPending;

  /// No description provided for @opErrorProfileConflict.
  ///
  /// In en, this message translates to:
  /// **'The profile already has an owner, or the requester already has a profile.'**
  String get opErrorProfileConflict;

  /// No description provided for @opErrorMergeInvalid.
  ///
  /// In en, this message translates to:
  /// **'Choose a different record.'**
  String get opErrorMergeInvalid;

  /// No description provided for @opErrorMergeSourceMerged.
  ///
  /// In en, this message translates to:
  /// **'This record is already merged. Undo that merge first.'**
  String get opErrorMergeSourceMerged;

  /// No description provided for @opErrorMergeTargetMerged.
  ///
  /// In en, this message translates to:
  /// **'The chosen record is itself merged. Choose the record it was merged into.'**
  String get opErrorMergeTargetMerged;

  /// No description provided for @opErrorMergeAnonymized.
  ///
  /// In en, this message translates to:
  /// **'Anonymized records cannot be merged.'**
  String get opErrorMergeAnonymized;

  /// No description provided for @opErrorNotMerged.
  ///
  /// In en, this message translates to:
  /// **'This record is not merged.'**
  String get opErrorNotMerged;

  /// No description provided for @opErrorUnknown.
  ///
  /// In en, this message translates to:
  /// **'Something went wrong. Try again.'**
  String get opErrorUnknown;

  /// No description provided for @navLists.
  ///
  /// In en, this message translates to:
  /// **'Lists'**
  String get navLists;

  /// No description provided for @back.
  ///
  /// In en, this message translates to:
  /// **'Back'**
  String get back;

  /// No description provided for @listsTitle.
  ///
  /// In en, this message translates to:
  /// **'Participant lists'**
  String get listsTitle;

  /// No description provided for @listsIntro.
  ///
  /// In en, this message translates to:
  /// **'An organizer\'s participant list (Excel) becomes Nysana IDs: everyone gets a profile, and a QR card for accreditation with which the archer takes the profile by signing in with Google.'**
  String get listsIntro;

  /// No description provided for @listsUpload.
  ///
  /// In en, this message translates to:
  /// **'Upload a list'**
  String get listsUpload;

  /// No description provided for @listsTemplate.
  ///
  /// In en, this message translates to:
  /// **'Excel template'**
  String get listsTemplate;

  /// No description provided for @listsTemplateFile.
  ///
  /// In en, this message translates to:
  /// **'Nysana participants template.xlsx'**
  String get listsTemplateFile;

  /// No description provided for @listsEmpty.
  ///
  /// In en, this message translates to:
  /// **'No lists yet'**
  String get listsEmpty;

  /// No description provided for @listsCounts.
  ///
  /// In en, this message translates to:
  /// **'{rows} people · {claimed} signed in'**
  String listsCounts(int rows, int claimed);

  /// No description provided for @importTitle.
  ///
  /// In en, this message translates to:
  /// **'Upload a list'**
  String get importTitle;

  /// No description provided for @importHowTo.
  ///
  /// In en, this message translates to:
  /// **'A sheet with columns: family name, given name, patronymic (or one «Full name» column), date or year of birth, sex, region, team, consent to publish the name (yes/no, may be empty: it can be recorded at accreditation). Headers in Kazakh, Russian or English, in any order. .xlsx or .csv.'**
  String get importHowTo;

  /// No description provided for @importPick.
  ///
  /// In en, this message translates to:
  /// **'Choose a file'**
  String get importPick;

  /// No description provided for @importPickAnother.
  ///
  /// In en, this message translates to:
  /// **'Another file'**
  String get importPickAnother;

  /// No description provided for @importNoBirthColumn.
  ///
  /// In en, this message translates to:
  /// **'No birth date column: without it children cannot be told from adults, so every row is held back.'**
  String get importNoBirthColumn;

  /// No description provided for @importSummary.
  ///
  /// In en, this message translates to:
  /// **'Rows: {total} · ready: {valid} · with errors: {invalid}'**
  String importSummary(int total, int valid, int invalid);

  /// No description provided for @importInvalidHint.
  ///
  /// In en, this message translates to:
  /// **'Rows with errors are not uploaded. Fix them in the file and upload them later as a separate list.'**
  String get importInvalidHint;

  /// No description provided for @rowNo.
  ///
  /// In en, this message translates to:
  /// **'row {row}'**
  String rowNo(int row);

  /// No description provided for @importListTitle.
  ///
  /// In en, this message translates to:
  /// **'List name'**
  String get importListTitle;

  /// No description provided for @importListTitleHint.
  ///
  /// In en, this message translates to:
  /// **'e.g. Championship of Kazakhstan, January 2027'**
  String get importListTitleHint;

  /// No description provided for @importMatch.
  ///
  /// In en, this message translates to:
  /// **'Compare {count} rows with the registry'**
  String importMatch(int count);

  /// No description provided for @importMatched.
  ///
  /// In en, this message translates to:
  /// **'Look-alikes in the registry: {similar} rows. New people: {fresh}.'**
  String importMatched(int similar, int fresh);

  /// No description provided for @importNew.
  ///
  /// In en, this message translates to:
  /// **'new profile'**
  String get importNew;

  /// No description provided for @importSame.
  ///
  /// In en, this message translates to:
  /// **'Same person:'**
  String get importSame;

  /// No description provided for @importYearMatch.
  ///
  /// In en, this message translates to:
  /// **'same birth year'**
  String get importYearMatch;

  /// No description provided for @importNewAnyway.
  ///
  /// In en, this message translates to:
  /// **'A different person: new profile'**
  String get importNewAnyway;

  /// No description provided for @importUnresolved.
  ///
  /// In en, this message translates to:
  /// **'Choose for {count} rows: same person or new profile.'**
  String importUnresolved(int count);

  /// No description provided for @importCreate.
  ///
  /// In en, this message translates to:
  /// **'Create IDs and codes ({count})'**
  String importCreate(int count);

  /// No description provided for @sheetFileUnsupported.
  ///
  /// In en, this message translates to:
  /// **'Only .xlsx and .csv files. Save an old .xls as .xlsx in Excel.'**
  String get sheetFileUnsupported;

  /// No description provided for @sheetFileUnreadable.
  ///
  /// In en, this message translates to:
  /// **'The file could not be read. Open it in Excel and save it again.'**
  String get sheetFileUnreadable;

  /// No description provided for @sheetFileNoHeader.
  ///
  /// In en, this message translates to:
  /// **'No header row with names found. Check the column titles or use the template.'**
  String get sheetFileNoHeader;

  /// No description provided for @issueMissingName.
  ///
  /// In en, this message translates to:
  /// **'no family and given name'**
  String get issueMissingName;

  /// No description provided for @issueMissingBirth.
  ///
  /// In en, this message translates to:
  /// **'no date of birth'**
  String get issueMissingBirth;

  /// No description provided for @issueBadBirth.
  ///
  /// In en, this message translates to:
  /// **'date of birth not understood'**
  String get issueBadBirth;

  /// No description provided for @issueBadSex.
  ///
  /// In en, this message translates to:
  /// **'sex not understood'**
  String get issueBadSex;

  /// No description provided for @issueBadConsent.
  ///
  /// In en, this message translates to:
  /// **'consent: write yes or no'**
  String get issueBadConsent;

  /// No description provided for @issueDuplicateInFile.
  ///
  /// In en, this message translates to:
  /// **'twice in the file'**
  String get issueDuplicateInFile;

  /// No description provided for @listStats.
  ///
  /// In en, this message translates to:
  /// **'{rows} people · signed in {claimed} · consent {consented}'**
  String listStats(int rows, int claimed, int consented);

  /// No description provided for @listQrSheet.
  ///
  /// In en, this message translates to:
  /// **'QR sheet, PDF ({count} cards)'**
  String listQrSheet(int count);

  /// No description provided for @listCsv.
  ///
  /// In en, this message translates to:
  /// **'CSV with Nysana IDs'**
  String get listCsv;

  /// No description provided for @listNoPublicUrl.
  ///
  /// In en, this message translates to:
  /// **'The QR sheet needs the archers\' app address: build the console with NYSANA_PUBLIC_URL.'**
  String get listNoPublicUrl;

  /// No description provided for @listRowNew.
  ///
  /// In en, this message translates to:
  /// **'New ID'**
  String get listRowNew;

  /// No description provided for @listRowLinked.
  ///
  /// In en, this message translates to:
  /// **'From the registry'**
  String get listRowLinked;

  /// No description provided for @listRowClaimed.
  ///
  /// In en, this message translates to:
  /// **'Profile taken'**
  String get listRowClaimed;

  /// No description provided for @listRowManaged.
  ///
  /// In en, this message translates to:
  /// **'Taken by a parent or coach'**
  String get listRowManaged;

  /// No description provided for @listRowCode.
  ///
  /// In en, this message translates to:
  /// **'Code {code}'**
  String listRowCode(String code);

  /// No description provided for @listConsentGranted.
  ///
  /// In en, this message translates to:
  /// **'Name: published'**
  String get listConsentGranted;

  /// No description provided for @listConsentRefused.
  ///
  /// In en, this message translates to:
  /// **'Name: hidden (refused)'**
  String get listConsentRefused;

  /// No description provided for @listConsentUnknown.
  ///
  /// In en, this message translates to:
  /// **'Consent not collected'**
  String get listConsentUnknown;

  /// No description provided for @listRowActions.
  ///
  /// In en, this message translates to:
  /// **'Actions'**
  String get listRowActions;

  /// No description provided for @listConsentYes.
  ///
  /// In en, this message translates to:
  /// **'Paper consent: yes'**
  String get listConsentYes;

  /// No description provided for @listConsentNo.
  ///
  /// In en, this message translates to:
  /// **'Paper consent: no'**
  String get listConsentNo;

  /// No description provided for @listReissue.
  ///
  /// In en, this message translates to:
  /// **'New code (old one stops working)'**
  String get listReissue;

  /// No description provided for @listOpenPerson.
  ///
  /// In en, this message translates to:
  /// **'Open the person'**
  String get listOpenPerson;

  /// No description provided for @csvRow.
  ///
  /// In en, this message translates to:
  /// **'Row'**
  String get csvRow;

  /// No description provided for @csvName.
  ///
  /// In en, this message translates to:
  /// **'Name'**
  String get csvName;

  /// No description provided for @csvLatin.
  ///
  /// In en, this message translates to:
  /// **'Latin'**
  String get csvLatin;

  /// No description provided for @csvBirthYear.
  ///
  /// In en, this message translates to:
  /// **'Birth year'**
  String get csvBirthYear;

  /// No description provided for @csvRegion.
  ///
  /// In en, this message translates to:
  /// **'Region'**
  String get csvRegion;

  /// No description provided for @csvTeam.
  ///
  /// In en, this message translates to:
  /// **'Team'**
  String get csvTeam;

  /// No description provided for @csvConsent.
  ///
  /// In en, this message translates to:
  /// **'Consent'**
  String get csvConsent;

  /// No description provided for @opErrorListExists.
  ///
  /// In en, this message translates to:
  /// **'This list has already been saved. Open it in «Lists».'**
  String get opErrorListExists;

  /// No description provided for @opErrorListInvalid.
  ///
  /// In en, this message translates to:
  /// **'Give the list a name.'**
  String get opErrorListInvalid;

  /// No description provided for @opErrorRowsInvalid.
  ///
  /// In en, this message translates to:
  /// **'A list holds 1 to 2000 people.'**
  String get opErrorRowsInvalid;

  /// No description provided for @opErrorRowInvalid.
  ///
  /// In en, this message translates to:
  /// **'The row has invalid data.'**
  String get opErrorRowInvalid;

  /// No description provided for @opErrorRowNamesInvalid.
  ///
  /// In en, this message translates to:
  /// **'The row\'s name is incomplete.'**
  String get opErrorRowNamesInvalid;

  /// No description provided for @opErrorRowPersonInvalid.
  ///
  /// In en, this message translates to:
  /// **'The chosen registry record no longer exists or was merged. Compare again.'**
  String get opErrorRowPersonInvalid;

  /// No description provided for @opErrorRowDuplicate.
  ///
  /// In en, this message translates to:
  /// **'The same person is chosen for two rows.'**
  String get opErrorRowDuplicate;

  /// No description provided for @opErrorUnknownList.
  ///
  /// In en, this message translates to:
  /// **'This list does not exist.'**
  String get opErrorUnknownList;

  /// No description provided for @opErrorProfileOwned.
  ///
  /// In en, this message translates to:
  /// **'The profile is already taken: no code is needed.'**
  String get opErrorProfileOwned;

  /// No description provided for @opErrorHideInvalid.
  ///
  /// In en, this message translates to:
  /// **'The note is at most 500 characters.'**
  String get opErrorHideInvalid;

  /// No description provided for @personNameSection.
  ///
  /// In en, this message translates to:
  /// **'Name in results'**
  String get personNameSection;

  /// No description provided for @personNameShown.
  ///
  /// In en, this message translates to:
  /// **'Shown by the usual rules (the person\'s consent or the tournament organizer\'s basis).'**
  String get personNameShown;

  /// No description provided for @personNameHiddenSince.
  ///
  /// In en, this message translates to:
  /// **'Hidden on request since {date} · {email}'**
  String personNameHiddenSince(String date, String email);

  /// No description provided for @personNameHiddenNote.
  ///
  /// In en, this message translates to:
  /// **'Note: {note}'**
  String personNameHiddenNote(String note);

  /// No description provided for @personHideName.
  ///
  /// In en, this message translates to:
  /// **'Hide the name'**
  String get personHideName;

  /// No description provided for @personShowName.
  ///
  /// In en, this message translates to:
  /// **'Show the name'**
  String get personShowName;

  /// No description provided for @hideNameTitle.
  ///
  /// In en, this message translates to:
  /// **'Hide the name of {name}?'**
  String hideNameTitle(String name);

  /// No description provided for @hideNameMessage.
  ///
  /// In en, this message translates to:
  /// **'Tables and brackets of every tournament will show «Participant No. N»; place and score stay. The personal page stops opening. Hiding beats both consent and the organizer\'s basis.'**
  String get hideNameMessage;

  /// No description provided for @hideNameNoteLabel.
  ///
  /// In en, this message translates to:
  /// **'Who asked and how (optional)'**
  String get hideNameNoteLabel;

  /// No description provided for @hiddenToast.
  ///
  /// In en, this message translates to:
  /// **'Name hidden'**
  String get hiddenToast;

  /// No description provided for @showNameTitle.
  ///
  /// In en, this message translates to:
  /// **'Show the name of {name}?'**
  String showNameTitle(String name);

  /// No description provided for @showNameMessage.
  ///
  /// In en, this message translates to:
  /// **'The name will be visible by the usual rules again: the person\'s consent or the tournament organizer\'s basis. Do this only if the person asked.'**
  String get showNameMessage;

  /// No description provided for @shownToast.
  ///
  /// In en, this message translates to:
  /// **'Name shown again'**
  String get shownToast;

  /// No description provided for @personAnonymize.
  ///
  /// In en, this message translates to:
  /// **'Anonymize'**
  String get personAnonymize;

  /// No description provided for @personAnonymizedSince.
  ///
  /// In en, this message translates to:
  /// **'Anonymized on {date} · {email}'**
  String personAnonymizedSince(String date, String email);

  /// No description provided for @personAnonymizedReason.
  ///
  /// In en, this message translates to:
  /// **'Reason: {reason}'**
  String personAnonymizedReason(String reason);

  /// No description provided for @anonymizeTitle.
  ///
  /// In en, this message translates to:
  /// **'Anonymize {name}?'**
  String anonymizeTitle(String name);

  /// No description provided for @anonymizeMessage.
  ///
  /// In en, this message translates to:
  /// **'This cannot be undone. Name, birth date, country, documents and QR codes are wiped. Trainings, club memberships and the app login are deleted. Tournament results stay: tables show «Participant No. N». Merged duplicates are included.'**
  String get anonymizeMessage;

  /// No description provided for @anonymizeReasonLabel.
  ///
  /// In en, this message translates to:
  /// **'Reason: where the request came from, no name'**
  String get anonymizeReasonLabel;

  /// No description provided for @anonymizeConfirmLabel.
  ///
  /// In en, this message translates to:
  /// **'Type {no} to confirm'**
  String anonymizeConfirmLabel(String no);

  /// No description provided for @anonymizedToast.
  ///
  /// In en, this message translates to:
  /// **'Person anonymized'**
  String get anonymizedToast;

  /// No description provided for @opErrorAnonymizeInvalid.
  ///
  /// In en, this message translates to:
  /// **'Give a reason, up to 200 characters.'**
  String get opErrorAnonymizeInvalid;

  /// No description provided for @opErrorAnonymizeConfirm.
  ///
  /// In en, this message translates to:
  /// **'The number does not match.'**
  String get opErrorAnonymizeConfirm;

  /// No description provided for @opErrorAnonymizeStaff.
  ///
  /// In en, this message translates to:
  /// **'This is platform staff: remove them from operators first.'**
  String get opErrorAnonymizeStaff;

  /// T17: tournaments and the major mark.
  ///
  /// In en, this message translates to:
  /// **'Tournaments'**
  String get navTournaments;

  /// T17: tournaments and the major mark.
  ///
  /// In en, this message translates to:
  /// **'Tournaments'**
  String get tournamentsTitle;

  /// T17: tournaments and the major mark.
  ///
  /// In en, this message translates to:
  /// **'The «Major tournament» mark gives everyone who shot in it a badge in their profile. Medals for places 1–3 come by themselves from the programs\' results.'**
  String get tournamentsIntro;

  /// T17: tournaments and the major mark.
  ///
  /// In en, this message translates to:
  /// **'Major tournament'**
  String get tournamentsMajor;

  /// T17: tournaments and the major mark.
  ///
  /// In en, this message translates to:
  /// **'No tournaments yet.'**
  String get tournamentsEmpty;

  /// T17: tournaments and the major mark.
  ///
  /// In en, this message translates to:
  /// **'private'**
  String get tournamentsPrivate;

  /// T17: tournaments and the major mark.
  ///
  /// In en, this message translates to:
  /// **'Marked as a major tournament'**
  String get majorOnToast;

  /// T17: tournaments and the major mark.
  ///
  /// In en, this message translates to:
  /// **'Mark removed'**
  String get majorOffToast;

  /// T17: tournaments and the major mark.
  ///
  /// In en, this message translates to:
  /// **'No such tournament.'**
  String get opErrorUnknownTournament;

  /// T22: tournament constructor.
  ///
  /// In en, this message translates to:
  /// **'New tournament'**
  String get setupNewTitle;

  /// T22: tournament constructor.
  ///
  /// In en, this message translates to:
  /// **'Organizer'**
  String get setupNewOrg;

  /// T22: tournament constructor.
  ///
  /// In en, this message translates to:
  /// **'Name (Russian)'**
  String get setupNewNameRu;

  /// T22: tournament constructor.
  ///
  /// In en, this message translates to:
  /// **'Name (Kazakh)'**
  String get setupNewNameKk;

  /// T22: tournament constructor.
  ///
  /// In en, this message translates to:
  /// **'Link name: a-z, 0-9, dash'**
  String get setupNewSlug;

  /// T22: tournament constructor.
  ///
  /// In en, this message translates to:
  /// **'Starts (YYYY-MM-DD)'**
  String get setupNewStarts;

  /// T22: tournament constructor.
  ///
  /// In en, this message translates to:
  /// **'Ends (YYYY-MM-DD)'**
  String get setupNewEnds;

  /// T22: tournament constructor.
  ///
  /// In en, this message translates to:
  /// **'Venue'**
  String get setupNewVenue;

  /// T22: tournament constructor.
  ///
  /// In en, this message translates to:
  /// **'Create'**
  String get setupNewCreate;

  /// T22: tournament constructor.
  ///
  /// In en, this message translates to:
  /// **'Fill in a name, the link name and both dates.'**
  String get setupNewIncomplete;

  /// T22: tournament constructor.
  ///
  /// In en, this message translates to:
  /// **'Programs'**
  String get setupTabPrograms;

  /// T22: tournament constructor.
  ///
  /// In en, this message translates to:
  /// **'Participants'**
  String get setupTabEntries;

  /// T22: tournament constructor.
  ///
  /// In en, this message translates to:
  /// **'Targets'**
  String get setupTabTargets;

  /// T22: tournament constructor.
  ///
  /// In en, this message translates to:
  /// **'Judges'**
  String get setupTabStaff;

  /// T22: tournament constructor.
  ///
  /// In en, this message translates to:
  /// **'Add program'**
  String get setupAddProgram;

  /// T22: tournament constructor.
  ///
  /// In en, this message translates to:
  /// **'Add'**
  String get setupAdd;

  /// T22: tournament constructor.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get setupSave;

  /// T22: tournament constructor.
  ///
  /// In en, this message translates to:
  /// **'Remove'**
  String get setupRemove;

  /// T22: tournament constructor.
  ///
  /// In en, this message translates to:
  /// **'No programs yet. Add one from a preset.'**
  String get setupNoPrograms;

  /// T22: tournament constructor.
  ///
  /// In en, this message translates to:
  /// **'started'**
  String get setupStarted;

  /// T22: tournament constructor.
  ///
  /// In en, this message translates to:
  /// **'The qualification has started: this program can\'t be changed.'**
  String get setupStartedReadOnly;

  /// T22: tournament constructor.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{no participants} =1{1 participant} other{{count} participants}}'**
  String setupEntriesCount(int count);

  /// T22: tournament constructor.
  ///
  /// In en, this message translates to:
  /// **'From a participant list'**
  String get setupFromList;

  /// T22: tournament constructor.
  ///
  /// In en, this message translates to:
  /// **'Add by Nysana ID'**
  String get setupAddPerson;

  /// T22: tournament constructor.
  ///
  /// In en, this message translates to:
  /// **'No participants yet.'**
  String get setupNoEntries;

  /// T22: tournament constructor.
  ///
  /// In en, this message translates to:
  /// **'No participant lists. Load one in «Lists».'**
  String get setupNoLists;

  /// T22: tournament constructor.
  ///
  /// In en, this message translates to:
  /// **'Added {added}, already in {existing}, other sex {wrongSex}, no sex in the list {noSex}.'**
  String setupListResult(int added, int existing, int wrongSex, int noSex);

  /// T22: tournament constructor.
  ///
  /// In en, this message translates to:
  /// **'Place in order, {count} per target'**
  String setupPlaceInOrder(int count);

  /// T22: tournament constructor.
  ///
  /// In en, this message translates to:
  /// **'Target {number}'**
  String setupTarget(int number);

  /// T22: tournament constructor.
  ///
  /// In en, this message translates to:
  /// **'Target number'**
  String get setupTargetLabel;

  /// T22: tournament constructor.
  ///
  /// In en, this message translates to:
  /// **'Not placed'**
  String get setupUnplaced;

  /// T22: tournament constructor.
  ///
  /// In en, this message translates to:
  /// **'Assign a judge'**
  String get setupAddStaff;

  /// T22: tournament constructor.
  ///
  /// In en, this message translates to:
  /// **'Nobody assigned yet.'**
  String get setupNoStaff;

  /// T22: tournament constructor.
  ///
  /// In en, this message translates to:
  /// **'targets {list}'**
  String setupTargets(String list);

  /// T22: tournament constructor.
  ///
  /// In en, this message translates to:
  /// **'Targets of this judge'**
  String get setupTargetsLabel;

  /// T22: tournament constructor.
  ///
  /// In en, this message translates to:
  /// **'Place the participants on targets first.'**
  String get setupPlaceFirst;

  /// T22: tournament constructor.
  ///
  /// In en, this message translates to:
  /// **'Find a person'**
  String get setupFindPerson;

  /// T22: tournament constructor.
  ///
  /// In en, this message translates to:
  /// **'Nysana ID or name'**
  String get setupFindPersonHint;

  /// T22: tournament constructor.
  ///
  /// In en, this message translates to:
  /// **'Nobody found.'**
  String get setupNobodyFound;

  /// T22: tournament constructor.
  ///
  /// In en, this message translates to:
  /// **'Men'**
  String get setupCategoryMen;

  /// T22: tournament constructor.
  ///
  /// In en, this message translates to:
  /// **'Women'**
  String get setupCategoryWomen;

  /// T22: tournament constructor.
  ///
  /// In en, this message translates to:
  /// **'Director'**
  String get setupRoleDirector;

  /// T22: tournament constructor.
  ///
  /// In en, this message translates to:
  /// **'Head judge'**
  String get setupRoleHeadJudge;

  /// T22: tournament constructor.
  ///
  /// In en, this message translates to:
  /// **'Judge'**
  String get setupRoleJudge;

  /// T22: tournament constructor.
  ///
  /// In en, this message translates to:
  /// **'Secretary'**
  String get setupRoleSecretary;

  /// T22: tournament constructor.
  ///
  /// In en, this message translates to:
  /// **'draft'**
  String get setupStatusDraft;

  /// T22: tournament constructor.
  ///
  /// In en, this message translates to:
  /// **'entries open'**
  String get setupStatusEntriesOpen;

  /// T22: tournament constructor.
  ///
  /// In en, this message translates to:
  /// **'running'**
  String get setupStatusRunning;

  /// T22: tournament constructor.
  ///
  /// In en, this message translates to:
  /// **'closed'**
  String get setupStatusClosed;

  /// T22: tournament constructor.
  ///
  /// In en, this message translates to:
  /// **'archived'**
  String get setupStatusArchived;

  /// T22: tournament constructor.
  ///
  /// In en, this message translates to:
  /// **'This link name is taken.'**
  String get opErrorSlugTaken;

  /// T22: tournament constructor.
  ///
  /// In en, this message translates to:
  /// **'Link name: 3–64 characters a-z, 0-9, dash.'**
  String get opErrorBadSlug;

  /// T22: tournament constructor.
  ///
  /// In en, this message translates to:
  /// **'The end is before the start.'**
  String get opErrorBadDates;

  /// T22: tournament constructor.
  ///
  /// In en, this message translates to:
  /// **'This preset can\'t make a program.'**
  String get opErrorBadProgram;

  /// T22: tournament constructor.
  ///
  /// In en, this message translates to:
  /// **'This program is already in the tournament.'**
  String get opErrorProgramExists;

  /// T22: tournament constructor.
  ///
  /// In en, this message translates to:
  /// **'The program has participants: remove them first.'**
  String get opErrorHasEntries;

  /// T22: tournament constructor.
  ///
  /// In en, this message translates to:
  /// **'This person is already in the program.'**
  String get opErrorEntryExists;

  /// T22: tournament constructor.
  ///
  /// In en, this message translates to:
  /// **'The qualification has started: nothing can be changed.'**
  String get opErrorAlreadyStarted;

  /// T22: tournament constructor.
  ///
  /// In en, this message translates to:
  /// **'Wrong target or position.'**
  String get opErrorBadTargets;

  /// T22: tournament constructor.
  ///
  /// In en, this message translates to:
  /// **'Unknown role.'**
  String get opErrorBadRole;

  /// T22: tournament constructor.
  ///
  /// In en, this message translates to:
  /// **'A judge needs a program and targets.'**
  String get opErrorJudgeScopeRequired;

  /// T22: tournament constructor.
  ///
  /// In en, this message translates to:
  /// **'Not found: maybe it was already removed.'**
  String get opErrorNotFound;

  /// T22 part 2: head judge console.
  ///
  /// In en, this message translates to:
  /// **'Console'**
  String get navConsole;

  /// T22 part 2: head judge console.
  ///
  /// In en, this message translates to:
  /// **'Head judge console'**
  String get consoleTitle;

  /// T22 part 2: head judge console.
  ///
  /// In en, this message translates to:
  /// **'Qualification of a programme step by step: rules, start, entry, closing, check, certification, publication. Each step is a journal event signed by you.'**
  String get consoleIntro;

  /// T22 part 2: head judge console.
  ///
  /// In en, this message translates to:
  /// **'You have no tournament with a console role.'**
  String get consoleEmpty;

  /// T22 part 2: head judge console.
  ///
  /// In en, this message translates to:
  /// **'view only'**
  String get consoleReadOnly;

  /// T22 part 2: head judge console.
  ///
  /// In en, this message translates to:
  /// **'qualification'**
  String get consoleQualification;

  /// T22 part 2: head judge console.
  ///
  /// In en, this message translates to:
  /// **'Results published'**
  String get consolePublished;

  /// T22 part 2: head judge console.
  ///
  /// In en, this message translates to:
  /// **'Rules'**
  String get consoleStepRules;

  /// T22 part 2: head judge console.
  ///
  /// In en, this message translates to:
  /// **'Start'**
  String get consoleStepStart;

  /// T22 part 2: head judge console.
  ///
  /// In en, this message translates to:
  /// **'Close entry'**
  String get consoleStepClose;

  /// T22 part 2: head judge console.
  ///
  /// In en, this message translates to:
  /// **'Check'**
  String get consoleStepValidate;

  /// T22 part 2: head judge console.
  ///
  /// In en, this message translates to:
  /// **'Certify'**
  String get consoleStepCertify;

  /// T22 part 2: head judge console.
  ///
  /// In en, this message translates to:
  /// **'Publish'**
  String get consoleStepPublish;

  /// T22 part 2: head judge console.
  ///
  /// In en, this message translates to:
  /// **'The worker has checked the programme\'s rules; the technical delegate approves them. After that they can\'t be changed.'**
  String get consoleHintRules;

  /// T22 part 2: head judge console.
  ///
  /// In en, this message translates to:
  /// **'Start fixes who shoots and on which target. Judges can enter ends after that.'**
  String get consoleHintStart;

  /// T22 part 2: head judge console.
  ///
  /// In en, this message translates to:
  /// **'Judges are entering ends. Close entry when every archer has all ends submitted.'**
  String get consoleHintClose;

  /// T22 part 2: head judge console.
  ///
  /// In en, this message translates to:
  /// **'Entry is closed. Check the table and the worker\'s flags, then mark the stage as checked.'**
  String get consoleHintValidate;

  /// T22 part 2: head judge console.
  ///
  /// In en, this message translates to:
  /// **'Certification makes the results official. After it the results only change through revocation.'**
  String get consoleHintCertify;

  /// T22 part 2: head judge console.
  ///
  /// In en, this message translates to:
  /// **'Publication shows the certified results on the public tournament page.'**
  String get consoleHintPublish;

  /// T22 part 2: head judge console.
  ///
  /// In en, this message translates to:
  /// **'The qualification is complete.'**
  String get consoleHintDone;

  /// T22 part 2: head judge console.
  ///
  /// In en, this message translates to:
  /// **'Approve rules'**
  String get consoleActionRules;

  /// T22 part 2: head judge console.
  ///
  /// In en, this message translates to:
  /// **'Start qualification'**
  String get consoleActionStart;

  /// T22 part 2: head judge console.
  ///
  /// In en, this message translates to:
  /// **'Close entry'**
  String get consoleActionClose;

  /// T22 part 2: head judge console.
  ///
  /// In en, this message translates to:
  /// **'Mark as checked'**
  String get consoleActionValidate;

  /// T22 part 2: head judge console.
  ///
  /// In en, this message translates to:
  /// **'Certify results'**
  String get consoleActionCertify;

  /// T22 part 2: head judge console.
  ///
  /// In en, this message translates to:
  /// **'Publish results'**
  String get consoleActionPublish;

  /// T22 part 2: head judge console.
  ///
  /// In en, this message translates to:
  /// **'This is recorded in the journal with your signature.'**
  String get consoleConfirmPlain;

  /// T22 part 2: head judge console.
  ///
  /// In en, this message translates to:
  /// **'Places are fixed as in the table. Changing them later is a separate decision.'**
  String get consoleConfirmStart;

  /// T22 part 2: head judge console.
  ///
  /// In en, this message translates to:
  /// **'Judges can no longer enter ends in this stage.'**
  String get consoleConfirmClose;

  /// T22 part 2: head judge console.
  ///
  /// In en, this message translates to:
  /// **'The results become official.'**
  String get consoleConfirmCertify;

  /// T22 part 2: head judge console.
  ///
  /// In en, this message translates to:
  /// **'Everyone will see the results on the tournament page.'**
  String get consoleConfirmPublish;

  /// T22 part 2: head judge console.
  ///
  /// In en, this message translates to:
  /// **'Done: {step}'**
  String consoleSent(String step);

  /// T22 part 2: head judge console.
  ///
  /// In en, this message translates to:
  /// **'The server put the decision in quarantine: it waits for a review.'**
  String get consoleQuarantined;

  /// T22 part 2: head judge console.
  ///
  /// In en, this message translates to:
  /// **'This step is done by: {role}'**
  String consoleOnlyRole(String role);

  /// T22 part 2: head judge console.
  ///
  /// In en, this message translates to:
  /// **'The worker hasn\'t checked the rules yet. Is it running?'**
  String get consoleBlockRulesNotChecked;

  /// T22 part 2: head judge console.
  ///
  /// In en, this message translates to:
  /// **'The worker found errors in the rules: fix the programme in the constructor.'**
  String get consoleBlockRulesInvalid;

  /// T22 part 2: head judge console.
  ///
  /// In en, this message translates to:
  /// **'No participants in the programme.'**
  String get consoleBlockNoEntries;

  /// T22 part 2: head judge console.
  ///
  /// In en, this message translates to:
  /// **'Place everyone on targets first (constructor, «Targets»).'**
  String get consoleBlockUnplaced;

  /// T22 part 2: head judge console.
  ///
  /// In en, this message translates to:
  /// **'Refused: you have no right for this step.'**
  String get consoleReasonNotAuthorized;

  /// T22 part 2: head judge console.
  ///
  /// In en, this message translates to:
  /// **'Refused: the rules are not approved yet.'**
  String get consoleReasonRulesNotApproved;

  /// T22 part 2: head judge console.
  ///
  /// In en, this message translates to:
  /// **'Refused: the previous stage is not certified.'**
  String get consoleReasonPreviousStage;

  /// T22 part 2: head judge console.
  ///
  /// In en, this message translates to:
  /// **'Refused: the list of places is wrong (someone twice or on a taken place).'**
  String get consoleReasonSnapshot;

  /// T22 part 2: head judge console.
  ///
  /// In en, this message translates to:
  /// **'The stage has already started.'**
  String get consoleReasonAlreadyStarted;

  /// T22 part 2: head judge console.
  ///
  /// In en, this message translates to:
  /// **'Refused: the stage is no longer open.'**
  String get consoleReasonNotOpen;

  /// T22 part 2: head judge console.
  ///
  /// In en, this message translates to:
  /// **'Refused: the worker hasn\'t caught up yet. Try again in a minute.'**
  String get consoleReasonStale;

  /// T22 part 2: head judge console.
  ///
  /// In en, this message translates to:
  /// **'Refused by the server: {reason}'**
  String consoleReasonOther(String reason);

  /// T22 part 2: head judge console.
  ///
  /// In en, this message translates to:
  /// **'The worker hasn\'t processed this stage yet: totals and places appear after it does.'**
  String get consoleWorkerNotYet;

  /// T22 part 2: head judge console.
  ///
  /// In en, this message translates to:
  /// **'Worker error: {error}'**
  String consoleWorkerError(String error);

  /// T22 part 2: head judge console.
  ///
  /// In en, this message translates to:
  /// **'Tie on the qualification line: draw lots.'**
  String get consoleFlagTie;

  /// T22 part 2: head judge console.
  ///
  /// In en, this message translates to:
  /// **'Worker flag: {flag}'**
  String consoleFlagOther(String flag);

  /// T22 part 2: head judge console.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 event in quarantine} other{{count} events in quarantine}}'**
  String consoleQuarantineCount(int count);

  /// T22 part 2: head judge console.
  ///
  /// In en, this message translates to:
  /// **'Target'**
  String get consoleColTarget;

  /// T22 part 2: head judge console.
  ///
  /// In en, this message translates to:
  /// **'Archer'**
  String get consoleColArcher;

  /// T22 part 2: head judge console.
  ///
  /// In en, this message translates to:
  /// **'Ends submitted/entered'**
  String get consoleColEnds;

  /// T22 part 2: head judge console.
  ///
  /// In en, this message translates to:
  /// **'Total'**
  String get consoleColTotal;

  /// T22 part 2: head judge console.
  ///
  /// In en, this message translates to:
  /// **'Place'**
  String get consoleColRank;

  /// T22 part 2: head judge console.
  ///
  /// In en, this message translates to:
  /// **'Technical delegate'**
  String get setupRoleTechnicalDelegate;

  /// T22 part 2: head judge console.
  ///
  /// In en, this message translates to:
  /// **'Chief secretary'**
  String get consoleRoleChiefSecretary;

  /// T22 part 2: head judge console.
  ///
  /// In en, this message translates to:
  /// **'Draw lots'**
  String get consoleDrawLots;

  /// T22 part 2: head judge console.
  ///
  /// In en, this message translates to:
  /// **'Lots drawn: the worker will update the places.'**
  String get consoleLotsDrawn;

  /// T22 part 2: head judge console.
  ///
  /// In en, this message translates to:
  /// **'Refused: the protest window is still open.'**
  String get consoleReasonProtestWindow;

  /// T22 part 2: head judge console.
  ///
  /// In en, this message translates to:
  /// **'The protest window is open until {time}: the check is possible after it.'**
  String consoleProtestWindow(String time);

  /// T22 part 4: bracket in the head judge console.
  ///
  /// In en, this message translates to:
  /// **'Bracket'**
  String get consoleBracket;

  /// T22 part 4: bracket in the head judge console.
  ///
  /// In en, this message translates to:
  /// **'Build the bracket'**
  String get bracketStepStart;

  /// T22 part 4: bracket in the head judge console.
  ///
  /// In en, this message translates to:
  /// **'The bracket is built from the qualification seeds and started at once. After that judges enter matches.'**
  String get bracketHintStart;

  /// T22 part 4: bracket in the head judge console.
  ///
  /// In en, this message translates to:
  /// **'Judges enter matches. Close entry when every match is finished.'**
  String get bracketHintClose;

  /// T22 part 4: bracket in the head judge console.
  ///
  /// In en, this message translates to:
  /// **'Build a bracket of {size} places from the qualification seeds and start it? It can\'t be rebuilt.'**
  String bracketConfirmStart(int size);

  /// T22 part 4: bracket in the head judge console.
  ///
  /// In en, this message translates to:
  /// **'First certify the qualification.'**
  String get bracketBlockQualification;

  /// T22 part 4: bracket in the head judge console.
  ///
  /// In en, this message translates to:
  /// **'The worker hasn\'t seeded the archers yet. Is it running?'**
  String get bracketBlockSeeds;

  /// T22 part 4: bracket in the head judge console.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 match is not finished yet.} other{{count} matches are not finished yet.}}'**
  String bracketBlockOpen(int count);

  /// T22 part 4: bracket in the head judge console.
  ///
  /// In en, this message translates to:
  /// **'Final'**
  String get bracketFinal;

  /// T22 part 4: bracket in the head judge console.
  ///
  /// In en, this message translates to:
  /// **'Third place'**
  String get bracketThird;

  /// T22 part 4: bracket in the head judge console.
  ///
  /// In en, this message translates to:
  /// **'1/{n}'**
  String bracketRoundOf(int n);

  /// T22 part 4: bracket in the head judge console.
  ///
  /// In en, this message translates to:
  /// **'No match with two archers yet.'**
  String get bracketNoMatches;

  /// T22 part 4: bracket in the head judge console.
  ///
  /// In en, this message translates to:
  /// **'waiting'**
  String get bracketStatusPending;

  /// T22 part 4: bracket in the head judge console.
  ///
  /// In en, this message translates to:
  /// **'in progress'**
  String get bracketStatusInProgress;

  /// T22 part 4: bracket in the head judge console.
  ///
  /// In en, this message translates to:
  /// **'finished'**
  String get bracketStatusDecided;

  /// T22 part 4: bracket in the head judge console.
  ///
  /// In en, this message translates to:
  /// **'empty'**
  String get bracketStatusVoid;

  /// T22 part 4: bracket in the head judge console.
  ///
  /// In en, this message translates to:
  /// **'shoot-off'**
  String get bracketByShootoff;

  /// T22 part 4: bracket in the head judge console.
  ///
  /// In en, this message translates to:
  /// **'closest to centre'**
  String get bracketByJudged;

  /// T22 part 4: bracket in the head judge console.
  ///
  /// In en, this message translates to:
  /// **'Level after the rounds. When the shoot-off arrows are also level, pick who is closest to centre:'**
  String get bracketJudgedHint;

  /// T22 part 4: bracket in the head judge console.
  ///
  /// In en, this message translates to:
  /// **'{name} wins the match: closest to centre. Record it?'**
  String bracketJudgedConfirm(String name);

  /// T22 part 4: bracket in the head judge console.
  ///
  /// In en, this message translates to:
  /// **'The decision is recorded.'**
  String get bracketJudgedDone;

  /// T22 part 4: bracket in the head judge console.
  ///
  /// In en, this message translates to:
  /// **'Finish the match'**
  String get bracketComplete;

  /// T22 part 4: bracket in the head judge console.
  ///
  /// In en, this message translates to:
  /// **'Finish the match {a} — {b}? After that only a correction changes it.'**
  String bracketCompleteConfirm(String a, String b);

  /// T22 part 4: bracket in the head judge console.
  ///
  /// In en, this message translates to:
  /// **'The match is finished.'**
  String get bracketCompleteDone;

  /// T22 part 4: a judge of the whole programme.
  ///
  /// In en, this message translates to:
  /// **'whole programme (bracket)'**
  String get setupWholeProgram;

  /// T22 part 4: a judge of the whole programme.
  ///
  /// In en, this message translates to:
  /// **'No target chosen: the judge works the whole programme and picks bracket matches.'**
  String get setupTargetsNone;

  /// T22 part 5: disputed queue in the head judge console.
  ///
  /// In en, this message translates to:
  /// **'Disputed'**
  String get consoleQueue;

  /// T22 part 5: disputed queue in the head judge console.
  ///
  /// In en, this message translates to:
  /// **'Quarantine'**
  String get queueQuarantine;

  /// T22 part 5: disputed queue in the head judge console.
  ///
  /// In en, this message translates to:
  /// **'Different values'**
  String get queueConflicts;

  /// T22 part 5: disputed queue in the head judge console.
  ///
  /// In en, this message translates to:
  /// **'end {n}'**
  String queueEnd(int n);

  /// T22 part 5: disputed queue in the head judge console.
  ///
  /// In en, this message translates to:
  /// **'round {n}'**
  String queueRound(int n);

  /// T22 part 5: disputed queue in the head judge console.
  ///
  /// In en, this message translates to:
  /// **'shoot-off {n}'**
  String queueShootoff(int n);

  /// T22 part 5: disputed queue in the head judge console.
  ///
  /// In en, this message translates to:
  /// **'by {name}'**
  String queueBy(String name);

  /// T22 part 5: disputed queue in the head judge console.
  ///
  /// In en, this message translates to:
  /// **'outside the judge\'s assignment'**
  String get queueReasonOutsideAssignment;

  /// T22 part 5: disputed queue in the head judge console.
  ///
  /// In en, this message translates to:
  /// **'a change after confirmation needs grounds'**
  String get queueReasonAuthority;

  /// T22 part 5: disputed queue in the head judge console.
  ///
  /// In en, this message translates to:
  /// **'from a revoked phone'**
  String get queueReasonDevice;

  /// T22 part 5: disputed queue in the head judge console.
  ///
  /// In en, this message translates to:
  /// **'Accept'**
  String get queueAccept;

  /// T22 part 5: disputed queue in the head judge console.
  ///
  /// In en, this message translates to:
  /// **'Reject'**
  String get queueReject;

  /// T22 part 5: disputed queue in the head judge console.
  ///
  /// In en, this message translates to:
  /// **'Accept the event? It goes into the score.'**
  String get queueAcceptConfirm;

  /// T22 part 5: disputed queue in the head judge console.
  ///
  /// In en, this message translates to:
  /// **'Reject the event? It stays out of the score.'**
  String get queueRejectConfirm;

  /// T22 part 5: disputed queue in the head judge console.
  ///
  /// In en, this message translates to:
  /// **'The decision is recorded.'**
  String get queueResolved;

  /// T22 part 5: disputed queue in the head judge console.
  ///
  /// In en, this message translates to:
  /// **'Take {value}'**
  String queueTake(String value);

  /// T22 part 5: disputed queue in the head judge console.
  ///
  /// In en, this message translates to:
  /// **'Other value'**
  String get queueOther;

  /// T22 part 5: disputed queue in the head judge console.
  ///
  /// In en, this message translates to:
  /// **'Record {value} for {name}, {what}?'**
  String queueCorrectConfirm(String value, String name, String what);

  /// T22 part 5: disputed queue in the head judge console.
  ///
  /// In en, this message translates to:
  /// **'Record'**
  String get queueCorrect;

  /// T22 part 5: disputed queue in the head judge console.
  ///
  /// In en, this message translates to:
  /// **'Corrected.'**
  String get queueCorrected;

  /// T22 part 5: disputed queue in the head judge console.
  ///
  /// In en, this message translates to:
  /// **'Value'**
  String get queueValueLabel;

  /// T22 part 5: disputed queue in the head judge console.
  ///
  /// In en, this message translates to:
  /// **'value not allowed'**
  String get queueInvalid;

  /// T22 part 5: disputed queue in the head judge console.
  ///
  /// In en, this message translates to:
  /// **'Only the head judge decides.'**
  String get queueOnlyHeadJudge;

  /// T23: league in the constructor and the head judge console.
  ///
  /// In en, this message translates to:
  /// **'Top league'**
  String get setupLeagueTop;

  /// T23: league in the constructor and the head judge console.
  ///
  /// In en, this message translates to:
  /// **'League {letter}'**
  String setupLeagueLetter(String letter);

  /// T23: league in the constructor and the head judge console.
  ///
  /// In en, this message translates to:
  /// **'League'**
  String get consoleLeague;

  /// T23: league in the constructor and the head judge console.
  ///
  /// In en, this message translates to:
  /// **'Start the league'**
  String get leagueStepStart;

  /// T23: league in the constructor and the head judge console.
  ///
  /// In en, this message translates to:
  /// **'The round robin is drawn up from the archers in list order: who meets whom in each tour and on which target. Then judges enter the matches.'**
  String get leagueHintStart;

  /// T23: league in the constructor and the head judge console.
  ///
  /// In en, this message translates to:
  /// **'Judges enter the matches. Close scoring when every match is finished.'**
  String get leagueHintClose;

  /// T23: league in the constructor and the head judge console.
  ///
  /// In en, this message translates to:
  /// **'Start a league of {count} archers, {matches} matches? The schedule can\'t be redrawn.'**
  String leagueConfirmStart(int count, int matches);

  /// T23: league in the constructor and the head judge console.
  ///
  /// In en, this message translates to:
  /// **'First approve the rules.'**
  String get leagueBlockRules;

  /// T23: league in the constructor and the head judge console.
  ///
  /// In en, this message translates to:
  /// **'A league needs at least two archers.'**
  String get leagueBlockFew;

  /// T23: league in the constructor and the head judge console.
  ///
  /// In en, this message translates to:
  /// **'Tour {n}'**
  String leagueTour(int n);

  /// T23: league in the constructor and the head judge console.
  ///
  /// In en, this message translates to:
  /// **'target {n}'**
  String leagueTarget(int n);

  /// T23: league in the constructor and the head judge console.
  ///
  /// In en, this message translates to:
  /// **'Table'**
  String get leagueTable;

  /// T23: league in the constructor and the head judge console.
  ///
  /// In en, this message translates to:
  /// **'Pts'**
  String get leagueColPoints;

  /// T23: league in the constructor and the head judge console.
  ///
  /// In en, this message translates to:
  /// **'Sets'**
  String get leagueColSets;

  /// T23: league in the constructor and the head judge console.
  ///
  /// In en, this message translates to:
  /// **'Hits'**
  String get leagueColHits;

  /// T23: league in the constructor and the head judge console.
  ///
  /// In en, this message translates to:
  /// **'W-D-L'**
  String get leagueColWdl;

  /// T23: league in the constructor and the head judge console.
  ///
  /// In en, this message translates to:
  /// **'draw'**
  String get leagueStatusDraw;

  /// No description provided for @leagueStatusUnconfirmed.
  ///
  /// In en, this message translates to:
  /// **'to confirm'**
  String get leagueStatusUnconfirmed;

  /// «Пилот» section.
  ///
  /// In en, this message translates to:
  /// **'Pilot'**
  String get navPilot;

  /// «Пилот» section.
  ///
  /// In en, this message translates to:
  /// **'Pilot'**
  String get pilotTitle;

  /// «Пилот» section.
  ///
  /// In en, this message translates to:
  /// **'What the pilot\'s archers report, what crashes in the app and how many people use it each week. Look through it once a day.'**
  String get pilotIntro;

  /// «Пилот» section.
  ///
  /// In en, this message translates to:
  /// **'New'**
  String get pilotTabOpen;

  /// «Пилот» section.
  ///
  /// In en, this message translates to:
  /// **'Resolved'**
  String get pilotTabResolved;

  /// «Пилот» section.
  ///
  /// In en, this message translates to:
  /// **'Crashes'**
  String get pilotTabErrors;

  /// «Пилот» section.
  ///
  /// In en, this message translates to:
  /// **'By week'**
  String get pilotTabWeekly;

  /// «Пилот» section.
  ///
  /// In en, this message translates to:
  /// **'No new reports'**
  String get pilotOpenEmpty;

  /// «Пилот» section.
  ///
  /// In en, this message translates to:
  /// **'Nothing resolved yet'**
  String get pilotResolvedEmpty;

  /// «Пилот» section.
  ///
  /// In en, this message translates to:
  /// **'guest'**
  String get pilotGuest;

  /// «Пилот» section.
  ///
  /// In en, this message translates to:
  /// **'from {screen}'**
  String pilotFromScreen(String screen);

  /// «Пилот» section.
  ///
  /// In en, this message translates to:
  /// **'Person'**
  String get pilotOpenPerson;

  /// «Пилот» section.
  ///
  /// In en, this message translates to:
  /// **'Resolved'**
  String get pilotResolve;

  /// «Пилот» section.
  ///
  /// In en, this message translates to:
  /// **'Back to new'**
  String get pilotReopen;

  /// «Пилот» section.
  ///
  /// In en, this message translates to:
  /// **'Show the screenshot'**
  String get pilotShowShot;

  /// «Пилот» section.
  ///
  /// In en, this message translates to:
  /// **'No crashes in the last 7 days'**
  String get pilotErrorsEmpty;

  /// «Пилот» section.
  ///
  /// In en, this message translates to:
  /// **'The last 7 days, the same error grouped, most frequent first. Records are kept for 90 days.'**
  String get pilotErrorsIntro;

  /// «Пилот» section.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{on 1 phone} other{on {count} phones}}'**
  String pilotErrorInstalls(int count);

  /// «Пилот» section.
  ///
  /// In en, this message translates to:
  /// **'last {when}'**
  String pilotErrorLast(String when);

  /// «Пилот» section.
  ///
  /// In en, this message translates to:
  /// **'No data yet'**
  String get pilotWeeklyEmpty;

  /// «Пилот» section.
  ///
  /// In en, this message translates to:
  /// **'The anonymous counter: phones (installs), no names. Week is Monday to Sunday, Kazakhstan time.'**
  String get pilotWeeklyIntro;

  /// «Пилот» section.
  ///
  /// In en, this message translates to:
  /// **'Week of {date}'**
  String pilotWeekOf(String date);

  /// «Пилот» section.
  ///
  /// In en, this message translates to:
  /// **'Opened the app: {active} · recorded a training: {trained}'**
  String pilotWeekActive(int active, int trained);

  /// «Пилот» section.
  ///
  /// In en, this message translates to:
  /// **'Do they come back'**
  String get pilotBackTitle;

  /// «Пилот» section.
  ///
  /// In en, this message translates to:
  /// **'Phones by the week of their first open: how many opened the app and recorded a training 1, 2 and 4 weeks later. A shared board counts only for the phone that kept it.'**
  String get pilotBackIntro;

  /// «Пилот» section.
  ///
  /// In en, this message translates to:
  /// **'First opened in the week of {date} · phones: {size}'**
  String pilotBackCohort(String date, int size);

  /// «Пилот» section.
  ///
  /// In en, this message translates to:
  /// **'After {weeks} wk: opened {active}, recorded a training {trained}'**
  String pilotBackLine(int weeks, int active, int trained);

  /// «Пилот» section.
  ///
  /// In en, this message translates to:
  /// **'After {weeks} wk: too early'**
  String pilotBackEarly(int weeks);

  /// «Пилот» section.
  ///
  /// In en, this message translates to:
  /// **'Most opened screens'**
  String get pilotTopScreens;

  /// «Пилот» section.
  ///
  /// In en, this message translates to:
  /// **'{installs} phones, {views} views'**
  String pilotScreenLine(int installs, int views);

  /// pilotTabOpenRound
  ///
  /// In en, this message translates to:
  /// **'Open round'**
  String get pilotTabOpenRound;

  /// pilotTabSeasons
  ///
  /// In en, this message translates to:
  /// **'Round seasons'**
  String get pilotTabSeasons;

  /// orIntro
  ///
  /// In en, this message translates to:
  /// **'All attempts of the week. The first attempt on a finished board with at least three club members with full 5 ends counts. «Remove» — on a complaint.'**
  String get orIntro;

  /// orWeekOf
  ///
  /// In en, this message translates to:
  /// **'Week {from} – {to}'**
  String orWeekOf(String from, String to);

  /// orPrev
  ///
  /// In en, this message translates to:
  /// **'Previous week'**
  String get orPrev;

  /// orNext
  ///
  /// In en, this message translates to:
  /// **'Next week'**
  String get orNext;

  /// orEmpty
  ///
  /// In en, this message translates to:
  /// **'No attempts this week'**
  String get orEmpty;

  /// orCounted
  ///
  /// In en, this message translates to:
  /// **'Counted'**
  String get orCounted;

  /// Why an attempt is not counted
  ///
  /// In en, this message translates to:
  /// **'{code, select, not_finished{Board not finished} not_full{Not all 5 ends} few_witnesses{Fewer than three witnesses} excluded{Removed by the operator} no_sex{Sex not set} later_attempt{Not the first attempt of the week} disowned{Said it was not them} other{Not counted}}'**
  String orReason(String code);

  /// orSex
  ///
  /// In en, this message translates to:
  /// **'{sex, select, m{men} f{women} other{no sex}}'**
  String orSex(String sex);

  /// orHits
  ///
  /// In en, this message translates to:
  /// **'{hits} of 25'**
  String orHits(int hits);

  /// orExclude
  ///
  /// In en, this message translates to:
  /// **'Remove'**
  String get orExclude;

  /// orRestore
  ///
  /// In en, this message translates to:
  /// **'Bring back'**
  String get orRestore;

  /// orExcludeTitle
  ///
  /// In en, this message translates to:
  /// **'Remove the result'**
  String get orExcludeTitle;

  /// orExcludeReason
  ///
  /// In en, this message translates to:
  /// **'Reason (operators see it)'**
  String get orExcludeReason;

  /// orError
  ///
  /// In en, this message translates to:
  /// **'Failed: {code}'**
  String orError(String code);

  /// seasonsIntro
  ///
  /// In en, this message translates to:
  /// **'Season dates follow the federation calendar. The season table sums an archer\'s best weeks; set how many here. Seasons don\'t overlap.'**
  String get seasonsIntro;

  /// seasonsEmpty
  ///
  /// In en, this message translates to:
  /// **'No seasons yet'**
  String get seasonsEmpty;

  /// seasonAdd
  ///
  /// In en, this message translates to:
  /// **'Add a season'**
  String get seasonAdd;

  /// seasonName
  ///
  /// In en, this message translates to:
  /// **'Name'**
  String get seasonName;

  /// seasonStarts
  ///
  /// In en, this message translates to:
  /// **'Start (YYYY-MM-DD)'**
  String get seasonStarts;

  /// seasonEnds
  ///
  /// In en, this message translates to:
  /// **'End (YYYY-MM-DD)'**
  String get seasonEnds;

  /// seasonBest
  ///
  /// In en, this message translates to:
  /// **'Best weeks that count'**
  String get seasonBest;

  /// seasonSave
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get seasonSave;

  /// seasonDelete
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get seasonDelete;

  /// seasonLine
  ///
  /// In en, this message translates to:
  /// **'{from} – {to} · best weeks: {best}'**
  String seasonLine(String from, String to, int best);

  /// seasonError
  ///
  /// In en, this message translates to:
  /// **'{code, select, season_overlap{The season overlaps another} season_invalid{Check the dates and the number of weeks} other{Couldn\'t save}}'**
  String seasonError(String code);

  /// navLessons
  ///
  /// In en, this message translates to:
  /// **'Lessons'**
  String get navLessons;

  /// lessonsTitle
  ///
  /// In en, this message translates to:
  /// **'Lessons'**
  String get lessonsTitle;

  /// lessonsIntro
  ///
  /// In en, this message translates to:
  /// **'Video lessons for the app. The video itself lives on YouTube, Instagram or TikTok; here is only its link in Kazakh and/or Russian. A hidden lesson is not shown in the app. «Opened» is how many times the lesson was opened in 30 days (anonymous).'**
  String get lessonsIntro;

  /// lessonsEmpty
  ///
  /// In en, this message translates to:
  /// **'No lessons yet'**
  String get lessonsEmpty;

  /// lessonAdd
  ///
  /// In en, this message translates to:
  /// **'Add a lesson'**
  String get lessonAdd;

  /// lessonEdit
  ///
  /// In en, this message translates to:
  /// **'Lesson'**
  String get lessonEdit;

  /// lessonTopicLabel
  ///
  /// In en, this message translates to:
  /// **'Topic'**
  String get lessonTopicLabel;

  /// lessonTopic
  ///
  /// In en, this message translates to:
  /// **'{topic, select, beginner{For beginners} technique{Technique} gear{Gear} rules{Discipline rules} other{Other}}'**
  String lessonTopic(String topic);

  /// lessonTitleKk
  ///
  /// In en, this message translates to:
  /// **'Title in Kazakh'**
  String get lessonTitleKk;

  /// lessonTitleRu
  ///
  /// In en, this message translates to:
  /// **'Title in Russian'**
  String get lessonTitleRu;

  /// lessonDescriptionKk
  ///
  /// In en, this message translates to:
  /// **'Description in Kazakh'**
  String get lessonDescriptionKk;

  /// lessonDescriptionRu
  ///
  /// In en, this message translates to:
  /// **'Description in Russian'**
  String get lessonDescriptionRu;

  /// lessonUrlKk
  ///
  /// In en, this message translates to:
  /// **'Video link in Kazakh'**
  String get lessonUrlKk;

  /// lessonUrlRu
  ///
  /// In en, this message translates to:
  /// **'Video link in Russian'**
  String get lessonUrlRu;

  /// lessonUrlHint
  ///
  /// In en, this message translates to:
  /// **'At least one link: https://youtu.be/…, youtube.com, instagram.com or tiktok.com'**
  String get lessonUrlHint;

  /// lessonMinutesLabel
  ///
  /// In en, this message translates to:
  /// **'Length, minutes (optional)'**
  String get lessonMinutesLabel;

  /// lessonShownInApp
  ///
  /// In en, this message translates to:
  /// **'Show in the app'**
  String get lessonShownInApp;

  /// lessonSave
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get lessonSave;

  /// lessonDelete
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get lessonDelete;

  /// lessonDeleteConfirm
  ///
  /// In en, this message translates to:
  /// **'Delete the lesson?'**
  String get lessonDeleteConfirm;

  /// lessonUp
  ///
  /// In en, this message translates to:
  /// **'Up'**
  String get lessonUp;

  /// lessonDown
  ///
  /// In en, this message translates to:
  /// **'Down'**
  String get lessonDown;

  /// lessonShown
  ///
  /// In en, this message translates to:
  /// **'Shown'**
  String get lessonShown;

  /// lessonHidden
  ///
  /// In en, this message translates to:
  /// **'Hidden'**
  String get lessonHidden;

  /// lessonHasKk
  ///
  /// In en, this message translates to:
  /// **'kk'**
  String get lessonHasKk;

  /// lessonHasRu
  ///
  /// In en, this message translates to:
  /// **'ru'**
  String get lessonHasRu;

  /// lessonMinutes
  ///
  /// In en, this message translates to:
  /// **'{count} min'**
  String lessonMinutes(int count);

  /// lessonOpens
  ///
  /// In en, this message translates to:
  /// **'Opened: {count}'**
  String lessonOpens(int count);

  /// lessonError
  ///
  /// In en, this message translates to:
  /// **'{code, select, lesson_url{Link: https only, YouTube, Instagram or TikTok, at least one} lesson_invalid{A topic and a title in at least one language are needed; length 1–600 minutes} unknown_lesson{The lesson is gone} not_authorized{No operator rights} other{Failed, check the connection}}'**
  String lessonError(String code);

  /// Label of the voting round picker.
  ///
  /// In en, this message translates to:
  /// **'Who will win? voting'**
  String get tournamentsVote;

  /// Voting open in every bracket round.
  ///
  /// In en, this message translates to:
  /// **'All rounds'**
  String get tournamentsVoteAll;

  /// Voting only in the final.
  ///
  /// In en, this message translates to:
  /// **'Final only'**
  String get tournamentsVoteFrom1;

  /// Voting from the semifinal (and bronze).
  ///
  /// In en, this message translates to:
  /// **'From the semifinal'**
  String get tournamentsVoteFrom2;

  /// Voting from the quarterfinal.
  ///
  /// In en, this message translates to:
  /// **'From the quarterfinal'**
  String get tournamentsVoteFrom3;

  /// Voting from 1/8.
  ///
  /// In en, this message translates to:
  /// **'From 1/8'**
  String get tournamentsVoteFrom4;

  /// Voting from 1/16.
  ///
  /// In en, this message translates to:
  /// **'From 1/16'**
  String get tournamentsVoteFrom5;

  /// Snack bar.
  ///
  /// In en, this message translates to:
  /// **'Voting round saved'**
  String get voteSavedToast;

  /// Tournament «Медиа» tab (media helper).
  ///
  /// In en, this message translates to:
  /// **'Media'**
  String get setupTabMedia;

  /// Tournament «Медиа» tab (media helper).
  ///
  /// In en, this message translates to:
  /// **'Moments for the mobilographer and ready video titles, built from the scores entered in Nysana.'**
  String get mediaIntro;

  /// Tournament «Медиа» tab (media helper).
  ///
  /// In en, this message translates to:
  /// **'The tournament is not public yet: moments appear when spectators can see it.'**
  String get mediaPrivate;

  /// Tournament «Медиа» tab (media helper).
  ///
  /// In en, this message translates to:
  /// **'Refresh'**
  String get mediaReload;

  /// Tournament «Медиа» tab (media helper).
  ///
  /// In en, this message translates to:
  /// **'All days'**
  String get mediaAllDays;

  /// Tournament «Медиа» tab (media helper).
  ///
  /// In en, this message translates to:
  /// **'Perfect rounds'**
  String get mediaPerfectRounds;

  /// Tournament «Медиа» tab (media helper).
  ///
  /// In en, this message translates to:
  /// **'Copy the list'**
  String get mediaCopyList;

  /// Tournament «Медиа» tab (media helper).
  ///
  /// In en, this message translates to:
  /// **'Download CSV'**
  String get mediaCsv;

  /// Tournament «Медиа» tab (media helper).
  ///
  /// In en, this message translates to:
  /// **'No moments yet'**
  String get mediaNoMoments;

  /// Tournament «Медиа» tab (media helper).
  ///
  /// In en, this message translates to:
  /// **'Title for YouTube'**
  String get mediaVideoTitle;

  /// Tournament «Медиа» tab (media helper).
  ///
  /// In en, this message translates to:
  /// **'{lang, select, kk{Kazakh} ru{Russian} other{{lang}}}'**
  String mediaLanguage(String lang);

  /// Tournament «Медиа» tab (media helper).
  ///
  /// In en, this message translates to:
  /// **'A name is hidden: no public title for this match.'**
  String get mediaNameHidden;

  /// Tournament «Медиа» tab (media helper).
  ///
  /// In en, this message translates to:
  /// **'Copy title'**
  String get mediaCopyTitle;

  /// Tournament «Медиа» tab (media helper).
  ///
  /// In en, this message translates to:
  /// **'Copy description'**
  String get mediaCopyDescription;

  /// Tournament «Медиа» tab (media helper).
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get mediaClose;

  /// Tournament «Медиа» tab (media helper).
  ///
  /// In en, this message translates to:
  /// **'Copied'**
  String get mediaCopied;

  /// Tournament «Медиа» tab, scoreboard plates (T53).
  ///
  /// In en, this message translates to:
  /// **'Scoreboard for editing and OBS'**
  String get mediaPlates;

  /// Tournament «Медиа» tab, scoreboard plates (T53).
  ///
  /// In en, this message translates to:
  /// **'The archive has 1920×1080 pictures with a transparent background, one after each round: lay them over the video when editing. The OBS link is the same plate live (Browser source, 1920×1080).'**
  String get mediaPlatesIntro;

  /// Tournament «Медиа» tab, scoreboard plates (T53).
  ///
  /// In en, this message translates to:
  /// **'All matches'**
  String get mediaPlatesAll;

  /// Tournament «Медиа» tab, scoreboard plates (T53).
  ///
  /// In en, this message translates to:
  /// **'No matches from the semifinals yet'**
  String get mediaPlatesNone;

  /// Tournament «Медиа» tab, scoreboard plates (T53).
  ///
  /// In en, this message translates to:
  /// **'Download plates (ZIP)'**
  String get mediaPlatesDownload;

  /// Tournament «Медиа» tab, scoreboard plates (T53).
  ///
  /// In en, this message translates to:
  /// **'Copy the OBS link'**
  String get mediaPlatesObs;

  /// Tournament «Розыгрыш» tab (prize draw, T54).
  ///
  /// In en, this message translates to:
  /// **'Nobody left to draw: everyone with a claimed profile has already won.'**
  String get opErrorPrizePoolEmpty;

  /// Tournament «Розыгрыш» tab (prize draw, T54).
  ///
  /// In en, this message translates to:
  /// **'Enter the prize name (up to 100 characters).'**
  String get opErrorInvalidPrize;

  /// Tournament «Розыгрыш» tab (prize draw, T54).
  ///
  /// In en, this message translates to:
  /// **'Prize draw'**
  String get setupTabPrizes;

  /// Tournament «Розыгрыш» tab (prize draw, T54).
  ///
  /// In en, this message translates to:
  /// **'Archers of the tournament who claimed their Nysana profile (signed in by QR) take part. The server picks the winner and records it. A winner does not take part again.'**
  String get prizeIntro;

  /// Tournament «Розыгрыш» tab (prize draw, T54).
  ///
  /// In en, this message translates to:
  /// **'Whole tournament'**
  String get prizeWholeTournament;

  /// Tournament «Розыгрыш» tab (prize draw, T54).
  ///
  /// In en, this message translates to:
  /// **'In the drum: {eligible}. Athletes {participants}, with a profile {owned}.'**
  String prizePool(int eligible, int participants, int owned);

  /// Tournament «Розыгрыш» tab (prize draw, T54).
  ///
  /// In en, this message translates to:
  /// **'Prize'**
  String get prizeName;

  /// Tournament «Розыгрыш» tab (prize draw, T54).
  ///
  /// In en, this message translates to:
  /// **'Draw'**
  String get prizeDraw;

  /// Tournament «Розыгрыш» tab (prize draw, T54).
  ///
  /// In en, this message translates to:
  /// **'Drawn'**
  String get prizeHistory;

  /// Tournament «Розыгрыш» tab (prize draw, T54).
  ///
  /// In en, this message translates to:
  /// **'Nothing drawn yet'**
  String get prizeNone;

  /// Tournament «Розыгрыш» tab (prize draw, T54).
  ///
  /// In en, this message translates to:
  /// **'On screen'**
  String get prizeShow;

  /// Tournament «Розыгрыш» tab (prize draw, T54).
  ///
  /// In en, this message translates to:
  /// **'Not handed'**
  String get prizeNotHanded;

  /// Tournament «Розыгрыш» tab (prize draw, T54).
  ///
  /// In en, this message translates to:
  /// **'Mark as not handed? This person stays out of the drum; the prize can be drawn again.'**
  String get prizeNotHandedConfirm;

  /// Tournament «Розыгрыш» tab (prize draw, T54).
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get prizeCancel;

  /// Tournament «Розыгрыш» tab (prize draw, T54).
  ///
  /// In en, this message translates to:
  /// **'Winner'**
  String get prizeWinner;

  /// Tournament «Розыгрыш» tab (prize draw, T54).
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get prizeClose;

  /// No description provided for @protocolTitle.
  ///
  /// In en, this message translates to:
  /// **'Final results protocol'**
  String get protocolTitle;

  /// No description provided for @protocolHint.
  ///
  /// In en, this message translates to:
  /// **'Export is available after all stages of the public programme are published.'**
  String get protocolHint;

  /// No description provided for @protocolUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Published protocol is not available yet. Check stages, visibility and final places.'**
  String get protocolUnavailable;

  /// No description provided for @protocolHtml.
  ///
  /// In en, this message translates to:
  /// **'Protocol · print / PDF'**
  String get protocolHtml;

  /// No description provided for @protocolCsv.
  ///
  /// In en, this message translates to:
  /// **'Download CSV'**
  String get protocolCsv;

  /// No description provided for @protocolDownloaded.
  ///
  /// In en, this message translates to:
  /// **'File handed to browser'**
  String get protocolDownloaded;

  /// No description provided for @protocolExportFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not prepare the protocol'**
  String get protocolExportFailed;

  /// No description provided for @protocolNote.
  ///
  /// In en, this message translates to:
  /// **'Note'**
  String get protocolNote;

  /// No description provided for @protocolDisclaimer.
  ///
  /// In en, this message translates to:
  /// **'Export of Nysana Live published results. Not an electronic signature or a substitute for the organiser’s signed protocol.'**
  String get protocolDisclaimer;

  /// No description provided for @protocolSnapshot.
  ///
  /// In en, this message translates to:
  /// **'Data snapshot (UTC)'**
  String get protocolSnapshot;

  /// No description provided for @protocolBib.
  ///
  /// In en, this message translates to:
  /// **'Bib'**
  String get protocolBib;

  /// No description provided for @protocolDelegation.
  ///
  /// In en, this message translates to:
  /// **'Delegation'**
  String get protocolDelegation;

  /// No description provided for @protocolCountry.
  ///
  /// In en, this message translates to:
  /// **'Country'**
  String get protocolCountry;

  /// No description provided for @protocolHidden.
  ///
  /// In en, this message translates to:
  /// **'Participant'**
  String get protocolHidden;

  /// No description provided for @protocolAggregate.
  ///
  /// In en, this message translates to:
  /// **'Aggregate'**
  String get protocolAggregate;

  /// No description provided for @protocolFinal.
  ///
  /// In en, this message translates to:
  /// **'Final places'**
  String get protocolFinal;

  /// No description provided for @protocolStage.
  ///
  /// In en, this message translates to:
  /// **'Stage'**
  String get protocolStage;

  /// No description provided for @protocolTournament.
  ///
  /// In en, this message translates to:
  /// **'Tournament'**
  String get protocolTournament;

  /// No description provided for @protocolProgram.
  ///
  /// In en, this message translates to:
  /// **'Programme'**
  String get protocolProgram;

  /// No description provided for @protocolStatus.
  ///
  /// In en, this message translates to:
  /// **'Entry status'**
  String get protocolStatus;

  /// No description provided for @protocolActive.
  ///
  /// In en, this message translates to:
  /// **'Active'**
  String get protocolActive;

  /// No description provided for @protocolWithdrawn.
  ///
  /// In en, this message translates to:
  /// **'Withdrawn'**
  String get protocolWithdrawn;

  /// No description provided for @protocolDns.
  ///
  /// In en, this message translates to:
  /// **'DNS'**
  String get protocolDns;

  /// No description provided for @protocolDsq.
  ///
  /// In en, this message translates to:
  /// **'DSQ'**
  String get protocolDsq;
}

class _AdminLocalizationsDelegate
    extends LocalizationsDelegate<AdminLocalizations> {
  const _AdminLocalizationsDelegate();

  @override
  Future<AdminLocalizations> load(Locale locale) {
    return SynchronousFuture<AdminLocalizations>(
      lookupAdminLocalizations(locale),
    );
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['en', 'kk', 'ru'].contains(locale.languageCode);

  @override
  bool shouldReload(_AdminLocalizationsDelegate old) => false;
}

AdminLocalizations lookupAdminLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'en':
      return AdminLocalizationsEn();
    case 'kk':
      return AdminLocalizationsKk();
    case 'ru':
      return AdminLocalizationsRu();
  }

  throw FlutterError(
    'AdminLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
