// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'admin_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AdminLocalizationsEn extends AdminLocalizations {
  AdminLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get appTitle => 'Nysana Admin';

  @override
  String get navRequests => 'Requests';

  @override
  String get navPeople => 'People';

  @override
  String get refresh => 'Refresh';

  @override
  String get language => 'Language';

  @override
  String get languageKk => 'Қазақша';

  @override
  String get languageRu => 'Русский';

  @override
  String get languageEn => 'English';

  @override
  String get signOut => 'Sign out';

  @override
  String get cancel => 'Cancel';

  @override
  String signedInAs(String email) {
    return 'Signed in as $email';
  }

  @override
  String get signInTitle => 'Operator sign-in';

  @override
  String get signInSubtitle => 'Only platform operators can use this console.';

  @override
  String get signInUnavailable => 'This build is not connected to a server.';

  @override
  String get deniedTitle => 'This account is not a platform operator';

  @override
  String get deniedMessage =>
      'Sign in with the operator account. Operators are assigned on the server.';

  @override
  String get statusPending => 'Waiting';

  @override
  String get statusApproved => 'Approved';

  @override
  String get statusRejected => 'Rejected';

  @override
  String get requestsEmptyPending => 'No requests are waiting';

  @override
  String get requestsEmpty => 'Nothing here yet';

  @override
  String get requestKindClaim => 'Profile hand-over';

  @override
  String get requestKindMerge => 'Merge duplicates';

  @override
  String get requestKindNumberDispute => 'Disputed number';

  @override
  String requestFrom(String email) {
    return 'From $email';
  }

  @override
  String get requestFromUnknown => 'an account without email';

  @override
  String requestSubmitted(String date) {
    return 'Submitted $date';
  }

  @override
  String requestNote(String note) {
    return 'Note: $note';
  }

  @override
  String get requestManagersTitle => 'Who created and manages the profile';

  @override
  String get requestNoManagers => 'No one manages this profile';

  @override
  String get relationCreator => 'created it';

  @override
  String get relationParent => 'parent';

  @override
  String get relationCoach => 'coach';

  @override
  String get relationOrganizer => 'organizer';

  @override
  String managerSince(String date) {
    return 'since $date';
  }

  @override
  String managerEnded(String date) {
    return 'until $date';
  }

  @override
  String requestResolved(String email, String date) {
    return 'Resolved by $email, $date';
  }

  @override
  String requestReason(String reason) {
    return 'Reason: $reason';
  }

  @override
  String get requestApprove => 'Approve';

  @override
  String get requestReject => 'Reject';

  @override
  String get requestOwnedWarning =>
      'This profile already belongs to an account: approval will fail.';

  @override
  String get requestRequesterHasProfile =>
      'The requester already has their own profile: approval will fail.';

  @override
  String approveTitle(String name, String number, String email) {
    return 'Hand $name ($number) over to $email?';
  }

  @override
  String get approveMessage =>
      'The account becomes this person\'s own profile. It shows up in their app without a restart.';

  @override
  String get approveEndManagers => 'End the current managers\' access';

  @override
  String get approveConfirm => 'Approve';

  @override
  String rejectTitle(String email) {
    return 'Reject the request from $email?';
  }

  @override
  String get rejectReasonLabel => 'Reason (the requester sees it)';

  @override
  String get rejectConfirm => 'Reject';

  @override
  String get approvedToast => 'Request approved';

  @override
  String get rejectedToast => 'Request rejected';

  @override
  String get peopleSearchLabel => 'Name or Nysana ID';

  @override
  String get peopleSearchHint => 'e.g. Testov Alpha or KZ-10001';

  @override
  String get peopleStart => 'Type at least two letters of a name, or a number';

  @override
  String get peopleNotFound => 'No one found';

  @override
  String get chipMerged => 'Merged';

  @override
  String get chipOwned => 'Has an account';

  @override
  String get chipMinor => 'Child';

  @override
  String get chipAnonymized => 'Anonymized';

  @override
  String bornIn(String year) {
    return 'born $year';
  }

  @override
  String get personTitle => 'Person';

  @override
  String get personNames => 'Names';

  @override
  String get personBaseName => 'Registry name';

  @override
  String get personLatin => 'Latin';

  @override
  String get personBirthDate => 'Date of birth';

  @override
  String get personSex => 'Sex';

  @override
  String get sexMale => 'm';

  @override
  String get sexFemale => 'f';

  @override
  String get personCountry => 'Country';

  @override
  String get personOwner => 'Account';

  @override
  String get personNoOwner => 'No account linked';

  @override
  String get personCreated => 'In the registry since';

  @override
  String get personManagers => 'Managers';

  @override
  String get personMergedInto => 'Merged into';

  @override
  String get personMergedFrom => 'Duplicates merged into this record';

  @override
  String get personRequests => 'Requests';

  @override
  String get personMerge => 'Merge into another record…';

  @override
  String get personUnmerge => 'Undo the merge';

  @override
  String get mergePickTitle => 'Which record stays?';

  @override
  String mergePickHint(String number) {
    return '$number will be merged into the record you choose; that record keeps its number.';
  }

  @override
  String mergeConfirmTitle(String from, String into) {
    return 'Merge $from into $into?';
  }

  @override
  String mergeConfirmMessage(String from, String into) {
    return '$from disappears from search and public pages; $into keeps its number and results. You can undo this.';
  }

  @override
  String get mergeConfirm => 'Merge';

  @override
  String get mergedToast => 'Records merged';

  @override
  String unmergeConfirmTitle(String number) {
    return 'Undo the merge of $number?';
  }

  @override
  String get unmergeConfirmMessage =>
      'The record becomes separate again and returns to search.';

  @override
  String get unmergedToast => 'Merge undone';

  @override
  String get opErrorNetwork => 'No connection to the server. Try again.';

  @override
  String get opErrorNotAuthorized => 'Only a platform operator can do this.';

  @override
  String get opErrorUnknownPerson => 'This person is not in the registry.';

  @override
  String get opErrorUnknownRequest => 'This request no longer exists.';

  @override
  String get opErrorRequestNotPending =>
      'This request has already been resolved.';

  @override
  String get opErrorProfileConflict =>
      'The profile already has an owner, or the requester already has a profile.';

  @override
  String get opErrorMergeInvalid => 'Choose a different record.';

  @override
  String get opErrorMergeSourceMerged =>
      'This record is already merged. Undo that merge first.';

  @override
  String get opErrorMergeTargetMerged =>
      'The chosen record is itself merged. Choose the record it was merged into.';

  @override
  String get opErrorMergeAnonymized => 'Anonymized records cannot be merged.';

  @override
  String get opErrorNotMerged => 'This record is not merged.';

  @override
  String get opErrorUnknown => 'Something went wrong. Try again.';

  @override
  String get navLists => 'Lists';

  @override
  String get back => 'Back';

  @override
  String get listsTitle => 'Participant lists';

  @override
  String get listsIntro =>
      'An organizer\'s participant list (Excel) becomes Nysana IDs: everyone gets a profile, and a QR card for accreditation with which the archer takes the profile by signing in with Google.';

  @override
  String get listsUpload => 'Upload a list';

  @override
  String get listsTemplate => 'Excel template';

  @override
  String get listsTemplateFile => 'Nysana participants template.xlsx';

  @override
  String get listsEmpty => 'No lists yet';

  @override
  String listsCounts(int rows, int claimed) {
    return '$rows people · $claimed signed in';
  }

  @override
  String get importTitle => 'Upload a list';

  @override
  String get importHowTo =>
      'A sheet with columns: family name, given name, patronymic (or one «Full name» column), date or year of birth, sex, region, team, consent to publish the name (yes/no, may be empty: it can be recorded at accreditation). Headers in Kazakh, Russian or English, in any order. .xlsx or .csv.';

  @override
  String get importPick => 'Choose a file';

  @override
  String get importPickAnother => 'Another file';

  @override
  String get importNoBirthColumn =>
      'No birth date column: without it children cannot be told from adults, so every row is held back.';

  @override
  String importSummary(int total, int valid, int invalid) {
    return 'Rows: $total · ready: $valid · with errors: $invalid';
  }

  @override
  String get importInvalidHint =>
      'Rows with errors are not uploaded. Fix them in the file and upload them later as a separate list.';

  @override
  String rowNo(int row) {
    return 'row $row';
  }

  @override
  String get importListTitle => 'List name';

  @override
  String get importListTitleHint =>
      'e.g. Championship of Kazakhstan, January 2027';

  @override
  String importMatch(int count) {
    return 'Compare $count rows with the registry';
  }

  @override
  String importMatched(int similar, int fresh) {
    return 'Look-alikes in the registry: $similar rows. New people: $fresh.';
  }

  @override
  String get importNew => 'new profile';

  @override
  String get importSame => 'Same person:';

  @override
  String get importYearMatch => 'same birth year';

  @override
  String get importNewAnyway => 'A different person: new profile';

  @override
  String importUnresolved(int count) {
    return 'Choose for $count rows: same person or new profile.';
  }

  @override
  String importCreate(int count) {
    return 'Create IDs and codes ($count)';
  }

  @override
  String get sheetFileUnsupported =>
      'Only .xlsx and .csv files. Save an old .xls as .xlsx in Excel.';

  @override
  String get sheetFileUnreadable =>
      'The file could not be read. Open it in Excel and save it again.';

  @override
  String get sheetFileNoHeader =>
      'No header row with names found. Check the column titles or use the template.';

  @override
  String get issueMissingName => 'no family and given name';

  @override
  String get issueMissingBirth => 'no date of birth';

  @override
  String get issueBadBirth => 'date of birth not understood';

  @override
  String get issueBadSex => 'sex not understood';

  @override
  String get issueBadConsent => 'consent: write yes or no';

  @override
  String get issueDuplicateInFile => 'twice in the file';

  @override
  String listStats(int rows, int claimed, int consented) {
    return '$rows people · signed in $claimed · consent $consented';
  }

  @override
  String listQrSheet(int count) {
    return 'QR sheet, PDF ($count cards)';
  }

  @override
  String get listCsv => 'CSV with Nysana IDs';

  @override
  String get listNoPublicUrl =>
      'The QR sheet needs the archers\' app address: build the console with NYSANA_PUBLIC_URL.';

  @override
  String get listRowNew => 'New ID';

  @override
  String get listRowLinked => 'From the registry';

  @override
  String get listRowClaimed => 'Profile taken';

  @override
  String get listRowManaged => 'Taken by a parent or coach';

  @override
  String listRowCode(String code) {
    return 'Code $code';
  }

  @override
  String get listConsentGranted => 'Name: published';

  @override
  String get listConsentRefused => 'Name: hidden (refused)';

  @override
  String get listConsentUnknown => 'Consent not collected';

  @override
  String get listRowActions => 'Actions';

  @override
  String get listConsentYes => 'Paper consent: yes';

  @override
  String get listConsentNo => 'Paper consent: no';

  @override
  String get listReissue => 'New code (old one stops working)';

  @override
  String get listOpenPerson => 'Open the person';

  @override
  String get csvRow => 'Row';

  @override
  String get csvName => 'Name';

  @override
  String get csvLatin => 'Latin';

  @override
  String get csvBirthYear => 'Birth year';

  @override
  String get csvRegion => 'Region';

  @override
  String get csvTeam => 'Team';

  @override
  String get csvConsent => 'Consent';

  @override
  String get opErrorListExists =>
      'This list has already been saved. Open it in «Lists».';

  @override
  String get opErrorListInvalid => 'Give the list a name.';

  @override
  String get opErrorRowsInvalid => 'A list holds 1 to 2000 people.';

  @override
  String get opErrorRowInvalid => 'The row has invalid data.';

  @override
  String get opErrorRowNamesInvalid => 'The row\'s name is incomplete.';

  @override
  String get opErrorRowPersonInvalid =>
      'The chosen registry record no longer exists or was merged. Compare again.';

  @override
  String get opErrorRowDuplicate => 'The same person is chosen for two rows.';

  @override
  String get opErrorUnknownList => 'This list does not exist.';

  @override
  String get opErrorProfileOwned =>
      'The profile is already taken: no code is needed.';

  @override
  String get opErrorHideInvalid => 'The note is at most 500 characters.';

  @override
  String get personNameSection => 'Name in results';

  @override
  String get personNameShown =>
      'Shown by the usual rules (the person\'s consent or the tournament organizer\'s basis).';

  @override
  String personNameHiddenSince(String date, String email) {
    return 'Hidden on request since $date · $email';
  }

  @override
  String personNameHiddenNote(String note) {
    return 'Note: $note';
  }

  @override
  String get personHideName => 'Hide the name';

  @override
  String get personShowName => 'Show the name';

  @override
  String hideNameTitle(String name) {
    return 'Hide the name of $name?';
  }

  @override
  String get hideNameMessage =>
      'Tables and brackets of every tournament will show «Participant No. N»; place and score stay. The personal page stops opening. Hiding beats both consent and the organizer\'s basis.';

  @override
  String get hideNameNoteLabel => 'Who asked and how (optional)';

  @override
  String get hiddenToast => 'Name hidden';

  @override
  String showNameTitle(String name) {
    return 'Show the name of $name?';
  }

  @override
  String get showNameMessage =>
      'The name will be visible by the usual rules again: the person\'s consent or the tournament organizer\'s basis. Do this only if the person asked.';

  @override
  String get shownToast => 'Name shown again';

  @override
  String get personAnonymize => 'Anonymize';

  @override
  String personAnonymizedSince(String date, String email) {
    return 'Anonymized on $date · $email';
  }

  @override
  String personAnonymizedReason(String reason) {
    return 'Reason: $reason';
  }

  @override
  String anonymizeTitle(String name) {
    return 'Anonymize $name?';
  }

  @override
  String get anonymizeMessage =>
      'This cannot be undone. Name, birth date, country, documents and QR codes are wiped. Trainings, club memberships and the app login are deleted. Tournament results stay: tables show «Participant No. N». Merged duplicates are included.';

  @override
  String get anonymizeReasonLabel =>
      'Reason: where the request came from, no name';

  @override
  String anonymizeConfirmLabel(String no) {
    return 'Type $no to confirm';
  }

  @override
  String get anonymizedToast => 'Person anonymized';

  @override
  String get opErrorAnonymizeInvalid => 'Give a reason, up to 200 characters.';

  @override
  String get opErrorAnonymizeConfirm => 'The number does not match.';

  @override
  String get opErrorAnonymizeStaff =>
      'This is platform staff: remove them from operators first.';

  @override
  String get navTournaments => 'Tournaments';

  @override
  String get tournamentsTitle => 'Tournaments';

  @override
  String get tournamentsIntro =>
      'The «Major tournament» mark gives everyone who shot in it a badge in their profile. Medals for places 1–3 come by themselves from the programs\' results.';

  @override
  String get tournamentsMajor => 'Major tournament';

  @override
  String get tournamentsEmpty => 'No tournaments yet.';

  @override
  String get tournamentsPrivate => 'private';

  @override
  String get majorOnToast => 'Marked as a major tournament';

  @override
  String get majorOffToast => 'Mark removed';

  @override
  String get opErrorUnknownTournament => 'No such tournament.';
}
