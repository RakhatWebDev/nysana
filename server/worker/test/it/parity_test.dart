import 'package:nysana_worker/src/pg_store.dart';
import 'package:postgres/postgres.dart';
import 'package:test/test.dart';

import 'package:nysana_worker/src/app.dart';
import 'support/db.dart';
import 'support/running.dart';
import 'support/scenario.dart';

void main() {
  late Connection admin;

  setUpAll(() async {
    admin = await open();
    await installHelpers(admin);
  });
  tearDownAll(() async {
    await dropHelpers(admin);
    await admin.close();
  });

  const epoch = 1;
  setUp(
    () => admin.execute(
      "update public.worker_lease set epoch = $epoch, holder = 'parity', "
      'heartbeat_at = now() where singleton',
    ),
  );

  test('a full tournament scenario: after every phase the worker catches up '
      'and its projections equal a from-scratch fold', () async {
    final s = await E2e.create(admin);
    addTearDown(s.close);
    final worker = await openAsWorker();
    addTearDown(worker.close);
    final store = PgStore(worker);
    await runScenario(s, (name) async {
      await s.catchUp(store, epoch);
      await s.expectParity(store, name);
    });

    // Сверка не проходит вхолостую: испорченная строка замечена.
    await admin.runTx((tx) async {
      await tx.execute('set local session_replication_role = replica');
      await tx.execute(
        Sql.named(
          'update public.proj_standing set total = total + 1 '
          'where stage_id = @s::uuid and entry_id = @e::uuid',
        ),
        parameters: {'s': s.w.id('s1'), 'e': s.w.id('e1')},
      );
    });
    await expectLater(
      s.expectParity(store, 'tampered'),
      throwsA(isA<TestFailure>()),
    );
  });

  test('two workers in parallel on the same scenario: only the lease holder '
      'writes; after it is killed the other one takes over, rebuilds the '
      'tournament from scratch, and the result is the same', () async {
    await admin.execute(
      'update public.worker_lease set epoch = 0, holder = null where singleton',
    );
    final s = await E2e.create(admin);
    addTearDown(s.close);
    final reader = await openAsWorker();
    addTearDown(reader.close);
    final store = PgStore(reader);

    final a = WorkerRun(workerConfig(holder: 'worker-a'));
    await a.waitForRole('active');
    final b = WorkerRun(workerConfig(holder: 'worker-b'));
    addTearDown(() async {
      a.stop();
      b.stop();
      await a.exitCode;
      await b.exitCode;
    });
    await b.waitForRole('standby');

    await runScenario(s, (name) async {
      await s.waitCaughtUp();
      await s.expectParity(store, name);
      // Пишет только держатель аренды; второй всё это время в резерве.
      final (_, health) = await b.health();
      expect(health['role'], 'standby', reason: name);
      final lease = await s.rows(
        'select holder from public.worker_lease where singleton',
      );
      expect(lease.single['holder'], 'worker-a', reason: name);
    });
    final built = await projectionSnapshot(admin, s.w.id('t'));
    expect(built['proj_final_ranking'], hasLength(4));

    // Первый воркер убит: сессия блокировки оборвана.
    await admin.execute('''
select pg_terminate_backend(l.pid) from pg_locks l
where l.locktype = 'advisory' and l.objid = 7201 and l.granted
''');
    expect(
      await a.exitCode.timeout(const Duration(seconds: 20)),
      anyOf(ExitCode.leaseLost, ExitCode.staleEpoch),
    );
    final taken = await b.waitForRole('active');
    expect(taken['epoch'], 2);

    // Пересборка с нуля: ни строки проекций, ни курсора турнира.
    await s.wipeProjections();
    expect(
      (await projectionSnapshot(admin, s.w.id('t')))['proj_standing'],
      isEmpty,
    );
    await s.waitCaughtUp();
    await s.expectParity(store, 'rebuilt by the second worker');
    expect(await projectionSnapshot(admin, s.w.id('t')), built);
  });
}
