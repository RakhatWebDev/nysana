import 'package:nysana_core/nysana_core.dart';
import 'package:test/test.dart';

import '../support/event_builder.dart';

const params = BracketParams(
  size: FixedBracketSize(4),
  thirdPlace: true,
  dsqEffect: DsqEffect.annulAll,
  match: MatchCumulativeParams(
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

const slots = {'m11': 'r1:p1', 'm12': 'r1:p2', 'm21': 'r2:p1', 'm3': 'third'};

EliminationState fold(List<String?> seeds, List<Event> events) =>
    foldElimination(
      EliminationSnapshot(
        stageId: 'stage-1',
        params: params,
        size: 4,
        seeds: seeds,
        matchSlots: slots,
      ),
      events,
    );

/// Один раунд из одной стрелы для каждой стороны + match.completed.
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

List<Object?> view(EliminationState s) => [
  for (final m in s.matches)
    [m.slot.key, m.entry1, m.entry2, m.result.method, m.winner],
];

List<String> codes(List<StageFlag> f) => [
  for (final x in f) '${x.code}:${x.ref}',
];

void main() {
  test('full bracket with third place', () {
    final b = EventBuilder();
    final s = fold(
      ['a', 'b', 'c', 'd'],
      [
        ...play(b, 'm11', 'a', 'd', 1, 0),
        ...play(b, 'm12', 'c', 'b', 0, 1),
        ...play(b, 'm21', 'a', 'b', 1, 0),
        ...play(b, 'm3', 'd', 'c', 0, 1),
      ],
    );
    expect(view(s), [
      ['r1:p1', 'a', 'd', 'score', 'a'],
      ['r1:p2', 'c', 'b', 'score', 'b'],
      ['r2:p1', 'a', 'b', 'score', 'a'],
      ['third', 'd', 'c', 'score', 'c'],
    ]);
    expect(s.flags, isEmpty);
    expect(s.bySlot('third').loser, 'd');
  });

  test('missing seed is a bye', () {
    final s = fold(['a', 'b', 'c'], []);
    expect(view(s).first, ['r1:p1', 'a', null, 'bye', 'a']);
    // Финал: a уже есть, вторая сторона ждёт несыгранный r1:p2 — это не bye.
    expect(view(s)[2], ['r2:p1', 'a', null, 'none', null]);
  });

  test('dns before the match is a walkover and cascades into third place', () {
    final b = EventBuilder();
    final s = fold(
      ['a', 'b', 'c', 'd'],
      [b.statusChanged('d', 'dns'), ...play(b, 'm12', 'c', 'b', 0, 1)],
    );
    expect(view(s)[0], ['r1:p1', 'a', 'd', 'walkover', 'a']);
    expect(view(s)[3], ['third', 'd', 'c', 'walkover', 'c']);
  });

  test(
    'double absence leaves an empty slot that the next opponent passes as a bye',
    () {
      final b = EventBuilder();
      final s = fold(
        ['a', 'b', 'c', 'd'],
        [
          b.statusChanged('a', 'dns'),
          b.statusChanged('d', 'withdrawn'),
          ...play(b, 'm12', 'c', 'b', 0, 1),
        ],
      );
      expect(view(s)[0], ['r1:p1', 'a', 'd', 'double_walkover', null]);
      expect(view(s)[2], ['r2:p1', null, 'b', 'bye', 'b']);
      expect(view(s)[3], ['third', null, 'c', 'bye', 'c']);
    },
  );

  test(
    'correcting a match after the next one started raises bracket_conflict',
    () {
      final b = EventBuilder();
      final a1 = b.roundArrows('m11', 1, 1, 'a', [1]);
      final d1 = b.roundArrows('m11', 1, 2, 'd', [0]);
      final finalA = b.roundArrows('m21', 1, 1, 'a', [1]);
      final finalASubmit = b.roundSubmit('m21', 1, 1, 'a');
      final finalDone = b.matchCompleted('m21');
      final base = [
        a1, b.roundSubmit('m11', 1, 1, 'a'),
        d1, b.roundSubmit('m11', 1, 2, 'd'),
        b.matchCompleted('m11'),
        ...play(b, 'm12', 'c', 'b', 0, 1),
        finalA, finalASubmit,
        ...b.round('m21', 1, 2, 'b', [0]),
        finalDone,
        b.correct(a1, arrows([0])),
        b.correct(d1, arrows([1])), // теперь m11 выигрывает d
      ];
      final conflicted = fold(['a', 'b', 'c', 'd'], base);
      expect(conflicted.bySlot('r1:p1').winner, 'd');
      expect(
        conflicted.bySlot('r2:p1').entry1,
        'a',
        reason: 'no silent rewrite',
      );
      // a «прилип» к финалу и одновременно — расчётный проигравший m11 в
      // бою за 3-е: два живых слота.
      expect(codes(conflicted.flags), [
        'bracket_conflict:entry:a',
        'bracket_conflict:m21:1',
      ]);

      final keepEvents = [...base, b.override('m21', 1, 'a')];
      final keep = fold(['a', 'b', 'c', 'd'], keepEvents);
      expect(codes(keep.flags), ['bracket_conflict:entry:a']);
      expect(keep.bySlot('r2:p1').entry1, 'a');
      expect(keep.bySlot('third').entry1, 'a');

      final keepFixed = fold(
        ['a', 'b', 'c', 'd'],
        [...keepEvents, b.override('m3', 1, 'd')],
      );
      expect(keepFixed.flags, isEmpty);
      expect(keepFixed.bySlot('third').entry1, 'd');

      final redo = fold(
        ['a', 'b', 'c', 'd'],
        [
          ...base,
          b.voidEvent(finalA),
          b.voidEvent(finalASubmit),
          b.voidEvent(finalDone),
        ],
      );
      expect(redo.flags, isEmpty);
      expect(redo.bySlot('r2:p1').entry1, 'd');
    },
  );

  test('an entry overridden into two slots of one round is a conflict', () {
    final b = EventBuilder();
    final s = fold(['a', 'b', 'c', 'd'], [b.override('m12', 1, 'a')]);
    expect(view(s).take(2), [
      ['r1:p1', 'a', 'd', 'none', null],
      ['r1:p2', 'a', 'b', 'none', null],
    ]);
    expect(codes(s.flags), ['bracket_conflict:entry:a']);
  });

  test('seed swap changes first-round pairs', () {
    final b = EventBuilder();
    final s = fold(['a', 'b', 'c', 'd'], [b.seedSwap(1, 2)]);
    expect(view(s).take(2), [
      ['r1:p1', 'b', 'd', 'none', null],
      ['r1:p2', 'c', 'a', 'none', null],
    ]);
  });

  test('voiding match.completed brings back completion_missing', () {
    final b = EventBuilder();
    final events = play(b, 'm11', 'a', 'd', 1, 0);
    final s = fold(['a', 'b', 'c', 'd'], [...events, b.voidEvent(events.last)]);
    expect(codes(s.flags), ['match_completion_missing:m11']);
  });

  test('voiding match.completed twice is a no-op, not an orphan', () {
    final b = EventBuilder();
    final events = play(b, 'm11', 'a', 'd', 1, 0);
    final s = fold(
      ['a', 'b', 'c', 'd'],
      [...events, b.voidEvent(events.last), b.voidEvent(events.last)],
    );
    expect(codes(s.flags), ['match_completion_missing:m11']);
  });

  test('voiding a void of match.completed is a no-op, not an orphan', () {
    final b = EventBuilder();
    final events = play(b, 'm11', 'a', 'd', 1, 0);
    final v1 = b.voidEvent(events.last);
    final s = fold(['a', 'b', 'c', 'd'], [...events, v1, b.voidEvent(v1)]);
    expect(codes(s.flags), ['match_completion_missing:m11']);
  });

  test('unknown match and bad seed are invalid references', () {
    final b = EventBuilder();
    final unknown = b.matchCompleted('m99');
    final swap = b.seedSwap(1, 9);
    final s = fold(['a', 'b', 'c', 'd'], [unknown, swap]);
    expect(codes(s.flags), [
      'invalid_value:${unknown.eventId}',
      'invalid_value:${swap.eventId}',
    ]);
  });

  group('score.voided annuls stage-level events (P1c)', () {
    test('annulling an override returns the side to the sticky logic', () {
      final b = EventBuilder();
      final a1 = b.roundArrows('m11', 1, 1, 'a', [1]);
      final d1 = b.roundArrows('m11', 1, 2, 'd', [0]);
      final base = [
        a1,
        b.roundSubmit('m11', 1, 1, 'a'),
        d1,
        b.roundSubmit('m11', 1, 2, 'd'),
        b.matchCompleted('m11'),
        ...play(b, 'm12', 'c', 'b', 0, 1),
        ...play(b, 'm21', 'a', 'b', 1, 0),
        b.correct(a1, arrows([0])),
        b.correct(d1, arrows([1])),
      ];
      final keep = b.override('m21', 1, 'a');
      expect(codes(fold(['a', 'b', 'c', 'd'], [...base, keep]).flags), [
        'bracket_conflict:entry:a',
      ]);
      final annulled = fold(
        ['a', 'b', 'c', 'd'],
        [...base, keep, b.voidEvent(keep)],
      );
      expect(codes(annulled.flags), [
        'bracket_conflict:entry:a',
        'bracket_conflict:m21:1',
      ]);
      expect(annulled.bySlot('r2:p1').entry1, 'a', reason: 'sticky by score');
    });

    test('annulling a dns makes the entry active again', () {
      final b = EventBuilder();
      final dns = b.statusChanged('d', 'dns');
      final s = fold(['a', 'b', 'c', 'd'], [dns, b.voidEvent(dns)]);
      expect(view(s)[0], ['r1:p1', 'a', 'd', 'none', null]);
      expect(s.statuses['d'], EntryStatus.active);
      expect(s.flags, isEmpty);
    });

    test('annulling a seed swap and a legacy result', () {
      final b = EventBuilder();
      final swap = b.seedSwap(1, 2);
      final legacy = b.legacyResult('m11', 'a');
      final s = fold(
        ['a', 'b', 'c', 'd'],
        [swap, legacy, b.voidEvent(swap), b.voidEvent(legacy)],
      );
      expect(view(s).take(2), [
        ['r1:p1', 'a', 'd', 'none', null],
        ['r1:p2', 'c', 'b', 'none', null],
      ]);
      expect(s.flags, isEmpty);
      expect(s.notes, isEmpty);
    });

    test('annulment does not depend on order', () {
      final b = EventBuilder();
      final swap = b.seedSwap(1, 2);
      final annul = b.voidEvent(swap);
      // Void «увидел» этап раньше, чем цель: в порядке свёртки он первый.
      final early = Event.fromJson({
        ...annul.toJson(),
        'stage_event_no': null,
        'unit_id': 'u:head',
        'unit_event_no': 1,
        'stage_event_no_seen': 0,
      });
      expect(orderEvents([swap, early]).first, early);
      final s = fold(['a', 'b', 'c', 'd'], [swap, early]);
      expect(view(s).first, ['r1:p1', 'a', 'd', 'none', null]);
      expect(s.flags, isEmpty);
    });

    test('a void of an annulling void is a no-op', () {
      final b = EventBuilder();
      final swap = b.seedSwap(1, 2);
      final annul = b.voidEvent(swap);
      final s = fold(['a', 'b', 'c', 'd'], [swap, annul, b.voidEvent(annul)]);
      expect(view(s).first, ['r1:p1', 'a', 'd', 'none', null]);
      expect(s.flags, isEmpty);
    });

    test('two voids of an unknown-match completion leave no flags', () {
      final b = EventBuilder();
      final unknown = b.matchCompleted('m99');
      final s = fold(
        ['a', 'b', 'c', 'd'],
        [unknown, b.voidEvent(unknown), b.voidEvent(unknown)],
      );
      expect(s.flags, isEmpty);
    });

    test('two voids of a status for an unknown entry leave no flags', () {
      final b = EventBuilder();
      final ghost = b.statusChanged('ghost', 'dns');
      final s = fold(
        ['a', 'b', 'c', 'd'],
        [ghost, b.voidEvent(ghost), b.voidEvent(ghost)],
      );
      expect(s.flags, isEmpty);
    });

    test('voiding an unknown-match event clears its invalid_value', () {
      final b = EventBuilder();
      final unknown = b.matchCompleted('m99');
      final v1 = b.voidEvent(unknown);
      final s = fold(['a', 'b', 'c', 'd'], [unknown, v1, b.voidEvent(v1)]);
      expect(s.flags, isEmpty);
    });
  });

  test('seed below 1 is an invalid reference, not a crash', () {
    final b = EventBuilder();
    final swap = b.seedSwap(0, 2);
    final s = fold(['a', 'b', 'c', 'd'], [swap]);
    expect(codes(s.flags), ['invalid_value:${swap.eventId}']);
    expect(view(s).first, ['r1:p1', 'a', 'd', 'none', null]);
  });

  test('two entries scored on one side of a match is a conflict, and the '
      'match is not decided', () {
    final b = EventBuilder();
    final s = fold(
      ['a', 'b', 'c', 'd'],
      [
        ...b.round('m11', 1, 1, 'a', [1]),
        ...b.round('m11', 1, 1, 'c', [0]),
        ...b.round('m11', 1, 2, 'd', [0]),
        b.matchCompleted('m11'),
      ],
    );
    expect(s.bySlot('r1:p1').winner, isNull);
    expect(
      codes(s.flags),
      containsAll(['bracket_conflict:m11:1', 'match_completion_invalid:m11']),
    );
  });

  test('voiding a shootoff measurement removes it', () {
    final b = EventBuilder();
    final measured = b.measured('m11', 1, 'a', 10);
    final s = fold(['a', 'b', 'c', 'd'], [measured, b.voidEvent(measured)]);
    expect(s.flags, isEmpty);
    expect(s.bySlot('r1:p1').result.status, 'pending');
  });
}
