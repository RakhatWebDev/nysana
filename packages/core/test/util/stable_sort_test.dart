import 'package:nysana_core/nysana_core.dart';
import 'package:test/test.dart';

void main() {
  test('stableSorted keeps input order of equal elements', () {
    final items = [
      (k: 2, id: 'a'),
      (k: 1, id: 'b'),
      (k: 2, id: 'c'),
      (k: 1, id: 'd'),
      (k: 2, id: 'e'),
      (k: 1, id: 'f'),
    ];
    final sorted = stableSorted(items, (x, y) => x.k.compareTo(y.k));
    expect(sorted.map((e) => e.id).join(), 'bdface');
  });

  test('stableSorted does not mutate input and handles short lists', () {
    final input = [3, 1, 2];
    expect(stableSorted(input, (a, b) => a.compareTo(b)), [1, 2, 3]);
    expect(input, [3, 1, 2]);
    expect(stableSorted(<int>[], (a, b) => a.compareTo(b)), isEmpty);
    expect(stableSorted([7], (a, b) => a.compareTo(b)), [7]);
  });

  test('stableSorted is stable on a large list with many ties', () {
    final items = List.generate(1000, (i) => (k: i % 7, i: i));
    final sorted = stableSorted(items, (x, y) => x.k.compareTo(y.k));
    for (var n = 1; n < sorted.length; n++) {
      final p = sorted[n - 1], c = sorted[n];
      expect(p.k < c.k || (p.k == c.k && p.i < c.i), isTrue);
    }
  });

  test('compareIntLists is lexicographic', () {
    expect(compareIntLists([1, 2], [1, 3]), lessThan(0));
    expect(compareIntLists([2], [1, 9]), greaterThan(0));
    expect(compareIntLists([1, 2], [1, 2]), 0);
    expect(compareIntLists([1], [1, 0]), lessThan(0));
  });
}
