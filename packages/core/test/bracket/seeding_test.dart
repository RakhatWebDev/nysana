import 'package:nysana_core/nysana_core.dart';
import 'package:test/test.dart';

List<List<int>> pairs(int size) => [
  for (final (a, b) in seedPairs(size)) [a, b],
];

void main() {
  test('matches the legacy tables for 4, 8, 16, 32 and 64', () {
    expect(pairs(2), [
      [1, 2],
    ]);
    expect(pairs(4), [
      [1, 4],
      [3, 2],
    ]);
    expect(pairs(8), [
      [1, 8],
      [5, 4],
      [3, 6],
      [7, 2],
    ]);
    expect(pairs(16), [
      [1, 16],
      [9, 8],
      [5, 12],
      [13, 4],
      [3, 14],
      [11, 6],
      [7, 10],
      [15, 2],
    ]);
    expect(pairs(32), [
      [1, 32],
      [17, 16],
      [9, 24],
      [25, 8],
      [5, 28],
      [21, 12],
      [13, 20],
      [29, 4],
      [3, 30],
      [19, 14],
      [11, 22],
      [27, 6],
      [7, 26],
      [23, 10],
      [15, 18],
      [31, 2],
    ]);
    expect(pairs(64), [
      [1, 64],
      [33, 32],
      [17, 48],
      [49, 16],
      [9, 56],
      [41, 24],
      [25, 40],
      [57, 8],
      [5, 60],
      [37, 28],
      [21, 44],
      [53, 12],
      [13, 52],
      [45, 20],
      [29, 36],
      [61, 4],
      [3, 62],
      [35, 30],
      [19, 46],
      [51, 14],
      [11, 54],
      [43, 22],
      [27, 38],
      [59, 6],
      [7, 58],
      [39, 26],
      [23, 42],
      [55, 10],
      [15, 50],
      [47, 18],
      [31, 34],
      [63, 2],
    ]);
  });

  test('every seed appears exactly once', () {
    for (final size in [2, 4, 8, 16, 32, 64, 128]) {
      final all = [
        for (final (a, b) in seedPairs(size)) ...[a, b],
      ];
      expect(all.toSet(), {for (var i = 1; i <= size; i++) i}, reason: '$size');
    }
  });
}
