import 'package:flutter_test/flutter_test.dart';
import 'package:nysana_id/nysana_id.dart';
import 'package:nysana_id/src/minor.dart';

void main() {
  group('formatNysanaNo (as the server nysana_no_text)', () {
    test('at least four digits', () {
      expect(formatNysanaNo(7), 'KZ-0007');
      expect(formatNysanaNo(9999), 'KZ-9999');
      expect(formatNysanaNo(10001), 'KZ-10001');
    });
  });

  group('isMinorOn (as the server nysana_private.is_minor)', () {
    final today = DateTime.utc(2026, 11, 17);

    bool minor(DateTime? born, {bool flag = false, DateTime? on}) =>
        isMinorOn(birthDate: born, isMinorProfile: flag, today: on ?? today);

    test('18 today is an adult; a day younger is a child', () {
      expect(minor(DateTime.utc(2008, 11, 17)), isFalse);
      expect(minor(DateTime.utc(2008, 11, 18)), isTrue);
    });

    test('a known birth date decides over the flag', () {
      expect(minor(DateTime.utc(1990, 1, 1), flag: true), isFalse);
      expect(minor(DateTime.utc(2015, 1, 1)), isTrue);
    });

    test('without a birth date the flag decides', () {
      expect(minor(null, flag: true), isTrue);
      expect(minor(null), isFalse);
    });

    test('29 February: the cutoff is clamped like Postgres', () {
      final leapDay = DateTime.utc(2028, 2, 29);
      // 2028-02-29 - 18 years = 2010-02-28 in Postgres.
      expect(minor(DateTime.utc(2010, 2, 28), on: leapDay), isFalse);
      expect(minor(DateTime.utc(2010, 3, 1), on: leapDay), isTrue);
    });
  });

  group('PersonNames.displayName (as the server display_name)', () {
    const base = NameForm(familyName: 'Иванов', givenName: 'Иван');
    const kk = NameForm(
      familyName: 'Иванов',
      givenName: 'Иван',
      patronymic: 'Ұлы',
    );
    const ru = NameForm(
      familyName: 'Иванов',
      givenName: 'Иван',
      patronymic: 'Петрович',
    );

    test('the form of the language, the latin name for en', () {
      const names = PersonNames(
        base: base,
        kk: kk,
        ru: ru,
        latin: 'Ivanov Ivan',
      );
      expect(names.displayName('kk'), 'Иванов Иван Ұлы');
      expect(names.displayName('ru'), 'Иванов Иван Петрович');
      expect(names.displayName('en'), 'Ivanov Ivan');
    });

    test('falls back to the base fields, then the latin name', () {
      const noForms = PersonNames(base: base, latin: 'Ivanov Ivan');
      expect(noForms.displayName('kk'), 'Иванов Иван');
      const blank = PersonNames(
        base: NameForm(familyName: ' ', givenName: ''),
        latin: 'Ivanov Ivan',
      );
      expect(blank.displayName('ru'), 'Ivanov Ivan');
      const noLatin = PersonNames(base: base, ru: ru);
      expect(noLatin.displayName('en'), 'Иванов Иван');
    });

    test('given name first when the order says so', () {
      const names = PersonNames(
        base: base,
        ru: ru,
        order: NameOrder.givenFamily,
      );
      expect(names.displayName('ru'), 'Иван Петрович Иванов');
    });
  });

  test('GuestSession compares reason and notice', () {
    const first = GuestSession(reason: IdError.unknown);
    const again = GuestSession(reason: IdError.unknown, notice: 1);
    expect(first, const GuestSession(reason: IdError.unknown, notice: 0));
    expect(first, isNot(again));
    expect(again, const GuestSession(reason: IdError.unknown, notice: 1));
    expect(
      again.hashCode,
      const GuestSession(reason: IdError.unknown, notice: 1).hashCode,
    );
    expect(
      again,
      isNot(const GuestSession(reason: IdError.network, notice: 1)),
    );
    // Test names built from '$session' stay as they were for notice 0.
    expect('$first', 'GuestSession(reason: IdError.unknown)');
    expect('$again', 'GuestSession(reason: IdError.unknown, notice: 1)');
  });

  test('isMinorToday turns at the 18th birthday as a UTC date, like the '
      'server', () {
    final born = DateTime(2008, 11, 18);
    // 03:00 at +05:00 is still the 17th in UTC.
    expect(
      isMinorToday(
        born,
        clock: () => DateTime.parse('2026-11-18T03:00:00+05:00'),
      ),
      isTrue,
    );
    expect(
      isMinorToday(
        born,
        clock: () => DateTime.parse('2026-11-18T05:00:00+05:00'),
      ),
      isFalse,
    );
  });

  test('value equality', () {
    expect(const GuestSession(), const GuestSession());
    expect(
      const GuestSession(reason: IdError.sessionExpired),
      isNot(const GuestSession()),
    );
    expect(
      const SignedInSession(userId: 'u', profile: ProfileNone()),
      const SignedInSession(userId: 'u', profile: ProfileNone()),
    );
    expect(const IdResult.ok(), isNot(const IdResult.failed(IdError.unknown)));
  });
}
