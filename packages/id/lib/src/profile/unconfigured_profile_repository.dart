import '../registry/registry_error.dart';
import '../registry/registry_types.dart';
import '../session.dart';
import 'claim_types.dart';
import 'profile_repository.dart';
import 'profile_types.dart';

/// Profiles for a build without server settings (CI, a build without
/// defines): every call fails with [RegistryError.unknown] and sends
/// nothing.
final class UnconfiguredProfileRepository implements ProfileRepository {
  const UnconfiguredProfileRepository();

  @override
  Future<RegistryResult<PublicPerson?>> publicPerson(int nysanaNo) async =>
      const RegistryFailed(RegistryError.unknown);

  @override
  Future<RegistryResult<Profile>> person(String personId) async =>
      const RegistryFailed(RegistryError.unknown);

  @override
  Future<RegistryResult<void>> updatePerson(
    String personId, {
    NamesPatch? names,
    DateTime? birthDate,
    PersonSex? sex,
    String? country,
    bool guardianConsent = false,
  }) async => const RegistryFailed(RegistryError.unknown);

  @override
  Future<RegistryResult<String>> issueHandoverCode(String personId) async =>
      const RegistryFailed(RegistryError.unknown);

  @override
  Future<RegistryResult<void>> setPublic(
    String personId,
    bool published,
  ) async => const RegistryFailed(RegistryError.unknown);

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
  }) async => const RegistryFailed(RegistryError.unknown);

  @override
  Future<RegistryResult<ClaimPreview>> claimPreview(
    String code, {
    required String locale,
  }) async => const RegistryFailed(RegistryError.unknown);

  @override
  Future<RegistryResult<String>> claimWithCode(String code, ClaimAs as) async =>
      const RegistryFailed(RegistryError.unknown);
}
