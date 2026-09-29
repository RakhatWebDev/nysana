import 'dart:async';
import 'dart:convert';

import 'package:nysana_worker/src/app.dart';
import 'package:nysana_worker/src/config.dart';
import 'package:nysana_worker/src/pg_store.dart';
import 'package:postgres/postgres.dart';
import 'package:test/test.dart';

import 'support/db.dart';
import 'support/running.dart';

Future<void> _resetLease(Connection admin) => admin.execute(
  'update public.worker_lease set epoch = 0, holder = null, heartbeat_at = null '
  'where singleton',
);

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
  setUp(() => _resetLease(admin));

  test('PgStore.connect: the URL connects as nysana_worker and health stats '
      'read', () async {
    final store = await PgStore.connect(workerDbUrl);
    addTearDown(store.close);

    expect(await store.schemaVersion(), expectedSchemaVersion);
    final stats = await store.healthStats();
    expect(stats.horizonAgeMs, greaterThanOrEqualTo(0));
    expect(stats.recomputeQueued, greaterThanOrEqualTo(0));

    final c = await openWorkerConnection(workerDbUrl);
    addTearDown(c.close);
    expect(
      (await c.execute('select current_user')).first.first,
      'nysana_worker',
    );
  });

  test(
    'starts, takes the lease, serves /health, and exits 0 on stop',
    () async {
      final w = WorkerRun(workerConfig());
      final body = await w.waitForRole('active');

      expect(body['error'], isNull, reason: '$body');
      expect(body['epoch'], 1);
      expect(
        body.keys,
        containsAll([
          'horizon_age_ms',
          'tournaments',
          'stages_with_error',
          'quarantine_open',
          'recompute_queued',
        ]),
      );
      final lease = await admin.execute(
        'select holder from public.worker_lease where singleton',
      );
      expect(lease.first.first, 'app-test');

      w.stop();
      expect(await w.exitCode, ExitCode.ok);
    },
  );

  test('a second instance stays standby while the first holds the lease, '
      'and stops with 0', () async {
    final a = WorkerRun(workerConfig(holder: 'a'));
    await a.waitForRole('active');
    final b = WorkerRun(workerConfig(holder: 'b'));
    final body = await b.waitForRole('standby');
    expect(body['epoch'], isNull);

    b.stop();
    expect(await b.exitCode, ExitCode.ok);
    a.stop();
    expect(await a.exitCode, ExitCode.ok);
  });

  test('schema_version mismatch exits 2', () async {
    final before = await admin.execute(
      "select value from public.platform_setting where key = 'schema_version'",
    );
    addTearDown(
      () => admin.execute(
        Sql.named(
          "update public.platform_setting set value = @v::jsonb "
          "where key = 'schema_version'",
        ),
        parameters: {'v': jsonEncode(before.first.first)},
      ),
    );
    await admin.execute(
      "update public.platform_setting set value = '\"0.0\"' "
      "where key = 'schema_version'",
    );

    final w = WorkerRun(workerConfig());
    expect(await w.exitCode, ExitCode.schemaMismatch);
    expect(w.logs.toString(), contains('schema_version mismatch'));
  });

  test('recompute jobs left running by a previous leader are requeued and '
      'processed after the lease is taken', () async {
    final job = await admin.execute(
      "insert into public.recompute_job (scope, reason, status) "
      "values ('{\"stages\": []}', 'operator', 'running') returning id::text",
    );
    final id = job.first.first! as String;
    addTearDown(
      () => admin.execute(
        Sql.named('delete from public.recompute_job where id = @id::uuid'),
        parameters: {'id': id},
      ),
    );

    final w = WorkerRun(workerConfig());
    await w.waitForRole('active');
    final deadline = DateTime.now().add(const Duration(seconds: 20));
    String? status;
    while (DateTime.now().isBefore(deadline)) {
      final r = await admin.execute(
        Sql.named(
          'select status from public.recompute_job where id = @id::uuid',
        ),
        parameters: {'id': id},
      );
      status = r.first.first as String?;
      if (status == 'done') break;
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    w.stop();
    expect(await w.exitCode, ExitCode.ok);
    expect(status, 'done');
    expect(w.logs.toString(), contains('requeued'));
  });

  test('a write under a stale epoch exits 3', () async {
    final w = WorkerRun(workerConfig());
    await w.waitForRole('active');
    // Another instance took over: the epoch moved on without this one.
    await admin.execute(
      'update public.worker_lease set epoch = epoch + 1 where singleton',
    );
    // An unvalidated discipline gives the next iteration something to write.
    await newWorld(admin);

    expect(
      await w.exitCode.timeout(const Duration(seconds: 20)),
      ExitCode.staleEpoch,
    );
  });

  test('losing the lock session exits 4', () async {
    final w = WorkerRun(workerConfig());
    await w.waitForRole('active');
    await admin.execute('''
select pg_terminate_backend(pid) from pg_locks
where locktype = 'advisory' and objid = 7201 and granted
''');

    expect(
      await w.exitCode.timeout(const Duration(seconds: 20)),
      ExitCode.leaseLost,
    );
  });
}
