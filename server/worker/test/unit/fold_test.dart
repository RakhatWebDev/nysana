import 'package:nysana_core/nysana_core.dart';
import 'package:nysana_worker/src/fold.dart';
import 'package:nysana_worker/src/model.dart';
import 'package:nysana_worker/src/snapshot.dart';
import 'package:nysana_worker/src/store.dart';
import 'package:test/test.dart';

// Инфраструктура тестов ядра (§14 задания: «можно импортировать через
// path») — строит события с корректными счётчиками и доигрывает сетку по
// очкам, не дублируя эту логику здесь.
import '../../../../packages/core/test/support/event_builder.dart';
import '../../../../packages/core/test/support/scenarios.dart'
    show uuidN, generatedMatchSlots, simulateBracket;

/// Оборачивает события ядра в [StoredEvent] в порядке [events] (свой
/// монотонный `seq` — порядковый номер здесь роли не играет, порядок
/// свёртки ядро строит само по `unit_event_no`/`stage_event_no`).
List<StoredEvent> wrapAll(List<Event> events, {String tournamentId = 't-1'}) {
  var seq = 0;
  return [
    for (final e in events)
      StoredEvent(
        seq: ++seq,
        txId: '1',
        eventId: e.eventId,
        tournamentId: tournamentId,
        stageId: e.stageId,
        unitId: e.unitId,
        type: e.type,
        level: e.unitId != null ? 'unit' : 'stage',
        payload: e.payload,
        supersedesEventId: e.supersedesEventId,
        authorityRef: e.authorityRef,
        authorPersonId: e.authorPersonId,
        onBehalfOfPersonId: e.onBehalfOfPersonId,
        source: e.source,
        unitEventNo: e.unitEventNo,
        stageEventNo: e.stageEventNo,
        stageEventNoSeen: e.stageEventNoSeen,
        effectiveAt: DateTime.fromMillisecondsSinceEpoch(
          e.effectiveAtMs,
          isUtc: true,
        ),
        ingestStatus: 'accepted',
        admitted: true,
      ),
  ];
}

const _cv = 'core-test-1';

Map<String, Object?> _byEntry(
  List<Map<String, Object?>> rows,
  String entryId,
) => rows.singleWhere((r) => r['entry_id'] == entryId);

