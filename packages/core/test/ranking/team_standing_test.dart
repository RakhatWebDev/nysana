import 'package:nysana_core/nysana_core.dart';
import 'package:test/test.dart';

const group = {
  'a': 'KAZ',
  'b': 'KGZ',
  'c': 'KAZ',
  'd': 'MNG',
  'e': 'KAZ',
  'x': 'KGZ',
  'y': 'KAZ',
  'z': 'MNG',
  'w': 'UZB',
};

final comp1 = [
  const FinalPlace('a', 1, 'bracket'),
  const FinalPlace('b', 2, 'bracket'),
  const FinalPlace('c', 3, 'bracket'),
  const FinalPlace('d', 4, 'bracket'),
  const FinalPlace('e', 5, 'qualification'),
];
final comp2 = [
  const FinalPlace('x', 1, 'bracket'),
  const FinalPlace('y', 2, 'bracket'),
  const FinalPlace('z', 3, 'bracket'),
  const FinalPlace('w', 3, 'bracket'), // без боя за 3-е — две бронзы
];

List<List<Object?>> view(List<TeamRow> rows) => [
  for (final r in rows) [r.groupKey, r.rank, r.medals, r.points],
];

void main() {
  test('medal table', () {
    final rows = teamStanding(
      params: const TeamStandingParams(groupBy: 'country', mode: 'medals'),
      competitions: [comp1, comp2],
      groupOfEntry: group,
    );
    expect(view(rows), [
      [
        'KAZ',
        1,
        [1, 1, 1],
        0,
      ],
      [
        'KGZ',
        2,
        [1, 1, 0],
        0,
      ],
      [
        'MNG',
        3,
        [0, 0, 1],
        0,
      ],
      [
        'UZB',
        3,
        [0, 0, 1],
        0,
      ],
    ]);
  });

  test('points by place with best_n per competition', () {
    final rows = teamStanding(
      params: const TeamStandingParams(
        groupBy: 'country',
        mode: 'points_by_place',
        points: [10, 8, 6, 4],
        bestN: 1,
      ),
      competitions: [comp1, comp2],
      groupOfEntry: group,
    );
    // KAZ: comp1 лучшие из {10, 6, 0} → 10; comp2 {8} → 8; итого 18.
    // KGZ: 8 + 10 = 18. MNG: 4 + 6 = 10. UZB: 6.
    expect(view(rows), [
      [
        'KAZ',
        1,
        [0, 0, 0],
        18,
      ],
      [
        'KGZ',
        1,
        [0, 0, 0],
        18,
      ],
      [
        'MNG',
        3,
        [0, 0, 0],
        10,
      ],
      [
        'UZB',
        4,
        [0, 0, 0],
        6,
      ],
    ]);
  });

  test('entries without a group or without a place are ignored', () {
    final rows = teamStanding(
      params: const TeamStandingParams(groupBy: 'country', mode: 'medals'),
      competitions: [
        [
          const FinalPlace('nobody', 1, 'bracket'),
          const FinalPlace('a', null, 'excluded'),
        ],
      ],
      groupOfEntry: group,
    );
    expect(rows, isEmpty);
  });

  test('points without best_n add up every scoring place', () {
    final rows = teamStanding(
      params: const TeamStandingParams(
        groupBy: 'country',
        mode: 'points_by_place',
        points: [5, 3, 1],
      ),
      competitions: [comp1],
      groupOfEntry: group,
    );
    // KAZ: a (1) + c (3) → 5 + 1; KGZ: b (2) → 3.
    expect(view(rows), [
      [
        'KAZ',
        1,
        const [0, 0, 0],
        6,
      ],
      [
        'KGZ',
        2,
        const [0, 0, 0],
        3,
      ],
    ]);
  });

  test('a tie keeps the alphabetical order, whatever order the groups '
      'appear in', () {
    final rows = teamStanding(
      params: const TeamStandingParams(groupBy: 'country', mode: 'medals'),
      competitions: [
        [
          const FinalPlace('z', 1, 'bracket'), // MNG
          const FinalPlace('b', 1, 'bracket'), // KGZ
        ],
      ],
      groupOfEntry: group,
    );
    expect(view(rows), [
      [
        'KGZ',
        1,
        const [1, 0, 0],
        0,
      ],
      [
        'MNG',
        1,
        const [1, 0, 0],
        0,
      ],
    ]);
  });

  test('a place below 1 is ignored, not a crash', () {
    final rows = teamStanding(
      params: const TeamStandingParams(groupBy: 'country', mode: 'medals'),
      competitions: [
        [
          const FinalPlace('a', 0, 'bracket'),
          const FinalPlace('b', 1, 'bracket'),
        ],
      ],
      groupOfEntry: group,
    );
    expect(view(rows), [
      [
        'KGZ',
        1,
        const [1, 0, 0],
        0,
      ],
    ]);
  });
}
