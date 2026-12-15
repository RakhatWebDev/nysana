import 'dart:convert';

import '../profile/claim_types.dart';
import '../profile/profile_repository.dart';
import '../profile/profile_types.dart';
import '../registry/registry_error.dart';
import '../registry/registry_types.dart';
import '../session.dart';

/// An in-memory [ProfileRepository] for app widget tests: put people in
/// [publicPeople] and [people], set the `on…` handlers to script the
/// commands, and read [calls].
final class FakeProfileRepository implements ProfileRepository {
  FakeProfileRepository();

  /// The commands called, in order: `publicPerson(10001)`, `person(p1)`,
  /// `updatePerson(p1, names: {"ru":{…}}, birthDate: 1990-05-01, sex: male,
  /// country: KZ, guardianConsent: false)` (only the arguments given),
  /// `setPublic(p1, true)`, `createManagedPerson(names json, relation:
  /// parent, isMinor: true, guardianConsent: true, confirmNew: false)`.
  final List<String> calls = [];

  /// `person_public` by number. A number not here reads as no page.
  final Map<int, PublicPerson> publicPeople = {};

  /// `person_full` by person id. An id not here is
  /// [RegistryError.notAuthorized].
  final Map<String, Profile> people = {};

  /// Overrides [publicPeople].
  Future<RegistryResult<PublicPerson?>> Function(int nysanaNo)? onPublicPerson;

  /// Unset: success.
  Future<RegistryResult<void>> Function(String personId)? onUpdatePerson;

  /// Unset: success.
  Future<RegistryResult<void>> Function(String personId, bool published)?
  onSetPublic;

  /// Unset: `Registered` `w1` / `KZ-10050`.
  Future<RegistryResult<RegisterOutcome>> Function(bool confirmNew)?
  onCreateManagedPerson;

  /// Claim codes (normalized) → what they lead to. A code not here is
  /// [RegistryError.claimCodeInvalid].
  final Map<String, ClaimPreview> claimCodes = {};

  /// Unset: success, the code's person id.
  Future<RegistryResult<String>> Function(String code, ClaimAs as)?
  onClaimWithCode;

  @override
  Future<RegistryResult<ClaimPreview>> claimPreview(
    String code, {
    required String locale,
  }) async {
    calls.add('claimPreview(${normalizeClaimCode(code)})');
    final preview = claimCodes[normalizeClaimCode(code)];
    return preview == null
        ? const RegistryFailed(RegistryError.claimCodeInvalid)
        : RegistryOk(preview);
  }

  @override
  Future<RegistryResult<String>> claimWithCode(String code, ClaimAs as) async {
    final key = normalizeClaimCode(code);
    calls.add('claimWithCode($key, ${as.name})');
    if (onClaimWithCode case final handler?) return handler(key, as);
    final preview = claimCodes[key];
    return preview == null
        ? const RegistryFailed(RegistryError.claimCodeInvalid)
        : RegistryOk(preview.personId);
  }

  @override
  Future<RegistryResult<PublicPerson?>> publicPerson(int nysanaNo) async {
    calls.add('publicPerson($nysanaNo)');
    return await onPublicPerson?.call(nysanaNo) ??
        RegistryOk(publicPeople[nysanaNo]);
  }

  @override
  Future<RegistryResult<Profile>> person(String personId) async {
    calls.add('person($personId)');
    final profile = people[personId];
    return profile == null
        ? const RegistryFailed(RegistryError.notAuthorized)
        : RegistryOk(profile);
  }

  @override
  Future<RegistryResult<void>> updatePerson(
    String personId, {
    NamesPatch? names,
    DateTime? birthDate,
    PersonSex? sex,
    String? country,
    bool guardianConsent = false,
  }) async {
    final args = [
      personId,
      if (names != null) 'names: ${jsonEncode(names.toJson())}',
      if (birthDate != null)
        'birthDate: ${birthDate.toIso8601String().substring(0, 10)}',
      if (sex != null) 'sex: ${sex.name}',
      if (country != null) 'country: $country',
      if (guardianConsent) 'guardianConsent: true',
    ];
    calls.add('updatePerson(${args.join(', ')})');
    return await onUpdatePerson?.call(personId) ?? const RegistryOk<void>(null);
  }

  /// What [issueHandoverCode] answers; null — a fixed test code.
  RegistryResult<String>? handoverCodeResult;

  @override
  Future<RegistryResult<String>> issueHandoverCode(String personId) async {
    calls.add('issueHandoverCode($personId)');
    return handoverCodeResult ?? const RegistryOk<String>('ABCDE-FGHJK');
  }

  @override
  Future<RegistryResult<void>> setPublic(
    String personId,
    bool published,
  ) async {
    calls.add('setPublic($personId, $published)');
    return await onSetPublic?.call(personId, published) ??
        const RegistryOk<void>(null);
  }

  @override
  Future<RegistryResult<RegisterOutcome>> createManagedPerson({
    required PersonNamesInput names,
    DateTime? birthDate,
    PersonSex? sex,
    String? country,
    required WardRelation relation,
    bool isMinor = false,
    bool guardianConsent = false,
    required bool confirmNew,
  }) async {
    calls.add(
      'createManagedPerson(${jsonEncode(names.toJson())}, '
      'relation: ${relation.name}, isMinor: $isMinor, '
      'guardianConsent: $guardianConsent, confirmNew: $confirmNew)',
    );
    return await onCreateManagedPerson?.call(confirmNew) ??
        const RegistryOk(
          Registered(personId: 'w1', nysanaNo: 10050, nysanaNoText: 'KZ-10050'),
        );
  }
}
