import 'dart:convert';

import 'package:nysana_worker/src/loop.dart';
import 'package:nysana_worker/src/model.dart';
import 'package:nysana_worker/src/pg_store.dart';
import 'package:nysana_worker/src/store.dart';
import 'package:postgres/postgres.dart';
import 'package:test/test.dart';

import 'support/db.dart';

/// Дисциплина только с квалификацией (без сетки) — по умолчанию `tests.
/// world` ставит `tournament_discipline.params = '{}'`, которую `parse
/// DisciplineParams` не разбирает; для настоящей свёртки нужны валидные
/// параметры.
Map<String, Object?> _qualOnlyDiscipline() => {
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
    },
  ],
};

Future<void> _setDiscipline(
  Connection admin,
  String tournamentDisciplineId,
  Map<String, Object?> params,
) => admin.execute(
  Sql.named(
    'update public.tournament_discipline set params = @p::jsonb '
    'where id = @id::uuid',
  ),
  parameters: {'p': jsonEncode(params), 'id': tournamentDisciplineId},
);

void main() {
  late Connection admin;

  setUpAll(() async {
    admin = await open();
    await installHelpers(admin);
    // tests.raw_event (helpers.psql) hard-codes the author as u_hj of world
    // 'a': seed it once so raw_event works for any tournament in this file.
    await admin.execute("select tests.world('a')");
  });

  tearDownAll(() async {
    await dropHelpers(admin);
    await admin.close();
  });

  // Аренда — общее состояние с другими IT-файлами этого пакета (см. Task 9
  // note): каждый тест ставит эпоху сам.
  const epoch = 1;
  setUp(
    () => admin.execute(
      Sql.named(
        'update public.worker_lease set epoch = @e, holder = @h, '
        'heartbeat_at = now() where singleton',
      ),
      parameters: {'e': epoch, 'h': 'loop-test'},
    ),
  );

  test('a judge enters an approach; after one iteration proj_unit_score and '
      'proj_standing are updated', () async {
    final w = await newWorld(admin);
    await _setDiscipline(admin, w.id('td'), _qualOnlyDiscipline());
    await admin.execute(
      Sql.named('select tests.force_start(@s::uuid)'),
      parameters: {'s': w.id('s1')},
    );

    final judge = await open();
    addTearDown(judge.close);
    await actAs(judge, w.id('u_j1'));
    final result = await submit(
      judge,
      ev(w, 'score.entered', 's1', endScore(w.id('e1'), 1)),
    );
    expect(result['status'], 'accepted');

    final worker = await openAsWorker();
    addTearDown(worker.close);
    final store = PgStore(worker);
    final loop = WorkerLoop(store, epoch: epoch, coreVersion: 'core-loop-it');

    await loop.iterate();

    final unitScore = await admin.execute(
      Sql.named('''
select pus.total, pus.side
from public.proj_unit_score pus
join public.result_unit ru on ru.id = pus.unit_id
where ru.stage_id = @s::uuid
'''),
      parameters: {'s': w.id('s1')},
    );
    expect(unitScore, hasLength(1));
    expect(unitScore.first.toColumnMap(), {'total': 5, 'side': 1});

    final standing = await admin.execute(
      Sql.named(
        'select entry_id::text, total, rank '
        'from public.proj_standing where stage_id = @s::uuid',
      ),
      parameters: {'s': w.id('s1')},
    );
    final byEntry = {
      for (final r in standing) r.toColumnMap()['entry_id']: r.toColumnMap(),
    };
    expect(byEntry[w.id('e1')]!['total'], 5);
    // Единственный сдавший — первый; остальные трое по нулям делят второе.
    expect(byEntry[w.id('e1')]!['rank'], 1);

    final cursor = await store.currentCursor(w.id('t'));
    expect(cursor, isNotNull);
  });

  test(
    'a failure mid-writeStage (the connection closes right before commit) '
    'leaves the cursor untouched; the next iteration finishes the job',
    () async {
      final w = await newWorld(admin);
      await _setDiscipline(admin, w.id('td'), _qualOnlyDiscipline());
      await admin.execute(
        Sql.named('select tests.force_start(@s::uuid)'),
        parameters: {'s': w.id('s1')},
      );

      final judge = await open();
      addTearDown(judge.close);
      await actAs(judge, w.id('u_j1'));
      await submit(
        judge,
        ev(w, 'score.entered', 's1', endScore(w.id('e1'), 1)),
      );

      final worker1 = await openAsWorker();
      final flaky = _CloseMidWriteStore(worker1);
      final loop1 = WorkerLoop(
        flaky,
        epoch: epoch,
        coreVersion: 'core-loop-it',
      );

      // WorkerLoop лечит эту ошибку сама (§12: не StaleEpoch — курсор просто
      // не двигается) — iterate() не бросает исключение наружу.
      await loop1.iterate();

      final cursorRow = await admin.execute(
        Sql.named(
          'select 1 from public.worker_cursor where tournament_id = @t::uuid',
        ),
        parameters: {'t': w.id('t')},
      );
      expect(cursorRow, isEmpty);
      final statusRow = await admin.execute(
        Sql.named(
          'select 1 from public.proj_stage_status where stage_id = @s::uuid',
        ),
        parameters: {'s': w.id('s1')},
      );
      expect(statusRow, isEmpty);

      // Соединение worker1 закрыто самим сбоем — следующий проход открывает
      // новое (перезапуск/переподключение — уже забота main, не этого теста).
      final worker2 = await openAsWorker();
      addTearDown(worker2.close);
      final store2 = PgStore(worker2);
      final loop2 = WorkerLoop(
        store2,
        epoch: epoch,
        coreVersion: 'core-loop-it',
      );

      await loop2.iterate();

      final standing = await admin.execute(
        Sql.named(
          'select entry_id::text, total '
          'from public.proj_standing where stage_id = @s::uuid',
        ),
        parameters: {'s': w.id('s1')},
      );
      final byEntry = {
        for (final r in standing) r.toColumnMap()['entry_id']: r.toColumnMap(),
      };
      expect(byEntry[w.id('e1')]!['total'], 5);
      final cursor = await store2.currentCursor(w.id('t'));
      expect(cursor, isNotNull);
    },
  );

  test('PgStore.entryGroups groups by delegation or country; releasedStagesOf '
      'finds the stage of an accept-outcome released event', () async {
    final w = await newWorld(admin);
    final worker = await openAsWorker();
    addTearDown(worker.close);
    final store = PgStore(worker);

    // Не через WorkerLoop: это прямая проверка двух SQL-запросов PgStore,
    // которые ни один из двух сценариев выше не задевает (нет ни агрегатного
    // этапа, ни карантина ни в одном из них).
    final byDelegation = await store.entryGroups(w.id('t'), 'delegation');
    expect(byDelegation[w.id('e1')], w.id('d1'));
    expect(byDelegation[w.id('e3')], w.id('d2'));

    final byCountry = await store.entryGroups(w.id('t'), 'country');
    expect(byCountry[w.id('e1')], 'KZ'); // tests.world: d1.country
    expect(byCountry[w.id('e3')], 'KG'); // tests.world: d2.country

    final orgId = await admin
        .execute(
          Sql.named(
            'select org_id::text from public.tournament where id = @t::uuid',
          ),
          parameters: {'t': w.id('t')},
        )
        .then((r) => r.first.first! as String);
    final released = await rawEvent(admin, w.id('s1'), 'score.entered');
    final resolution = await rawEvent(admin, w.id('s1'), 'quarantine.resolved');
    await admin.execute(
      Sql.named('''
insert into public.quarantine_outcome
  (event_id, resolution_event_id, tournament_id, org_id, outcome)
values (@e::uuid, @r::uuid, @t::uuid, @org::uuid, 'accept')
'''),
      parameters: {
        'e': released,
        'r': resolution,
        't': w.id('t'),
        'org': orgId,
      },
    );

    expect(await store.releasedStagesOf(resolution), [w.id('s1')]);
    // Отклонённый исход не отпускает этап.
    expect(
      await store.releasedStagesOf('00000000-0000-0000-0000-000000000000'),
      isEmpty,
    );
  });
}

