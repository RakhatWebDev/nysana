import 'package:nysana_core/nysana_core.dart';
import 'package:test/test.dart';

import '../support/event_builder.dart';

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

List<List<Object?>> rankPoints(List<TeamRow> rows) => [
  for (final r in rows) [r.groupKey, r.rank, r.points],
];

/// Квалификация программы [stageId] по готовым суммам (один подход,
/// `end_total`) и статусам — ядро само сворачивает её в QualificationState.
QualificationState qualState(
  Map<String, int> totals, {
  String stageId = 'q',
  Map<String, String> status = const {},
}) {
  final b = EventBuilder(stageId: stageId);
  return foldQualification(
    QualificationSnapshot(
      stageId: stageId,
      params: const QualificationParams(
        ends: 1,
        arrowsPerEnd: 20,
        arrowValues: [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10],
        input: 'end_total',
        entryMode: 'single',
        tiebreak: [TotalTb(), MarkerTb('shootoff')],
      ),
      entryIds: [
        ...totals.keys,
        ...status.keys.where((k) => !totals.containsKey(k)),
      ],
      advanceCount: null,
    ),
    [
      for (final t in totals.entries) b.endTotal(t.key, 1, t.value),
      for (final s in status.entries) b.statusChanged(s.key, s.value),
    ],
  );
}

/// Очки участников программы без сетки (только квалификация).
Map<String, int> qual(
  Map<String, int> totals, {
  String stageId = 'q',
  Map<String, String> status = const {},
}) => qualificationTotals(
  qualification: qualState(totals, stageId: stageId, status: status),
  dsqEffect: DsqEffect.annulAll,
);

/// Сетка на 2 (a1 против b1) без сыгранных матчей, со статусами [status]
/// этапа сетки.
EliminationState bracketWith(Map<String, String> status) {
  final b = EventBuilder(stageId: 'e');
  return foldElimination(
    const EliminationSnapshot(
      stageId: 'e',
      params: BracketParams(
        size: FixedBracketSize(2),
        thirdPlace: false,
        dsqEffect: DsqEffect.annulAll,
        match: MatchCumulativeParams(
          rounds: 1,
          arrowsPerRound: 1,
          arrowValues: [0, 1],
          input: 'per_arrow',
          entryMode: 'single',
          shootoff: [],
        ),
      ),
      size: 2,
      seeds: ['a1', 'b1'],
      matchSlots: {'m': 'r1:p1'},
    ),
    [for (final s in status.entries) b.statusChanged(s.key, s.value)],
  );
}

