import 'package:nysana_core/nysana_core.dart';
import 'package:nysana_worker/src/lease.dart';
import 'package:nysana_worker/src/model.dart';
import 'package:nysana_worker/src/recompute.dart';
import 'package:nysana_worker/src/store.dart';
import 'package:postgres/postgres.dart' show PgException;
import 'package:test/test.dart';

import '../../../../packages/core/test/support/event_builder.dart';
import '../support/memory_store.dart';

const _cv = 'core-recompute-test';

/// Квалификация без сетки (`advanceCount`/`qualified` — всегда `null`, нет
/// границы отбора) — достаточно, чтобы получить настоящую свёртку ядра
/// (`rank`/`total`) без лишних деталей сетки, которые эти тесты не проверяют.
Map<String, Object?> _qualOnlyDiscipline() => {
  'stages': [
    {
      'format': 'qualification.ends@1',
      'params': {
        'ends': 1,
        'arrows_per_end': 1,
        'arrow_values': [0, 1, 2, 3],
        'input': 'end_total',
        'entry_mode': 'single',
        'tiebreak': [
          {'kind': 'total'},
        ],
      },
    },
  ],
};

List<StoredEvent> _wrap(List<Event> events, {required String tournamentId}) {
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

/// Готовит `store` с одним квалификационным этапом 'q' турнира 't1', двумя
/// заявками (`e1` набирает больше `e2`, так что свежая свёртка даёт
/// `e1.rank=1/total=2`, `e2.rank=2/total=1`), и очередь с одним заданием
/// `reason`/`scope`, готовым к [RecomputeQueue.recomputeStep].
MemoryStore _worldWithJob({
  required String reason,
  required Map<String, Object?> scope,
  String tournamentStatus = 'running',
}) {
  final store = MemoryStore();
  final b = EventBuilder(stageId: 'q');
  final events = _wrap([
    b.endTotal('e1', 1, 2),
    b.endTotal('e2', 1, 1),
  ], tournamentId: 't1');
  for (final e in events) {
    store.addEvent(e);
  }
  store.stagesByTournament['t1'] = const [
    StageMeta(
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
    disciplineParams: _qualOnlyDiscipline(),
    fieldEntryIds: const ['e1', 'e2'],
    matches: const [],
    events: events,
  );
  store.tournamentStatuses['t1'] = tournamentStatus;
  store.jobs.add({
    'id': 'job-1',
    'scope': scope,
    'reason': reason,
    'priority': 0,
    'status': 'queued',
    'report': null,
    'createdAt': 0,
  });
  return store;
}

/// Как [_worldWithJob], но два независимых квалификационных этапа ('q1',
/// 'q2') того же турнира, оба со своими двумя заявками, и одно задание
/// `reason: 'operator'`, `priority: [priority]`, `scope.stages: ['q1', 'q2']`
/// — для тестов бюджета/частичного провала, которым нужно больше одного
/// этапа в scope.
MemoryStore _worldWithTwoStageJob({required int priority}) {
  final store = MemoryStore();
  store.stagesByTournament['t1'] = const [
    StageMeta(
      stageId: 'q1',
      competitionId: 'c1',
      tournamentDisciplineId: 'd1',
      seq: 1,
      kind: 'qualification',
    ),
    StageMeta(
      stageId: 'q2',
      competitionId: 'c2',
      tournamentDisciplineId: 'd1',
      seq: 1,
      kind: 'qualification',
    ),
  ];
  for (final stageId in ['q1', 'q2']) {
    final b = EventBuilder(stageId: stageId);
    final events = _wrap([
      b.endTotal('e1', 1, 2),
      b.endTotal('e2', 1, 1),
    ], tournamentId: 't1');
    for (final e in events) {
      store.addEvent(e);
    }
    store.stageInputsByStage[stageId] = StageInputs(
      stageId: stageId,
      tournamentId: 't1',
      competitionId: stageId == 'q1' ? 'c1' : 'c2',
      stageKind: 'qualification',
      stageSeq: 1,
      stageParams: const {},
      disciplineParams: _qualOnlyDiscipline(),
      fieldEntryIds: const ['e1', 'e2'],
      matches: const [],
      events: events,
    );
  }
  store.tournamentStatuses['t1'] = 'running';
  store.jobs.add({
    'id': 'job-1',
    'scope': {
      'stages': ['q1', 'q2'],
    },
    'reason': 'operator',
    'priority': priority,
    'status': 'queued',
    'report': null,
    'createdAt': 0,
  });
  return store;
}

Map<String, Object?> _standingRow({
  required String entryId,
  required int rank,
  required int total,
  bool? qualified,
  int? seed,
}) => {
  'stage_id': 'q',
  'entry_id': entryId,
  'rank': rank,
  'total': total,
  'tiebreak': null,
  'tie_group': null,
  'qualified': qualified,
  'seed': seed,
  'computed_at_seq': 1,
  'core_version': 'old-version',
};

void main() {
  group('RecomputeQueue.recomputeStep: official-only report', () {
    test('the report lists only official fields (rank/qualified/seed) that '
        'changed — an unofficial field difference (total) in the same row '
        'is not reported, even though it is real and would still be '
        'upserted', () async {
      final store = _worldWithJob(
        reason: 'operator',
        scope: {
          'stages': ['q'],
        },
      );
      // "Previously recorded" standings: both ranks reversed from what a
      // fresh fold gives, and a wildly different (unofficial) total on
      // both rows — proves the report does not just echo diffStage.
      store.projectionsByStage['q'] = ProjectionSet(
        tables: {
          'proj_standing': [
            _standingRow(entryId: 'e1', rank: 2, total: 999),
            _standingRow(entryId: 'e2', rank: 1, total: 999),
          ],
        },
      );

      final queue = RecomputeQueue(store, epoch: 1, coreVersion: _cv);
      final handled = await queue.recomputeStep(
        const Duration(milliseconds: 200),
      );

      expect(handled, isTrue);
      final job = store.jobs.single;
      expect(job['status'], 'done');
      final changes =
          (job['report']! as Map<String, Object?>)['changes']! as List<Object?>;
      expect(changes, hasLength(1));
      final stageChange = changes.single! as Map<String, Object?>;
      expect(stageChange['stage_id'], 'q');
      final fields = stageChange['fields']! as List<Object?>;

      // Both entries' rank flipped — two official changes, one per entry.
      final rankChanges = fields.where(
        (f) => (f! as Map<String, Object?>)['table'] == 'proj_standing',
      );
      expect(rankChanges, hasLength(2));
      for (final f in rankChanges) {
        final m = f! as Map<String, Object?>;
        expect((m['before']! as Map)['rank'], isNotNull);
        expect((m['after']! as Map)['rank'], isNotNull);
        // The unofficial "total" difference must never surface here.
        expect((m['before']! as Map).containsKey('total'), isFalse);
        expect((m['after']! as Map).containsKey('total'), isFalse);
      }

      // The actual write still carries the real (unofficial-included)
      // values — the report narrows what is shown, not what is written.
      expect(store.writes, hasLength(1));
      final upserted = store.writes.single.$2.upserts['proj_standing']!;
      final e1 = upserted.singleWhere((r) => r['entry_id'] == 'e1');
      expect(e1['rank'], 1);
      expect(e1['total'], 2);
    });

    test('no official field changed (only cosmetic re-fold) produces an empty '
        'changes list', () async {
      final store = _worldWithJob(
        reason: 'operator',
        scope: {
          'stages': ['q'],
        },
      );
      store.projectionsByStage['q'] = ProjectionSet(
        tables: {
          'proj_standing': [
            _standingRow(entryId: 'e1', rank: 1, total: 2, qualified: false),
            _standingRow(entryId: 'e2', rank: 2, total: 1, qualified: false),
          ],
        },
      );

      final queue = RecomputeQueue(store, epoch: 1, coreVersion: _cv);
      await queue.recomputeStep(const Duration(milliseconds: 200));

      final job = store.jobs.single;
      expect(job['status'], 'done');
      final changes =
          (job['report']! as Map<String, Object?>)['changes']! as List<Object?>;
      expect(changes, isEmpty);
    });
  });

  group('RecomputeQueue.recomputeStep: archive', () {
    test('an archived tournament without scope.force does not write, but the '
        'job still reaches done with a report', () async {
      final store = _worldWithJob(
        reason: 'operator',
        scope: {
          'stages': ['q'],
        },
        tournamentStatus: 'archived',
      );
      store.projectionsByStage['q'] = const ProjectionSet(
        tables: {'proj_standing': []},
      );

      final queue = RecomputeQueue(store, epoch: 1, coreVersion: _cv);
      final handled = await queue.recomputeStep(
        const Duration(milliseconds: 200),
      );

      expect(handled, isTrue);
      expect(store.writes, isEmpty);
      final job = store.jobs.single;
      expect(job['status'], 'done');
      final changes =
          (job['report']! as Map<String, Object?>)['changes']! as List<Object?>;
      expect(changes, isNotEmpty); // still compared and reported.
    });

    test('an archived tournament with scope.force=true and a reason does '
        'write', () async {
      final store = _worldWithJob(
        reason: 'operator',
        scope: {
          'stages': ['q'],
          'force': true,
          'reason': 'owner-approved backfill',
        },
        tournamentStatus: 'closed',
      );
      store.projectionsByStage['q'] = const ProjectionSet(
        tables: {'proj_standing': []},
      );

      final queue = RecomputeQueue(store, epoch: 1, coreVersion: _cv);
      await queue.recomputeStep(const Duration(milliseconds: 200));

      expect(store.writes, hasLength(1));
    });
  });

  group('RecomputeQueue.recomputeStep: queue empty', () {
    test(
      'returns false and touches nothing when there is no queued job',
      () async {
        final store = MemoryStore();
        final queue = RecomputeQueue(store, epoch: 1, coreVersion: _cv);

        final handled = await queue.recomputeStep(
          const Duration(milliseconds: 200),
        );

        expect(handled, isFalse);
        expect(store.writes, isEmpty);
      },
    );
  });

  group('RecomputeQueue.recomputeStep: zombie worker', () {
    test(
      'a StaleEpoch from writeStage is never caught into report.error — it '
      'propagates out of recomputeStep unmodified, leaving the job '
      '"running" (§4: the caller — main, task 14 — exits the process, it '
      'does not keep marking jobs failed under a lease it no longer holds)',
      () async {
        final inner = _worldWithJob(
          reason: 'operator',
          scope: {
            'stages': ['q'],
          },
        );
        final store = _StaleEpochOnWriteStore(inner);
        final queue = RecomputeQueue(store, epoch: 1, coreVersion: _cv);

        await expectLater(
          () => queue.recomputeStep(const Duration(milliseconds: 200)),
          throwsA(isA<StaleEpoch>()),
        );

        expect(inner.jobs.single['status'], 'running');
      },
    );
  });

  group('RecomputeQueue.recomputeStep: proj_stage_status cursor '
      '(fix round 1, п.1)', () {
    test('with no worker_cursor row for the tournament, the written cursor is '
        "the max (tx_id, seq) among the stage's own events, not Cursor(0, 0) "
        '— nysana_private.stage_fresh (20260924001500_ingest_lifecycle.sql) '
        'would read a freshly recomputed stage as stale forever otherwise: '
        'any real event has (tx_id, seq) > (0, 0)', () async {
      final store = _worldWithJob(
        reason: 'operator',
        scope: {
          'stages': ['q'],
        },
      );
      expect(await store.currentCursor('t1'), isNull);

      final queue = RecomputeQueue(store, epoch: 1, coreVersion: _cv);
      await queue.recomputeStep(const Duration(milliseconds: 200));

      expect(store.writes, hasLength(1));
      // _worldWithJob's two endTotal events get seq 1 and 2 on tx '1'.
      expect(store.writes.single.$2.cursor, const Cursor('1', 2));
    });

    test(
      'a worker_cursor ahead of the stage\'s own events (other stages moved '
      "it further) is not moved backwards by the stage's own, smaller max",
      () async {
        final store = _worldWithJob(
          reason: 'operator',
          scope: {
            'stages': ['q'],
          },
        );
        await store.advanceCursor(1, 't1', const Cursor('9', 99), _cv);

        final queue = RecomputeQueue(store, epoch: 1, coreVersion: _cv);
        await queue.recomputeStep(const Duration(milliseconds: 200));

        expect(store.writes.single.$2.cursor, const Cursor('9', 99));
      },
    );
  });

  group('RecomputeQueue.recomputeStep: budget (fix round 1, п.2)', () {
    test('a budget exceeded after the first of two stages completes the job '
        'with a partial report and spawns a continuation job for the rest, '
        'with the same reason/priority', () async {
      final store = _worldWithTwoStageJob(priority: 5);
      final fakeSw = _FakeStopwatch(const Duration(seconds: 1));
      final queue = RecomputeQueue(
        store,
        epoch: 1,
        coreVersion: _cv,
        stopwatch: () => fakeSw,
      );

      final handled = await queue.recomputeStep(
        const Duration(milliseconds: 1),
      );

      expect(handled, isTrue);
      // Only the first stage was actually folded/written.
      expect(store.writes, hasLength(1));
      expect(store.writes.single.$2.stageId, 'q1');

      final original = store.jobs.singleWhere((j) => j['id'] == 'job-1');
      expect(original['status'], 'done');
      final report = original['report']! as Map<String, Object?>;
      final changes = report['changes']! as List<Object?>;
      expect(changes, hasLength(1));
      expect((changes.single! as Map)['stage_id'], 'q1');
      final continuedAs = report['continued_as'];
      expect(continuedAs, isNotNull);

      final continuation = store.jobs.singleWhere(
        (j) => j['id'] == continuedAs,
      );
      expect(continuation['status'], 'queued');
      expect(continuation['reason'], 'operator');
      expect(continuation['priority'], 5);
      expect(continuation['scope'], {
        'stages': ['q2'],
      });
    });

    test('a budget that is never exceeded processes every stage in one call, '
        'no continuation job', () async {
      final store = _worldWithTwoStageJob(priority: 0);
      final fakeSw = _FakeStopwatch(Duration.zero);
      final queue = RecomputeQueue(
        store,
        epoch: 1,
        coreVersion: _cv,
        stopwatch: () => fakeSw,
      );

      await queue.recomputeStep(const Duration(seconds: 10));

      expect(store.writes, hasLength(2));
      final original = store.jobs.singleWhere((j) => j['id'] == 'job-1');
      expect(original['status'], 'done');
      final report = original['report']! as Map<String, Object?>;
      expect(report.containsKey('continued_as'), isFalse);
      expect((report['changes']! as List).length, 2);
      expect(store.jobs, hasLength(1)); // no continuation job was created.
    });

    test('an unrecognised scope.stages entry fails the job instead of '
        'continuing misaligned stages (a real check, not an assert — '
        'release builds drop asserts)', () async {
      final store = _worldWithTwoStageJob(priority: 0);
      store.jobs.single['scope'] = {
        'stages': ['q1', 42, 'q2'],
      };
      final queue = RecomputeQueue(
        store,
        epoch: 1,
        coreVersion: _cv,
        stopwatch: () => _FakeStopwatch(const Duration(seconds: 1)),
      );

      await queue.recomputeStep(const Duration(milliseconds: 1));

      final job = store.jobs.single;
      expect(job['status'], 'failed');
      final report = job['report']! as Map<String, Object?>;
      expect(report['error'], contains('_continueJob'));
    });
  });

  group('RecomputeQueue.recomputeStep: partial failure keeps prior changes '
      '(fix round 1, Minor)', () {
    test('a job that fails on its second stage keeps the first stage\'s '
        'already-written official change in report.changes', () async {
      final inner = _worldWithTwoStageJob(priority: 0);
      final store = _FailOnNthWriteStore(inner, failOn: 2);
      final queue = RecomputeQueue(store, epoch: 1, coreVersion: _cv);

      final handled = await queue.recomputeStep(
        const Duration(milliseconds: 200),
      );

      expect(handled, isTrue);
      // The first stage's write went through before the second failed.
      expect(inner.writes, hasLength(1));
      expect(inner.writes.single.$2.stageId, 'q1');

      final job = inner.jobs.single;
      expect(job['status'], 'failed');
      final report = job['report']! as Map<String, Object?>;
      expect(report['error'], isNotNull);
      final changes = report['changes']! as List<Object?>;
      expect(changes, hasLength(1));
      expect((changes.single! as Map)['stage_id'], 'q1');
    });
  });

  group('RecomputeQueue.recomputeStep: transient DB errors (final review)', () {
    test('a lost connection mid-job requeues the job and rethrows, so the '
        'caller backs off and the job runs again', () async {
      final inner = _worldWithTwoStageJob(priority: 0);
      final store = _FailOnNthWriteStore(
        inner,
        failOn: 1,
        error: PgException('connection closed'),
      );
      final queue = RecomputeQueue(store, epoch: 1, coreVersion: _cv);

      await expectLater(
        queue.recomputeStep(const Duration(milliseconds: 200)),
        throwsA(isA<PgException>()),
      );

      expect(inner.jobs.single['status'], 'queued');
      expect(inner.jobs.single['report'], isNull);

      // Следующий шаг — то же задание, уже без сбоя.
      await queue.recomputeStep(const Duration(milliseconds: 200));
      expect(inner.jobs.single['status'], 'done');
    });

    test(
      'isTransientDbError: client-side PgException yes, anything else no',
      () {
        expect(isTransientDbError(PgException('socket closed')), isTrue);
        expect(isTransientDbError(Exception('core bug')), isFalse);
        expect(isTransientDbError(StateError('misaligned')), isFalse);
      },
    );
  });

  group('WorkerStore.requeueRunningJobs (fix round 1, п.3)', () {
    test('returns running jobs to queued and reports how many, leaving '
        'queued/done/failed jobs alone', () async {
      final store = MemoryStore();
      store.jobs.addAll([
        {
          'id': 'r1',
          'scope': <String, Object?>{},
          'reason': 'operator',
          'priority': 0,
          'status': 'running',
          'report': null,
          'createdAt': 0,
        },
        {
          'id': 'r2',
          'scope': <String, Object?>{},
          'reason': 'operator',
          'priority': 0,
          'status': 'running',
          'report': null,
          'createdAt': 1,
        },
        {
          'id': 'q1',
          'scope': <String, Object?>{},
          'reason': 'operator',
          'priority': 0,
          'status': 'queued',
          'report': null,
          'createdAt': 2,
        },
        {
          'id': 'd1',
          'scope': <String, Object?>{},
          'reason': 'operator',
          'priority': 0,
          'status': 'done',
          'report': null,
          'createdAt': 3,
        },
      ]);

      final count = await store.requeueRunningJobs();

      expect(count, 2);
      final byId = {for (final j in store.jobs) j['id']: j['status']};
      expect(byId, {
        'r1': 'queued',
        'r2': 'queued',
        'q1': 'queued',
        'd1': 'done',
      });
    });
  });

  group('RecomputeQueue.checkCoreVersion', () {
    test('a stale worker_cursor.core_version enqueues a core_version job for '
        'the tournament\'s open stages and bumps the cursor version', () async {
      final store = MemoryStore();
      store.stageInputsByStage['q'] = StageInputs(
        stageId: 'q',
        tournamentId: 't1',
        competitionId: 'c1',
        stageKind: 'qualification',
        stageSeq: 1,
        stageParams: const {},
        disciplineParams: _qualOnlyDiscipline(),
        fieldEntryIds: const ['e1'],
        matches: const [],
        events: const [],
      );
      store.stagesByTournament['t1'] = const [
        StageMeta(
          stageId: 'q',
          competitionId: 'c1',
          tournamentDisciplineId: 'd1',
          seq: 1,
          kind: 'qualification',
        ),
      ];
      await store.advanceCursor(1, 't1', const Cursor('1', 1), 'old-core');

      final queue = RecomputeQueue(store, epoch: 1, coreVersion: _cv);
      await queue.checkCoreVersion('t1');

      expect(store.jobs, hasLength(1));
      final job = store.jobs.single;
      expect(job['reason'], 'core_version');
      expect(job['scope'], {
        'tournament_id': 't1',
        'stages': ['q'],
      });
      expect(await store.cursorCoreVersion('t1'), _cv);
    });

    test('a matching core version does nothing', () async {
      final store = MemoryStore();
      await store.advanceCursor(1, 't1', const Cursor('1', 1), _cv);

      final queue = RecomputeQueue(store, epoch: 1, coreVersion: _cv);
      await queue.checkCoreVersion('t1');

      expect(store.jobs, isEmpty);
    });

    test('a tournament worker_cursor never touched does nothing', () async {
      final store = MemoryStore();
      final queue = RecomputeQueue(store, epoch: 1, coreVersion: _cv);

      await queue.checkCoreVersion('unknown-t');

      expect(store.jobs, isEmpty);
    });
  });

  group('RecomputeQueue.selfCheck', () {
    test('a from-scratch refold that disagrees with the stored rows enqueues '
        'a self_check job and logs an alarm', () async {
      final store = MemoryStore();
      final b = EventBuilder(stageId: 'q');
      final events = _wrap([b.endTotal('e1', 1, 2)], tournamentId: 't1');
      for (final e in events) {
        store.addEvent(e);
      }
      store.stagesByTournament['t1'] = const [
        StageMeta(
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
        disciplineParams: _qualOnlyDiscipline(),
        fieldEntryIds: const ['e1'],
        matches: const [],
        events: events,
      );
      // Nothing recorded yet — a fresh fold definitely disagrees with
      // "no rows at all".
      store.projectionsByStage['q'] = const ProjectionSet();
      final queue = RecomputeQueue(store, epoch: 1, coreVersion: _cv);

      // The live loop has not read the event yet: a lag, not a divergence.
      await queue.selfCheck();
      expect(store.jobs, isEmpty);

      await store.advanceCursor(1, 't1', events.last.cursor, _cv);
      await queue.selfCheck();

      expect(store.jobs, hasLength(1));
      expect(store.jobs.single['reason'], 'self_check');
      expect(store.jobs.single['scope'], {'stage_id': 'q'});
    });

    test('a refold matching the stored rows enqueues nothing', () async {
      final store = MemoryStore();
      final b = EventBuilder(stageId: 'q');
      final events = _wrap([b.endTotal('e1', 1, 2)], tournamentId: 't1');
      for (final e in events) {
        store.addEvent(e);
      }
      store.stagesByTournament['t1'] = const [
        StageMeta(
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
        disciplineParams: _qualOnlyDiscipline(),
        fieldEntryIds: const ['e1'],
        matches: const [],
        events: events,
      );

      // Run one recompute job over 'q' first (against an empty "current")
      // and seed exactly what that write produced as "already recorded" —
      // the most faithful way to build a "matches a real fold" fixture
      // without hand-guessing the core's own row shapes.
      store.jobs.add({
        'id': 'seed',
        'scope': {'stage_id': 'q'},
        'reason': 'operator',
        'priority': 0,
        'status': 'queued',
        'report': null,
        'createdAt': 0,
      });
      final seedQueue = RecomputeQueue(store, epoch: 1, coreVersion: _cv);
      await seedQueue.recomputeStep(const Duration(milliseconds: 200));
      final write = store.writes.single.$2;
      store.projectionsByStage['q'] = ProjectionSet(
        tables: {
          ...write.upserts,
          'proj_stage_status': [
            {
              'stage_id': write.stageId,
              'flags': write.flags,
              'error': write.error,
              'computed_at_seq': write.computedAtSeq,
              'computed_at_stage_event_no': write.computedAtStageEventNo,
              'core_version': write.coreVersion,
            },
          ],
        },
      );
      store.jobs.clear();
      store.writes.clear();

      final queue = RecomputeQueue(store, epoch: 1, coreVersion: _cv);
      await queue.selfCheck();

      expect(store.jobs, isEmpty);
    });
  });
}

/// Оборачивает [MemoryStore] и bросает [StaleEpoch] из `writeStage` — как
/// `PgStore.writeStage` бросило бы её на настоящем `proj_begin` со старой
/// эпохой (§4), без обращения к настоящей БД.
final class _StaleEpochOnWriteStore implements WorkerStore {
  _StaleEpochOnWriteStore(this.inner);

  final MemoryStore inner;

  @override
  Future<void> writeStage(int epoch, StageWrite w) async {
    throw const StaleEpoch();
  }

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
}

/// A [Stopwatch] whose [elapsed] is a fixed value the test controls
/// directly — no real time ever passes, so budget tests are deterministic
/// and need no `sleep` (fix round 1, п.2's own requirement).
final class _FakeStopwatch implements Stopwatch {
  _FakeStopwatch(this.elapsed);

  @override
  final Duration elapsed;

  @override
  bool get isRunning => true;

  @override
  void start() {}

  @override
  void stop() {}

  @override
  void reset() {}

  @override
  int get elapsedMicroseconds => elapsed.inMicroseconds;

  @override
  int get elapsedMilliseconds => elapsed.inMilliseconds;

  @override
  int get elapsedTicks => elapsed.inMicroseconds;

  @override
  int get frequency => 1000000;
}

/// Оборачивает [MemoryStore] и бросает обычное `Exception` из `writeStage`
/// на [failOn]-й по счёту вызов (1-based) — раньше успевшие записи
/// (`inner.writes`) остаются реальными, ровно как и посмотрел бы
/// `RecomputeQueue.recomputeStep`'s catch (fix round 1, Minor).
final class _FailOnNthWriteStore implements WorkerStore {
  _FailOnNthWriteStore(this.inner, {required this.failOn, Object? error})
    : _error = error;

  final MemoryStore inner;
  final int failOn;
  final Object? _error;
  int _writeCount = 0;

  @override
  Future<void> writeStage(int epoch, StageWrite w) async {
    _writeCount++;
    if (_writeCount == failOn) {
      throw _error ??
          Exception('simulated write failure on stage ${w.stageId}');
    }
    return inner.writeStage(epoch, w);
  }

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
}
