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
  dsqEffect: 'annul_all',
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
QualificationState qualification() {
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
        finalRanking(qualification: q, elimination: e, dsqEffect: 'annul_all'),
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
        finalRanking(qualification: q, elimination: e, dsqEffect: 'annul_all'),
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
        finalRanking(qualification: q, elimination: e, dsqEffect: 'annul_all'),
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

  test('incomplete bracket gives no ranking yet', () {
    final e = bracket(q, (b) => play(b, 'm11', 'a', 'd', 1, 0));
    expect(
      finalRanking(qualification: q, elimination: e, dsqEffect: 'annul_all'),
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
      expect(view(finalRanking(qualification: state, dsqEffect: 'annul_all')), [
        ['a', 1, 'qualification'],
        ['b', 2, 'qualification'],
        ['c', 2, 'qualification'],
        ['d', null, 'excluded'],
      ]);
    },
  );
}
