import 'dart:convert';

import '../registry/registry_error.dart';
import '../registry/registry_repository.dart';
import '../registry/registry_types.dart';
import '../session.dart';

/// An in-memory [RegistryRepository] for app widget tests: set the `on…`
/// handlers to script the commands, and read [calls].
///
/// ```dart
/// final registry = FakeRegistryRepository();
/// registry.onFindCandidates = (names, birthYear) async =>
///     const RegistryOk(<PersonCandidate>[]);
/// await tester.pumpWidget(ProviderScope(
///   overrides: [registryRepositoryProvider.overrideWithValue(registry)],
///   child: const App(),
/// ));
/// expect(registry.calls, [
///   'setLocale(ru)',
///   'findCandidates({"latin":{"family_name":"Testov","given_name":"Aidar"}}, 1990)',
/// ]);
/// ```
///
/// The locale follows the real repository's order: [findCandidates] and
/// [registerSelf] first record `setLocale(<code>)` and run [onSetLocale]
/// when the code differs from the last one written successfully. A failing
/// [onSetLocale] clears that code and is the command's result; the command
/// is then neither recorded nor run.
final class FakeRegistryRepository implements RegistryRepository {
  FakeRegistryRepository();

  /// The commands called, in order: `setLocale(ru)`,
  /// `findCandidates(<jsonEncode(names.toJson())>, <birthYear>)`,
  /// `registerSelf(confirmNew: false)`, `requestProfile(<personId>)`.
  final List<String> calls = [];

  /// Command handlers. Unset: success, with no candidates, `Registered`
  /// `p1` / `KZ-10001`, request `r1`.
  Future<RegistryResult<List<PersonCandidate>>> Function(
    PersonNamesInput names,
    int? birthYear,
  )?
  onFindCandidates;

  Future<RegistryResult<RegisterOutcome>> Function(
    PersonNamesInput names,
    DateTime birthDate,
    PersonSex sex,
    String country,
    bool confirmNew,
  )?
  onRegisterSelf;

  Future<RegistryResult<String>> Function(String personId, String? note)?
  onRequestProfile;

  Future<RegistryResult<void>> Function(String languageCode)? onSetLocale;

  /// The code last written successfully.
  String? _written;

  @override
  Future<RegistryResult<List<PersonCandidate>>> findCandidates(
    PersonNamesInput names, {
    int? birthYear,
    required String languageCode,
  }) async {
    if (await _localeFor(languageCode) case final RegistryError error) {
      return RegistryFailed(error);
    }
    calls.add('findCandidates(${jsonEncode(names.toJson())}, $birthYear)');
    return await onFindCandidates?.call(names, birthYear) ??
        const RegistryOk(<PersonCandidate>[]);
  }

  @override
  Future<RegistryResult<RegisterOutcome>> registerSelf({
    required PersonNamesInput names,
    required DateTime birthDate,
    required PersonSex sex,
    required String country,
    required bool confirmNew,
    required String languageCode,
  }) async {
    if (await _localeFor(languageCode) case final RegistryError error) {
      return RegistryFailed(error);
    }
    calls.add('registerSelf(confirmNew: $confirmNew)');
    return await onRegisterSelf?.call(
          names,
          birthDate,
          sex,
          country,
          confirmNew,
        ) ??
        const RegistryOk(
          Registered(personId: 'p1', nysanaNo: 10001, nysanaNoText: 'KZ-10001'),
        );
  }

  @override
  Future<RegistryResult<String>> requestProfile(
    String personId, {
    String? note,
  }) async {
    calls.add('requestProfile($personId)');
    return await onRequestProfile?.call(personId, note) ??
        const RegistryOk('r1');
  }

  @override
  Future<RegistryResult<void>> setLocale(String languageCode) async {
    calls.add('setLocale($languageCode)');
    final result =
        await onSetLocale?.call(languageCode) ?? const RegistryOk<void>(null);
    _written = result is RegistryOk ? languageCode : null;
    return result;
  }

  /// Null when the command may run: the code is already written, or was
  /// written now. Otherwise the failed write's error.
  Future<RegistryError?> _localeFor(String languageCode) async {
    if (languageCode == _written) return null;
    return switch (await setLocale(languageCode)) {
      RegistryOk() => null,
      RegistryFailed(:final error) => error,
    };
  }
}
