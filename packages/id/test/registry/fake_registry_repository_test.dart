import 'package:flutter_test/flutter_test.dart';
import 'package:nysana_id/nysana_id.dart';
import 'package:nysana_id/testing.dart';

const _names = PersonNamesInput(
  latin: NameForm(familyName: 'Testov', givenName: 'Aidar'),
);

const _candidate = PersonCandidate(
  personId: 'p7',
  nysanaNoText: 'KZ-0007',
  displayName: 'Тестов Айдар',
  hasOwner: false,
);

void main() {
  late FakeRegistryRepository registry;

  setUp(() => registry = FakeRegistryRepository());

  Future<RegistryResult<RegisterOutcome>> register({
    bool confirmNew = false,
    String languageCode = 'ru',
  }) => registry.registerSelf(
    names: _names,
    birthDate: DateTime(1990, 5, 1),
    sex: PersonSex.male,
    country: 'KZ',
    confirmNew: confirmNew,
    languageCode: languageCode,
  );

  test('defaults succeed, and the calls are recorded', () async {
    final found = await registry.findCandidates(
      _names,
      birthYear: 1990,
      languageCode: 'ru',
    );
    expect(found, isA<RegistryOk<List<PersonCandidate>>>());
    expect((found as RegistryOk<List<PersonCandidate>>).value, isEmpty);
    expect(
      await register(),
      const RegistryOk<RegisterOutcome>(
        Registered(personId: 'p1', nysanaNo: 10001, nysanaNoText: 'KZ-10001'),
      ),
    );
    expect(await registry.requestProfile('p7'), const RegistryOk('r1'));
    expect(await registry.setLocale('kk'), const RegistryOk<void>(null));
    expect(registry.calls, [
      'setLocale(ru)',
      'findCandidates({"latin":{"family_name":"Testov","given_name":"Aidar"}}, '
          '1990)',
      'registerSelf(confirmNew: false)',
      'requestProfile(p7)',
      'setLocale(kk)',
    ]);
  });

  test('handlers script the outcome and get the arguments', () async {
    final seen = <Object?>[];
    registry.onFindCandidates = (names, birthYear) async {
      seen.add((names, birthYear));
      return const RegistryOk([_candidate]);
    };
    registry.onRegisterSelf =
        (names, birthDate, sex, country, confirmNew) async {
          seen.add((names, birthDate, sex, country, confirmNew));
          return const RegistryOk(CandidatesFound([_candidate]));
        };
    registry.onRequestProfile = (personId, note) async {
      seen.add((personId, note));
      return const RegistryFailed(RegistryError.requestPending);
    };
    registry.onSetLocale = (languageCode) async {
      seen.add(languageCode);
      return const RegistryOk<void>(null);
    };

    final found = await registry.findCandidates(_names, languageCode: 'en');
    expect((found as RegistryOk<List<PersonCandidate>>).value, [_candidate]);
    expect(
      await register(confirmNew: true, languageCode: 'en'),
      const RegistryOk<RegisterOutcome>(CandidatesFound([_candidate])),
    );
    expect(
      await registry.requestProfile('p7', note: 'it'),
      const RegistryFailed<String>(RegistryError.requestPending),
    );
    expect(seen, [
      'en',
      (_names, null),
      (_names, DateTime(1990, 5, 1), PersonSex.male, 'KZ', true),
      ('p7', 'it'),
    ]);
    expect(registry.calls, [
      'setLocale(en)',
      'findCandidates({"latin":{"family_name":"Testov","given_name":"Aidar"}}, '
          'null)',
      'registerSelf(confirmNew: true)',
      'requestProfile(p7)',
    ]);
  });

  test('the locale is recorded only when it changes', () async {
    await registry.findCandidates(_names, languageCode: 'ru');
    await registry.findCandidates(_names, languageCode: 'ru');
    await register(languageCode: 'kk');
    await registry.findCandidates(_names, languageCode: 'ru');
    expect(registry.calls.where((c) => c.startsWith('setLocale')), [
      'setLocale(ru)',
      'setLocale(kk)',
      'setLocale(ru)',
    ]);
    expect(registry.calls, hasLength(7));
  });

  test('an explicit setLocale is always recorded', () async {
    await registry.setLocale('ru');
    await registry.setLocale('ru');
    await registry.findCandidates(_names, languageCode: 'ru');
    expect(registry.calls, [
      'setLocale(ru)',
      'setLocale(ru)',
      'findCandidates({"latin":{"family_name":"Testov","given_name":"Aidar"}}, '
          'null)',
    ]);
  });

  test('a failing locale write stops the command and clears the code', () async {
    await registry.setLocale('ru');
    registry.onSetLocale = (_) async =>
        const RegistryFailed(RegistryError.network);
    expect(
      await registry.findCandidates(_names, languageCode: 'kk'),
      const RegistryFailed<List<PersonCandidate>>(RegistryError.network),
    );
    expect(
      await register(languageCode: 'kk'),
      const RegistryFailed<RegisterOutcome>(RegistryError.network),
    );
    registry.onSetLocale = null;
    // 'ru' was written before the failure, but the code is cleared.
    await registry.findCandidates(_names, languageCode: 'ru');
    expect(registry.calls, [
      'setLocale(ru)',
      'setLocale(kk)',
      'setLocale(kk)',
      'setLocale(ru)',
      'findCandidates({"latin":{"family_name":"Testov","given_name":"Aidar"}}, '
          'null)',
    ]);
  });
}
