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
  dsqEffect: 'annul_all',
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
      events.add(b.endSubmit(e, end));
    }
  }
  if (r.nextBool()) {
    events.add(b.statusChanged(entries[r.nextInt(entries.length)], 'dns'));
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
}
