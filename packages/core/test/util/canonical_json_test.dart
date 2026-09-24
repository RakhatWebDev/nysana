import 'package:nysana_core/nysana_core.dart';
import 'package:test/test.dart';

void main() {
  test('sorts keys recursively and has no whitespace', () {
    final v = {
      'b': 1,
      'a': [
        {'z': true, 'y': null},
        'x',
      ],
    };
    expect(canonicalJson(v), '{"a":[{"y":null,"z":true},"x"],"b":1}');
  });

  test('key order of input does not change output', () {
    expect(canonicalJson({'a': 1, 'b': 2}), canonicalJson({'b': 2, 'a': 1}));
  });

  test('escapes strings like JSON', () {
    expect(canonicalJson('a"b\\c\nд'), '"a\\"b\\\\c\\nд"');
  });

  test('rejects non-integral numbers and unsupported types', () {
    expect(() => canonicalJson(1.5), throwsArgumentError);
    expect(() => canonicalJson(Object()), throwsArgumentError);
  });

  test('digestOf is stable hex sha256', () {
    expect(
      digestOf({'a': 1}),
      '015abd7f5cc57a2dd94b7590f04ad8084273905ee33ec5cebeae62276a97f862',
    );
  });
}
