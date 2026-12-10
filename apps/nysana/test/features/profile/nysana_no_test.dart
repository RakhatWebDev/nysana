import 'package:flutter_test/flutter_test.dart';
import 'package:nysana/features/profile/nysana_no.dart';

void main() {
  group('parseNysanaNo', () {
    test('reads the canonical form', () {
      expect(parseNysanaNo('KZ-10001'), 10001);
      expect(parseNysanaNo('KZ-0042'), 42);
    });

    test('reads a bare number, a lower-case prefix and padding', () {
      expect(parseNysanaNo('10001'), 10001);
      expect(parseNysanaNo('kz-10001'), 10001);
      expect(parseNysanaNo(' KZ-10001 '), 10001);
      expect(parseNysanaNo('KZ-010001'), 10001);
    });

    test('accepts up to 12 digits', () {
      expect(parseNysanaNo('999999999999'), 999999999999);
      expect(parseNysanaNo('KZ-000000000001'), 1);
    });

    test('rejects everything else', () {
      for (final raw in [
        '',
        'KZ-',
        'KZ-12a',
        '-1',
        '0',
        'KZ-0000',
        '1234567890123',
        'KZ 10001',
        'KZ--10001',
        'XX-10001',
        '+10001',
        '١٠٠٠١',
      ]) {
        expect(parseNysanaNo(raw), isNull, reason: "'$raw'");
      }
    });
  });
}
