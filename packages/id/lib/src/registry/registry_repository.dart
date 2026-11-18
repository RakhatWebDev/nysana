import '../session.dart';
import 'registry_error.dart';
import 'registry_types.dart';

/// The Nysana ID registry for the signed-in person (platform spec §3.2):
/// find oneself, register oneself, ask for an ownerless record.
///
/// [SupabaseRegistryRepository] is the real one;
/// `package:nysana_id/testing.dart` has `FakeRegistryRepository` for widget
/// tests. Commands never throw: they return a [RegistryResult], and raw SDK
/// text never reaches it. Without a signed-in user every call is
/// [RegistryError.notAuthorized] and sends nothing.
///
/// `languageCode` is the UI language (kk, ru, en). [findCandidates] and
/// [registerSelf] first write it to the caller's `app_user.locale`, which
/// the server's candidate names are built in, but only when it differs from
/// the last value written for the signed-in user. A failed write is that
/// call's failure, and the call itself is not made.
abstract interface class RegistryRepository {
  /// Records that may be the person (`find_person_candidates`): a match on
  /// family and given name in any stored form, at most 10, ordered by
  /// number. A search sends one form (family and given). [birthYear]
  /// narrows adults' records; children's records are not narrowed and show
  /// no year or country.
  Future<RegistryResult<List<PersonCandidate>>> findCandidates(
    PersonNamesInput names, {
    int? birthYear,
    required String languageCode,
  });

  /// The person's own profile (`register_self`). [CandidatesFound] only when
  /// [confirmNew] is false and the server found similar records; otherwise
  /// [Registered], after which `IdRepository.refresh` shows the profile.
  ///
  /// Only [birthDate]'s year, month and day are sent (`YYYY-MM-DD`): pass
  /// `DateTime(y, m, d)` built from the field's parts. [country] is an ISO
  /// alpha-2 code. Under 18 is [RegistryError.minorRequiresGuardian]
  /// (`isMinorToday` is the same rule on the device).
  Future<RegistryResult<RegisterOutcome>> registerSelf({
    required PersonNamesInput names,
    required DateTime birthDate,
    required PersonSex sex,
    required String country,
    required bool confirmNew,
    required String languageCode,
  });

  /// Asks a platform administrator for the ownerless record [personId]
  /// («Это я», `request_profile`). The value is the request's id; the
  /// pending request then shows as `ProfileNone.pendingClaim` after
  /// `IdRepository.refresh`. [note] is trimmed; a blank one is not sent.
  /// Writes no locale.
  Future<RegistryResult<String>> requestProfile(
    String personId, {
    String? note,
  });

  /// Writes [languageCode] to the caller's `app_user.locale`, always.
  Future<RegistryResult<void>> setLocale(String languageCode);
}
