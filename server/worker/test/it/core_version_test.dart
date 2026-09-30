import 'package:nysana_core/nysana_core.dart' show coreVersion;
import 'package:nysana_worker/src/app.dart';
import 'package:postgres/postgres.dart';
import 'package:test/test.dart';

import 'support/db.dart';
import 'support/running.dart';

/// Final review of subproject 5 (worker extensions privilege): the worker's
/// startup `checkCoreVersion` enqueues a `core_version` recompute job, whose
/// id defaults to `nysana_private.uuid_v7()` (→ `extensions.gen_random_bytes`).
/// Production's `nysana_worker` has no USAGE on schema `extensions`; this test
/// runs with exactly that privilege set.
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

  test('a stale worker_cursor.core_version: the worker (as nysana_worker, no '
      'usage on schema extensions) enqueues a core_version job, moves the '
      'cursor to its coreVersion and keeps running', () async {
    await admin.execute(
      'update public.worker_lease set epoch = 0, holder = null, '
      'heartbeat_at = null where singleton',
    );
    await admin.execute(
      'revoke usage on schema extensions from nysana_worker, nysana_import',
    );
    final privilege = await admin.execute(
      "select has_schema_privilege('nysana_worker', 'extensions', 'usage')",
    );
    expect(privilege.first.first, isFalse);

    final w = await newWorld(admin);
    await admin.execute(
      Sql.named('select tests.force_start(@s::uuid)'),
      parameters: {'s': w.id('s1')},
    );
    await admin.execute(
      Sql.named('''
insert into public.worker_cursor (tournament_id, cursor_tx, cursor_seq, core_version)
values (@t::uuid, '0'::xid8, 0, '0.0.0')
on conflict (tournament_id) do update set core_version = '0.0.0'
'''),
      parameters: {'t': w.id('t')},
    );

    final run = WorkerRun(workerConfig(holder: 'core-version-test'));
    addTearDown(() async {
      run.stop();
      await run.exitCode;
    });
    await run.waitForRole('active');

    final deadline = DateTime.now().add(const Duration(seconds: 20));
    String? cursorVersion;
    while (DateTime.now().isBefore(deadline)) {
      if (run.exited) {
        fail('worker exited during checkCoreVersion; logs:\n${run.logs}');
      }
      final r = await admin.execute(
        Sql.named(
          'select core_version from public.worker_cursor '
          'where tournament_id = @t::uuid',
        ),
        parameters: {'t': w.id('t')},
      );
      cursorVersion = r.first.first! as String;
      if (cursorVersion == coreVersion) break;
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    expect(cursorVersion, coreVersion, reason: '${run.logs}');

    final jobs = await admin.execute(
      Sql.named('''
select count(*)::int from public.recompute_job
where reason = 'core_version' and scope->>'tournament_id' = @t
'''),
      parameters: {'t': w.id('t')},
    );
    expect(jobs.first.first, greaterThanOrEqualTo(1));

    final (status, body) = await run.health();
    expect(status, 200, reason: '$body');
    expect(body['role'], 'active');
    expect(run.exited, isFalse, reason: '${run.logs}');

    run.stop();
    expect(await run.exitCode, ExitCode.ok, reason: '${run.logs}');
  });
}