void main() {
  group('foldStage: qualification', () {
    const params = QualificationParams(
      ends: 1,
      arrowsPerEnd: 1,
      arrowValues: [0, 1, 2, 3],
      input: 'end_total',
      entryMode: 'single',
      tiebreak: [TotalTb()],
    );
    final snap = QualSnap(
      const QualificationSnapshot(
        stageId: 'q',
        params: params,
        entryIds: ['e1', 'e2', 'e3', 'e4'],
        advanceCount: 2,
        dsqEffect: DsqEffect.annulAll,
      ),
    );
    final b = EventBuilder(stageId: 'q');
    // e1 в отрыве; e2/e3 делят 2–3 место (входят в границу отбора n=2 —
    // без разрешения ни один не проходит); e4 — вне отбора.
    final baseEvents = [
      b.endTotal('e1', 1, 3),
      b.endTotal('e2', 1, 2),
      b.endTotal('e3', 1, 2),
      b.endTotal('e4', 1, 1),
    ];

    test('an unresolved boundary tie is a flag in code:ref form and blocks '
        'the seed list', () {
      final result = foldStage(snap, wrapAll(baseEvents), coreVersion: _cv);

      final status = result.tables['proj_stage_status']!.single;
      expect(status['flags'], ['tie_unresolved:tb:2']);
      expect(status['error'], isNull);

      final standings = result.tables['proj_standing']!;
      for (final row in standings) {
        expect(row['seed'], isNull);
      }
      expect(_byEntry(standings, 'e2')['tie_group'], 'tb:2');
      expect(_byEntry(standings, 'e3')['tie_group'], 'tb:2');
      expect(_byEntry(standings, 'e1')['tie_group'], isNull);
    });

    test('resolving the tie fills seed only for the entries who passed', () {
      final events = [
        ...baseEvents,
        b.tieResolved([
          tieGroup('tb:2', ['e2', 'e3'], ['e3', 'e2']),
        ]),
      ];

      final result = foldStage(snap, wrapAll(events), coreVersion: _cv);

      expect(result.tables['proj_stage_status']!.single['flags'], isEmpty);
      final standings = result.tables['proj_standing']!;
      expect(_byEntry(standings, 'e1')['seed'], 1);
      expect(_byEntry(standings, 'e3')['seed'], 2);
      expect(_byEntry(standings, 'e2')['seed'], isNull);
      expect(_byEntry(standings, 'e4')['seed'], isNull);
      // Группа переживает разрешение — ссылка на неё не меняется.
      expect(_byEntry(standings, 'e2')['tie_group'], 'tb:2');
      expect(_byEntry(standings, 'e3')['tie_group'], 'tb:2');
    });

    test('unit scores carry arrows/total and per-subject flags', () {
      final result = foldStage(snap, wrapAll(baseEvents), coreVersion: _cv);

      final scores = result.tables['proj_unit_score']!;
      expect(scores, hasLength(4));
      final e1 = scores.singleWhere((r) => r['unit_id'] == 'u:end:e1:1');
      expect(e1['side'], 1);
      expect(e1['total'], 3);
      expect(e1['arrows'], isNull); // input: end_total — не постреловой ввод.
      expect(e1['flags'], isEmpty);
    });

    test(
      'reordering events across different units does not change the rows',
      () {
        final forward = foldStage(snap, wrapAll(baseEvents), coreVersion: _cv);
        final shuffled = foldStage(
          snap,
          wrapAll(baseEvents.reversed.toList()),
          coreVersion: _cv,
        );

        List<Map<String, Object?>> sorted(ProjectionSet p) =>
            [...p.tables['proj_standing']!]..sort(
              (a, b) => (a['entry_id']! as String).compareTo(
                b['entry_id']! as String,
              ),
            );

        expect(sorted(shuffled), sorted(forward));
        expect(
          shuffled.tables['proj_stage_status'],
          forward.tables['proj_stage_status'],
        );
      },
    );

    test('a plain qualification fold never emits proj_final_ranking — fix '
        'round 1 invariant: exactly one stage of a competition may ever emit '
        'that table (the elimination stage, or, absent a bracket, the '
        'qualification stage), never both, since its rows are keyed by '
        'competition_id, not stage_id, and two independent diffs against the '
        'same competition-wide "current" rows would fight over deletes', () {
      final result = foldStage(snap, wrapAll(baseEvents), coreVersion: _cv);

      expect(result.has('proj_final_ranking'), isFalse);
    });
  });

  group('foldStage: absent table key vs empty list', () {
    // Task 9's controller ruling: a table key ABSENT from ProjectionSet.
    // tables means "this fold doesn't manage the table" (diff must not
    // touch it); an EMPTY list means "no rows" (diff deletes what's there).
    test('proj_final_ranking is absent (not just empty) without feeding', () {
      const bracketParams = BracketParams(
        size: FixedBracketSize(2),
        thirdPlace: false,
        dsqEffect: DsqEffect.annulAll,
        match: MatchCumulativeParams(
          rounds: 1,
          arrowsPerRound: 1,
          arrowValues: [0, 1],
          input: 'end_total',
          entryMode: 'single',
          shootoff: [],
        ),
      );
      final snap = ElimSnap(
        const EliminationSnapshot(
          stageId: 'e',
          params: bracketParams,
          size: 2,
          seeds: ['e1', 'e2'],
          matchSlots: {'m1': 'r1:p1'},
        ),
        null, // без feeding
        competitionId: 'c-1',
      );

      final result = foldStage(snap, const [], coreVersion: _cv);

      expect(result.has('proj_final_ranking'), isFalse);
      expect(result.tables.containsKey('proj_final_ranking'), isFalse);
    });

    test('proj_team_standing is absent (not just empty) with no sources', () {
      final snap = AggregateSnap(
        'agg',
        const TeamStandingParams(groupBy: 'delegation', mode: 'medals'),
        const [],
      );

      final result = foldStage(snap, const [], coreVersion: _cv);

      expect(result.has('proj_team_standing'), isFalse);
    });

    test('proj_team_standing is present once there is at least one source', () {
      const params = QualificationParams(
        ends: 1,
        arrowsPerEnd: 1,
        arrowValues: [0, 1, 2, 3],
        input: 'end_total',
        entryMode: 'single',
        tiebreak: [TotalTb()],
      );
      const qSnap = QualificationSnapshot(
        stageId: 'q',
        params: params,
        entryIds: ['e1', 'e2'],
        advanceCount: null,
        dsqEffect: DsqEffect.annulAll,
      );
      final b = EventBuilder(stageId: 'q');
      final qEvents = [b.endTotal('e1', 1, 2), b.endTotal('e2', 1, 1)];
      final source = FinalRankingSource(
        qualification: QualificationStateRef(
          snapshot: qSnap,
          events: wrapAll(qEvents),
        ),
        dsqEffect: DsqEffect.annulAll,
        groupOfEntry: const {'e1': 'G1', 'e2': 'G2'},
      );
      final snap = AggregateSnap(
        'agg',
        const TeamStandingParams(groupBy: 'delegation', mode: 'medals'),
        [source],
      );

      final result = foldStage(snap, const [], coreVersion: _cv);

      expect(result.has('proj_team_standing'), isTrue);
      final rows = result.tables['proj_team_standing']!;
      expect(rows, isNotEmpty);
      // e1 total(2) > e2 total(1), so e1/G1 places first without a
      // bracket — one gold medal for its group in `medals` mode.
      final g1 = rows.singleWhere((r) => r['group_key'] == 'G1');
      expect(g1['rank'], 1);
    });
  });

  group('foldStage: aggregate qualification_total and the bracket dsq', () {
    const qParams = QualificationParams(
      ends: 1,
      arrowsPerEnd: 1,
      arrowValues: [0, 1, 2, 3],
      input: 'end_total',
      entryMode: 'single',
      tiebreak: [TotalTb()],
    );
    const qSnap = QualificationSnapshot(
      stageId: 'q',
      params: qParams,
      entryIds: ['e1', 'e2', 'e3'],
      advanceCount: 2,
      dsqEffect: DsqEffect.annulAll,
    );
    EliminationSnapshot eSnap(DsqEffect effect) => EliminationSnapshot(
      stageId: 'e',
      params: BracketParams(
        size: const FixedBracketSize(2),
        thirdPlace: false,
        dsqEffect: effect,
        match: const MatchCumulativeParams(
          rounds: 1,
          arrowsPerRound: 1,
          arrowValues: [0, 1],
          input: 'end_total',
          entryMode: 'single',
          shootoff: [],
        ),
      ),
      size: 2,
      seeds: const ['e1', 'e2'],
      matchSlots: const {'m': 'r1:p1'},
    );

    List<List<Object?>> teams(DsqEffect effect) {
      final qb = EventBuilder(stageId: 'q');
      final eb = EventBuilder(stageId: 'e');
      final source = FinalRankingSource(
        qualification: QualificationStateRef(
          snapshot: qSnap,
          events: wrapAll([
            qb.endTotal('e1', 1, 3),
            qb.endTotal('e2', 1, 2),
            qb.endTotal('e3', 1, 1),
          ]),
        ),
        elimination: eSnap(effect),
        // Сетка не доиграна (итоговых мест нет) — суммы квалификации всё
        // равно идут в зачёт.
        eliminationEvents: wrapAll([eb.statusChanged('e1', 'dsq')]),
        dsqEffect: effect,
        groupOfEntry: const {'e1': 'G1', 'e2': 'G2', 'e3': 'G1'},
      );
      final result = foldStage(
        AggregateSnap(
          'agg',
          const TeamStandingParams(
            groupBy: 'delegation',
            mode: 'qualification_total',
            bestN: 3,
          ),
          [source],
        ),
        const [],
        coreVersion: _cv,
      );
      return [
        for (final r in result.tables['proj_team_standing']!)
          [r['group_key'], r['rank'], r['points']],
      ];
    }

    test('annul_all: a member disqualified in the bracket brings nothing', () {
      expect(teams(DsqEffect.annulAll), [
        ['G2', 1, 2],
        ['G1', 2, 1],
      ]);
    });

    test('forfeit_remaining: the qualification total still counts', () {
      expect(teams(DsqEffect.forfeitRemaining), [
        ['G1', 1, 4],
        ['G2', 2, 2],
      ]);
    });
  });

  group('foldStage: elimination bracket_slot conflict', () {
    const matchParams = MatchCumulativeParams(
      rounds: 1,
      arrowsPerRound: 1,
      arrowValues: [0, 1],
      input: 'end_total',
      entryMode: 'single',
      shootoff: [],
    );
    const bracketParams = BracketParams(
      size: FixedBracketSize(4),
      thirdPlace: false,
      dsqEffect: DsqEffect.annulAll,
      match: matchParams,
    );
    final snap = ElimSnap(
      const EliminationSnapshot(
        stageId: 'e',
        params: bracketParams,
        size: 4,
        seeds: ['e1', 'e2', 'e3', 'e4'],
        matchSlots: {'m1': 'r1:p1', 'm2': 'r1:p2', 'm3': 'r2:p1'},
      ),
      null,
      competitionId: 'c-1',
    );

    test("an 'entry:<id>' flag (same entrant, two live slots) marks every "
        'slot row that entrant occupies as conflict, not just the '
        "'matchId:side' pair", () {
      // e1 (seed 1) already occupies r1:p1 side1; override forces it into
      // r1:p2 side1 too — elimination.dart flags this as bracket_conflict
      // with ref 'entry:e1' (no match/side in the ref at all).
      final eb = EventBuilder(stageId: 'e');
      final result = foldStage(
        snap,
        wrapAll([eb.override('m2', 1, 'e1')]),
        coreVersion: _cv,
      );

      final rows = result.tables['proj_bracket_slot']!;
      Map<String, Object?> at(int round, int position) => rows.singleWhere(
        (r) => r['round'] == round && r['position'] == position,
      );

      final m1Side1 = at(1, 1); // r1:p1, side 1 → position 1
      final m2Side1 = at(1, 3); // r1:p2, side 1 → position 3
      final m1Side2 = at(1, 2); // r1:p1, side 2 → position 2
      final m2Side2 = at(1, 4); // r1:p2, side 2 → position 4

      expect(m1Side1['entry_id'], 'e1');
      expect(m2Side1['entry_id'], 'e1');
      expect(m1Side1['conflict'], isTrue);
      expect(m2Side1['conflict'], isTrue);
      // Стороны без e1 не задеты этим флагом.
      expect(m1Side2['conflict'], isFalse);
      expect(m2Side2['conflict'], isFalse);
    });
  });

  group('foldStage: exceptions become an error-only ProjectionSet', () {
    test('a broken elimination snapshot yields only proj_stage_status', () {
      const badSnap = ElimSnap(
        EliminationSnapshot(
          stageId: 'e',
          params: BracketParams(
            size: FixedBracketSize(4),
            thirdPlace: false,
            dsqEffect: DsqEffect.annulAll,
            match: MatchCumulativeParams(
              rounds: 1,
              arrowsPerRound: 1,
              arrowValues: [0, 1],
              input: 'end_total',
              entryMode: 'single',
              shootoff: [],
            ),
          ),
          size: 4,
          seeds: [],
          matchSlots: {}, // сетка на 4 требует 3 слота — ни одного нет.
        ),
        null,
        competitionId: 'c-1',
      );

      // Пара событий этапа с известными seq/stage_event_no — чтобы проверить,
      // что error-строка несёт ровно то же computed_at_seq/computed_at_stage
      // _event_no, что получила бы успешная свёртка тех же событий.
      final admitted = [
        StoredEvent(
          seq: 5,
          txId: '1',
          eventId: 'ev-1',
          tournamentId: 't-1',
          stageId: 'e',
          type: 'stage.started',
          level: 'stage',
          payload: const {},
          authorPersonId: 'p1',
          source: 'device',
          stageEventNo: 2,
          effectiveAt: DateTime.utc(2026),
          ingestStatus: 'accepted',
          admitted: true,
        ),
        StoredEvent(
          seq: 9,
          txId: '1',
          eventId: 'ev-2',
          tournamentId: 't-1',
          stageId: 'e',
          type: 'entry.status_changed',
          level: 'stage',
          payload: const {},
          authorPersonId: 'p1',
          source: 'device',
          stageEventNo: 3,
          effectiveAt: DateTime.utc(2026),
          ingestStatus: 'accepted',
          admitted: true,
        ),
      ];

      final result = foldStage(badSnap, admitted, coreVersion: _cv);

      expect(result.tables.keys, ['proj_stage_status']);
      expect(result.has('proj_stage_status'), isTrue);
      expect(result.has('proj_unit_score'), isFalse);
      final status = result.tables['proj_stage_status']!.single;
      expect(status['stage_id'], 'e');
      expect(status['error'], contains('snapshot has no match for slot'));
      // §5.5/§12: не только текст, но и все not-null колонки
      // proj_stage_status (journal.sql) — иначе строка не вставится.
      expect(status['computed_at_seq'], 9);
      expect(status['computed_at_stage_event_no'], 3);
      expect(status['core_version'], _cv);
      expect(status['flags'], isEmpty);
    });
  });

  group(
    'foldStage: a full qualification-into-bracket program (ALTYN ORDA)',
    () {
      test('standings, matches, bracket slots and final ranking match a plain '
          'core fold of the same events', () {
        final discipline =
            (parseDisciplineParams(
                      altynOrdaPresetDrafts
                          .firstWhere((d) => d.key == 'puta')
                          .params,
                    )
                    as ParamsOk<DisciplineParams>)
                .value;
        final entries = [for (var i = 1; i <= 12; i++) uuidN(i)];

        final qb = EventBuilder(stageId: 'q');
        final qEvents = <Event>[
          for (var i = 0; i < entries.length; i++)
            for (var end = 1; end <= 7; end++)
              ...qb.end(entries[i], end, [
                for (var a = 0; a < 9; a++)
                  (i * 7 + end * 3 + a) % 5 == 0 ? 0 : 1,
              ]),
        ];
        final qSnap = QualificationSnapshot(
          stageId: 'q',
          params: discipline.qualification,
          entryIds: entries,
          advanceCount: 32,
          dsqEffect: discipline.bracket!.dsqEffect,
        );
        var q = foldQualification(qSnap, qEvents);
        final pending = [
          for (final g in q.tieGroups)
            if (g.needsResolution && g.state != 'resolved')
              {
                'group_key': g.key,
                'members': g.members,
                'order': g.members.reversed.toList(),
                'method': 'protocol',
                'reason_code': 'scenario',
              },
        ];
        if (pending.isNotEmpty) {
          qEvents.add(qb.tieResolved(pending));
          q = foldQualification(qSnap, qEvents);
        }

        final structure = BracketStructure(32, thirdPlace: true);
        final eSnap = EliminationSnapshot(
          stageId: 'e',
          params: discipline.bracket!,
          size: 32,
          seeds: q.seeds!,
          matchSlots: generatedMatchSlots(structure),
        );
        final eb = EventBuilder(stageId: 'e');
        final eEvents = simulateBracket(
          eSnap,
          eb,
          (id) => id.codeUnits.fold(0, (a, c) => a + c).isEven ? 1 : 2,
        );
        final e = foldElimination(eSnap, eEvents);
        final expectedRanking = finalRanking(
          qualification: q,
          elimination: e,
          dsqEffect: DsqEffect.annulAll,
        )!;

        final qResult = foldStage(
          QualSnap(qSnap),
          wrapAll(qEvents),
          coreVersion: _cv,
        );
        final elimSnap = ElimSnap(
          eSnap,
          QualificationStateRef(snapshot: qSnap, events: wrapAll(qEvents)),
          competitionId: 'comp-1',
        );
        final eResult = foldStage(elimSnap, wrapAll(eEvents), coreVersion: _cv);

        // proj_standing совпадает построчно с QualificationState напрямую.
        for (final row in q.standings) {
          final actual = _byEntry(
            qResult.tables['proj_standing']!,
            row.entryId,
          );
          expect(actual['rank'], row.position);
          expect(actual['total'], row.total);
          expect(actual['tiebreak'], row.tiebreak);
          expect(actual['tie_group'], row.tieGroupKey);
          expect(actual['qualified'], row.qualified);
          expect(
            actual['seed'],
            q.seeds!.contains(row.entryId)
                ? q.seeds!.indexOf(row.entryId) + 1
                : null,
          );
        }

        // proj_match совпадает с BracketMatch напрямую.
        expect(eResult.tables['proj_match'], hasLength(e.matches.length));
        for (final m in e.matches) {
          final actual = eResult.tables['proj_match']!.singleWhere(
            (r) => r['match_id'] == m.matchId,
          );
          expect(actual['entry1'], m.entry1);
          expect(actual['entry2'], m.entry2);
          expect(actual['status'], m.result.status);
          expect(actual['winner_entry'], m.winner);
        }

        // proj_bracket_slot: ровно 2 строки на слот (по стороне), сторона и
        // позиция в слоте кодируют друг друга — обратное преобразование
        // должно вернуть тот же участник и тот же conflict, что в BracketMatch.
        expect(
          eResult.tables['proj_bracket_slot'],
          hasLength(structure.slots.length * 2),
        );
        for (final row in eResult.tables['proj_bracket_slot']!) {
          final pos = row['position']! as int;
          final side = pos.isOdd ? 1 : 2;
          final slotPosition = (pos + 1) ~/ 2;
          final slot = row['kind'] == 'third'
              ? MatchSlot.thirdPlace
              : MatchSlot(row['round']! as int, slotPosition);
          final match = e.bySlot(slot.key);
          expect(row['entry_id'], side == 1 ? match.entry1 : match.entry2);
          final expectedConflict = e.flags.any(
            (f) =>
                f.code == FlagCode.bracketConflict &&
                f.ref == '${match.matchId}:$side',
          );
          expect(row['conflict'], expectedConflict);
        }

        // proj_final_ranking: как finalRanking, минус исключённые (без места).
        final placedExpected = [
          for (final p in expectedRanking)
            if (p.place != null) p,
        ];
        expect(
          eResult.tables['proj_final_ranking'],
          hasLength(placedExpected.length),
        );
        for (final p in placedExpected) {
          final actual = _byEntry(
            eResult.tables['proj_final_ranking']!,
            p.entryId,
          );
          expect(actual['place'], p.place);
          expect(actual['competition_id'], 'comp-1');
        }
      });
    },
  );
}
