import 'package:nysana_core/nysana_core.dart';
import 'package:test/test.dart';

void main() {
  test('coreVersion is a semver string', () {
    expect(coreVersion, matches(RegExp(r'^\d+\.\d+\.\d+$')));
  });
}