const qt3 = TeamStandingParams(
  groupBy: 'delegation',
  mode: 'qualification_total',
  bestN: 3,
  tiebreak: 'best_member',
);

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

  test(
    'qualification_total: team = sum of its best three qualification totals',
    () {
      final rows = teamStanding(
        params: qt3,
        competitions: const [],
        qualificationTotals: [
          qual({'a1': 50, 'a2': 40, 'a3': 30, 'a4': 20, 'b1': 45, 'b2': 45}),
        ],
        groupOfEntry: const {
          'a1': 'A',
          'a2': 'A',
          'a3': 'A',
          'a4': 'A',
          'b1': 'B',
          'b2': 'B',
        },
      );
      // A: 50 + 40 + 30 (20 — четвёртый, не в зачёте); B: 45 + 45.
      expect(rankPoints(rows), [
        ['A', 1, 120],
        ['B', 2, 90],
      ]);
    },
  );

  test(
    'qualification_total: equal sums: the best member decides, then the second best',
    () {
      final rows = teamStanding(
        params: qt3,
        competitions: const [],
        qualificationTotals: [
          qual({
            'b1': 45, 'b2': 45, 'b3': 30, // 120, лучший 45
            'c1': 50, 'c2': 35, 'c3': 35, // 120, лучший 50, второй 35
            'a1': 50, 'a2': 40, 'a3': 30, // 120, лучший 50, второй 40
          }),
        ],
        groupOfEntry: const {
          'a1': 'A',
          'a2': 'A',
          'a3': 'A',
          'b1': 'B',
          'b2': 'B',
          'b3': 'B',
          'c1': 'C',
          'c2': 'C',
          'c3': 'C',
        },
      );
      expect(rankPoints(rows), [
        ['A', 1, 120],
        ['C', 2, 120],
        ['B', 3, 120],
      ]);
    },
  );

  test(
    'qualification_total: full equality of the counted members is a shared place',
    () {
      final rows = teamStanding(
        params: qt3,
        competitions: const [],
        qualificationTotals: [
          qual({'x1': 40, 'x2': 30, 'y1': 30, 'y2': 40, 'z1': 10}),
        ],
        groupOfEntry: const {
          'x1': 'X',
          'x2': 'X',
          'y1': 'Y',
          'y2': 'Y',
          'z1': 'Z',
        },
      );
      expect(rankPoints(rows), [
        ['X', 1, 70],
        ['Y', 1, 70],
        ['Z', 3, 10],
      ]);
    },
  );

  test(
    'qualification_total: without the tiebreak equal sums share the place',
    () {
      final rows = teamStanding(
        params: const TeamStandingParams(
          groupBy: 'delegation',
          mode: 'qualification_total',
          bestN: 3,
        ),
        competitions: const [],
        qualificationTotals: [
          qual({'a1': 50, 'a2': 10, 'b1': 30, 'b2': 30}),
        ],
        groupOfEntry: const {'a1': 'A', 'a2': 'A', 'b1': 'B', 'b2': 'B'},
      );
      expect(rankPoints(rows), [
        ['A', 1, 60],
        ['B', 1, 60],
      ]);
    },
  );

  test(
    'qualification_total: a disqualified member brings no points and is not counted',
    () {
      final rows = teamStanding(
        params: qt3,
        competitions: const [],
        qualificationTotals: [
          qual(
            {
              'a1': 60,
              'a2': 10,
              'a3': 10,
              'a4': 5,
              'b1': 20,
              'b2': 5,
              'c1': 90,
            },
            status: const {'a1': 'dsq', 'c1': 'dsq', 'd1': 'dns'},
          ),
        ],
        groupOfEntry: const {
          'a1': 'A',
          'a2': 'A',
          'a3': 'A',
          'a4': 'A',
          'b1': 'B',
          'b2': 'B',
          'c1': 'C',
          'd1': 'D',
        },
      );
      // A без a1: 10 + 10 + 5 — четвёртый встаёт на место дисквалифицированного.
      // B: 20 + 5 = 25 — равенство, лучший участник B (20) выше A (10).
      // C (только dsq) и D (только dns) в зачёт не попадают.
      expect(rankPoints(rows), [
        ['B', 1, 25],
        ['A', 2, 25],
      ]);
    },
  );

  test(
    'qualification_total: a team of two with best_n 3 scores the sum of the two',
    () {
      final rows = teamStanding(
        params: qt3,
        competitions: const [],
        qualificationTotals: [
          qual({'a1': 40, 'a2': 35, 'b1': 30, 'b2': 25, 'b3': 15}),
        ],
        groupOfEntry: const {
          'a1': 'A',
          'a2': 'A',
          'b1': 'B',
          'b2': 'B',
          'b3': 'B',
        },
      );
      expect(rankPoints(rows), [
        ['A', 1, 75],
        ['B', 2, 70],
      ]);
    },
  );

  test(
    'qualification_total: best_n applies per program; totals of all programs add up',
    () {
      final rows = teamStanding(
        params: const TeamStandingParams(
          groupBy: 'delegation',
          mode: 'qualification_total',
          bestN: 1,
        ),
        competitions: const [],
        qualificationTotals: [
          qual({'a1': 50, 'a2': 49, 'b1': 45}, stageId: 'q1'),
          qual({'a5': 10, 'b5': 30, 'b6': 29}, stageId: 'q2'),
        ],
        groupOfEntry: const {
          'a1': 'A',
          'a2': 'A',
          'a5': 'A',
          'b1': 'B',
          'b5': 'B',
          'b6': 'B',
        },
      );
      expect(rankPoints(rows), [
        ['B', 1, 75],
        ['A', 2, 60],
      ]);
    },
  );

  test(
    'qualification_total: a team whose counted members all scored zero is still listed',
    () {
      final rows = teamStanding(
        params: qt3,
        competitions: const [],
        qualificationTotals: [
          qual({'a1': 3, 'b1': 0}),
        ],
        groupOfEntry: const {'a1': 'A', 'b1': 'B'},
      );
      expect(rankPoints(rows), [
        ['A', 1, 3],
        ['B', 2, 0],
      ]);
    },
  );

  test('points_by_place with best_member: equal points, the best place '
      'points decide', () {
    final rows = teamStanding(
      params: const TeamStandingParams(
        groupBy: 'country',
        mode: 'points_by_place',
        points: [10, 8, 6, 4],
        tiebreak: 'best_member',
      ),
      competitions: [comp1, comp2],
      groupOfEntry: group,
    );
    // KAZ: 10 + 6 + 8 = 24 (лучший 10); KGZ: 8 + 10 = 18; MNG: 4 + 6 = 10;
    // UZB: 6. Без равенства сумм порядок тот же, что и без tiebreak.
    expect(rankPoints(rows), [
      ['KAZ', 1, 24],
      ['KGZ', 2, 18],
      ['MNG', 3, 10],
      ['UZB', 4, 6],
    ]);
    final tied = teamStanding(
      params: const TeamStandingParams(
        groupBy: 'country',
        mode: 'points_by_place',
        points: [10, 8, 6, 4],
        bestN: 1,
        tiebreak: 'best_member',
      ),
      competitions: [comp1, comp2],
      groupOfEntry: group,
    );
    // KAZ 10 + 8 и KGZ 8 + 10 — очки участников совпадают: общее место.
    expect(rankPoints(tied).take(2), [
      ['KAZ', 1, 18],
      ['KGZ', 1, 18],
    ]);
    final split = teamStanding(
      params: const TeamStandingParams(
        groupBy: 'country',
        mode: 'points_by_place',
        points: [10, 8, 6, 4],
        tiebreak: 'best_member',
      ),
      competitions: [
        [
          const FinalPlace('a', 1, 'bracket'), // KAZ 10
          const FinalPlace('b', 2, 'bracket'), // KGZ 8
          const FinalPlace('x', 4, 'bracket'), // KGZ 4
          const FinalPlace('c', 5, 'bracket'), // KAZ 0 (вне таблицы очков)
          const FinalPlace('d', 3, 'bracket'), // MNG 6
          const FinalPlace('z', 3, 'bracket'), // MNG 6
        ],
      ],
      groupOfEntry: group,
    );
    // MNG 12 (6, 6), KGZ 12 (8, 4) — лучший участник KGZ выше; KAZ 10.
    expect(rankPoints(split), [
      ['KGZ', 1, 12],
      ['MNG', 2, 12],
      ['KAZ', 3, 10],
    ]);
  });

  final bracketQ = qualState({'a1': 50, 'a2': 10, 'b1': 30, 'b2': 20});
  final bracketE = bracketWith(const {'a1': 'dsq', 'b1': 'dns'});
  const bracketGroups = {'a1': 'A', 'a2': 'A', 'b1': 'B', 'b2': 'B'};

  test(
    'bracket dsq: annul_all: a member disqualified in the bracket brings nothing',
    () {
      expect(bracketE.statuses['a1'], EntryStatus.dsq);
      final totals = qualificationTotals(
        qualification: bracketQ,
        elimination: bracketE,
        dsqEffect: DsqEffect.annulAll,
      );
      // b1 — dns в сетке: это не дисквалификация, сумма квалификации
      // остаётся.
      expect(totals, {'b1': 30, 'b2': 20, 'a2': 10});
      final rows = teamStanding(
        params: qt3,
        competitions: const [],
        qualificationTotals: [totals],
        groupOfEntry: bracketGroups,
      );
      expect(rankPoints(rows), [
        ['B', 1, 50],
        ['A', 2, 10],
      ]);
    },
  );

  test(
    'bracket dsq: forfeit_remaining: only the qualification status counts',
    () {
      final totals = qualificationTotals(
        qualification: bracketQ,
        elimination: bracketE,
        dsqEffect: DsqEffect.forfeitRemaining,
      );
      expect(totals, {'a1': 50, 'b1': 30, 'b2': 20, 'a2': 10});
      final rows = teamStanding(
        params: qt3,
        competitions: const [],
        qualificationTotals: [totals],
        groupOfEntry: bracketGroups,
      );
      expect(rankPoints(rows), [
        ['A', 1, 60],
        ['B', 2, 50],
      ]);
    },
  );

  test('bracket dsq: a dsq in qualification excludes under any dsq_effect', () {
    final dq = qualState({'a1': 50, 'a2': 10}, status: const {'a1': 'dsq'});
    for (final effect in DsqEffect.values) {
      expect(qualificationTotals(qualification: dq, dsqEffect: effect), {
        'a2': 10,
      }, reason: '$effect');
    }
  });
}