/// Оборачивает [PgStore] и один раз закрывает [_connection] прямо перед тем,
/// как `writeStage` закоммитит свою транзакцию — симулирует «падение
/// соединения посреди записи» (task-10-brief) без риска сетевой
/// нестабильности настоящего обрыва: [_connection] — та же самая, на которой
/// `writeStage` выполняет свой неявный `COMMIT`, поэтому закрытие валит
/// именно эту команду и транзакция откатывается (проверено эмпирически до
/// написания этого теста — `close(force: true)` изнутри колбэка,
/// выполняющегося на этом же соединении, гарантированно бросает исключение
/// наружу `runTx`).
final class _CloseMidWriteStore implements WorkerStore {
  _CloseMidWriteStore(this._connection) : _inner = PgStore(_connection);

  final Connection _connection;
  final PgStore _inner;
  bool _armed = true;

  @override
  Future<void> writeStage(int epoch, StageWrite w) {
    if (_armed) {
      _armed = false;
      return _inner.writeStage(
        epoch,
        w,
        beforeCommit: () => _connection.close(force: true),
      );
    }
    return _inner.writeStage(epoch, w);
  }

  @override
  Future<List<String>> tournamentsWithWork() => _inner.tournamentsWithWork();

  @override
  Future<Cursor?> currentCursor(String tournamentId) =>
      _inner.currentCursor(tournamentId);

