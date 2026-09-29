import 'package:nysana_core/nysana_core.dart';
import 'package:test/test.dart';

import '../support/event_builder.dart';

const puta = MatchCumulativeParams(
  rounds: 2,
  arrowsPerRound: 3,
  arrowValues: [0, 1],
  input: 'per_arrow',
  entryMode: 'single',
  shootoff: [
    ArrowsPhase(arrows: 3, arrowValues: [0, 1]),
    ArrowsPhase(arrows: 1, arrowValues: [0, 1]),
    ClosestToCenterPhase(measure: 'mm'),
  ],
);

const jamby = MatchCumulativeParams(
  rounds: 1,
  arrowsPerRound: 1,
  arrowValues: [0, 1],
  input: 'per_arrow',
  entryMode: 'single',
  shootoff: [
    ArrowsPhase(arrows: 1, arrowValues: [0, 1, 2, 3, 4, 5]),
  ],
);

MatchResult decide(
  List<Event> events, {
  MatchCumulativeParams p = puta,
  String? e1 = 'x',
  String? e2 = 'y',
  bool a1 = true,
  bool a2 = true,
  Map<int, int> mm = const {},
  int? judged,
  String? legacy,
  bool completed = false,
}) {
  final ledger = SubjectLedger(matchValueValidator(p, {'m'}));
  for (final e in orderEvents(events)) {
    ledger.apply(e);
  }
  return decideMatch(
    MatchInputs(
      matchId: 'm',
      entry1: e1,
      entry2: e2,
      available1: a1,
      available2: a2,
      measuredMm: mm,
      judgedWinnerSide: judged,
      legacyWinnerEntry: legacy,
      completedEventId: completed ? 'done-1' : null,
      completedAtMs: completed ? 7000 : null,
    ),
    p,
    ledger,
  );
}

List<Event> rounds(
  EventBuilder b,
  List<List<int?>> side1,
  List<List<int?>> side2,
) => [
  for (var r = 0; r < side1.length; r++)
    ...b.round('m', r + 1, 1, 'x', side1[r]),
  for (var r = 0; r < side2.length; r++)
    ...b.round('m', r + 1, 2, 'y', side2[r]),
];

List<String> codes(List<StageFlag> f) => [
  for (final x in f) '${x.code}:${x.ref}',
];

