@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';

import 'package:nysana_core/nysana_core.dart';
import 'package:test/test.dart';

List<String> _entries(int n) => [
  for (var i = 0; i < n; i++) 'e${(i + 1).toString().padLeft(2, '0')}',
];

int _maxRepeats(List<LeagueFixture> fixtures) {
  final count = <String, int>{};
  for (final f in fixtures) {
    for (final p in [f.entry1, f.entry2]) {
      final key = '$p@${f.target}';
      count[key] = (count[key] ?? 0) + 1;
    }
  }
  return count.values.fold(0, (m, v) => v > m ? v : m);
}

void main() {
  // Расписания, посчитанные кодом archers_league_kz (generateAllTourMatches
  // + TargetRotation) для тех же участников: перенос без расхождений.
  final golden =
      (jsonDecode(
                File(
                  'test/fixtures/league_schedule_cases.json',
                ).readAsStringSync(),
              )
              as Map)
          .cast<String, List<Object?>>();

  golden.forEach((n, expected) {
    test('N=$n: the schedule equals archers_league_kz', () {
      expect([
        for (final f in roundRobinSchedule(_entries(int.parse(n)))) f.toJson(),
      ], expected);
    });
  });

  test('every pair meets exactly once; nobody plays twice in a tour', () {
    for (final n in [2, 5, 9, 12]) {
      final fixtures = roundRobinSchedule(_entries(n));
      final pairs = {
        for (final f in fixtures) ([f.entry1, f.entry2]..sort()).join('-'),
      };
      expect(pairs, hasLength(n * (n - 1) ~/ 2));
      expect(fixtures, hasLength(n * (n - 1) ~/ 2));
      final byTour = <int, List<String>>{};
      for (final f in fixtures) {
        byTour.putIfAbsent(f.tour, () => []).addAll([f.entry1, f.entry2]);
      }
      for (final ps in byTour.values) {
        expect(ps.toSet(), hasLength(ps.length));
      }
      expect(byTour.keys, hasLength(n.isEven ? n - 1 : n));
    }
  });

  test('targets in a tour are 1..M without repeats', () {
    final fixtures = roundRobinSchedule(_entries(10));
    for (var t = 1; t <= 9; t++) {
      expect(
        {
          for (final f in fixtures)
            if (f.tour == t) f.target,
        },
        {1, 2, 3, 4, 5},
      );
    }
  });

  for (final n in [6, 8, 10, 16, 20, 34]) {
    test('N=$n: nobody stands on one target more than 3 tours', () {
      expect(
        _maxRepeats(roundRobinSchedule(_entries(n))),
        lessThanOrEqualTo(3),
      );
    });
  }

  test('fewer than two entries: no matches', () {
    expect(roundRobinSchedule(const []), isEmpty);
    expect(roundRobinSchedule(const ['a']), isEmpty);
  });
}
