import 'package:nysana_core/nysana_core.dart';
import 'package:test/test.dart';

void main() {
  test('checkedInt passes values within 2^53', () {
    expect(checkedInt(maxSafeInt), maxSafeInt);
    expect(checkedInt(-maxSafeInt), -maxSafeInt);
  });
}
