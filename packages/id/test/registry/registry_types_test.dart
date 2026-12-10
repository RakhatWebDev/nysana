import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:nysana_id/nysana_id.dart';

void main() {
  group('PersonNamesInput.toJson (the server names_norm shape)', () {
    test('values are trimmed', () {
      const names = PersonNamesInput(
        ru: NameForm(
          familyName: '  Иванова ',
          givenName: ' Анна',
          patronymic: 'Петровна  ',
        ),
      );
      expect(names.toJson(), {
        'ru': {
          'family_name': 'Иванова',
          'given_name': 'Анна',
          'patronymic': 'Петровна',
        },
      });
    });

    test('blank values and empty forms are left out', () {
      const names = PersonNamesInput(
        kk: NameForm(familyName: ' ', givenName: '', patronymic: '  '),
        ru: NameForm(familyName: 'Иванова', givenName: 'Анна', patronymic: ' '),
        latin: NameForm(familyName: '', givenName: '   '),
      );
      expect(names.toJson(), {
        'ru': {'family_name': 'Иванова', 'given_name': 'Анна'},
      });
    });

    test('a half-filled form is still sent (the server says '
        'names_required)', () {
      const names = PersonNamesInput(
        latin: NameForm(familyName: 'Ivanova', givenName: '  '),
      );
      expect(names.toJson(), {
        'latin': {'family_name': 'Ivanova'},
      });
    });

    test('a patronymic is never sent under latin', () {
      const names = PersonNamesInput(
        latin: NameForm(
          familyName: 'Ivanova',
          givenName: 'Anna',
          patronymic: 'Petrovna',
        ),
      );
      expect(names.toJson(), {
        'latin': {'family_name': 'Ivanova', 'given_name': 'Anna'},
      });
    });

    test('no forms is an empty object', () {
      expect(const PersonNamesInput().toJson(), <String, Object?>{});
    });

    test('keys in the order kk, ru, latin; family, given, patronymic', () {
      const names = PersonNamesInput(
        latin: NameForm(familyName: 'Ivanova', givenName: 'Anna'),
        ru: NameForm(
          patronymic: 'Петровна',
          givenName: 'Анна',
          familyName: 'Иванова',
        ),
        kk: NameForm(familyName: 'Иванова', givenName: 'Анна'),
      );
      expect(
        jsonEncode(names.toJson()),
        '{"kk":{"family_name":"Иванова","given_name":"Анна"},'
        '"ru":{"family_name":"Иванова","given_name":"Анна",'
        '"patronymic":"Петровна"},'
        '"latin":{"family_name":"Ivanova","given_name":"Anna"}}',
      );
    });
  });

  group('value equality', () {
    PersonCandidate candidate({String country = 'KZ'}) => PersonCandidate(
      personId: 'p1',
      nysanaNoText: 'KZ-10001',
      displayName: 'Иванова Анна',
      birthYear: 1990,
      country: country,
      hasOwner: false,
    );

    test('PersonNamesInput', () {
      const a = PersonNamesInput(
        ru: NameForm(familyName: 'Иванова', givenName: 'Анна'),
      );
      const b = PersonNamesInput(
        ru: NameForm(familyName: 'Иванова', givenName: 'Анна'),
      );
      expect(a, b);
      expect(a.hashCode, b.hashCode);
      expect(a, isNot(const PersonNamesInput()));
    });

    test('PersonCandidate', () {
      expect(candidate(), candidate());
      expect(candidate().hashCode, candidate().hashCode);
      expect(candidate(), isNot(candidate(country: 'RU')));
      expect('${candidate()}', contains('KZ-10001'));
    });

    test('Registered and CandidatesFound', () {
      const registered = Registered(
        personId: 'p1',
        nysanaNo: 10001,
        nysanaNoText: 'KZ-10001',
      );
      expect(
        registered,
        const Registered(
          personId: 'p1',
          nysanaNo: 10001,
          nysanaNoText: 'KZ-10001',
        ),
      );
      expect(CandidatesFound([candidate()]), CandidatesFound([candidate()]));
      expect(
        CandidatesFound([candidate()]).hashCode,
        CandidatesFound([candidate()]).hashCode,
      );
      expect(
        CandidatesFound([candidate()]),
        isNot(CandidatesFound([candidate(country: 'RU')])),
      );
      expect(registered, isNot(const CandidatesFound([])));
    });

    test('RegistryOk and RegistryFailed', () {
      expect(const RegistryOk('r1'), const RegistryOk('r1'));
      expect(const RegistryOk('r1').hashCode, const RegistryOk('r1').hashCode);
      expect(const RegistryOk('r1'), isNot(const RegistryOk('r2')));
      expect(
        const RegistryFailed<String>(RegistryError.network),
        const RegistryFailed<String>(RegistryError.network),
      );
      expect(
        const RegistryFailed<String>(RegistryError.network),
        isNot(const RegistryFailed<String>(RegistryError.unknown)),
      );
      expect(
        const RegistryOk<void>(null),
        isNot(const RegistryFailed<void>(RegistryError.unknown)),
      );
      expect(
        '${const RegistryFailed<void>(RegistryError.network)}',
        contains('network'),
      );
    });
  });
}
