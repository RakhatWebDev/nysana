import 'package:nysana_core/nysana_core.dart';
import 'package:test/test.dart';

import '../support/event_builder.dart';

const qParams = QualificationParams(
  ends: 1,
  arrowsPerEnd: 6,
  arrowValues: [0, 1],
  input: 'per_arrow',
  entryMode: 'single',
  tiebreak: [TotalTb(), MarkerTb('shootoff')],
);

BracketParams bParams({required bool third}) => BracketParams(
  size: const FixedBracketSize(4),
  thirdPlace: third,
  dsqEffect: DsqEffect.annulAll,
  match: const MatchCumulativeParams(
    rounds: 1,
    arrowsPerRound: 1,
    arrowValues: [0, 1],
    input: 'per_arrow',
    entryMode: 'single',
    shootoff: [
      ArrowsPhase(arrows: 1, arrowValues: [0, 1]),
    ],
  ),
);

/// a..f с суммами 6..1 → топ-4 в сетку.
QualificationState qualification({List<String> dsq = const []}) {
  final b = EventBuilder(stageId: 'q');
  const totals = {'a': 6, 'b': 5, 'c': 4, 'd': 3, 'e': 2, 'f': 1};
  return foldQualification(
    QualificationSnapshot(
      stageId: 'q',
      params: qParams,
      entryIds: totals.keys.toList(),
      advanceCount: 4,
    ),
    [
      for (final t in totals.entries)
        ...b.end(t.key, 1, [for (var i = 0; i < 6; i++) i < t.value ? 1 : 0]),
      for (final id in dsq) b.statusChanged(id, 'dsq'),
    ],
  );
}

List<Event> play(
  EventBuilder b,
  String m,
  String e1,
  String e2,
  int s1,
  int s2,
) => [
  ...b.round(m, 1, 1, e1, [s1]),
  ...b.round(m, 1, 2, e2, [s2]),
  b.matchCompleted(m),
];

EliminationState bracket(
  QualificationState q,
  List<Event> Function(EventBuilder) events, {
  bool third = true,
}) {
  final b = EventBuilder(stageId: 'e');
  return foldElimination(
    EliminationSnapshot(
      stageId: 'e',
      params: bParams(third: third),
      size: 4,
      seeds: q.seeds!,
      matchSlots: {
        'm11': 'r1:p1',
        'm12': 'r1:p2',
        'm21': 'r2:p1',
        if (third) 'm3': 'third',
      },
    ),
    events(b),
  );
}

/// a..j с суммами 10..1 → топ-8 в сетку размера 8.
QualificationState qualification8() {
  final b = EventBuilder(stageId: 'q');
  const totals = {
    'a': 10,
    'b': 9,
    'c': 8,
    'd': 7,
    'e': 6,
    'f': 5,
    'g': 4,
    'h': 3,
    'i': 2,
    'j': 1,
  };
  return foldQualification(
    QualificationSnapshot(
      stageId: 'q',
      params: const QualificationParams(
        ends: 1,
        arrowsPerEnd: 10,
        arrowValues: [0, 1],
        input: 'per_arrow',
        entryMode: 'single',
        tiebreak: [TotalTb(), MarkerTb('shootoff')],
      ),
      entryIds: totals.keys.toList(),
      advanceCount: 8,
    ),
    [
      for (final t in totals.entries)
        ...b.end(t.key, 1, [for (var i = 0; i < 10; i++) i < t.value ? 1 : 0]),
    ],
  );
}

/// Сетка на 8: r1 — 1v8, 5v4, 3v6, 7v2 (a-h, e-d, c-f, g-b).
EliminationState bracket8(
  QualificationState q,
  List<Event> Function(EventBuilder) events,
) {
  final b = EventBuilder(stageId: 'e');
  return foldElimination(
    EliminationSnapshot(
      stageId: 'e',
      params: BracketParams(
        size: const FixedBracketSize(8),
        thirdPlace: true,
        dsqEffect: DsqEffect.annulAll,
        match: bParams(third: true).match,
      ),
      size: 8,
      seeds: q.seeds!,
      matchSlots: {
        'm11': 'r1:p1',
        'm12': 'r1:p2',
        'm13': 'r1:p3',
        'm14': 'r1:p4',
        'm21': 'r2:p1',
        'm22': 'r2:p2',
        'm31': 'r3:p1',
        'm3': 'third',
      },
    ),
    events(b),
  );
}

