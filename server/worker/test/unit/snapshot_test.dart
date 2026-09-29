import 'package:nysana_core/nysana_core.dart';
import 'package:nysana_worker/src/model.dart';
import 'package:nysana_worker/src/snapshot.dart';
import 'package:nysana_worker/src/store.dart';
import 'package:test/test.dart';

Map<String, Object?> _putaParams() =>
    altynOrdaPresetDrafts.firstWhere((d) => d.key == 'puta').params;

/// Дисциплина с одной только квалификацией (без сетки): убирает сам этап
/// сетки и ссылку на неё в `advance`, иначе разбор параметров упадёт раньше
/// (`advance without a bracket stage`) — не то, что проверяют эти тесты.
Map<String, Object?> _withoutBracket(Map<String, Object?> params) {
  final stages = (params['stages'] as List).cast<Map<String, Object?>>();
  return {
    ...params,
    'stages': [
      {...stages.first}..remove('advance'),
    ],
  };
}

/// Заменяет `bracket_size` в параметрах сетки дисциплины [params], не трогая
/// общий (переиспользуемый в других тестах) объект `altynOrdaPresetDrafts`.
Map<String, Object?> _withBracketSize(
  Map<String, Object?> params,
  Object? bracketSize,
) {
  final stages = (params['stages'] as List).cast<Map<String, Object?>>();
  final bracketStage = stages[1];
  final bracketParams = Map<String, Object?>.from(
    bracketStage['params']! as Map,
  );
  bracketParams['bracket_size'] = bracketSize;
  return {
    ...params,
    'stages': [
      stages[0],
      {...bracketStage, 'params': bracketParams},
    ],
  };
}

StoredEvent _stageStarted(
  String stageId, {
  required List<String?> seeds,
  int seq = 1,
}) => StoredEvent(
  seq: seq,
  txId: '1',
  eventId: 'started-$stageId',
  tournamentId: 't-1',
  stageId: stageId,
  type: 'stage.started',
  level: 'stage',
  payload: {
    'entries': [
      for (final s in seeds)
        if (s != null) {'entry_id': s},
    ],
    'seeds': seeds,
  },
  authorPersonId: 'person-1',
  source: 'device',
  stageEventNo: 1,
  effectiveAt: DateTime.utc(2026, 9, 25),
  ingestStatus: 'accepted',
  admitted: true,
);

StageInputs _qualificationInputs({
  required List<String> entryIds,
  Map<String, Object?>? disciplineParams,
}) => StageInputs(
  stageId: 'q',
  tournamentId: 't-1',
  competitionId: 'c-1',
  stageKind: 'qualification',
  stageSeq: 1,
  stageParams: const {},
  disciplineParams: disciplineParams ?? _putaParams(),
  fieldEntryIds: entryIds,
  matches: const [],
  events: const [],
);

