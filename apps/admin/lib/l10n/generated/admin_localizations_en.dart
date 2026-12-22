// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'admin_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AdminLocalizationsEn extends AdminLocalizations {
  AdminLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get arenaBroadcast => 'Video broadcast';

  @override
  String get arenaBroadcastHint =>
      'The link is visible only during a running public tournament. It neither starts the stream nor contains a stream key.';

  @override
  String get arenaVideoUrl => 'Public YouTube URL';

  @override
  String get arenaPermission =>
      'I confirm permission to publish the video and the required participant consents.';

  @override
  String get arenaInvalidUrl =>
      'Enter a public YouTube URL without extra parameters.';

  @override
  String get arenaSaved => 'Broadcast setting saved';

  @override
  String get arenaSaveLink => 'Save link';

  @override
  String get arenaRemoveLink => 'Remove link';

  @override
  String get arenaNoLink => 'No link configured';

  @override
  String get arenaLinkConfigured => 'Link configured';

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

  @override
  String get setupNewTitle => 'New tournament';

  @override
  String get setupNewOrg => 'Organizer';

  @override
  String get setupNewNameRu => 'Name (Russian)';

  @override
  String get setupNewNameKk => 'Name (Kazakh)';

  @override
  String get setupNewSlug => 'Link name: a-z, 0-9, dash';

  @override
  String get setupNewStarts => 'Starts (YYYY-MM-DD)';

  @override
  String get setupNewEnds => 'Ends (YYYY-MM-DD)';

  @override
  String get setupNewVenue => 'Venue';

  @override
  String get setupNewCreate => 'Create';

  @override
  String get setupNewIncomplete =>
      'Fill in a name, the link name and both dates.';

  @override
  String get setupTabPrograms => 'Programs';

  @override
  String get setupTabEntries => 'Participants';

  @override
  String get setupTabTargets => 'Targets';

  @override
  String get setupTabStaff => 'Judges';

  @override
  String get setupAddProgram => 'Add program';

  @override
  String get setupAdd => 'Add';

  @override
  String get setupSave => 'Save';

  @override
  String get setupRemove => 'Remove';

  @override
  String get setupNoPrograms => 'No programs yet. Add one from a preset.';

  @override
  String get setupStarted => 'started';

  @override
  String get setupStartedReadOnly =>
      'The qualification has started: this program can\'t be changed.';

  @override
  String setupEntriesCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count participants',
      one: '1 participant',
      zero: 'no participants',
    );
    return '$_temp0';
  }

  @override
  String get setupFromList => 'From a participant list';

  @override
  String get setupAddPerson => 'Add by Nysana ID';

  @override
  String get setupNoEntries => 'No participants yet.';

  @override
  String get setupNoLists => 'No participant lists. Load one in «Lists».';

  @override
  String setupListResult(int added, int existing, int wrongSex, int noSex) {
    return 'Added $added, already in $existing, other sex $wrongSex, no sex in the list $noSex.';
  }

  @override
  String setupPlaceInOrder(int count) {
    return 'Place in order, $count per target';
  }

  @override
  String setupTarget(int number) {
    return 'Target $number';
  }

  @override
  String get setupTargetLabel => 'Target number';

  @override
  String get setupUnplaced => 'Not placed';

  @override
  String get setupAddStaff => 'Assign a judge';

  @override
  String get setupNoStaff => 'Nobody assigned yet.';

  @override
  String setupTargets(String list) {
    return 'targets $list';
  }

  @override
  String get setupTargetsLabel => 'Targets of this judge';

  @override
  String get setupPlaceFirst => 'Place the participants on targets first.';

  @override
  String get setupFindPerson => 'Find a person';

  @override
  String get setupFindPersonHint => 'Nysana ID or name';

  @override
  String get setupNobodyFound => 'Nobody found.';

  @override
  String get setupCategoryMen => 'Men';

  @override
  String get setupCategoryWomen => 'Women';

  @override
  String get setupRoleDirector => 'Director';

  @override
  String get setupRoleHeadJudge => 'Head judge';

  @override
  String get setupRoleJudge => 'Judge';

  @override
  String get setupRoleSecretary => 'Secretary';

  @override
  String get setupStatusDraft => 'draft';

  @override
  String get setupStatusEntriesOpen => 'entries open';

  @override
  String get setupStatusRunning => 'running';

  @override
  String get setupStatusClosed => 'closed';

  @override
  String get setupStatusArchived => 'archived';

  @override
  String get opErrorSlugTaken => 'This link name is taken.';

  @override
  String get opErrorBadSlug => 'Link name: 3–64 characters a-z, 0-9, dash.';

  @override
  String get opErrorBadDates => 'The end is before the start.';

  @override
  String get opErrorBadProgram => 'This preset can\'t make a program.';

  @override
  String get opErrorProgramExists =>
      'This program is already in the tournament.';

  @override
  String get opErrorHasEntries =>
      'The program has participants: remove them first.';

  @override
  String get opErrorEntryExists => 'This person is already in the program.';

  @override
  String get opErrorAlreadyStarted =>
      'The qualification has started: nothing can be changed.';

  @override
  String get opErrorBadTargets => 'Wrong target or position.';

  @override
  String get opErrorBadRole => 'Unknown role.';

  @override
  String get opErrorJudgeScopeRequired =>
      'A judge needs a program and targets.';

  @override
  String get opErrorNotFound => 'Not found: maybe it was already removed.';

  @override
  String get navConsole => 'Console';

  @override
  String get consoleTitle => 'Head judge console';

  @override
  String get consoleIntro =>
      'Qualification of a programme step by step: rules, start, entry, closing, check, certification, publication. Each step is a journal event signed by you.';

  @override
  String get consoleEmpty => 'You have no tournament with a console role.';

  @override
  String get consoleReadOnly => 'view only';

  @override
  String get consoleQualification => 'qualification';

  @override
  String get consolePublished => 'Results published';

  @override
  String get consoleStepRules => 'Rules';

  @override
  String get consoleStepStart => 'Start';

  @override
  String get consoleStepClose => 'Close entry';

  @override
  String get consoleStepValidate => 'Check';

  @override
  String get consoleStepCertify => 'Certify';

  @override
  String get consoleStepPublish => 'Publish';

  @override
  String get consoleHintRules =>
      'The worker has checked the programme\'s rules; the technical delegate approves them. After that they can\'t be changed.';

  @override
  String get consoleHintStart =>
      'Start fixes who shoots and on which target. Judges can enter ends after that.';

  @override
  String get consoleHintClose =>
      'Judges are entering ends. Close entry when every archer has all ends submitted.';

  @override
  String get consoleHintValidate =>
      'Entry is closed. Check the table and the worker\'s flags, then mark the stage as checked.';

  @override
  String get consoleHintCertify =>
      'Certification makes the results official. After it the results only change through revocation.';

  @override
  String get consoleHintPublish =>
      'Publication shows the certified results on the public tournament page.';

  @override
  String get consoleHintDone => 'The qualification is complete.';

  @override
  String get consoleActionRules => 'Approve rules';

  @override
  String get consoleActionStart => 'Start qualification';

  @override
  String get consoleActionClose => 'Close entry';

  @override
  String get consoleActionValidate => 'Mark as checked';

  @override
  String get consoleActionCertify => 'Certify results';

  @override
  String get consoleActionPublish => 'Publish results';

  @override
  String get consoleConfirmPlain =>
      'This is recorded in the journal with your signature.';

  @override
  String get consoleConfirmStart =>
      'Places are fixed as in the table. Changing them later is a separate decision.';

  @override
  String get consoleConfirmClose =>
      'Judges can no longer enter ends in this stage.';

  @override
  String get consoleConfirmCertify => 'The results become official.';

  @override
  String get consoleConfirmPublish =>
      'Everyone will see the results on the tournament page.';

  @override
  String consoleSent(String step) {
    return 'Done: $step';
  }

  @override
  String get consoleQuarantined =>
      'The server put the decision in quarantine: it waits for a review.';

  @override
  String consoleOnlyRole(String role) {
    return 'This step is done by: $role';
  }

  @override
  String get consoleBlockRulesNotChecked =>
      'The worker hasn\'t checked the rules yet. Is it running?';

  @override
  String get consoleBlockRulesInvalid =>
      'The worker found errors in the rules: fix the programme in the constructor.';

  @override
  String get consoleBlockNoEntries => 'No participants in the programme.';

  @override
  String get consoleBlockUnplaced =>
      'Place everyone on targets first (constructor, «Targets»).';

  @override
  String get consoleReasonNotAuthorized =>
      'Refused: you have no right for this step.';

  @override
  String get consoleReasonRulesNotApproved =>
      'Refused: the rules are not approved yet.';

  @override
  String get consoleReasonPreviousStage =>
      'Refused: the previous stage is not certified.';

  @override
  String get consoleReasonSnapshot =>
      'Refused: the list of places is wrong (someone twice or on a taken place).';

  @override
  String get consoleReasonAlreadyStarted => 'The stage has already started.';

  @override
  String get consoleReasonNotOpen => 'Refused: the stage is no longer open.';

  @override
  String get consoleReasonStale =>
      'Refused: the worker hasn\'t caught up yet. Try again in a minute.';

  @override
  String consoleReasonOther(String reason) {
    return 'Refused by the server: $reason';
  }

  @override
  String get consoleWorkerNotYet =>
      'The worker hasn\'t processed this stage yet: totals and places appear after it does.';

  @override
  String consoleWorkerError(String error) {
    return 'Worker error: $error';
  }

  @override
  String get consoleFlagTie => 'Tie on the qualification line: draw lots.';

  @override
  String consoleFlagOther(String flag) {
    return 'Worker flag: $flag';
  }

  @override
  String consoleQuarantineCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count events in quarantine',
      one: '1 event in quarantine',
    );
    return '$_temp0';
  }

  @override
  String get consoleColTarget => 'Target';

  @override
  String get consoleColArcher => 'Archer';

  @override
  String get consoleColEnds => 'Ends submitted/entered';

  @override
  String get consoleColTotal => 'Total';

  @override
  String get consoleColRank => 'Place';

  @override
  String get setupRoleTechnicalDelegate => 'Technical delegate';

  @override
  String get consoleRoleChiefSecretary => 'Chief secretary';

  @override
  String get consoleDrawLots => 'Draw lots';

  @override
  String get consoleLotsDrawn =>
      'Lots drawn: the worker will update the places.';

  @override
  String get consoleReasonProtestWindow =>
      'Refused: the protest window is still open.';

  @override
  String consoleProtestWindow(String time) {
    return 'The protest window is open until $time: the check is possible after it.';
  }

  @override
  String get consoleBracket => 'Bracket';

  @override
  String get bracketStepStart => 'Build the bracket';

  @override
  String get bracketHintStart =>
      'The bracket is built from the qualification seeds and started at once. After that judges enter matches.';

  @override
  String get bracketHintClose =>
      'Judges enter matches. Close entry when every match is finished.';

  @override
  String bracketConfirmStart(int size) {
    return 'Build a bracket of $size places from the qualification seeds and start it? It can\'t be rebuilt.';
  }

  @override
  String get bracketBlockQualification => 'First certify the qualification.';

  @override
  String get bracketBlockSeeds =>
      'The worker hasn\'t seeded the archers yet. Is it running?';

  @override
  String bracketBlockOpen(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count matches are not finished yet.',
      one: '1 match is not finished yet.',
    );
    return '$_temp0';
  }

  @override
  String get bracketFinal => 'Final';

  @override
  String get bracketThird => 'Third place';

  @override
  String bracketRoundOf(int n) {
    return '1/$n';
  }

  @override
  String get bracketNoMatches => 'No match with two archers yet.';

  @override
  String get bracketStatusPending => 'waiting';

  @override
  String get bracketStatusInProgress => 'in progress';

  @override
  String get bracketStatusDecided => 'finished';

  @override
  String get bracketStatusVoid => 'empty';

  @override
  String get bracketByShootoff => 'shoot-off';

  @override
  String get bracketByJudged => 'closest to centre';

  @override
  String get bracketJudgedHint =>
      'Level after the rounds. When the shoot-off arrows are also level, pick who is closest to centre:';

  @override
  String bracketJudgedConfirm(String name) {
    return '$name wins the match: closest to centre. Record it?';
  }

  @override
  String get bracketJudgedDone => 'The decision is recorded.';

  @override
  String get bracketComplete => 'Finish the match';

  @override
  String bracketCompleteConfirm(String a, String b) {
    return 'Finish the match $a — $b? After that only a correction changes it.';
  }

  @override
  String get bracketCompleteDone => 'The match is finished.';

  @override
  String get setupWholeProgram => 'whole programme (bracket)';

  @override
  String get setupTargetsNone =>
      'No target chosen: the judge works the whole programme and picks bracket matches.';

  @override
  String get consoleQueue => 'Disputed';

  @override
  String get queueQuarantine => 'Quarantine';

  @override
  String get queueConflicts => 'Different values';

  @override
  String queueEnd(int n) {
    return 'end $n';
  }

  @override
  String queueRound(int n) {
    return 'round $n';
  }

  @override
  String queueShootoff(int n) {
    return 'shoot-off $n';
  }

  @override
  String queueBy(String name) {
    return 'by $name';
  }

  @override
  String get queueReasonOutsideAssignment => 'outside the judge\'s assignment';

  @override
  String get queueReasonAuthority =>
      'a change after confirmation needs grounds';

  @override
  String get queueReasonDevice => 'from a revoked phone';

  @override
  String get queueAccept => 'Accept';

  @override
  String get queueReject => 'Reject';

  @override
  String get queueAcceptConfirm => 'Accept the event? It goes into the score.';

  @override
  String get queueRejectConfirm =>
      'Reject the event? It stays out of the score.';

  @override
  String get queueResolved => 'The decision is recorded.';

  @override
  String queueTake(String value) {
    return 'Take $value';
  }

  @override
  String get queueOther => 'Other value';

  @override
  String queueCorrectConfirm(String value, String name, String what) {
    return 'Record $value for $name, $what?';
  }

  @override
  String get queueCorrect => 'Record';

  @override
  String get queueCorrected => 'Corrected.';

  @override
  String get queueValueLabel => 'Value';

  @override
  String get queueInvalid => 'value not allowed';

  @override
  String get queueOnlyHeadJudge => 'Only the head judge decides.';

  @override
  String get setupLeagueTop => 'Top league';

  @override
  String setupLeagueLetter(String letter) {
    return 'League $letter';
  }

  @override
  String get consoleLeague => 'League';

  @override
  String get leagueStepStart => 'Start the league';

  @override
  String get leagueHintStart =>
      'The round robin is drawn up from the archers in list order: who meets whom in each tour and on which target. Then judges enter the matches.';

  @override
  String get leagueHintClose =>
      'Judges enter the matches. Close scoring when every match is finished.';

  @override
  String leagueConfirmStart(int count, int matches) {
    return 'Start a league of $count archers, $matches matches? The schedule can\'t be redrawn.';
  }

  @override
  String get leagueBlockRules => 'First approve the rules.';

  @override
  String get leagueBlockFew => 'A league needs at least two archers.';

  @override
  String leagueTour(int n) {
    return 'Tour $n';
  }

  @override
  String leagueTarget(int n) {
    return 'target $n';
  }

  @override
  String get leagueTable => 'Table';

  @override
  String get leagueColPoints => 'Pts';

  @override
  String get leagueColSets => 'Sets';

  @override
  String get leagueColHits => 'Hits';

  @override
  String get leagueColWdl => 'W-D-L';

  @override
  String get leagueStatusDraw => 'draw';

  @override
  String get leagueStatusUnconfirmed => 'to confirm';

  @override
  String get navPilot => 'Pilot';

  @override
  String get pilotTitle => 'Pilot';

  @override
  String get pilotIntro =>
      'What the pilot\'s archers report, what crashes in the app and how many people use it each week. Look through it once a day.';

  @override
  String get pilotTabOpen => 'New';

  @override
  String get pilotTabResolved => 'Resolved';

  @override
  String get pilotTabErrors => 'Crashes';

  @override
  String get pilotTabWeekly => 'By week';

  @override
  String get pilotOpenEmpty => 'No new reports';

  @override
  String get pilotResolvedEmpty => 'Nothing resolved yet';

  @override
  String get pilotGuest => 'guest';

  @override
  String pilotFromScreen(String screen) {
    return 'from $screen';
  }

  @override
  String get pilotOpenPerson => 'Person';

  @override
  String get pilotResolve => 'Resolved';

  @override
  String get pilotReopen => 'Back to new';

  @override
  String get pilotShowShot => 'Show the screenshot';

  @override
  String get pilotErrorsEmpty => 'No crashes in the last 7 days';

  @override
  String get pilotErrorsIntro =>
      'The last 7 days, the same error grouped, most frequent first. Records are kept for 90 days.';

  @override
  String pilotErrorInstalls(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'on $count phones',
      one: 'on 1 phone',
    );
    return '$_temp0';
  }

  @override
  String pilotErrorLast(String when) {
    return 'last $when';
  }

  @override
  String get pilotWeeklyEmpty => 'No data yet';

  @override
  String get pilotWeeklyIntro =>
      'The anonymous counter: phones (installs), no names. Week is Monday to Sunday, Kazakhstan time.';

  @override
  String pilotWeekOf(String date) {
    return 'Week of $date';
  }

  @override
  String pilotWeekActive(int active, int trained) {
    return 'Opened the app: $active · recorded a training: $trained';
  }

  @override
  String get pilotBackTitle => 'Do they come back';

  @override
  String get pilotBackIntro =>
      'Phones by the week of their first open: how many opened the app and recorded a training 1, 2 and 4 weeks later. A shared board counts only for the phone that kept it.';

  @override
  String pilotBackCohort(String date, int size) {
    return 'First opened in the week of $date · phones: $size';
  }

  @override
  String pilotBackLine(int weeks, int active, int trained) {
    return 'After $weeks wk: opened $active, recorded a training $trained';
  }

  @override
  String pilotBackEarly(int weeks) {
    return 'After $weeks wk: too early';
  }

  @override
  String get pilotTopScreens => 'Most opened screens';

  @override
  String pilotScreenLine(int installs, int views) {
    return '$installs phones, $views views';
  }

  @override
  String get pilotTabOpenRound => 'Open round';

  @override
  String get pilotTabSeasons => 'Round seasons';

  @override
  String get orIntro =>
      'All attempts of the week. The first attempt on a finished board with at least three club members with full 5 ends counts. «Remove» — on a complaint.';

  @override
  String orWeekOf(String from, String to) {
    return 'Week $from – $to';
  }

  @override
  String get orPrev => 'Previous week';

  @override
  String get orNext => 'Next week';

  @override
  String get orEmpty => 'No attempts this week';

  @override
  String get orCounted => 'Counted';

  @override
  String orReason(String code) {
    String _temp0 = intl.Intl.selectLogic(code, {
      'not_finished': 'Board not finished',
      'not_full': 'Not all 5 ends',
      'few_witnesses': 'Fewer than three witnesses',
      'excluded': 'Removed by the operator',
      'no_sex': 'Sex not set',
      'later_attempt': 'Not the first attempt of the week',
      'disowned': 'Said it was not them',
      'other': 'Not counted',
    });
    return '$_temp0';
  }

  @override
  String orSex(String sex) {
    String _temp0 = intl.Intl.selectLogic(sex, {
      'm': 'men',
      'f': 'women',
      'other': 'no sex',
    });
    return '$_temp0';
  }

  @override
  String orHits(int hits) {
    return '$hits of 25';
  }

  @override
  String get orExclude => 'Remove';

  @override
  String get orRestore => 'Bring back';

  @override
  String get orExcludeTitle => 'Remove the result';

  @override
  String get orExcludeReason => 'Reason (operators see it)';

  @override
  String orError(String code) {
    return 'Failed: $code';
  }

  @override
  String get seasonsIntro =>
      'Season dates follow the federation calendar. The season table sums an archer\'s best weeks; set how many here. Seasons don\'t overlap.';

  @override
  String get seasonsEmpty => 'No seasons yet';

  @override
  String get seasonAdd => 'Add a season';

  @override
  String get seasonName => 'Name';

  @override
  String get seasonStarts => 'Start (YYYY-MM-DD)';

  @override
  String get seasonEnds => 'End (YYYY-MM-DD)';

  @override
  String get seasonBest => 'Best weeks that count';

  @override
  String get seasonSave => 'Save';

  @override
  String get seasonDelete => 'Delete';

  @override
  String seasonLine(String from, String to, int best) {
    return '$from – $to · best weeks: $best';
  }

  @override
  String seasonError(String code) {
    String _temp0 = intl.Intl.selectLogic(code, {
      'season_overlap': 'The season overlaps another',
      'season_invalid': 'Check the dates and the number of weeks',
      'other': 'Couldn\'t save',
    });
    return '$_temp0';
  }

  @override
  String get navLessons => 'Lessons';

  @override
  String get lessonsTitle => 'Lessons';

  @override
  String get lessonsIntro =>
      'Video lessons for the app. The video itself lives on YouTube, Instagram or TikTok; here is only its link in Kazakh and/or Russian. A hidden lesson is not shown in the app. «Opened» is how many times the lesson was opened in 30 days (anonymous).';

  @override
  String get lessonsEmpty => 'No lessons yet';

  @override
  String get lessonAdd => 'Add a lesson';

  @override
  String get lessonEdit => 'Lesson';

  @override
  String get lessonTopicLabel => 'Topic';

  @override
  String lessonTopic(String topic) {
    String _temp0 = intl.Intl.selectLogic(topic, {
      'beginner': 'For beginners',
      'technique': 'Technique',
      'gear': 'Gear',
      'rules': 'Discipline rules',
      'other': 'Other',
    });
    return '$_temp0';
  }

  @override
  String get lessonTitleKk => 'Title in Kazakh';

  @override
  String get lessonTitleRu => 'Title in Russian';

  @override
  String get lessonDescriptionKk => 'Description in Kazakh';

  @override
  String get lessonDescriptionRu => 'Description in Russian';

  @override
  String get lessonUrlKk => 'Video link in Kazakh';

  @override
  String get lessonUrlRu => 'Video link in Russian';

  @override
  String get lessonUrlHint =>
      'At least one link: https://youtu.be/…, youtube.com, instagram.com or tiktok.com';

  @override
  String get lessonMinutesLabel => 'Length, minutes (optional)';

  @override
  String get lessonShownInApp => 'Show in the app';

  @override
  String get lessonSave => 'Save';

  @override
  String get lessonDelete => 'Delete';

  @override
  String get lessonDeleteConfirm => 'Delete the lesson?';

  @override
  String get lessonUp => 'Up';

  @override
  String get lessonDown => 'Down';

  @override
  String get lessonShown => 'Shown';

  @override
  String get lessonHidden => 'Hidden';

  @override
  String get lessonHasKk => 'kk';

  @override
  String get lessonHasRu => 'ru';

  @override
  String lessonMinutes(int count) {
    return '$count min';
  }

  @override
  String lessonOpens(int count) {
    return 'Opened: $count';
  }

  @override
  String lessonError(String code) {
    String _temp0 = intl.Intl.selectLogic(code, {
      'lesson_url':
          'Link: https only, YouTube, Instagram or TikTok, at least one',
      'lesson_invalid':
          'A topic and a title in at least one language are needed; length 1–600 minutes',
      'unknown_lesson': 'The lesson is gone',
      'not_authorized': 'No operator rights',
      'other': 'Failed, check the connection',
    });
    return '$_temp0';
  }

  @override
  String get tournamentsVote => 'Who will win? voting';

  @override
  String get tournamentsVoteAll => 'All rounds';

  @override
  String get tournamentsVoteFrom1 => 'Final only';

  @override
  String get tournamentsVoteFrom2 => 'From the semifinal';

  @override
  String get tournamentsVoteFrom3 => 'From the quarterfinal';

  @override
  String get tournamentsVoteFrom4 => 'From 1/8';

  @override
  String get tournamentsVoteFrom5 => 'From 1/16';

  @override
  String get voteSavedToast => 'Voting round saved';

  @override
  String get setupTabMedia => 'Media';

  @override
  String get mediaIntro =>
      'Moments for the mobilographer and ready video titles, built from the scores entered in Nysana.';

  @override
  String get mediaPrivate =>
      'The tournament is not public yet: moments appear when spectators can see it.';

  @override
  String get mediaReload => 'Refresh';

  @override
  String get mediaAllDays => 'All days';

  @override
  String get mediaPerfectRounds => 'Perfect rounds';

  @override
  String get mediaCopyList => 'Copy the list';

  @override
  String get mediaCsv => 'Download CSV';

  @override
  String get mediaNoMoments => 'No moments yet';

  @override
  String get mediaVideoTitle => 'Title for YouTube';

  @override
  String mediaLanguage(String lang) {
    String _temp0 = intl.Intl.selectLogic(lang, {
      'kk': 'Kazakh',
      'ru': 'Russian',
      'other': '$lang',
    });
    return '$_temp0';
  }

  @override
  String get mediaNameHidden =>
      'A name is hidden: no public title for this match.';

  @override
  String get mediaCopyTitle => 'Copy title';

  @override
  String get mediaCopyDescription => 'Copy description';

  @override
  String get mediaClose => 'Close';

  @override
  String get mediaCopied => 'Copied';

  @override
  String get mediaPlates => 'Scoreboard for editing and OBS';

  @override
  String get mediaPlatesIntro =>
      'The archive has 1920×1080 pictures with a transparent background, one after each round: lay them over the video when editing. The OBS link is the same plate live (Browser source, 1920×1080).';

  @override
  String get mediaPlatesAll => 'All matches';

  @override
  String get mediaPlatesNone => 'No matches from the semifinals yet';

  @override
  String get mediaPlatesDownload => 'Download plates (ZIP)';

  @override
  String get mediaPlatesObs => 'Copy the OBS link';

  @override
  String get opErrorPrizePoolEmpty =>
      'Nobody left to draw: everyone with a claimed profile has already won.';

  @override
  String get opErrorInvalidPrize =>
      'Enter the prize name (up to 100 characters).';

  @override
  String get setupTabPrizes => 'Prize draw';

  @override
  String get prizeIntro =>
      'Archers of the tournament who claimed their Nysana profile (signed in by QR) take part. The server picks the winner and records it. A winner does not take part again.';

  @override
  String get prizeWholeTournament => 'Whole tournament';

  @override
  String prizePool(int eligible, int participants, int owned) {
    return 'In the drum: $eligible. Athletes $participants, with a profile $owned.';
  }

  @override
  String get prizeName => 'Prize';

  @override
  String get prizeDraw => 'Draw';

  @override
  String get prizeHistory => 'Drawn';

  @override
  String get prizeNone => 'Nothing drawn yet';

  @override
  String get prizeShow => 'On screen';

  @override
  String get prizeNotHanded => 'Not handed';

  @override
  String get prizeNotHandedConfirm =>
      'Mark as not handed? This person stays out of the drum; the prize can be drawn again.';

  @override
  String get prizeCancel => 'Cancel';

  @override
  String get prizeWinner => 'Winner';

  @override
  String get prizeClose => 'Close';

  @override
  String get protocolTitle => 'Final results protocol';

  @override
  String get protocolHint =>
      'Export is available after all stages of the public programme are published.';

  @override
  String get protocolUnavailable =>
      'Published protocol is not available yet. Check stages, visibility and final places.';

  @override
  String get protocolHtml => 'Protocol · print / PDF';

  @override
  String get protocolCsv => 'Download CSV';

  @override
  String get protocolDownloaded => 'File handed to browser';

  @override
  String get protocolExportFailed => 'Could not prepare the protocol';

  @override
  String get protocolNote => 'Note';

  @override
  String get protocolDisclaimer =>
      'Export of Nysana Live published results. Not an electronic signature or a substitute for the organiser’s signed protocol.';

  @override
  String get protocolSnapshot => 'Data snapshot (UTC)';

  @override
  String get protocolBib => 'Bib';

  @override
  String get protocolDelegation => 'Delegation';

  @override
  String get protocolCountry => 'Country';

  @override
  String get protocolHidden => 'Participant';

  @override
  String get protocolAggregate => 'Aggregate';

  @override
  String get protocolFinal => 'Final places';

  @override
  String get protocolStage => 'Stage';

  @override
  String get protocolTournament => 'Tournament';

  @override
  String get protocolProgram => 'Programme';

  @override
  String get protocolStatus => 'Entry status';

  @override
  String get protocolActive => 'Active';

  @override
  String get protocolWithdrawn => 'Withdrawn';

  @override
  String get protocolDns => 'DNS';

  @override
  String get protocolDsq => 'DSQ';
}