List<List<Object?>> view(List<FinalPlace>? r) => [
  for (final p in r!) [p.entryId, p.place, p.basis],
];

void main() {
  final q = qualification();

  test('bracket places, then qualification for the rest', () {
    final e = bracket(
      q,
      (b) => [
        ...play(b, 'm11', 'a', 'd', 1, 0),
        ...play(b, 'm12', 'c', 'b', 0, 1),
        ...play(b, 'm21', 'a', 'b', 1, 0),
        ...play(b, 'm3', 'd', 'c', 0, 1),
      ],
    );
    expect(
      view(
        finalRanking(
          qualification: q,
          elimination: e,
          dsqEffect: DsqEffect.annulAll,
        ),
      ),
      [
        ['a', 1, 'bracket'],
        ['b', 2, 'bracket'],
        ['c', 3, 'bracket'],
        ['d', 4, 'bracket'],
        ['e', 5, 'qualification'],
        ['f', 6, 'qualification'],
      ],
    );
  });

  test('annul_all removes a disqualified winner and shifts places up', () {
    final e = bracket(
      q,
      (b) => [
        ...play(b, 'm11', 'a', 'd', 1, 0),
        ...play(b, 'm12', 'c', 'b', 0, 1),
        ...play(b, 'm21', 'a', 'b', 1, 0),
        ...play(b, 'm3', 'd', 'c', 0, 1),
        b.statusChanged('a', 'dsq'),
      ],
    );
    expect(
      view(
        finalRanking(
          qualification: q,
          elimination: e,
          dsqEffect: DsqEffect.annulAll,
        ),
      ),
      [
        ['b', 1, 'bracket'],
        ['c', 2, 'bracket'],
        ['d', 3, 'bracket'],
        ['e', 4, 'qualification'],
        ['f', 5, 'qualification'],
      ],
    );
  });

  test('dsq recorded in qualification wins over active in the bracket', () {
    final e = bracket(
      q,
      (b) => [
        ...play(b, 'm11', 'a', 'd', 1, 0),
        ...play(b, 'm12', 'c', 'b', 0, 1),
        ...play(b, 'm21', 'a', 'b', 1, 0),
        ...play(b, 'm3', 'd', 'c', 0, 1),
      ],
    );
    expect(e.statuses['a'], EntryStatus.active);
    expect(
      view(
        finalRanking(
          qualification: qualification(dsq: ['a']),
          elimination: e,
          dsqEffect: DsqEffect.annulAll,
        ),
      ),
      [
        ['b', 1, 'bracket'],
        ['c', 2, 'bracket'],
        ['d', 3, 'bracket'],
        ['e', 4, 'qualification'],
        ['f', 5, 'qualification'],
      ],
    );
  });

  test('without a third-place match semi-final losers share third', () {
    final e = bracket(
      q,
      third: false,
      (b) => [
        ...play(b, 'm11', 'a', 'd', 1, 0),
        ...play(b, 'm12', 'c', 'b', 0, 1),
        ...play(b, 'm21', 'a', 'b', 1, 0),
      ],
    );
    expect(
      view(
        finalRanking(
          qualification: q,
          elimination: e,
          dsqEffect: DsqEffect.annulAll,
        ),
      ),
      [
        ['a', 1, 'bracket'],
        ['b', 2, 'bracket'],
        ['c', 3, 'bracket'],
        ['d', 3, 'bracket'],
        ['e', 5, 'qualification'],
        ['f', 6, 'qualification'],
      ],
    );
  });

  test('void final: both finalists take the final loser place', () {
    final e = bracket(
      q,
      (b) => [
        ...play(b, 'm11', 'a', 'd', 1, 0),
        ...play(b, 'm12', 'c', 'b', 0, 1),
        b.statusChanged('a', 'withdrawn'),
        b.statusChanged('b', 'withdrawn'),
        ...play(b, 'm3', 'd', 'c', 0, 1),
      ],
    );
    expect(e.bySlot('r2:p1').result.status, 'void');
    // Место 1 вакантно, a и b делят 2-е (занимают два места) → бой за 3-е
    // даёт 4 и 5 (нумерация «1 + число участников в предыдущих группах»).
    expect(
      view(
        finalRanking(
          qualification: q,
          elimination: e,
          dsqEffect: DsqEffect.annulAll,
        ),
      ),
      [
        ['a', 2, 'bracket'],
        ['b', 2, 'bracket'],
        ['c', 4, 'bracket'],
        ['d', 5, 'bracket'],
        ['e', 6, 'qualification'],
        ['f', 7, 'qualification'],
      ],
    );
  });

  test('unplayed final (5c): both finalists absent — no 1st place, both '
      'finalists 2nd, the bronze match gives 4th and 5th, no gold', () {
    final e = bracket(
      q,
      (b) => [
        ...play(b, 'm11', 'a', 'd', 1, 0),
        ...play(b, 'm12', 'c', 'b', 0, 1),
        b.statusChanged('a', 'dns'),
        b.statusChanged('b', 'dns'),
        ...play(b, 'm3', 'd', 'c', 0, 1),
      ],
    );
    expect(e.bySlot('r2:p1').result.status, 'void');
    final ranking = finalRanking(
      qualification: q,
      elimination: e,
      dsqEffect: DsqEffect.annulAll,
    );
    expect(view(ranking), [
      ['a', 2, 'bracket'],
      ['b', 2, 'bracket'],
      ['c', 4, 'bracket'],
      ['d', 5, 'bracket'],
      ['e', 6, 'qualification'],
      ['f', 7, 'qualification'],
    ]);
    // В медальном зачёте золото не выдаётся: два серебра, бронзы нет
    // (4-е место — не медаль).
    final medals = teamStanding(
      params: const TeamStandingParams(groupBy: 'country', mode: 'medals'),
      competitions: [ranking!],
      groupOfEntry: const {'a': 'A', 'b': 'B', 'c': 'C', 'd': 'D'},
    );
    expect(
      [
        for (final r in medals) [r.groupKey, r.rank, r.medals],
      ],
      [
        [
          'A',
          1,
          [0, 1, 0],
        ],
        [
          'B',
          1,
          [0, 1, 0],
        ],
      ],
    );
  });

  test('unplayed final (5c): the finalists\' bracket dns leaves their '
      'qualification status, total and team-standing points untouched', () {
    final e = bracket(
      q,
      (b) => [
        ...play(b, 'm11', 'a', 'd', 1, 0),
        ...play(b, 'm12', 'c', 'b', 0, 1),
        b.statusChanged('a', 'dns'),
        b.statusChanged('b', 'dns'),
        ...play(b, 'm3', 'd', 'c', 0, 1),
      ],
    );
    expect(e.bySlot('r2:p1').result.status, 'void');
    // The bracket stage holds the dns; the qualification rows are its own.
    expect(e.statuses['a'], EntryStatus.dns);
    final rows = {for (final r in q.standings) r.entryId: r};
    for (final (id, total) in [('a', 6), ('b', 5)]) {
      expect(rows[id]!.status, EntryStatus.active, reason: id);
      expect(rows[id]!.total, total, reason: id);
      expect(rows[id]!.qualified, isTrue, reason: id);
    }
    // qualification_total: a bracket dns excludes no one (only a bracket
    // dsq under annul_all does).
    for (final effect in DsqEffect.values) {
      final withBracket = qualificationTotals(
        qualification: q,
        elimination: e,
        dsqEffect: effect,
      );
      expect(
        withBracket,
        qualificationTotals(qualification: q, dsqEffect: effect),
        reason: effect.name,
      );
      expect(withBracket['a'], 6);
      expect(withBracket['b'], 5);
    }
    // Their team points (best 3 of a group) are the same as without it.
    const params = TeamStandingParams(
      groupBy: 'country',
      mode: 'qualification_total',
      bestN: 3,
      tiebreak: 'best_member',
    );
    List<Object?> points(Map<String, int> totals) => [
      for (final r in teamStanding(
        params: params,
        competitions: const [],
        programTotals: [totals],
        groupOfEntry: const {'a': 'A', 'b': 'B', 'c': 'A', 'd': 'B'},
      ))
        [r.groupKey, r.rank, r.points],
    ];
    expect(
      points(
        qualificationTotals(
          qualification: q,
          elimination: e,
          dsqEffect: DsqEffect.annulAll,
        ),
      ),
      points(
        qualificationTotals(qualification: q, dsqEffect: DsqEffect.annulAll),
      ),
    );
  });

  test('void third-place match: both take the third-place loser place', () {
    final e = bracket(
      q,
      (b) => [
        ...play(b, 'm11', 'a', 'd', 1, 0),
        ...play(b, 'm12', 'c', 'b', 0, 1),
        ...play(b, 'm21', 'a', 'b', 1, 0),
        b.statusChanged('c', 'withdrawn'),
        b.statusChanged('d', 'withdrawn'),
      ],
    );
    expect(e.bySlot('third').result.status, 'void');
    expect(
      view(
        finalRanking(
          qualification: q,
          elimination: e,
          dsqEffect: DsqEffect.annulAll,
        ),
      ),
      [
        ['a', 1, 'bracket'],
        ['b', 2, 'bracket'],
        ['c', 4, 'bracket'],
        ['d', 4, 'bracket'],
        ['e', 6, 'qualification'],
        ['f', 7, 'qualification'],
      ],
    );
  });

  final q8 = qualification8();

  test('size 8: quarter-final losers share 5th, walkover loser included', () {
    final e = bracket8(
      q8,
      (b) => [
        ...play(b, 'm11', 'a', 'h', 1, 0),
        ...play(b, 'm12', 'e', 'd', 0, 1),
        b.statusChanged('f', 'withdrawn'), // m13: c проходит по неявке f
        ...play(b, 'm14', 'g', 'b', 0, 1),
        ...play(b, 'm21', 'a', 'd', 1, 0),
        ...play(b, 'm22', 'c', 'b', 0, 1),
        ...play(b, 'm31', 'a', 'b', 1, 0),
        ...play(b, 'm3', 'd', 'c', 0, 1),
      ],
    );
    expect(e.bySlot('r1:p3').result.method, 'walkover');
    expect(
      view(
        finalRanking(
          qualification: q8,
          elimination: e,
          dsqEffect: DsqEffect.annulAll,
        ),
      ),
      [
        ['a', 1, 'bracket'],
        ['b', 2, 'bracket'],
        ['c', 3, 'bracket'],
        ['d', 4, 'bracket'],
        ['e', 5, 'bracket'],
        ['f', 5, 'bracket'],
        ['g', 5, 'bracket'],
        ['h', 5, 'bracket'],
        ['i', 9, 'qualification'],
        ['j', 10, 'qualification'],
      ],
    );
  });

  test('size 8: a void first-round match puts both entries at that round '
      'loser place', () {
    final e = bracket8(
      q8,
      (b) => [
        ...play(b, 'm11', 'a', 'h', 1, 0),
        b.statusChanged('e', 'withdrawn'), // m12: e и d — двойная неявка
        b.statusChanged('d', 'withdrawn'),
        ...play(b, 'm13', 'c', 'f', 1, 0),
        ...play(b, 'm14', 'g', 'b', 0, 1),
        // m21: a проходит без соперника (bye)
        ...play(b, 'm22', 'c', 'b', 0, 1),
        ...play(b, 'm31', 'a', 'b', 1, 0),
        // m3: у c нет соперника (проигравший m21 — пусто) → bye
      ],
    );
    expect(e.bySlot('r1:p2').result.status, 'void');
    expect(e.bySlot('third').winner, 'c');
    // Проигравшего боя за 3-е нет, и это не void → вакансии нет, 1/8 — 4-е.
    expect(
      view(
        finalRanking(
          qualification: q8,
          elimination: e,
          dsqEffect: DsqEffect.annulAll,
        ),
      ),
      [
        ['a', 1, 'bracket'],
        ['b', 2, 'bracket'],
        ['c', 3, 'bracket'],
        ['d', 4, 'bracket'],
        ['e', 4, 'bracket'],
        ['f', 4, 'bracket'],
        ['g', 4, 'bracket'],
        ['h', 4, 'bracket'],
        ['i', 9, 'qualification'],
        ['j', 10, 'qualification'],
      ],
    );
  });

  test('an entry in two bracket places (and one in none) gives no ranking', () {
    // a — в финале и (через override) в бою за 3-е; d не попадает никуда.
    final e = bracket(
      q,
      (b) => [
        ...play(b, 'm11', 'a', 'd', 1, 0),
        ...play(b, 'm12', 'c', 'b', 0, 1),
        b.override('m3', 1, 'a'),
        ...play(b, 'm21', 'a', 'b', 1, 0),
        ...play(b, 'm3', 'a', 'c', 1, 0),
      ],
    );
    expect(e.matches.every((m) => m.result.status == 'decided'), isTrue);
    expect(e.flags.map((f) => '${f.code}:${f.ref}'), [
      'bracket_conflict:entry:a',
    ]);
    expect(
      finalRanking(
        qualification: q,
        elimination: e,
        dsqEffect: DsqEffect.annulAll,
      ),
      isNull,
    );
  });

  test('incomplete bracket gives no ranking yet', () {
    final e = bracket(q, (b) => play(b, 'm11', 'a', 'd', 1, 0));
    expect(
      finalRanking(
        qualification: q,
        elimination: e,
        dsqEffect: DsqEffect.annulAll,
      ),
      isNull,
    );
  });

  test(
    'qualification only: shared positions share places; dns has no place',
    () {
      final b = EventBuilder(stageId: 'q');
      final state = foldQualification(
        const QualificationSnapshot(
          stageId: 'q',
          params: qParams,
          entryIds: ['a', 'b', 'c', 'd'],
          advanceCount: null,
        ),
        [
          ...b.end('a', 1, [1, 1, 1, 1, 1, 0]),
          ...b.end('b', 1, [1, 1, 0, 0, 0, 0]),
          ...b.end('c', 1, [1, 1, 0, 0, 0, 0]),
          b.statusChanged('d', 'dns'),
        ],
      );
      expect(
        view(finalRanking(qualification: state, dsqEffect: DsqEffect.annulAll)),
        [
          ['a', 1, 'qualification'],
          ['b', 2, 'qualification'],
          ['c', 2, 'qualification'],
          ['d', null, 'excluded'],
        ],
      );
    },
  );

  group('forfeit_remaining (polish debt)', () {
    test('a dsq after the last match keeps the places already earned', () {
      final e = bracket(
        q,
        (b) => [
          ...play(b, 'm11', 'a', 'd', 1, 0),
          ...play(b, 'm12', 'c', 'b', 0, 1),
          ...play(b, 'm21', 'a', 'b', 1, 0),
          ...play(b, 'm3', 'd', 'c', 0, 1),
          b.statusChanged('a', 'dsq'),
        ],
      );
      expect(
        view(
          finalRanking(
            qualification: q,
            elimination: e,
            dsqEffect: DsqEffect.forfeitRemaining,
          ),
        ),
        [
          ['a', 1, 'bracket'],
          ['b', 2, 'bracket'],
          ['c', 3, 'bracket'],
          ['d', 4, 'bracket'],
          ['e', 5, 'qualification'],
          ['f', 6, 'qualification'],
        ],
      );
    });

    test('a dsq before the final forfeits it: the opponent wins by '
        'walkover', () {
      final e = bracket(
        q,
        (b) => [
          ...play(b, 'm11', 'a', 'd', 1, 0),
          ...play(b, 'm12', 'c', 'b', 0, 1),
          b.statusChanged('a', 'dsq'),
          ...play(b, 'm3', 'd', 'c', 0, 1),
        ],
      );
      expect(e.bySlot('r2:p1').result.method, 'walkover');
      expect(
        view(
          finalRanking(
            qualification: q,
            elimination: e,
            dsqEffect: DsqEffect.forfeitRemaining,
          ),
        ).take(2),
        [
          ['b', 1, 'bracket'],
          ['a', 2, 'bracket'],
        ],
      );
    });
  });
}