void main() {
  test('decided by score once both sides submitted every round', () {
    final b = EventBuilder();
    final r = decide([
      ...rounds(
        b,
        [
          [1, 1, 1],
          [1, 0, 0],
        ],
        [
          [1, 0, 0],
          [0, 0, 0],
        ],
      ),
    ], completed: true);
    expect(
      [r.status, r.method, r.winnerSide, r.total1, r.total2],
      ['decided', 'score', 1, 4, 1],
    );
    expect(r.flags, isEmpty);
  });

  test('live totals include unsubmitted input but do not decide', () {
    final b = EventBuilder();
    final r = decide([
      ...b.round('m', 1, 1, 'x', [1, 1, 1]),
      b.roundArrows('m', 1, 2, 'y', [0, 0, null]),
    ]);
    expect(
      [r.status, r.total1, r.total2, r.rounds2],
      [
        'in_progress',
        3,
        0,
        [0, null],
      ],
    );
    expect(r.winnerSide, isNull);
  });

  test('tie goes through shootoff phases in order', () {
    final b = EventBuilder();
    final base = rounds(
      b,
      [
        [1, 1, 0],
        [0, 0, 0],
      ],
      [
        [0, 1, 1],
        [0, 0, 0],
      ],
    );
    final phase1Tie = [
      ...b.shootoff('m', 1, 'x', 1, [1, 0, 0]),
      ...b.shootoff('m', 2, 'y', 1, [0, 0, 1]),
    ];
    final phase2 = [
      ...b.shootoff('m', 1, 'x', 2, [0]),
      ...b.shootoff('m', 2, 'y', 2, [1]),
    ];
    final r = decide([...base, ...phase1Tie, ...phase2], completed: true);
    expect([r.status, r.method, r.winnerSide], ['decided', 'shootoff', 2]);
  });

  test('closest to center: smaller distance wins, equal waits for judge', () {
    final b = EventBuilder();
    final tied = [
      ...rounds(
        b,
        [
          [1, 0, 0],
          [0, 0, 0],
        ],
        [
          [0, 0, 1],
          [0, 0, 0],
        ],
      ),
      ...b.shootoff('m', 1, 'x', 1, [1, 1, 1]),
      ...b.shootoff('m', 2, 'y', 1, [1, 1, 1]),
      ...b.shootoff('m', 1, 'x', 2, [1]),
      ...b.shootoff('m', 2, 'y', 2, [1]),
    ];
    final measured = decide(tied, mm: {1: 40, 2: 12}, completed: true);
    expect([measured.method, measured.winnerSide], ['measured', 2]);
    final equal = decide(tied, mm: {1: 20, 2: 20});
    expect([equal.status, equal.winnerSide], ['in_progress', null]);
    expect(codes(equal.flags), ['shootoff_exhausted:m']);
    final unmeasured = decide(tied, mm: {1: 20});
    expect(unmeasured.flags, isEmpty, reason: 'one distance is not a tie');
    final judged = decide(tied, mm: {1: 20, 2: 20}, judged: 1, completed: true);
    expect([judged.method, judged.winnerSide], ['judged', 1]);
    expect(judged.flags, isEmpty);
  });

  test('exhausted phases flag shootoff_exhausted until judged', () {
    final b = EventBuilder();
    final events = [
      ...b.round('m', 1, 1, 'x', [1]),
      ...b.round('m', 1, 2, 'y', [1]),
      ...b.shootoff('m', 1, 'x', 1, [4]),
      ...b.shootoff('m', 2, 'y', 1, [4]),
    ];
    final open = decide(events, p: jamby);
    expect(codes(open.flags), ['shootoff_exhausted:m']);
    final closed = decide(events, p: jamby, judged: 2, completed: true);
    expect(
      [closed.method, closed.winnerSide, closed.flags],
      ['judged', 2, isEmpty],
    );
  });

  test('walkover, bye and double walkover', () {
    final b = EventBuilder();
    expect(
      [decide([], a2: false).method, decide([], a2: false).winnerSide],
      ['walkover', 1],
    );
    final bye = decide(
      [],
      e1: null,
      a1: false,
    ); // пустой слот всегда недоступен
    expect([bye.method, bye.winnerSide], ['bye', 2]);
    final dbl = decide([], a1: false, a2: false);
    expect(
      [dbl.status, dbl.method, dbl.winnerSide],
      ['void', 'double_walkover', null],
    );
    // Сторона ждёт матч-источник — это не bye.
    final waiting = decideMatch(
      const MatchInputs(
        matchId: 'm',
        entry1: 'x',
        entry2: null,
        available1: true,
        available2: false,
        sidePending: true,
      ),
      puta,
      SubjectLedger(matchValueValidator(puta, {'m'})),
    );
    expect([waiting.status, waiting.winnerSide], ['pending', null]);
    // Уже решённый по очкам матч не превращается в walkover при поздней дисквалификации.
    final played = decide(
      rounds(
        b,
        [
          [1, 1, 1],
          [1, 1, 1],
        ],
        [
          [0, 0, 0],
          [0, 0, 0],
        ],
      ),
      a1: false,
      completed: true,
    );
    expect([played.method, played.winnerSide], ['score', 1]);
  });

  test('legacy result decides with a note; unknown winner is invalid', () {
    final ok = decide([], legacy: 'y');
    expect([ok.status, ok.method, ok.winnerSide], ['decided', 'legacy', 2]);
    expect(codes(ok.notes), ['legacy_no_score:m']);
    expect(ok.flags, isEmpty);
    final bad = decide([], legacy: 'zzz');
    expect(codes(bad.flags), ['invalid_value:m']);
  });

  test('completion in force is carried into the result and its JSON', () {
    final done = decide([], a2: false, completed: true);
    expect(
      [done.method, done.completedEventId, done.completedAtMs],
      ['walkover', 'done-1', 7000],
    );
    expect(done.toJson(), containsPair('completed_event_id', 'done-1'));
    expect(done.toJson(), containsPair('completed_at_ms', 7000));
    final none = decide([]);
    expect([none.completedEventId, none.completedAtMs], [null, null]);
  });

  test('completion flags', () {
    final b = EventBuilder();
    final decided = rounds(
      b,
      [
        [1, 1, 1],
        [1, 1, 1],
      ],
      [
        [0, 0, 0],
        [0, 0, 0],
      ],
    );
    expect(codes(decide(decided).flags), ['match_completion_missing:m']);
    expect(codes(decide([], completed: true).flags), [
      'match_completion_invalid:m',
    ]);
    expect(
      decide([], a2: false).flags,
      isEmpty,
      reason: 'walkover needs no completion',
    );
  });

  group('decideMatch branches (polish debt)', () {
    List<Event> tiedThroughArrows(EventBuilder b) => [
      ...rounds(
        b,
        [
          [1, 0, 0],
          [0, 0, 0],
        ],
        [
          [0, 0, 1],
          [0, 0, 0],
        ],
      ),
      ...b.shootoff('m', 1, 'x', 1, [1, 1, 1]),
      ...b.shootoff('m', 2, 'y', 1, [1, 1, 1]),
      ...b.shootoff('m', 1, 'x', 2, [1]),
      ...b.shootoff('m', 2, 'y', 2, [1]),
    ];

    test('the judge overrides the measurement', () {
      final r = decide(
        tiedThroughArrows(EventBuilder()),
        mm: {1: 40, 2: 12},
        judged: 1,
        completed: true,
      );
      expect([r.method, r.winnerSide], ['judged', 1]);
    });

    test('measure: judged waits for the judge without a flag', () {
      const judgedPhase = MatchCumulativeParams(
        rounds: 2,
        arrowsPerRound: 3,
        arrowValues: [0, 1],
        input: 'per_arrow',
        entryMode: 'single',
        shootoff: [
          ArrowsPhase(arrows: 3, arrowValues: [0, 1]),
          ArrowsPhase(arrows: 1, arrowValues: [0, 1]),
          ClosestToCenterPhase(measure: 'judged'),
        ],
      );
      final events = tiedThroughArrows(EventBuilder());
      final waiting = decide(events, p: judgedPhase, mm: {1: 5, 2: 50});
      expect([waiting.status, waiting.winnerSide], ['in_progress', null]);
      expect(waiting.flags, isEmpty, reason: 'mm is ignored when judged');
      final judged = decide(events, p: judgedPhase, judged: 2, completed: true);
      expect([judged.method, judged.winnerSide], ['judged', 2]);
    });

    test('a judge decision is ignored while an earlier phase awaits input', () {
      final b = EventBuilder();
      final r = decide([
        ...rounds(
          b,
          [
            [1, 0, 0],
            [0, 0, 0],
          ],
          [
            [0, 0, 1],
            [0, 0, 0],
          ],
        ),
      ], judged: 1);
      expect([r.status, r.winnerSide], ['in_progress', null]);
    });

    test('a side that becomes unavailable mid-match loses by walkover', () {
      final b = EventBuilder();
      final r = decide([
        ...b.round('m', 1, 1, 'x', [1, 1, 0]),
        ...b.round('m', 1, 2, 'y', [1, 1, 1]),
      ], a2: false);
      expect([r.status, r.method, r.winnerSide], ['decided', 'walkover', 1]);
    });
  });

  test('matchValueValidator checks match, round, phase and input mode', () {
    final v = matchValueValidator(puta, {'m'});
    const ok = ArrowsValue([1, 0, 1]);
    expect(v(const RoundSubject('m', 1, 1, 'x'), ok), isNull);
    expect(v(const RoundSubject('zz', 1, 1, 'x'), ok), 'unknown_subject');
    expect(v(const RoundSubject('m', 3, 1, 'x'), ok), 'unknown_subject');
    expect(
      v(const RoundSubject('m', 1, 1, 'x'), const TotalValue(2)),
      'input_mode_mismatch',
    );
    expect(v(const ShootoffSubject('m', 1, 'x', 1), ok), isNull);
    expect(v(const ShootoffSubject('m', 1, 'x', 4), ok), 'unknown_subject');
    expect(
      v(const ShootoffSubject('m', 1, 'x', 3), const ArrowsValue([1])),
      'not_a_scoring_phase',
    );
    expect(v(const EndSubject('x', 1), ok), 'unknown_subject');
  });
}
