import 'dart:math';

import 'package:nysana_core/nysana_core.dart';
import 'package:test/test.dart';

import '../support/event_builder.dart';
import '../support/scenarios.dart';

const qp = QualificationParams(
  ends: 3,
  arrowsPerEnd: 3,
  arrowValues: [0, 1],
  input: 'per_arrow',
  entryMode: 'single',
  tiebreak: [TotalTb(), MarkerTb('shootoff')],
);

const bp = BracketParams(
  size: FixedBracketSize(8),
  thirdPlace: true,
  dsqEffect: DsqEffect.annulAll,
  match: MatchCumulativeParams(
    rounds: 2,
    arrowsPerRound: 3,
    arrowValues: [0, 1],
    input: 'per_arrow',
    entryMode: 'single',
    shootoff: [
      ArrowsPhase(arrows: 1, arrowValues: [0, 1]),
    ],
  ),
);

const bpMeasured = BracketParams(
  size: FixedBracketSize(8),
  thirdPlace: true,
  dsqEffect: DsqEffect.annulAll,
  match: MatchCumulativeParams(
    rounds: 1,
    arrowsPerRound: 1,
    arrowValues: [0, 1],
    input: 'per_arrow',
    entryMode: 'single',
    shootoff: [ClosestToCenterPhase(measure: 'mm')],
  ),
);

/// Сетка, где события уровня матча (match.completed, shootoff.measured,
/// shootoff.judged и void завершения) идут без единицы и без unit_event_no —
/// их порядок задаёт только seq сервера.
List<Event> randomMatchLevelBracket(
  Random r,
  EliminationSnapshot snap,
  EventBuilder b,
) {
  var seq = 0;
  Event matchLevel(
    String type,
    Map<String, Object?> payload, {
    String? supersedes,
  }) {
    seq++;
    return Event(
      eventId: 'mx-${r.nextInt(1 << 30)}-$seq',
      type: type,
      stageId: snap.stageId,
      authorPersonId: 'judge-1',
      source: 'device',
      supersedesEventId: supersedes,
      stageEventNoSeen: 0,
      seq: seq,
      effectiveAtMs: seq * 1000,
      payload: payload,
    );
  }

  final events = <Event>[];
  for (var guard = 0; guard < 64; guard++) {
    final state = foldElimination(snap, events);
    final playable = [
      for (final x in state.matches)
        if (x.result.status == 'pending' &&
            x.entry1 != null &&
            x.entry2 != null)
          x,
    ];
    if (playable.isEmpty) break;
    for (final x in playable) {
      final m = x.matchId;
      final tie = r.nextBool();
      final w = r.nextInt(2) + 1;
      events
        ..addAll(b.round(m, 1, 1, x.entry1!, [if (tie || w == 1) 1 else 0]))
        ..addAll(b.round(m, 1, 2, x.entry2!, [if (tie || w == 2) 1 else 0]));
      if (tie) {
        // Несколько замеров на сторону: действует последний по seq.
        for (var k = r.nextInt(3) + 1; k > 0; k--) {
          final side = r.nextInt(2) + 1;
          events.add(
            matchLevel('shootoff.measured', {
              'match_id': m,
              'side': side,
              'entry_id': side == 1 ? x.entry1 : x.entry2,
              'distance_mm': r.nextInt(40) + 1,
            }),
          );
        }
        for (final side in const [1, 2]) {
          events.add(
            matchLevel('shootoff.measured', {
              'match_id': m,
              'side': side,
              'entry_id': side == 1 ? x.entry1 : x.entry2,
              'distance_mm': side == w ? 5 : 30,
            }),
          );
        }
        if (r.nextBool()) {
          events
            ..add(
              matchLevel('shootoff.judged', {
                'match_id': m,
                'winner_side': 3 - w,
                'reason_code': 'closest_to_center',
              }),
            )
            ..add(
              matchLevel('shootoff.judged', {
                'match_id': m,
                'winner_side': w,
                'reason_code': 'closest_to_center',
              }),
            );
        }
      }
      final done = matchLevel('match.completed', {'match_id': m});
      events.add(done);
      if (r.nextInt(3) == 0) {
        events
          ..add(
            matchLevel('score.voided', {
              'reason_code': 'entered_by_mistake',
            }, supersedes: done.eventId),
          )
          ..add(matchLevel('match.completed', {'match_id': m}));
      }
    }
  }
  return events;
}

