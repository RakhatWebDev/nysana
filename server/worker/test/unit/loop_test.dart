import 'package:nysana_core/nysana_core.dart';
import 'package:nysana_worker/src/loop.dart';
import 'package:nysana_worker/src/model.dart';
import 'package:nysana_worker/src/store.dart';
import 'package:test/test.dart';

import '../../../../packages/core/test/support/event_builder.dart';
import '../../../../packages/core/test/support/scenarios.dart'
    show generatedMatchSlots, simulateBracket;
import '../support/memory_store.dart';

const _cv = 'core-loop-test';

/// Заворачивает события ядра [events] в [StoredEvent] c монотонным `seq`,
/// продолжая от [start] (по одному счётчику на весь сценарий теста — разные
/// этапы одного турнира делят одну временную шкалу журнала, как в БД).
(List<StoredEvent>, int) _wrapFrom(
  List<Event> events,
  int start, {
  required String tournamentId,
}) {
  var seq = start;
  final wrapped = [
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
  return (wrapped, seq);
}

StoredEvent _stageEvent({
  required int seq,
  required String tournamentId,
  String? stageId,
  required String type,
  Map<String, Object?> payload = const {},
}) => StoredEvent(
  seq: seq,
  txId: '1',
  eventId: 'raw-$seq',
  tournamentId: tournamentId,
  stageId: stageId,
  type: type,
  level: 'stage',
  payload: payload,
  authorPersonId: 'p1',
  source: 'device',
  effectiveAt: DateTime.utc(2026),
  ingestStatus: 'accepted',
  admitted: true,
);

/// Дисциплина программы `c1`: квалификация на 4 заявки (1 конец на 2 стрелы
/// — разрешение, достаточное, чтобы одной правкой передвинуть участника мимо
/// другого без ничьей), сетка только на 2 верхних места отбора (`e3`/`e4` в
/// сетку не входят — их места в `finalRanking` решает исключительно порядок
/// квалификации, §4.2 core design «не прошедшие в сетку»).
Map<String, Object?> _discipline() => {
  'stages': [
    {
      'format': 'qualification.ends@1',
      'params': {
        'ends': 1,
        'arrows_per_end': 2,
        'arrow_values': [0, 1, 2, 3],
        'input': 'end_total',
        'entry_mode': 'single',
        'tiebreak': [
          {'kind': 'total'},
        ],
      },
      'advance': {'count_from': 'bracket_size', 'boundary_tie': 'resolve'},
    },
    {
      'format': 'bracket.single_elimination@1',
      'params': {
        'bracket_size': {'kind': 'fixed', 'size': 2},
        'third_place': false,
        'byes': 'top_seeds',
        'dsq_effect': 'annul_all',
        'match': {
          'format': 'match.cumulative@1',
          'params': {
            'rounds': 1,
            'arrows_per_round': 1,
            'arrow_values': [0, 1],
            // simulateBracket вводит раунды стрелами.
            'input': 'per_arrow',
            'entry_mode': 'single',
            'shootoff': <Object?>[],
          },
        },
      },
    },
  ],
};

const _matchParams = MatchCumulativeParams(
  rounds: 1,
  arrowsPerRound: 1,
  arrowValues: [0, 1],
  input: 'per_arrow',
  entryMode: 'single',
  shootoff: [],
);
const _bracketParams = BracketParams(
  size: FixedBracketSize(2),
  thirdPlace: false,
  dsqEffect: DsqEffect.annulAll,
  match: _matchParams,
);

void main() {
  group('WorkerLoop.iterate: dirty detection', () {
    test('a plain stage event makes that stage dirty and advances the '
        'cursor once it is written', () async {
      final store = MemoryStore();
      final qb = EventBuilder(stageId: 'q');
      final (events, lastSeq) = _wrapFrom(
        [qb.endTotal('e1', 1, 1)],
        0,
        tournamentId: 't1',
      );
      for (final e in events) {
        store.addEvent(e);
      }
      store.stagesByTournament['t1'] = [
        const StageMeta(
          stageId: 'q',
          competitionId: 'c1',
          tournamentDisciplineId: 'd1',
          seq: 1,
          kind: 'qualification',
        ),
      ];
      store.stageInputsByStage['q'] = StageInputs(
        stageId: 'q',
        tournamentId: 't1',
        competitionId: 'c1',
        stageKind: 'qualification',
        stageSeq: 1,
        stageParams: const {},
        disciplineParams: _discipline(),
        fieldEntryIds: const ['e1'],
        matches: const [],
        events: events,
      );

      final loop = WorkerLoop(store, epoch: 1, coreVersion: _cv);
      await loop.iterate();

      expect(store.writes, hasLength(1));
      expect(store.writes.single.$2.stageId, 'q');
      final cursor = await store.currentCursor('t1');
      expect(cursor, Cursor('1', lastSeq));
    });

    test(
      'quarantine.resolved makes the stages of its released events dirty '
      'even though the resolution event itself carries no stage_id',
      () async {
        final store = MemoryStore();
        final resolution = _stageEvent(
          seq: 1,
          tournamentId: 't1',
          stageId: null, // §2.8: quarantine.resolved — уровень турнира.
          type: 'quarantine.resolved',
          payload: const {'outcome': 'accept'},
        );
        store.addEvent(resolution);
        store.releasedStagesByResolution[resolution.eventId] = ['a'];
        store.stagesByTournament['t1'] = [
          const StageMeta(
            stageId: 'a',
            competitionId: 'c1',
            tournamentDisciplineId: 'd1',
            seq: 1,
            kind: 'qualification',
          ),
        ];
        store.stageInputsByStage['a'] = StageInputs(
          stageId: 'a',
          tournamentId: 't1',
          competitionId: 'c1',
          stageKind: 'qualification',
          stageSeq: 1,
          stageParams: const {},
          disciplineParams: _discipline(),
          fieldEntryIds: const ['e1'],
          matches: const [],
          events: const [],
        );

        final loop = WorkerLoop(store, epoch: 1, coreVersion: _cv);
        await loop.iterate();

        expect(store.writes, hasLength(1));
        expect(store.writes.single.$2.stageId, 'a');
      },
    );
  });

  group('WorkerLoop.iterate: cross-stage recompute (dirty propagation)', () {
    test('a qualification-only correction (no new event on the bracket or '
        'aggregate stage) recomputes the bracket\'s proj_final_ranking and '
        'the tournament\'s proj_team_standing', () async {
      final store = MemoryStore();
      const tournamentId = 't1';
      final qb = EventBuilder(stageId: 'q');
      final eb = EventBuilder(stageId: 'e');

      // Квалификация на 4: e1 > e2 > e3 > e4 по итогу (6, 4, 2, 1) — сетка
      // берёт только двух верхних (bracket_size: fixed 2), e3/e4 в неё не
      // входят: их места в finalRanking решает исключительно порядок
      // квалификации («не прошедшие в сетку», core §4.2), без единого
      // события самой сетки — ровно то, что делает эту пару чувствительной
      // к пересчёту квалификации отдельно от сетки.
      final qTotals = qb.endTotal('e1', 1, 6);
      final e2Total = qb.endTotal('e2', 1, 4);
      final e3Total = qb.endTotal('e3', 1, 2);
      final e4Total = qb.endTotal('e4', 1, 1);
      var (qEvents, seq) = _wrapFrom(
        [qTotals, e2Total, e3Total, e4Total],
        0,
        tournamentId: tournamentId,
      );

      // Сетка на 2 (только e1/e2), посев зафиксирован в stage.started —
      // сторона 1 всегда выигрывает: e1 (seed 1) бьёт e2 (seed 2).
      final matchSlots = generatedMatchSlots(
        BracketStructure(2, thirdPlace: false),
      );
      final eSnapForSim = EliminationSnapshot(
        stageId: 'e',
        params: _bracketParams,
        size: 2,
        seeds: const ['e1', 'e2'],
        matchSlots: matchSlots,
      );
      final bracketEvents = simulateBracket(eSnapForSim, eb, (_) => 1);
      final (wrappedBracketEvents, seq2) = _wrapFrom(
        bracketEvents,
        seq,
        tournamentId: tournamentId,
      );
      seq = seq2;
      final started = _stageEvent(
        seq: ++seq,
        tournamentId: tournamentId,
        stageId: 'e',
        type: 'stage.started',
        payload: const {
          'seeds': ['e1', 'e2'],
        },
      );
      final eEvents = [started, ...wrappedBracketEvents];

      for (final e in [...qEvents, ...eEvents]) {
        store.addEvent(e);
      }

      store.stagesByTournament[tournamentId] = [
        const StageMeta(
          stageId: 'q',
          competitionId: 'c1',
          tournamentDisciplineId: 'd1',
          seq: 1,
          kind: 'qualification',
        ),
        const StageMeta(
          stageId: 'e',
          competitionId: 'c1',
          tournamentDisciplineId: 'd1',
          seq: 2,
          kind: 'elimination',
        ),
        const StageMeta(
          stageId: 'agg',
          competitionId: 'c-agg',
          tournamentDisciplineId: 'd-agg',
          seq: 1,
          kind: 'aggregate',
        ),
      ];
      final disciplineParams = _discipline();
      store.stageInputsByStage['q'] = StageInputs(
        stageId: 'q',
        tournamentId: tournamentId,
        competitionId: 'c1',
        stageKind: 'qualification',
        stageSeq: 1,
        stageParams: const {},
        disciplineParams: disciplineParams,
        fieldEntryIds: const ['e1', 'e2', 'e3', 'e4'],
        matches: const [],
        events: qEvents,
      );
      store.stageInputsByStage['e'] = StageInputs(
        stageId: 'e',
        tournamentId: tournamentId,
        competitionId: 'c1',
        stageKind: 'elimination',
        stageSeq: 2,
        stageParams: const {},
        disciplineParams: disciplineParams,
        fieldEntryIds: const ['e1', 'e2'],
        matches: [
          for (final entry in matchSlots.entries)
            StageMatch(
              matchId: entry.key,
              kind: 'main',
              round: MatchSlot.parse(entry.value).round,
              position: MatchSlot.parse(entry.value).position,
            ),
        ],
        events: eEvents,
      );
      store.stageInputsByStage['agg'] = const StageInputs(
        stageId: 'agg',
        tournamentId: tournamentId,
        competitionId: 'c-agg',
        stageKind: 'aggregate',
        stageSeq: 1,
        stageParams: {'group_by': 'delegation', 'mode': 'medals'},
        disciplineParams: {},
        fieldEntryIds: [],
        matches: [],
        events: [],
      );
      // e3/e4 (не прошедшие в сетку — единственная пара, чьё место решает
      // квалификация) — в разных делегациях, чтобы смена бронзы была видна
      // в командном зачёте.
      store.entryGroupsByTournamentAndGroupBy['$tournamentId:delegation'] = {
        'e1': 'DA',
        'e2': 'DB',
        'e3': 'DC',
        'e4': 'DD',
      };

      final loop = WorkerLoop(store, epoch: 1, coreVersion: _cv);
      await loop.iterate();

      Map<String, Object?> placeOf(String entryId) => store.writes
          .where((w) => w.$2.stageId == 'e')
          .last
          .$2
          .upserts['proj_final_ranking']!
          .singleWhere((r) => r['entry_id'] == entryId);
      expect(placeOf('e1')['place'], 1);
      expect(placeOf('e2')['place'], 2);
      // Изначальный порядок квалификации (e3 впереди e4) отдаёт 3-е место e3.
      expect(placeOf('e3')['place'], 3);
      expect(placeOf('e4')['place'], 4);

      List<Map<String, Object?>> teamRows() => store.writes
          .where((w) => w.$2.stageId == 'agg')
          .last
          .$2
          .upserts['proj_team_standing']!;
      List<Object?> medalsOf(String groupKey) =>
          (teamRows().singleWhere(
                    (r) => r['group_key'] == groupKey,
                  )['breakdown']!
                  as Map)['medals']!
              as List;
      expect(medalsOf('DC'), [0, 0, 1]); // DC: e3 бронза (3-е место).

      // Правка квалификации e4 (1 → 3) выводит её впереди e3 (2) в
      // квалификации, не трогая ни сетку, ни агрегатный этап напрямую —
      // ни один из них не получает своего нового события в этом проходе.
      final correction = qb.correct(e4Total, total(3));
      final (wrappedCorrection, _) = _wrapFrom(
        [correction],
        seq,
        tournamentId: tournamentId,
      );
      for (final e in wrappedCorrection) {
        store.addEvent(e);
      }
      store.stageInputsByStage['q'] = StageInputs(
        stageId: 'q',
        tournamentId: tournamentId,
        competitionId: 'c1',
        stageKind: 'qualification',
        stageSeq: 1,
        stageParams: const {},
        disciplineParams: disciplineParams,
        fieldEntryIds: const ['e1', 'e2', 'e3', 'e4'],
        matches: const [],
        events: [...qEvents, ...wrappedCorrection],
      );

      await loop.iterate();

      // e1/e2 без изменений (сетка не тронута); e3 и e4 поменялись местами
      // исключительно из-за правки квалификации.
      expect(placeOf('e1')['place'], 1);
      expect(placeOf('e2')['place'], 2);
      expect(placeOf('e4')['place'], 3);
      expect(placeOf('e3')['place'], 4);

      // Бронза перешла от e3 (DC) к e4 (DD): без единой медали DC вообще
      // выпадает из командного зачёта (только группы хоть с одной медалью
      // попадают в teamStanding в режиме medals), DD в нём появляется с
      // бронзой.
      expect(teamRows().where((r) => r['group_key'] == 'DC'), isEmpty);
      expect(medalsOf('DD'), [0, 0, 1]);

      // Оба прохода записали все грязные этапы — курсор турнира продвинут
      // до последнего прочитанного события обоих раз.
      final cursor = await store.currentCursor(tournamentId);
      expect(cursor!.seq, wrappedCorrection.last.seq);
    });
  });

  group('WorkerLoop.iterate: aggregate stage, qualification_total', () {
    test('team standing by the best three qualification totals with the '
        'best-member tiebreak; a qualification correction re-ranks the '
        'teams', () async {
      final store = MemoryStore();
      const tournamentId = 't1';
      // Две программы без сетки (только квалификация).
      final b1 = EventBuilder(stageId: 'q1');
      final b2 = EventBuilder(stageId: 'q2');
      final a5 = b2.endTotal('a5', 1, 30);
      var (events, seq) = _wrapFrom(
        [
          b1.endTotal('a1', 1, 50),
          b1.endTotal('a2', 1, 40),
          b1.endTotal('a3', 1, 30),
          b1.endTotal('a4', 1, 25),
          b1.endTotal('b1', 1, 45),
          b1.endTotal('b2', 1, 35),
          b1.endTotal('b3', 1, 20),
          // Дисквалифицированный не приносит очков: в зачёт A встаёт a4.
          b1.statusChanged('a1', 'dsq'),
          a5,
          b2.endTotal('b5', 1, 25),
        ],
        0,
        tournamentId: tournamentId,
      );
      for (final e in events) {
        store.addEvent(e);
      }
      Map<String, Object?> qualOnly() => {
        'stages': [
          {
            'format': 'qualification.ends@1',
            'params': {
              'ends': 1,
              'arrows_per_end': 10,
              'arrow_values': [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10],
              'input': 'end_total',
              'entry_mode': 'single',
              'tiebreak': [
                {'kind': 'total'},
                {'kind': 'shootoff'},
              ],
            },
          },
        ],
      };
      store.stagesByTournament[tournamentId] = [
        const StageMeta(
          stageId: 'q1',
          competitionId: 'c1',
          tournamentDisciplineId: 'd1',
          seq: 1,
          kind: 'qualification',
        ),
        const StageMeta(
          stageId: 'q2',
          competitionId: 'c2',
          tournamentDisciplineId: 'd2',
          seq: 1,
          kind: 'qualification',
        ),
        const StageMeta(
          stageId: 'agg',
          competitionId: 'c-agg',
          tournamentDisciplineId: 'd-agg',
          seq: 1,
          kind: 'aggregate',
        ),
      ];
      StageInputs qualInputs(String stageId, String competitionId) =>
          StageInputs(
            stageId: stageId,
            tournamentId: tournamentId,
            competitionId: competitionId,
            stageKind: 'qualification',
            stageSeq: 1,
            stageParams: const {},
            disciplineParams: qualOnly(),
            fieldEntryIds: stageId == 'q1'
                ? const ['a1', 'a2', 'a3', 'a4', 'b1', 'b2', 'b3']
                : const ['a5', 'b5'],
            matches: const [],
            events: [
              for (final e in events)
                if (e.stageId == stageId) e,
            ],
          );
      store.stageInputsByStage['q1'] = qualInputs('q1', 'c1');
      store.stageInputsByStage['q2'] = qualInputs('q2', 'c2');
      store.stageInputsByStage['agg'] = const StageInputs(
        stageId: 'agg',
        tournamentId: tournamentId,
        competitionId: 'c-agg',
        stageKind: 'aggregate',
        stageSeq: 1,
        stageParams: {
          'group_by': 'delegation',
          'mode': 'qualification_total',
          'best_n': 3,
          'tiebreak': 'best_member',
        },
        disciplineParams: {},
        fieldEntryIds: [],
        matches: [],
        events: [],
      );
      store.entryGroupsByTournamentAndGroupBy['$tournamentId:delegation'] = {
        for (final id in ['a1', 'a2', 'a3', 'a4', 'a5']) id: 'A',
        for (final id in ['b1', 'b2', 'b3', 'b5']) id: 'B',
      };

      final loop = WorkerLoop(store, epoch: 1, coreVersion: _cv);
      await loop.iterate();

      List<List<Object?>> teams() => [
        for (final r
            in store.writes
                .where((w) => w.$2.stageId == 'agg')
                .last
                .$2
                .upserts['proj_team_standing']!)
          [r['group_key'], r['rank'], r['points'], r['core_version']],
      ];
      // A: c1 40 + 30 + 25 (a1 — dsq), c2 30 → 125;
      // B: c1 45 + 35 + 20, c2 25 → 125. Равенство: лучший участник B (45)
      // выше лучшего A (40).
      expect(teams(), [
        ['B', 1, 125, _cv],
        ['A', 2, 125, _cv],
      ]);

      // Правка квалификации c2 (a5: 30 → 31) — ни одного события
      // агрегатного этапа, но зачёт пересчитан: A 126 впереди.
      final (fix, _) = _wrapFrom(
        [b2.correct(a5, total(31))],
        seq,
        tournamentId: tournamentId,
      );
      for (final e in fix) {
        store.addEvent(e);
      }
      events = [...events, ...fix];
      store.stageInputsByStage['q2'] = qualInputs('q2', 'c2');

      await loop.iterate();

      expect(teams(), [
        ['A', 1, 126, _cv],
        ['B', 2, 125, _cv],
      ]);
    });
  });

  group('WorkerLoop.iterate: cursor safety', () {
    test('a write exception leaves the cursor untouched; the next iteration '
        'retries and finishes the job', () async {
      final store = _FlakyStore(failuresLeft: 1);
      final qb = EventBuilder(stageId: 'q');
      final (events, lastSeq) = _wrapFrom(
        [qb.endTotal('e1', 1, 1)],
        0,
        tournamentId: 't1',
      );
      for (final e in events) {
        store.addEvent(e);
      }
      store.stagesByTournament['t1'] = [
        const StageMeta(
          stageId: 'q',
          competitionId: 'c1',
          tournamentDisciplineId: 'd1',
          seq: 1,
          kind: 'qualification',
        ),
      ];
      store.stageInputsByStage['q'] = StageInputs(
        stageId: 'q',
        tournamentId: 't1',
        competitionId: 'c1',
        stageKind: 'qualification',
        stageSeq: 1,
        stageParams: const {},
        disciplineParams: _discipline(),
        fieldEntryIds: const ['e1'],
        matches: const [],
        events: events,
      );

      final loop = WorkerLoop(store, epoch: 1, coreVersion: _cv);
      await loop.iterate();

      expect(store.writes, isEmpty);
      expect(await store.currentCursor('t1'), isNull);

      await loop.iterate();

      expect(store.writes, hasLength(1));
      expect(await store.currentCursor('t1'), Cursor('1', lastSeq));
    });

    test('a core exception during fold gets an error status, and the cursor '
        'still advances past it (the error was written)', () async {
      final store = MemoryStore();
      final broken = _stageEvent(
        seq: 1,
        tournamentId: 't1',
        stageId: 'e',
        type: 'stage.started',
        payload: const {
          'seeds': ['e1', 'e2'],
        },
      );
      store.addEvent(broken);
      store.stagesByTournament['t1'] = [
        const StageMeta(
          stageId: 'e',
          competitionId: 'c1',
          tournamentDisciplineId: 'd1',
          seq: 2,
          kind: 'elimination',
        ),
      ];
      store.stageInputsByStage['e'] = StageInputs(
        stageId: 'e',
        tournamentId: 't1',
        competitionId: 'c1',
        stageKind: 'elimination',
        stageSeq: 2,
        stageParams: const {},
        // Пустые параметры дисциплины — parseDisciplineParams провалится
        // ещё до сборки снимка, ровно как в task-8's "broken snapshot".
        disciplineParams: const {},
        fieldEntryIds: const ['e1', 'e2'],
        matches: const [],
        events: [broken],
      );

      final loop = WorkerLoop(store, epoch: 1, coreVersion: _cv);
      await loop.iterate();

      expect(store.writes, hasLength(1));
      expect(store.writes.single.$2.error, isNotNull);
      expect(await store.currentCursor('t1'), Cursor('1', 1));
    });

    test(
      'a DB/connection error from a dependency read during cross-stage '
      'assembly is not turned into an error row — it propagates to the '
      'retry path exactly like a top-level write failure (task-10 review '
      'ruling: only SnapshotError/core exceptions become ProjectionSet.error)',
      () async {
        final inner = MemoryStore();
        final qb = EventBuilder(stageId: 'q');
        final (qEvents, qLastSeq) = _wrapFrom(
          [qb.endTotal('e1', 1, 1), qb.endTotal('e2', 1, 1)],
          0,
          tournamentId: 't1',
        );
        for (final e in qEvents) {
          inner.addEvent(e);
        }
        inner.stagesByTournament['t1'] = [
          const StageMeta(
            stageId: 'q',
            competitionId: 'c1',
            tournamentDisciplineId: 'd1',
            seq: 1,
            kind: 'qualification',
          ),
          const StageMeta(
            stageId: 'e',
            competitionId: 'c1',
            tournamentDisciplineId: 'd1',
            seq: 2,
            kind: 'elimination',
          ),
        ];
        final disciplineParams = _discipline();
        inner.stageInputsByStage['q'] = StageInputs(
          stageId: 'q',
          tournamentId: 't1',
          competitionId: 'c1',
          stageKind: 'qualification',
          stageSeq: 1,
          stageParams: const {},
          disciplineParams: disciplineParams,
          fieldEntryIds: const ['e1', 'e2'],
          matches: const [],
          events: qEvents,
        );
        // q's own events are already "processed" (cursor pre-set past them)
        // — only a new event on 'e' is unread this pass, so 'q' is never
        // directly dirty and its stageInputs is read only via 'e's
        // cross-stage lookup below, never via _writeStage('q', ...) itself.
        await inner.advanceCursor(1, 't1', Cursor('1', qLastSeq), _cv);

        final started = _stageEvent(
          seq: qLastSeq + 1,
          tournamentId: 't1',
          stageId: 'e',
          type: 'stage.started',
          payload: const {
            'seeds': ['e1', 'e2'],
          },
        );
        inner.addEvent(started);
        inner.stageInputsByStage['e'] = StageInputs(
          stageId: 'e',
          tournamentId: 't1',
          competitionId: 'c1',
          stageKind: 'elimination',
          stageSeq: 2,
          stageParams: const {},
          disciplineParams: disciplineParams,
          fieldEntryIds: const ['e1', 'e2'],
          matches: const [
            StageMatch(matchId: 'm1', kind: 'main', round: 1, position: 1),
          ],
          events: [started],
        );

        final store = _FlakyCrossStageStore(
          inner,
          throwForStageId: 'q',
          failuresLeft: 1,
        );
        final loop = WorkerLoop(store, epoch: 1, coreVersion: _cv);
        await loop.iterate();

        // No write at all for 'e' — not even a ProjectionSet.error row —
        // and the cursor stays where it was before the new 'e' event.
        expect(store.writes, isEmpty);
        expect(await store.currentCursor('t1'), Cursor('1', qLastSeq));

        await loop.iterate();

        expect(store.writes, hasLength(1));
        expect(store.writes.single.$2.stageId, 'e');
        expect(store.writes.single.$2.error, isNull);
        expect(await store.currentCursor('t1'), Cursor('1', started.seq));
      },
    );
  });
}

/// Оборачивает [MemoryStore] (класс `final`, не расширяется вне своего
/// файла) и бросает исключение из `writeStage` [failuresLeft] раз, затем
/// ведёт себя как обычно — проверяет, что курсор не двигается, пока запись
/// не удалась (§12), без обращения к настоящей БД.
final class _FlakyStore implements WorkerStore {
  _FlakyStore({required this.failuresLeft});

  final MemoryStore inner = MemoryStore();
  int failuresLeft;

  void addEvent(StoredEvent e) => inner.addEvent(e);
  Map<String, List<StageMeta>> get stagesByTournament =>
      inner.stagesByTournament;
  Map<String, StageInputs?> get stageInputsByStage => inner.stageInputsByStage;
  List<(int epoch, StageWrite write)> get writes => inner.writes;

  @override
  Future<void> writeStage(int epoch, StageWrite w) async {
    if (failuresLeft > 0) {
      failuresLeft--;
      throw Exception('simulated write failure');
    }
    return inner.writeStage(epoch, w);
  }

  @override
  Future<List<String>> tournamentsWithWork() => inner.tournamentsWithWork();

  @override
  Future<Cursor?> currentCursor(String tournamentId) =>
      inner.currentCursor(tournamentId);

  @override
  Future<(List<StoredEvent>, Cursor?)> readAbove(
    String tournamentId,
    Cursor? after, {
    int limit = 500,
  }) => inner.readAbove(tournamentId, after, limit: limit);

  @override
  Future<List<StoredEvent>> admittedEventsOfStage(String stageId) =>
      inner.admittedEventsOfStage(stageId);

  @override
  Future<StageInputs?> stageInputs(String stageId) =>
      inner.stageInputs(stageId);

  @override
  Future<ProjectionSet> currentProjections(String stageId) =>
      inner.currentProjections(stageId);

  @override
  Future<void> advanceCursor(
    int epoch,
    String tournamentId,
    Cursor c,
    String coreVersion,
  ) => inner.advanceCursor(epoch, tournamentId, c, coreVersion);

  @override
  Future<List<StageMeta>> stagesOfTournament(String tournamentId) =>
      inner.stagesOfTournament(tournamentId);

  @override
  Future<List<String>> releasedStagesOf(String resolutionEventId) =>
      inner.releasedStagesOf(resolutionEventId);

  @override
  Future<Map<String, String>> entryGroups(
    String tournamentId,
    String groupBy,
  ) => inner.entryGroups(tournamentId, groupBy);

  @override
  Future<RecomputeJob?> claimRecomputeJob(int epoch) =>
      inner.claimRecomputeJob(epoch);

  @override
  Future<void> requeueRecomputeJob(String jobId) =>
      inner.requeueRecomputeJob(jobId);

  @override
  Future<void> completeRecomputeJob(
    String jobId,
    Map<String, Object?> report,
  ) => inner.completeRecomputeJob(jobId, report);

  @override
  Future<void> failRecomputeJob(
    String jobId,
    String error, {
    List<Map<String, Object?>> changes = const [],
  }) => inner.failRecomputeJob(jobId, error, changes: changes);

  @override
  Future<String> enqueueRecomputeJob({
    required Map<String, Object?> scope,
    required String reason,
    int priority = 0,
  }) => inner.enqueueRecomputeJob(
    scope: scope,
    reason: reason,
    priority: priority,
  );

  @override
  Future<int> requeueRunningJobs() => inner.requeueRunningJobs();

  @override
  Future<String?> schemaVersion() => inner.schemaVersion();

  @override
  Future<List<String>> cursorTournaments() => inner.cursorTournaments();

  @override
  Future<HealthStats> healthStats() => inner.healthStats();

  @override
  Future<String> tournamentStatus(String tournamentId) =>
      inner.tournamentStatus(tournamentId);

  @override
  Future<String?> cursorCoreVersion(String tournamentId) =>
      inner.cursorCoreVersion(tournamentId);

  @override
  Future<void> setCursorCoreVersion(
    int epoch,
    String tournamentId,
    String coreVersion,
  ) => inner.setCursorCoreVersion(epoch, tournamentId, coreVersion);

  @override
  Future<List<String>> openStagesOf(String tournamentId) =>
      inner.openStagesOf(tournamentId);

  @override
  Future<String?> randomOpenStage() => inner.randomOpenStage();
  @override
  Future<DisciplineParamsRow?> nextUnvalidatedDiscipline() =>
      inner.nextUnvalidatedDiscipline();

  @override
  Future<void> setParamsValidated(
    int epoch,
    String id,
    Map<String, Object?> params,
    String hash,
  ) => inner.setParamsValidated(epoch, id, params, hash);

  @override
  Future<void> setParamsErrors(
    int epoch,
    String id,
    Map<String, Object?> params,
    List<Map<String, Object?>> errors,
  ) => inner.setParamsErrors(epoch, id, params, errors);

  @override
  Future<List<ProtestCase>> protestsOfStage(String stageId) =>
      inner.protestsOfStage(stageId);
}

/// Оборачивает [MemoryStore] и бросает исключение из `stageInputs` для
/// [throwForStageId] [failuresLeft] раз (без вызова [inner] тем разом) — для
/// эту задачу: DB/connection-подобная ошибка при чтении меж-этапного
/// источника (не собственного этапа — тот читает `_writeStage` напрямую, вне
/// [computeProjectionSet]'а `try`) должна дойти до цикла как есть, не стать
/// `ProjectionSet.error`.
final class _FlakyCrossStageStore implements WorkerStore {
  _FlakyCrossStageStore(
    this.inner, {
    required this.throwForStageId,
    required this.failuresLeft,
  });

  final MemoryStore inner;
  final String throwForStageId;
  int failuresLeft;

  void addEvent(StoredEvent e) => inner.addEvent(e);
  List<(int epoch, StageWrite write)> get writes => inner.writes;

  @override
  Future<StageInputs?> stageInputs(String stageId) async {
    if (stageId == throwForStageId && failuresLeft > 0) {
      failuresLeft--;
      throw Exception('simulated db read failure');
    }
    return inner.stageInputs(stageId);
  }

  @override
  Future<void> writeStage(int epoch, StageWrite w) =>
      inner.writeStage(epoch, w);

  @override
  Future<List<String>> tournamentsWithWork() => inner.tournamentsWithWork();

  @override
  Future<Cursor?> currentCursor(String tournamentId) =>
      inner.currentCursor(tournamentId);

  @override
  Future<(List<StoredEvent>, Cursor?)> readAbove(
    String tournamentId,
    Cursor? after, {
    int limit = 500,
  }) => inner.readAbove(tournamentId, after, limit: limit);

  @override
  Future<List<StoredEvent>> admittedEventsOfStage(String stageId) =>
      inner.admittedEventsOfStage(stageId);

  @override
  Future<ProjectionSet> currentProjections(String stageId) =>
      inner.currentProjections(stageId);

  @override
  Future<void> advanceCursor(
    int epoch,
    String tournamentId,
    Cursor c,
    String coreVersion,
  ) => inner.advanceCursor(epoch, tournamentId, c, coreVersion);

  @override
  Future<List<StageMeta>> stagesOfTournament(String tournamentId) =>
      inner.stagesOfTournament(tournamentId);

  @override
  Future<List<String>> releasedStagesOf(String resolutionEventId) =>
      inner.releasedStagesOf(resolutionEventId);

  @override
  Future<Map<String, String>> entryGroups(
    String tournamentId,
    String groupBy,
  ) => inner.entryGroups(tournamentId, groupBy);

  @override
  Future<RecomputeJob?> claimRecomputeJob(int epoch) =>
      inner.claimRecomputeJob(epoch);

  @override
  Future<void> requeueRecomputeJob(String jobId) =>
      inner.requeueRecomputeJob(jobId);

  @override
  Future<void> completeRecomputeJob(
    String jobId,
    Map<String, Object?> report,
  ) => inner.completeRecomputeJob(jobId, report);

  @override
  Future<void> failRecomputeJob(
    String jobId,
    String error, {
    List<Map<String, Object?>> changes = const [],
  }) => inner.failRecomputeJob(jobId, error, changes: changes);

  @override
  Future<String> enqueueRecomputeJob({
    required Map<String, Object?> scope,
    required String reason,
    int priority = 0,
  }) => inner.enqueueRecomputeJob(
    scope: scope,
    reason: reason,
    priority: priority,
  );

  @override
  Future<int> requeueRunningJobs() => inner.requeueRunningJobs();

  @override
  Future<String?> schemaVersion() => inner.schemaVersion();

  @override
  Future<List<String>> cursorTournaments() => inner.cursorTournaments();

  @override
  Future<HealthStats> healthStats() => inner.healthStats();

  @override
  Future<String> tournamentStatus(String tournamentId) =>
      inner.tournamentStatus(tournamentId);

  @override
  Future<String?> cursorCoreVersion(String tournamentId) =>
      inner.cursorCoreVersion(tournamentId);

  @override
  Future<void> setCursorCoreVersion(
    int epoch,
    String tournamentId,
    String coreVersion,
  ) => inner.setCursorCoreVersion(epoch, tournamentId, coreVersion);

  @override
  Future<List<String>> openStagesOf(String tournamentId) =>
      inner.openStagesOf(tournamentId);

  @override
  Future<String?> randomOpenStage() => inner.randomOpenStage();
  @override
  Future<DisciplineParamsRow?> nextUnvalidatedDiscipline() =>
      inner.nextUnvalidatedDiscipline();

  @override
  Future<void> setParamsValidated(
    int epoch,
    String id,
    Map<String, Object?> params,
    String hash,
  ) => inner.setParamsValidated(epoch, id, params, hash);

  @override
  Future<void> setParamsErrors(
    int epoch,
    String id,
    Map<String, Object?> params,
    List<Map<String, Object?>> errors,
  ) => inner.setParamsErrors(epoch, id, params, errors);

  @override
  Future<List<ProtestCase>> protestsOfStage(String stageId) =>
      inner.protestsOfStage(stageId);
}
