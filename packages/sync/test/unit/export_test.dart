import 'dart:convert';

import 'package:nysana_sync/nysana_sync.dart';
import 'package:test/test.dart';

import '../support/fake_server.dart';

void main() {
  late ManualClock clock;
  late MemoryStore store;
  late ({String publicKey, List<int> privateKey}) keys;

  setUp(() async {
    clock = ManualClock(DateTime.utc(2026, 9, 27, 10));
    store = MemoryStore();
    keys = await generateExportKeyPair();
    await store.putScope('t', {'export_public_key': keys.publicKey});
    final outbox = Outbox(store, clock);
    for (var i = 0; i < 3; i++) {
      await outbox.record(
        tournamentId: 't',
        stageId: 's',
        type: 'timer.stopped',
        payload: const {},
        authorUserId: 'u1',
        authorPersonId: 'p1',
        deviceId: 'd1',
        leaseId: 'l1',
      );
    }
    final first = (await store.outbox()).first;
    await store.ack(first.eventId, const ServerStatus(IngestStatus.accepted));
  });

  test('the unsent queue round-trips through the sealed file', () async {
    final file = await exportQueue(
      store,
      clock,
      tournamentId: 't',
      deviceId: 'd1',
    );
    expect(utf8.decode(file), isNot(contains('timer.stopped')));
    final opened = await openExport(file, keys.privateKey);
    expect(opened.deviceId, 'd1');
    expect(opened.tournamentId, 't');
    expect(opened.exportedAt, clock.now());
    final unsent = await store.outbox(state: SendState.pending);
    expect(opened.events, [for (final e in unsent) e.envelope]);
    expect(opened.importEnvelopes().map((e) => e['source']).toSet(), {
      'manual_import',
    });
  });

  test('a key-less organisation forbids the export', () async {
    await store.putScope('t', const {});
    await expectLater(
      exportQueue(store, clock, tournamentId: 't', deviceId: 'd1'),
      throwsA(isA<ExportNotAllowed>()),
    );
  });

  test('another key or a damaged file cannot be read', () async {
    final file = await exportQueue(
      store,
      clock,
      tournamentId: 't',
      deviceId: 'd1',
    );
    final other = await generateExportKeyPair();
    await expectLater(
      openExport(file, other.privateKey),
      throwsA(isA<ExportUnreadable>()),
    );
    final j = (jsonDecode(utf8.decode(file)) as Map).cast<String, Object?>();
    final ct = base64.decode(j['ct']! as String)..[0] ^= 1;
    final damaged = utf8.encode(jsonEncode({...j, 'ct': base64.encode(ct)}));
    await expectLater(
      openExport(damaged, keys.privateKey),
      throwsA(isA<ExportUnreadable>()),
    );
    await expectLater(
      openExport(utf8.encode('garbage'), keys.privateKey),
      throwsA(isA<ExportUnreadable>()),
    );
  });

  test('an imported event resent by the device is a duplicate', () async {
    // сервер кладёт ручную загрузку в карантин, повтор с устройства —
    // duplicate с исходным статусом (хеш не включает source и lease_id)
    final server = FakeServer(clock)
      ..decide = (e) => e['source'] == 'manual_import'
          ? ('quarantined', 'manual_import')
          : ('accepted', null);
    final file = await exportQueue(
      store,
      clock,
      tournamentId: 't',
      deviceId: 'd1',
    );
    final opened = await openExport(file, keys.privateKey);
    await server.submit('hj', opened.importEnvelopes());
    final r = await Sender(store, server, clock).flush();
    expect(
      {for (final e in r.acked) e.serverStatus},
      {
        const ServerStatus(
          IngestStatus.quarantined,
          reason: 'manual_import',
          duplicate: true,
        ),
      },
    );
  });
}