  @override
  Future<(List<StoredEvent>, Cursor?)> readAbove(
    String tournamentId,
    Cursor? after, {
    int limit = 500,
  }) => _inner.readAbove(tournamentId, after, limit: limit);

  @override
  Future<List<StoredEvent>> admittedEventsOfStage(String stageId) =>
      _inner.admittedEventsOfStage(stageId);

  @override
  Future<StageInputs?> stageInputs(String stageId) =>
      _inner.stageInputs(stageId);

  @override
  Future<ProjectionSet> currentProjections(String stageId) =>
      _inner.currentProjections(stageId);

  @override
  Future<void> advanceCursor(
    int epoch,
    String tournamentId,
    Cursor c,
    String coreVersion,
  ) => _inner.advanceCursor(epoch, tournamentId, c, coreVersion);

  @override
  Future<List<StageMeta>> stagesOfTournament(String tournamentId) =>
      _inner.stagesOfTournament(tournamentId);

  @override
  Future<List<String>> releasedStagesOf(String resolutionEventId) =>
      _inner.releasedStagesOf(resolutionEventId);

  @override
  Future<Map<String, String>> entryGroups(
    String tournamentId,
    String groupBy,
  ) => _inner.entryGroups(tournamentId, groupBy);

  @override
  Future<RecomputeJob?> claimRecomputeJob(int epoch) =>
      _inner.claimRecomputeJob(epoch);

  @override
  Future<void> requeueRecomputeJob(String jobId) =>
      _inner.requeueRecomputeJob(jobId);

  @override
  Future<void> completeRecomputeJob(
    String jobId,
    Map<String, Object?> report,
  ) => _inner.completeRecomputeJob(jobId, report);

  @override
  Future<void> failRecomputeJob(
    String jobId,
    String error, {
    List<Map<String, Object?>> changes = const [],
  }) => _inner.failRecomputeJob(jobId, error, changes: changes);

  @override
  Future<String> enqueueRecomputeJob({
    required Map<String, Object?> scope,
    required String reason,
    int priority = 0,
  }) => _inner.enqueueRecomputeJob(
    scope: scope,
    reason: reason,
    priority: priority,
  );

  @override
  Future<int> requeueRunningJobs() => _inner.requeueRunningJobs();

  @override
  Future<String?> schemaVersion() => _inner.schemaVersion();

  @override
  Future<List<String>> cursorTournaments() => _inner.cursorTournaments();

  @override
  Future<HealthStats> healthStats() => _inner.healthStats();

  @override
  Future<String> tournamentStatus(String tournamentId) =>
      _inner.tournamentStatus(tournamentId);

  @override
  Future<String?> cursorCoreVersion(String tournamentId) =>
      _inner.cursorCoreVersion(tournamentId);

  @override
  Future<void> setCursorCoreVersion(
    int epoch,
    String tournamentId,
    String coreVersion,
  ) => _inner.setCursorCoreVersion(epoch, tournamentId, coreVersion);

  @override
  Future<List<String>> openStagesOf(String tournamentId) =>
      _inner.openStagesOf(tournamentId);

  @override
  Future<String?> randomOpenStage() => _inner.randomOpenStage();
  @override
  Future<DisciplineParamsRow?> nextUnvalidatedDiscipline() =>
      _inner.nextUnvalidatedDiscipline();

  @override
  Future<void> setParamsValidated(
    int epoch,
    String id,
    Map<String, Object?> params,
    String hash,
  ) => _inner.setParamsValidated(epoch, id, params, hash);

  @override
  Future<void> setParamsErrors(
    int epoch,
    String id,
    Map<String, Object?> params,
    List<Map<String, Object?>> errors,
  ) => _inner.setParamsErrors(epoch, id, params, errors);

  @override
  Future<List<ProtestCase>> protestsOfStage(String stageId) =>
      _inner.protestsOfStage(stageId);
}
