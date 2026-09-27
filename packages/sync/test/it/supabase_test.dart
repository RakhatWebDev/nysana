import 'package:nysana_sync/nysana_sync.dart';
import 'package:test/test.dart';

import 'support/local.dart';

void main() {
  late LocalSupabase sb;
  late SyncWorld w;

  setUpAll(() async => sb = await LocalSupabase.open());
  tearDownAll(() => sb.close());
  setUp(() async {
    w = await SyncWorld.create(sb);
    await w.forceStart();
  });

  test('register, start work, send and receive', () async {
    final (engine, transport, client) = await deviceFor(
      sb,
      w,
      w.timer,
      scope: w.timerScope,
    );
    final lease = (await engine.leases.lease(w.timer.id, w.tournamentId))!;
    expect(lease.personId, isNotEmpty);
    expect(await engine.stage(w.id('s1')), isNotNull);

    final e = await engine.record(
      stageId: w.id('s1'),
      type: 'timer.stopped',
      payload: const {},
    );
    final r = await engine.runOnce();
    expect(r.offline, isFalse);
    expect(
      r.acked.single.serverStatus,
      const ServerStatus(IngestStatus.accepted),
    );
    expect(r.clockOffset!.abs(), lessThan(const Duration(seconds: 5)));
    final got = await engine.stage(w.id('s1'));
    expect(got!.events.map((x) => x.eventId), contains(e.eventId));

    // повтор того же конверта — duplicate с исходным статусом
    final again = await transport.submit(w.timer.id, [e.envelope]);
    expect(again.single.status, 'duplicate');
    expect(
      again.single.finalStatus,
      const ServerStatus(IngestStatus.accepted, duplicate: true),
    );
    await client.dispose();
  });
}
