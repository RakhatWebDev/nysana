import 'package:flutter_test/flutter_test.dart';
import 'package:nysana_id/nysana_id.dart';

void main() {
  const registry = UnconfiguredRegistryRepository();
  const names = PersonNamesInput(
    latin: NameForm(familyName: 'Testov', givenName: 'Aidar'),
  );

  test('every call fails with unknown', () async {
    expect(
      await registry.findCandidates(names, birthYear: 1990, languageCode: 'ru'),
      const RegistryFailed<List<PersonCandidate>>(RegistryError.unknown),
    );
    expect(
      await registry.registerSelf(
        names: names,
        birthDate: DateTime(1990, 5, 1),
        sex: PersonSex.male,
        country: 'KZ',
        confirmNew: false,
        languageCode: 'ru',
      ),
      const RegistryFailed<RegisterOutcome>(RegistryError.unknown),
    );
    expect(
      await registry.requestProfile('p1', note: 'it'),
      const RegistryFailed<String>(RegistryError.unknown),
    );
    expect(
      await registry.setLocale('kk'),
      const RegistryFailed<void>(RegistryError.unknown),
    );
  });
}