void main() {
  group('buildSnapshot: qualification', () {
    test('carries params, field and advance/dsq from the bracket stage', () {
      final entries = [for (var i = 1; i <= 12; i++) 'e$i'];
      final inputs = _qualificationInputs(entryIds: entries);

      final snap = buildSnapshot(inputs);

      expect(snap, isA<QualSnap>());
      final q = (snap as QualSnap).core;
      expect(q.stageId, 'q');
      expect(q.entryIds, entries);
      expect(q.params.ends, 7);
      expect(q.params.arrowsPerEnd, 9);
      expect(q.advanceCount, 32);
      expect(q.dsqEffect, DsqEffect.annulAll);
    });

    test('a discipline without a bracket has no advance count', () {
      final params = _withoutBracket(_putaParams());
      final inputs = _qualificationInputs(
        entryIds: ['e1'],
        disciplineParams: params,
      );

      final q = (buildSnapshot(inputs)! as QualSnap).core;

      expect(q.advanceCount, isNull);
    });

    test('invalid discipline params throw SnapshotError, not the loop', () {
      final inputs = _qualificationInputs(
        entryIds: ['e1'],
        disciplineParams: const {},
      );

      expect(
        () => buildSnapshot(inputs),
        throwsA(isA<SnapshotError>().having((e) => e.stageId, 'stageId', 'q')),
      );
    });

    test(
      'a rule-based bracket size resolves against the qualification field',
      () {
        final params = _withBracketSize(_putaParams(), {
          'kind': 'rule',
          'rule': [
            {'size': 16, 'lte': 8},
            {'size': 32},
          ],
        });

        final small = _qualificationInputs(
          entryIds: [for (var i = 1; i <= 6; i++) 'e$i'],
          disciplineParams: params,
        );
        final big = _qualificationInputs(
          entryIds: [for (var i = 1; i <= 12; i++) 'e$i'],
          disciplineParams: params,
        );

        expect((buildSnapshot(small)! as QualSnap).core.advanceCount, 16);
        expect((buildSnapshot(big)! as QualSnap).core.advanceCount, 32);
      },
    );
  });

  group('buildSnapshot: elimination', () {
    test(
      'size, seeds and matchSlots come from stage.started and match rows',
      () {
        final structure = BracketStructure(32, thirdPlace: true);
        final seeds = [for (var i = 1; i <= 32; i++) 'e$i'];
        final matches = [
          for (final slot in structure.slots)
            StageMatch(
              matchId: 'm-${slot.key}',
              kind: slot.third ? 'third' : 'main',
              round: slot.third ? structure.rounds : slot.round,
              position: slot.position,
            ),
        ];
        final inputs = StageInputs(
          stageId: 'e',
          tournamentId: 't-1',
          competitionId: 'c-1',
          stageKind: 'elimination',
          stageSeq: 2,
          stageParams: const {},
          disciplineParams: _putaParams(),
          fieldEntryIds: seeds,
          matches: matches,
          events: [_stageStarted('e', seeds: seeds)],
        );

        final snap = buildSnapshot(inputs);

        expect(snap, isA<ElimSnap>());
        final e = snap as ElimSnap;
        expect(e.core.stageId, 'e');
        expect(e.core.size, 32);
        expect(e.core.seeds, seeds);
        expect(e.core.matchSlots, hasLength(32));
        for (final slot in structure.slots) {
          expect(e.core.matchSlots['m-${slot.key}'], slot.key);
        }
        // 31 обычных матча (rounds 1..5) плюс матч за 3-е место.
        expect(
          e.core.matchSlots.values.where((k) => k != 'third'),
          hasLength(31),
        );
        expect(e.feeding, isNull);
      },
    );

    test('no bracket stage in discipline params is a SnapshotError', () {
      final params = _withoutBracket(_putaParams());
      final inputs = StageInputs(
        stageId: 'e',
        tournamentId: 't-1',
        competitionId: 'c-1',
        stageKind: 'elimination',
        stageSeq: 2,
        stageParams: const {},
        disciplineParams: params,
        fieldEntryIds: const [],
        matches: const [],
        events: const [],
      );

      expect(() => buildSnapshot(inputs), throwsA(isA<SnapshotError>()));
    });

    test('no round-1 matches is a SnapshotError, not a bad assert', () {
      final inputs = StageInputs(
        stageId: 'e',
        tournamentId: 't-1',
        competitionId: 'c-1',
        stageKind: 'elimination',
        stageSeq: 2,
        stageParams: const {},
        disciplineParams: _putaParams(),
        fieldEntryIds: const [],
        matches: const [],
        events: const [],
      );

      expect(
        () => buildSnapshot(inputs),
        throwsA(
          isA<SnapshotError>().having(
            (e) => e.message,
            'message',
            contains('no round-1 matches'),
          ),
        ),
      );
    });

    test(
      'a round-1 match count that is not a power of two is a SnapshotError',
      () {
        final matches = [
          for (var p = 1; p <= 3; p++)
            StageMatch(matchId: 'm$p', kind: 'main', round: 1, position: p),
        ];
        final inputs = StageInputs(
          stageId: 'e',
          tournamentId: 't-1',
          competitionId: 'c-1',
          stageKind: 'elimination',
          stageSeq: 2,
          stageParams: const {},
          disciplineParams: _putaParams(),
          fieldEntryIds: const [],
          matches: matches,
          events: const [],
        );

        expect(
          () => buildSnapshot(inputs),
          throwsA(
            isA<SnapshotError>().having(
              (e) => e.message,
              'message',
              contains('not a power of two'),
            ),
          ),
        );
      },
    );
  });

  group('buildSnapshot: aggregate', () {
    test('parses the team-standing params from the stage\'s own params', () {
      final inputs = StageInputs(
        stageId: 'agg',
        tournamentId: 't-1',
        competitionId: 'c-1',
        stageKind: 'aggregate',
        stageSeq: 1,
        stageParams: const {'group_by': 'delegation', 'mode': 'medals'},
        disciplineParams: const {},
        fieldEntryIds: const [],
        matches: const [],
        events: const [],
      );

      final snap = buildSnapshot(inputs);

      expect(snap, isA<AggregateSnap>());
      final a = snap as AggregateSnap;
      expect(a.params.groupBy, 'delegation');
      expect(a.params.mode, 'medals');
      expect(a.sources, isEmpty);
    });

    test('invalid team-standing params throw SnapshotError', () {
      final inputs = StageInputs(
        stageId: 'agg',
        tournamentId: 't-1',
        competitionId: 'c-1',
        stageKind: 'aggregate',
        stageSeq: 1,
        stageParams: const {
          'group_by': 'delegation',
          'mode': 'points_by_place',
        },
        disciplineParams: const {},
        fieldEntryIds: const [],
        matches: const [],
        events: const [],
      );

      expect(() => buildSnapshot(inputs), throwsA(isA<SnapshotError>()));
    });
  });

  test('an unknown stage kind has no snapshot', () {
    final inputs = StageInputs(
      stageId: 's',
      tournamentId: 't-1',
      competitionId: 'c-1',
      stageKind: 'something_else',
      stageSeq: 1,
      stageParams: const {},
      disciplineParams: const {},
      fieldEntryIds: const [],
      matches: const [],
      events: const [],
    );

    expect(buildSnapshot(inputs), isNull);
  });
}
