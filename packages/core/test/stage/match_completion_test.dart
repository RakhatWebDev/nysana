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

EliminationState fold(List<String?> seeds, List<Event> events) =>
    foldElimination(
      EliminationSnapshot(
        stageId: 'stage-1',
        params: params,
        size: 4,
        seeds: seeds,
        matchSlots: const {
          'm11': 'r1:p1',
          'm12': 'r1:p2',
          'm21': 'r2:p1',
          'm3': 'third',
        },
      ),
      events,
    );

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

/// Действует последнее match.completed матча по порядку свёртки, не
/// аннулированное score.voided (§2.5); окно протеста — от его effective_at.
void main() {
  group('the last match.completed is in force (P2)', () {
    test('second completion is in force; voiding it restores the first', () {
      final b = EventBuilder();
      final events = play(b, 'm11', 'a', 'd', 1, 0);
      final first = events.last;
      final second = b.matchCompleted('m11');
      final both = fold(['a', 'b', 'c', 'd'], [...events, second]);
      final r = both.bySlot('r1:p1').result;
      expect(r.completedEventId, second.eventId);
      expect(r.completedAtMs, second.effectiveAtMs);
      expect(r.toJson()['completed_event_id'], second.eventId);
      expect(r.toJson()['completed_at_ms'], second.effectiveAtMs);

      final voided = fold(
        ['a', 'b', 'c', 'd'],
        [...events, second, b.voidEvent(second)],
      );
      final r2 = voided.bySlot('r1:p1').result;
      expect(r2.completedEventId, first.eventId);
      expect(r2.completedAtMs, first.effectiveAtMs);
      expect(voided.flags, isEmpty);
    });

    test('no completion in force → null ids', () {
      final s = fold(['a', 'b', 'c', 'd'], []);
      final r = s.bySlot('r1:p1').result;
      expect(r.completedEventId, isNull);
      expect(r.completedAtMs, isNull);
      expect(r.toJson(), containsPair('completed_event_id', null));
      expect(r.toJson(), containsPair('completed_at_ms', null));
    });

    test('completion in force is reported for a walkover too', () {
      final b = EventBuilder();
      final done = b.matchCompleted('m11');
      final s = fold(['a', 'b', 'c', 'd'], [b.statusChanged('d', 'dns'), done]);
      final r = s.bySlot('r1:p1').result;
      expect(r.method, 'walkover');
      expect(r.completedEventId, done.eventId);
    });
  });
}
