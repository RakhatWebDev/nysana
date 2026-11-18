import '../session.dart';
import 'registry_error.dart';
import 'registry_repository.dart';
import 'registry_types.dart';

/// The registry for a build without server settings (CI, a build without
/// defines), next to `UnconfiguredIdRepository`: nobody signs in there, so
/// every call fails with [RegistryError.unknown] and sends nothing.
final class UnconfiguredRegistryRepository implements RegistryRepository {
  const UnconfiguredRegistryRepository();

  @override
  Future<RegistryResult<List<PersonCandidate>>> findCandidates(
    PersonNamesInput names, {
    int? birthYear,
    required String languageCode,
  }) async => const RegistryFailed(RegistryError.unknown);

  @override
  Future<RegistryResult<RegisterOutcome>> registerSelf({
    required PersonNamesInput names,
    required DateTime birthDate,
    required PersonSex sex,
    required String country,
    required bool confirmNew,
    required String languageCode,
  }) async => const RegistryFailed(RegistryError.unknown);

  @override
  Future<RegistryResult<String>> requestProfile(
    String personId, {
    String? note,
  }) async => const RegistryFailed(RegistryError.unknown);

  @override
  Future<RegistryResult<void>> setLocale(String languageCode) async =>
      const RegistryFailed(RegistryError.unknown);
}
