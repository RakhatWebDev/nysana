import 'package:nysana_core/nysana_core.dart';
import 'package:nysana_worker/src/lease.dart';
import 'package:nysana_worker/src/model.dart';
import 'package:nysana_worker/src/recompute.dart';
import 'package:nysana_worker/src/store.dart';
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
  Future<RecomputeJob?> claimRecomputeJob() => inner.claimRecomputeJob();

  @override
  Future<void> completeRecomputeJob(
    String jobId,
    Map<String, Object?> report,
  ) => inner.completeRecomputeJob(jobId, report);

  @override
  Future<void> failRecomputeJob(String jobId, String error) =>
      inner.failRecomputeJob(jobId, error);

  @override
  Future<void> enqueueRecomputeJob({
    required Map<String, Object?> scope,
    required String reason,
    int priority = 0,
  }) => inner.enqueueRecomputeJob(
    scope: scope,
    reason: reason,
    priority: priority,
  );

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
