import 'package:nysana_core/nysana_core.dart';
import 'package:test/test.dart';

Map<String, Object?> _puta() =>
    altynOrdaPresetDrafts.firstWhere((d) => d.key == 'puta').params;

void main() {
  test('qualification snapshot takes the field and the bracket size', () {
    final q = qualificationSnapshotOf(
      stageId: 'q',
      disciplineParams: _puta(),
      fieldEntryIds: [for (var i = 0; i < 20; i++) 'e$i'],
    );
    expect(q.stageId, 'q');
    expect(q.entryIds, hasLength(20));
    expect(q.advanceCount, isNotNull);
  });

  test('elimination snapshot reads size, slots and seeds', () {
    final matches = [
      for (var p = 1; p <= 4; p++)
        StageMatch(matchId: 'm$p', kind: 'main', round: 1, position: p),
      const StageMatch(matchId: 'b', kind: 'third', round: 3, position: 1),
    ];
    final e = eliminationSnapshotOf(
      stageId: 'el',
      disciplineParams: _puta(),
      matches: matches,
      events: [
        const Event(
          eventId: 'st',
          type: 'stage.started',
          stageId: 'el',
          authorPersonId: 'p',
          source: 'device',
          effectiveAtMs: 0,
          payload: {
            'seeds': ['a', null, 'b'],
          },
        ),
      ],
    );
    expect(e.size, 8);
    expect(e.seeds, ['a', null, 'b']);
    expect(e.matchSlots['m3'], 'r1:p3');
    expect(e.matchSlots['b'], 'third');
  });

  test('broken inputs are a StageSnapshotError', () {
    expect(
      () => qualificationSnapshotOf(
        stageId: 'q',
        disciplineParams: const {'nonsense': true},
        fieldEntryIds: const [],
      ),
      throwsA(isA<StageSnapshotError>()),
    );
    expect(
      () => eliminationSnapshotOf(
        stageId: 'el',
        disciplineParams: _puta(),
        matches: const [
          StageMatch(matchId: 'm', kind: 'main', round: 2, position: 1),
        ],
        events: const [],
      ),
      throwsA(isA<StageSnapshotError>()),
    );
    expect(
      () => teamStandingSnapshotParams('a', const {'x': 1}),
      throwsA(isA<StageSnapshotError>()),
    );
  });
}
