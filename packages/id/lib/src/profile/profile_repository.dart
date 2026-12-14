import '../registry/registry_error.dart';
import '../registry/registry_types.dart';
import '../session.dart';
import 'claim_types.dart';
import 'profile_types.dart';

/// Profiles after sign-in (plan of stage 1, tasks 6–7): edit one's own
/// profile or a ward's, publish it, create a profile for someone else, and
/// read anyone's public page.
///
/// [SupabaseProfileRepository] is the real one;
/// `package:nysana_id/testing.dart` has `FakeProfileRepository`. Commands
/// never throw: they return a [RegistryResult] with a [RegistryError], and
/// raw SDK text never reaches it. After a successful change, call
/// `IdRepository.refresh` so the session shows it.
abstract interface class ProfileRepository {
  /// The public page of [nysanaNo] (`person_public`), or null when there is
  /// none: no such number, a merged or anonymised record, or the person has
  /// not published it. Works for a guest.
  Future<RegistryResult<PublicPerson?>> publicPerson(int nysanaNo);

  /// The full record of [personId] (`person_full`): one's own profile or a
  /// ward's. [RegistryError.notAuthorized] for anyone else's.
  Future<RegistryResult<Profile>> person(String personId);

  /// Changes [personId] (`update_person`): its own profile, a ward, or any
  /// one for an operator. A null argument leaves that field as it is;
  /// [names] changes only the forms it names. Making an adult a child by
  /// the birth date needs [guardianConsent].
  Future<RegistryResult<void>> updatePerson(
    String personId, {
    NamesPatch? names,
    DateTime? birthDate,
    PersonSex? sex,
    String? country,
    bool guardianConsent = false,
  });

  /// Turns the public page of [personId] on or off
  /// (`set_publication_consent`).
  Future<RegistryResult<void>> setPublic(String personId, bool published);

  /// A one-time code (`ABCDE-FGHJK`) with which a ward who is now an adult
  /// takes [personId] as their own profile (`manager_issue_handover_code`);
  /// the managers' access ends when it is used. Replaces any unused code.
  /// Under 18 — [RegistryError.minorRequiresGuardian].
  Future<RegistryResult<String>> issueHandoverCode(String personId);

  /// A profile for someone who cannot make one themselves
  /// (`create_managed_person`); the caller becomes its manager. A child's
  /// profile ([isMinor], or under 18 by [birthDate]) needs
  /// [guardianConsent]. [CandidatesFound] only when [confirmNew] is false
  /// and similar records exist.
  Future<RegistryResult<RegisterOutcome>> createManagedPerson({
    required PersonNamesInput names,
    DateTime? birthDate,
    PersonSex? sex,
    String? country,
    required WardRelation relation,
    bool isMinor = false,
    bool guardianConsent = false,
    required bool confirmNew,
  });

  /// The profile a claim code from the accreditation sheet leads to
  /// (`claim_code_preview`), with its name in [locale]. Signed in only.
  Future<RegistryResult<ClaimPreview>> claimPreview(
    String code, {
    required String locale,
  });

  /// Takes the profile of a claim code (`claim_profile_with_code`):
  /// [ClaimAs.self] makes it the account's own, a parent or coach manages a
  /// child's. Returns the person id.
  Future<RegistryResult<String>> claimWithCode(String code, ClaimAs as);
}
