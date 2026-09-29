import 'package:nysana_worker/src/pg_store.dart';
import 'package:postgres/postgres.dart';
import 'package:test/test.dart';

import 'support/db.dart';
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
      "update public.worker_lease set epoch = $epoch, holder = 'freshness', "
      'heartbeat_at = now() where singleton',
    ),
  );

  test('stage.validated is rejected as not_fresh until the worker has caught '
      'up with the stage, and accepted after its next iteration', () async {
    final s = await E2e.create(admin);
    addTearDown(s.close);
    final worker = await openAsWorker();
    addTearDown(worker.close);
    final store = PgStore(worker);

    await s.ok('u_hj', 'stage.started', {
      'entries': [
        for (final (e, t, p) in [
          ('e1', 1, 'A'),
          ('e2', 1, 'B'),
          ('e3', 2, 'A'),
          ('e4', 2, 'B'),
        ])
          {'entry_id': s.w.id(e), 'target_no': t, 'position': p},
      ],
    }, stage: 's1');
    // Разные суммы — ни одного равенства, флагов нет.
    for (final (e, total) in [('e1', 3), ('e2', 2), ('e3', 1), ('e4', 0)]) {
      for (final end in [1, 2]) {
        await s.enter(e, end, total);
        await s.submitEnd(e, end);
      }
    }
    await s.ok('u_hj', 'stage.scoring_closed', {}, stage: 's1');
    await s.closeProtestWindows('s1');

    // Воркер ни разу не сворачивал этап — строки proj_stage_status нет.
    final none = await s.send('u_hj', 'stage.validated', {}, stage: 's1');
    expect(none, containsPair('reason', 'not_fresh'));

    // Воркер свернул этап, но после этого пришло новое событие этапа.
    await s.catchUp(store, epoch);
    await s.ok('u_hj', 'stage.protest_window_changed', {
      'duration_s': 60,
      'anchor': 'unit_submitted',
    }, stage: 's1');
    await s.closeProtestWindows('s1');
    final behind = await s.send('u_hj', 'stage.validated', {}, stage: 's1');
    expect(behind, containsPair('reason', 'not_fresh'));
    expect(behind['status'], 'rejected');

    await s.catchUp(store, epoch);
    await s.ok('u_hj', 'stage.validated', {}, stage: 's1');
    final lifecycle = await s.rows(
      'select lifecycle::text as l from public.stage where id = @s::uuid',
      {'s': s.w.id('s1')},
    );
    expect(lifecycle.single['l'], 'validated');
  });
}
