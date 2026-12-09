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
  String get sexMale => 'male';

  @override
  String get sexFemale => 'female';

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
}