Event withUnit(Event e, String? unit) => Event(
  eventId: e.eventId,
  type: e.type,
  stageId: e.stageId,
  unitId: unit,
  authorPersonId: e.authorPersonId,
  onBehalfOfPersonId: e.onBehalfOfPersonId,
  source: e.source,
  supersedesEventId: e.supersedesEventId,
  authorityRef: e.authorityRef,
  unitEventNo: e.unitEventNo,
  stageEventNo: e.stageEventNo,
  stageEventNoSeen: e.stageEventNoSeen,
  seq: e.seq,
  effectiveAtMs: e.effectiveAtMs,
  payload: e.payload,
);

List<Event> randomQualification(
  Random r,
  EventBuilder b,
  List<String> entries,
) {
  List<int?> arrows() => [for (var i = 0; i < 3; i++) r.nextBool() ? 1 : 0];
  final events = <Event>[];
  for (final e in entries) {
    for (var end = 1; end <= 3; end++) {
      final first = b.endArrows(e, end, arrows());
      events.add(first);
      if (r.nextInt(8) == 0) {
        events.add(b.endArrows(e, end, arrows(), author: 'judge-2'));
      }
      if (r.nextInt(8) == 0) {
        events.add(b.correct(first, {'kind': 'arrows', 'arrows': arrows()}));
      }
      if (r.nextInt(10) == 0) {
        // Ошибочный ввод аннулирован и введён заново.
        events
          ..add(b.voidEvent(first))
          ..add(b.endArrows(e, end, arrows()));
      }
      events.add(b.endSubmit(e, end));
    }
  }
  if (r.nextBool()) {
    events.add(b.statusChanged(entries[r.nextInt(entries.length)], 'dns'));
  }
  return events;
}

/// Сетка, где часть матчей идёт в перестрелку (равенство по раундам), а
/// часть раундов исправлена или аннулирована и введена заново.
List<Event> randomBracketWithShootoffs(
  Random r,
  EliminationSnapshot snap,
  EventBuilder b,
) {
  final events = <Event>[];
  for (var guard = 0; guard < 64; guard++) {
    final state = foldElimination(snap, events);
    final playable = [
      for (final x in state.matches)
        if (x.result.status == 'pending' &&
            x.entry1 != null &&
            x.entry2 != null)
          x,
    ];
    if (playable.isEmpty) break;
    for (final x in playable) {
      final m = x.matchId;
      final w = r.nextInt(2) + 1;
      final tie = r.nextInt(3) == 0;
      for (var round = 1; round <= 2; round++) {
        final a1 = [1, 1, if (tie || w == 1) 1 else 0];
        final a2 = [1, 1, if (tie || w == 2) 1 else 0];
        final first1 = b.roundArrows(m, round, 1, x.entry1!, [0, 0, 0]);
        if (r.nextInt(4) == 0) {
          events
            ..add(first1)
            ..add(b.correct(first1, {'kind': 'arrows', 'arrows': a1}));
        } else if (r.nextInt(6) == 0) {
          events
            ..add(first1)
            ..add(b.voidEvent(first1))
            ..add(b.roundArrows(m, round, 1, x.entry1!, a1));
        } else {
          events.add(b.roundArrows(m, round, 1, x.entry1!, a1));
        }
        events
          ..add(b.roundSubmit(m, round, 1, x.entry1!))
          ..addAll(b.round(m, round, 2, x.entry2!, a2));
      }
      if (tie) {
        events
          ..addAll(b.shootoff(m, 1, x.entry1!, 1, [if (w == 1) 1 else 0]))
          ..addAll(b.shootoff(m, 2, x.entry2!, 1, [if (w == 2) 1 else 0]));
      }
      events.add(b.matchCompleted(m));
    }
  }
  return events;
}

