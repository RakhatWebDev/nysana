import 'package:nysana_core/nysana_core.dart';
import 'package:test/test.dart';

import '../support/event_builder.dart';

/// Инвариант (§2.6): у каждого блокирующего флага есть снимающее его
/// событие человека. Сценарий: `before` — события, порождающие флаг `code`
/// по `ref`; `after` — те же события плюс ОДНО снимающее событие (и данные,
/// без которых оно не имеет смысла).
final class Clearing {
  final String name;
  final String ref;
  final List<StageFlag> Function() before;
  final List<StageFlag> Function() after;
  const Clearing(this.name, this.ref, this.before, this.after);
}

const qParams = QualificationParams(
  ends: 2,
  arrowsPerEnd: 3,
  arrowValues: [0, 1],
  input: 'per_arrow',
  entryMode: 'single',
  tiebreak: [TotalTb(), MarkerTb('shootoff')],
);

List<StageFlag> q(List<String> entries, List<Event> events) =>
    foldQualification(
      QualificationSnapshot(
        stageId: 'stage-1',
        params: qParams,
        entryIds: entries,
        advanceCount: 2,
      ),
      events,
    ).flags;

const eParams = BracketParams(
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

List<StageFlag> e(List<Event> events) => foldElimination(
  const EliminationSnapshot(
    stageId: 'stage-1',
    params: eParams,
    size: 4,
    seeds: ['a', 'b', 'c', 'd'],
    matchSlots: {'m11': 'r1:p1', 'm12': 'r1:p2', 'm21': 'r2:p1', 'm3': 'third'},
  ),
  events,
).flags;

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

/// a=6, b=2, c=2 при N=2 — группа tb:2 на границе отбора.
List<Event> boundary(EventBuilder b) => [
  ...b.end('a', 1, [1, 1, 1]),
  ...b.end('a', 2, [1, 1, 1]),
  ...b.end('b', 1, [1, 1, 0]),
  ...b.end('b', 2, [0, 0, 0]),
  ...b.end('c', 1, [1, 0, 1]),
  ...b.end('c', 2, [0, 0, 0]),
];

/// Исправление m11 после начала финала: a «прилип» к финалу (m21:1)
/// и одновременно — расчётный проигравший m11 в бою за 3-е (entry:a).
List<Event> stuckFinal(EventBuilder b) {
  final a1 = b.roundArrows('m11', 1, 1, 'a', [1]);
  final d1 = b.roundArrows('m11', 1, 2, 'd', [0]);
  return [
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
}

Clearing scenario(
  String name,
  String Function(List<Event> base) ref,
  List<Event> Function(EventBuilder b) base,
  List<Event> Function(EventBuilder b, List<Event> base) clear,
  List<StageFlag> Function(List<Event>) fold,
) {
  final b = EventBuilder();
  final events = base(b);
  final cleared = [...events, ...clear(b, events)];
  return Clearing(name, ref(events), () => fold(events), () => fold(cleared));
}

Event byType(List<Event> events, String type) =>
    events.lastWhere((e) => e.type == type);

final Map<String, List<Clearing>> clearingTable = {
  FlagCode.scoreConflict: [
    scenario(
      'two authors disagree → score.corrected by head judge',
      (_) => 'end:a:1',
      (b) => [
        b.endArrows('a', 1, [1, 1, 1]),
        b.endArrows('a', 1, [1, 1, 0], author: 'judge-2'),
      ],
      (b, base) => [
        b.correct(base.first, arrows([1, 1, 1])),
      ],
      (ev) => q(['a', 'b'], ev),
    ),
  ],
  FlagCode.invalidValue: [
    scenario(
      'subject: arrow value 2 on [0,1] → score.corrected',
      (_) => 'end:a:1',
      (b) => [
        b.endArrows('a', 1, [2, 0, 0]),
      ],
      (b, base) => [
        b.correct(base.first, arrows([1, 0, 0])),
      ],
      (ev) => q(['a', 'b'], ev),
    ),
    scenario(
      'event-keyed: status for unknown entry → score.voided of it',
      (base) => base.single.eventId,
      (b) => [b.statusChanged('ghost', 'dns')],
      (b, base) => [b.voidEvent(base.single)],
      (ev) => q(['a', 'b'], ev),
    ),
    scenario(
      'event-keyed: correction of an unknown event → score.voided of it',
      (base) => base.single.eventId,
      (b) {
        final lost = b.endArrows('a', 1, [1, 0, 0]); // в журнал не попал
        return [
          b.correct(lost, arrows([1, 1, 0])),
        ];
      },
      (b, base) => [b.voidEvent(base.single)],
      (ev) => q(['a', 'b'], ev),
    ),
    scenario(
      'event-keyed (elimination): unknown match in match.completed',
      (base) => base.single.eventId,
      (b) => [b.matchCompleted('m99')],
      (b, base) => [b.voidEvent(base.single)],
      e,
    ),
    scenario(
      'event-keyed (elimination): bad seed.swapped',
      (base) => base.single.eventId,
      (b) => [b.seedSwap(1, 9)],
      (b, base) => [b.voidEvent(base.single)],
      e,
    ),
  ],
  FlagCode.incompleteValue: [
    scenario(
      'submitted partial end → score.corrected with a full end',
      (_) => 'end:a:1',
      (b) => b.end('a', 1, [1, null, null]),
      (b, base) => [
        b.correct(base.first, arrows([1, 0, 0])),
      ],
      (ev) => q(['a', 'b'], ev),
    ),
  ],
  FlagCode.tieUnresolved: [
    scenario(
      'tie across the cut → tie.resolved',
      (_) => 'tb:2',
      boundary,
      (b, _) => [
        b.tieResolved([
          tieGroup('tb:2', ['b', 'c'], ['c', 'b']),
        ]),
      ],
      (ev) => q(['a', 'b', 'c'], ev),
    ),
  ],
  FlagCode.tieResolutionStale: [
    scenario(
      'group changed after tie.resolved → new tie.resolved with members',
      (_) => 'tb:2',
      (b) {
        final cEnd = b.endArrows('c', 2, [1, 0, 0]);
        return [
          ...b.end('a', 1, [1, 1, 0]),
          ...b.end('a', 2, [0, 0, 0]),
          ...b.end('b', 1, [1, 0, 0]),
          ...b.end('b', 2, [1, 0, 0]),
          ...b.end('c', 1, [1, 0, 0]),
          cEnd,
          b.tieResolved([
            tieGroup('tb:2', ['a', 'b', 'c'], ['c', 'b', 'a']),
          ]),
          b.correct(cEnd, arrows([0, 0, 0])),
        ];
      },
      (b, _) => [
        b.tieResolved([
          tieGroup('tb:2', ['a', 'b'], ['b', 'a']),
        ]),
      ],
      (ev) => q(['a', 'b', 'c'], ev),
    ),
  ],
  FlagCode.tieOrderContradictsScore: [
    scenario(
      'order contradicts shootoff score → score.voided of tie.resolved',
      (_) => 'tb:2',
      (b) => [
        ...boundary(b),
        b.tieResolved([
          {
            ...tieGroup('tb:2', ['b', 'c'], ['b', 'c']),
            'shootoff_scores': [
              {'entry_id': 'b', 'total': 5},
              {'entry_id': 'c', 'total': 7},
            ],
          },
        ]),
      ],
      (b, base) => [b.voidEvent(base.last)],
      (ev) => q(['a', 'b', 'c'], ev),
    ),
  ],
  FlagCode.bracketConflict: [
    scenario(
      'side: stuck entry → bracket.override',
      (_) => 'm21:1',
      stuckFinal,
      (b, _) => [b.override('m21', 1, 'a')],
      e,
    ),
    scenario(
      'entry-level: final and third place → override of the third slot',
      (_) => 'entry:a',
      (b) => [...stuckFinal(b), b.override('m21', 1, 'a')],
      (b, _) => [b.override('m3', 1, 'd')],
      e,
    ),
  ],
  FlagCode.matchCompletionMissing: [
    scenario(
      'decided by score without completion → match.completed',
      (_) => 'm11',
      (b) => [
        ...b.round('m11', 1, 1, 'a', [1]),
        ...b.round('m11', 1, 2, 'd', [0]),
      ],
      (b, _) => [b.matchCompleted('m11')],
      e,
    ),
  ],
  FlagCode.matchCompletionInvalid: [
    scenario(
      'completion of an undecided match → score.voided of it',
      (_) => 'm11',
      (b) => [b.matchCompleted('m11')],
      (b, base) => [b.voidEvent(byType(base, 'match.completed'))],
      e,
    ),
  ],
  FlagCode.shootoffExhausted: [
    scenario(
      'all shootoff phases tied → shootoff.judged',
      (_) => 'm11',
      (b) => [
        ...b.round('m11', 1, 1, 'a', [1]),
        ...b.round('m11', 1, 2, 'd', [1]),
        ...b.shootoff('m11', 1, 'a', 1, [1]),
        ...b.shootoff('m11', 2, 'd', 1, [1]),
      ],
      (b, _) => [b.judged('m11', 1)],
      e,
    ),
  ],
};

bool has(List<StageFlag> flags, String code, String ref) =>
    flags.any((f) => f.code == code && f.ref == ref);

void main() {
  test('every blocking flag has a clearing scenario', () {
    expect(clearingTable.keys.toSet(), FlagCode.blocking);
    expect(FlagCode.blocking, isNot(contains(FlagCode.legacyNoScore)));
  });

  test('every flag code except the legacy note is blocking', () {
    expect(FlagCode.all, contains(FlagCode.legacyNoScore));
    expect(
      FlagCode.all.difference({FlagCode.legacyNoScore}),
      FlagCode.blocking,
    );
  });

  for (final entry in clearingTable.entries) {
    for (final c in entry.value) {
      test('${entry.key}: ${c.name}', () {
        final before = c.before();
        expect(
          has(before, entry.key, c.ref),
          isTrue,
          reason: 'scenario must produce ${entry.key}(${c.ref}): $before',
        );
        final after = c.after();
        expect(
          has(after, entry.key, c.ref),
          isFalse,
          reason: 'clearing event must remove ${entry.key}(${c.ref}): $after',
        );
        // Снимающее событие само не становится сиротой.
        expect(
          after.where((f) => f.code == FlagCode.invalidValue).length,
          lessThanOrEqualTo(
            before.where((f) => f.code == FlagCode.invalidValue).length,
          ),
          reason: 'no new invalid_value: $after',
        );
      });
    }
  }
}
