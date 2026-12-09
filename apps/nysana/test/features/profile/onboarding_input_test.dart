import 'package:flutter_test/flutter_test.dart';
import 'package:nysana/features/profile/onboarding/onboarding_input.dart';
import 'package:nysana_id/nysana_id.dart';

void main() {
  final today = DateTime(2026, 12, 9);

  group('parseBirthYear', () {
    test('four digits from 1900 to this year', () {
      expect(parseBirthYear('1990', today), 1990);
      expect(parseBirthYear(' 2026 ', today), 2026);
      expect(parseBirthYear('1900', today), 1900);
    });

    test('anything else is null', () {
      for (final text in ['', '199', '19900', '1899', '2027', 'abcd']) {
        expect(parseBirthYear(text, today), isNull, reason: text);
      }
    });
  });

  group('parseBirthDate', () {
    test('DD.MM.YYYY, one-digit day and month too', () {
      expect(parseBirthDate('05.03.1990', today), DateTime(1990, 3, 5));
      expect(parseBirthDate('5.3.1990', today), DateTime(1990, 3, 5));
      expect(parseBirthDate('09.12.2026', today), DateTime(2026, 12, 9));
    });

    test('not a real date, before 1900 or after today is null', () {
      for (final text in [
        '31.02.1990',
        '00.01.1990',
        '01.13.1990',
        '01.01.1899',
        '10.12.2026',
        '1990-03-05',
        '05.03.90',
        '',
      ]) {
        expect(parseBirthDate(text, today), isNull, reason: text);
      }
    });
  });

  group('namesInput', () {
    test('kk and ru fill their own forms, trimmed', () {
      expect(
        namesInput('kk', family: ' Тестов ', given: 'Айдар', patronymic: ' '),
        const PersonNamesInput(
          kk: NameForm(familyName: 'Тестов', givenName: 'Айдар'),
        ),
      );
      expect(
        namesInput('ru', family: 'Тестов', given: 'Айдар', patronymic: 'Б'),
        const PersonNamesInput(
          ru: NameForm(
            familyName: 'Тестов',
            givenName: 'Айдар',
            patronymic: 'Б',
          ),
        ),
      );
    });

    test('en is the latin name, without a patronymic', () {
      expect(
        namesInput('en', family: 'Testov', given: 'Aidar', patronymic: 'B'),
        const PersonNamesInput(
          latin: NameForm(familyName: 'Testov', givenName: 'Aidar'),
        ),
      );
    });
  });
}