/// Три свойства из заголовка задачи для одной свёртки.
void checkProperties(
  Random r,
  List<Event> events,
  String Function(List<Event>) digest,
) {
  final base = digest(events);
  final shuffled = [...events]..shuffle(r);
  expect(digest(shuffled), base, reason: 'input order');
  final dupes = [
    ...events,
    for (final e in events)
      if (r.nextInt(4) == 0) e,
  ];
  expect(digest(dupes), base, reason: 'duplicates');
  final rename = <String, String>{};
  final renamed = [
    for (final e in events)
      e.unitId == null
          ? e
          : withUnit(
              e,
              rename.putIfAbsent(
                e.unitId!,
                () => 'u${r.nextInt(1 << 30)}-${e.unitId}',
              ),
            ),
  ];
  expect(digest(renamed), base, reason: 'cross-unit order');
}

void main() {
  final entries = [for (var i = 1; i <= 10; i++) uuidN(i)];

  test(
    'qualification fold is order-, duplicate- and unit-order-independent',
    () {
      for (var seed = 0; seed < 200; seed++) {
        final r = Random(seed);
        final events = randomQualification(
          r,
          EventBuilder(stageId: 'q'),
          entries,
        );
        final snap = QualificationSnapshot(
          stageId: 'q',
          params: qp,
          entryIds: entries,
          advanceCount: 4,
        );
        checkProperties(
          r,
          events,
          (es) => digestOf(foldQualification(snap, es).toJson()),
        );
      }
    },
  );

  test('elimination fold is order-, duplicate- and unit-order-independent', () {
    final structure = BracketStructure(8, thirdPlace: true);
    for (var seed = 0; seed < 100; seed++) {
      final r = Random(seed);
      final seeds = [...entries.take(8)]..shuffle(r);
      final snap = EliminationSnapshot(
        stageId: 'e',
        params: bp,
        size: 8,
        seeds: seeds,
        matchSlots: generatedMatchSlots(structure),
      );
      final events = simulateBracket(
        snap,
        EventBuilder(stageId: 'e'),
        (_) => r.nextInt(2) + 1,
      );
      checkProperties(
        r,
        events,
        (es) => digestOf(foldElimination(snap, es).toJson()),
      );
    }
  });

  test('match-level events without unit counters are ordered by seq', () {
    final structure = BracketStructure(8, thirdPlace: true);
    for (var seed = 0; seed < 100; seed++) {
      final r = Random(seed);
      final seeds = [...entries.take(8)]..shuffle(r);
      final snap = EliminationSnapshot(
        stageId: 'e',
        params: bpMeasured,
        size: 8,
        seeds: seeds,
        matchSlots: generatedMatchSlots(structure),
      );
      final events = randomMatchLevelBracket(
        r,
        snap,
        EventBuilder(stageId: 'e'),
      );
      final state = foldElimination(snap, events);
      expect(state.flags, isEmpty, reason: 'seed $seed');
      checkProperties(
        r,
        events,
        (es) => digestOf(foldElimination(snap, es).toJson()),
      );
    }
  });

  test('corrections, voids and shoot-offs keep the fold order-, duplicate- '
      'and unit-order-independent, and every match is resolved', () {
    final structure = BracketStructure(8, thirdPlace: true);
    for (var seed = 0; seed < 100; seed++) {
      final r = Random(seed);
      final seeds = [...entries.take(8)]..shuffle(r);
      final snap = EliminationSnapshot(
        stageId: 'e',
        params: bp,
        size: 8,
        seeds: seeds,
        matchSlots: generatedMatchSlots(structure),
      );
      final events = randomBracketWithShootoffs(
        r,
        snap,
        EventBuilder(stageId: 'e'),
      );
      final state = foldElimination(snap, events);
      expect(state.flags, isEmpty, reason: 'seed $seed');
      expect(state.matches.map((m) => m.result.status).toSet(), {
        'decided',
      }, reason: 'seed $seed');
      checkProperties(
        r,
        events,
        (es) => digestOf(foldElimination(snap, es).toJson()),
      );
    }
  });
}
