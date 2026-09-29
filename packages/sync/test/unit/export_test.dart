import 'dart:convert';

import 'package:nysana_sync/nysana_sync.dart';
import 'package:test/test.dart';

import '../support/fake_server.dart';

void main() {
  late ManualClock clock;
  late MemoryStore store;
  late FakeServer server;
  late LeaseManager leases;
  late ({String publicKey, List<int> privateKey}) keys;

  /// Событие автора [user], подписанное ключом его устройства.
  Future<OutboxEntry> record(String user, {String tournament = 't'}) async {
    final d = (await leases.device(user))!;
    return Outbox(store, clock).record(
      tournamentId: tournament,
      stageId: 's',
      type: 'timer.stopped',
      payload: const {},
      authorUserId: user,
      authorPersonId: 'p-$user',
      deviceId: d.deviceId,
      leaseId: 'l-$user',
      signingSeed: await leases.signingSeed(user, d.deviceId),
    );
  }

  Future<List<int>> seed(String user) async =>
      (await leases.signingSeed(user, (await leases.device(user))!.deviceId))!;

  Future<List<int>> export() =>
      exportQueue(store, clock, tournamentId: 't', deviceId: 'dev-1');

  Future<ExportFile> open(List<int> file) =>
      openExport(file, keys.privateKey, keys: server);

  /// Файл, собранный кем угодно из персонала: открытый ключ организации
  /// известен всем, поэтому запечатать можно что угодно.
  Future<List<int>> forge(List<Map<String, Object?>> events) => seal(
    utf8.encode(
      jsonEncode({
        'format': exportFormat,
        'device_id': 'dev-2',
        'tournament_id': 't',
        'exported_at': clock.now().toIso8601String(),
        'events': events,
      }),
    ),
    keys.publicKey,
  );

  setUp(() async {
    clock = ManualClock(DateTime.utc(2026, 9, 27, 10));
    store = MemoryStore();
    server = FakeServer(clock);
    leases = LeaseManager(store, server, clock);
    // Общий планшет: у каждого автора своё устройство и свой ключ.
    await leases.ensureDevice('u1', label: 'T1', platform: 'android');
    await leases.ensureDevice('u2', label: 'T1', platform: 'android');
    keys = await generateExportKeyPair();
    await store.putScope('t', {'export_public_key': keys.publicKey});
    for (var i = 0; i < 3; i++) {
      await record('u1');
    }
    final first = (await store.outbox()).first;
    await store.ack(first.eventId, const ServerStatus(IngestStatus.accepted));
  });

  test(
    'the unsent queue round-trips through the sealed file, signed',
    () async {
      final file = await export();
      expect(utf8.decode(file), isNot(contains('timer.stopped')));
      final opened = await open(file);
      expect(opened.deviceId, 'dev-1');
      expect(opened.tournamentId, 't');
      expect(opened.exportedAt, clock.now());
      expect(opened.rejected, isEmpty);
      final unsent = await store.outbox(state: SendState.pending);
      expect(opened.events.map((e) => e.envelope), [
        for (final e in unsent) e.envelope,
      ]);
      expect(opened.events.every((e) => !e.deviceRevoked), isTrue);
      expect(
        opened.events.every((e) => e.envelope[signatureField] is String),
        isTrue,
      );
      expect(opened.importEnvelopes().map((e) => e['source']).toSet(), {
        'manual_import',
      });
    },
  );

  test('verified envelopes cannot be changed after verification', () async {
    final tampered = await record('u2');
    final opened = await open(
      await forge([
        tampered.envelope,
        {...tampered.envelope, 'event_id': 'x'},
      ]),
    );
    final ok = opened.events.single.envelope;
    expect(() => ok['author_user_id'] = 'u1', throwsUnsupportedError);
    expect(
      () => (ok['payload']! as Map<String, Object?>)['forged'] = true,
      throwsUnsupportedError,
    );
    expect(
      () => opened.rejected.single.envelope['event_id'] = 'y',
      throwsUnsupportedError,
    );
  });

  test('a genuine multi-author shared-tablet file is accepted', () async {
    await record('u2');
    await record('u1');
    await record('u2');
    final opened = await open(await export());
    expect(opened.rejected, isEmpty);
    expect(
      [for (final e in opened.events) e.envelope['author_user_id']],
      ['u1', 'u1', 'u2', 'u1', 'u2'],
    );
    expect(
      {for (final e in opened.events) e.envelope['device_id']},
      {'dev-1', 'dev-2'},
    );
  });

  test('a forged author is rejected and cannot be imported', () async {
    final mine = (await record('u2')).envelope;
    // u2 выдаёт своё событие за событие u1, подписывая своим ключом...
    final claimed = {...mine, 'author_user_id': 'u1'}..remove(signatureField);
    final asVictim = {
      ...claimed,
      signatureField: await signEnvelope(claimed, await seed('u2')),
    };
    // ...или вписывает устройство u1, но подписать его ключом не может.
    final victimDevice = {
      ...claimed,
      'device_id': (await leases.device('u1'))!.deviceId,
    };
    final onVictimDevice = {
      ...victimDevice,
      signatureField: await signEnvelope(victimDevice, await seed('u2')),
    };
    // ...или не подписывает вовсе.
    final unsigned = {...claimed, 'event_id': 'x-unsigned'};
    final opened = await open(
      await forge([asVictim, onVictimDevice, unsigned]),
    );
    expect(opened.events, isEmpty);
    expect(
      [for (final r in opened.rejected) r.reason],
      ['author_mismatch', 'bad_signature', 'unsigned'],
    );
    expect(opened.importEnvelopes(), isEmpty);
  });

  test('a tampered payload is rejected', () async {
    final genuine = (await record('u2')).envelope;
    final tampered = {
      ...genuine,
      'payload': {'forged': true},
    };
    final opened = await open(await forge([genuine, tampered]));
    expect(opened.events.single.envelope, genuine);
    expect(opened.rejected.single.reason, 'bad_signature');
    expect(opened.rejected.single.envelope['payload'], {'forged': true});
  });

  test('an event of another tournament is rejected', () async {
    final other = (await record('u2', tournament: 't2')).envelope;
    final opened = await open(await forge([other]));
    expect(opened.rejected.single.reason, 'tournament_mismatch');
    expect(opened.importEnvelopes(), isEmpty);
  });

  test('an event of a device unknown to the tournament is rejected', () async {
    final genuine = (await record('u2')).envelope;
    server.devices.remove(genuine['device_id']);
    final opened = await open(await forge([genuine]));
    expect(opened.rejected.single.reason, 'unknown_device');
  });

  test('a revoked device still signs its history: accepted, marked', () async {
    server.revokedDevices['dev-1'] = 'hj';
    final opened = await open(await export());
    expect(opened.rejected, isEmpty);
    expect(opened.events, hasLength(2));
    expect(opened.events.every((e) => e.deviceRevoked), isTrue);
  });

  test('version 1 files are not read', () async {
    final file = await export();
    final j = (jsonDecode(utf8.decode(file)) as Map).cast<String, Object?>();
    await expectLater(
      open(utf8.encode(jsonEncode({...j, 'format': 'nysana.outbox.sealed@1'}))),
      throwsA(isA<ExportUnreadable>()),
    );
    final innerV1 = await seal(
      utf8.encode(
        jsonEncode({
          'format': 'nysana.outbox@1',
          'device_id': 'dev-1',
          'tournament_id': 't',
          'exported_at': clock.now().toIso8601String(),
          'events': const <Object?>[],
        }),
      ),
      keys.publicKey,
    );
    await expectLater(open(innerV1), throwsA(isA<ExportUnreadable>()));
  });

  test('a key-less organisation forbids the export', () async {
    await store.putScope('t', const {});
    await expectLater(export(), throwsA(isA<ExportNotAllowed>()));
  });

  test('another key or a damaged file cannot be read', () async {
    final file = await export();
    final other = await generateExportKeyPair();
    await expectLater(
      openExport(file, other.privateKey, keys: server),
      throwsA(isA<ExportUnreadable>()),
    );
    final j = (jsonDecode(utf8.decode(file)) as Map).cast<String, Object?>();
    final ct = base64.decode(j['ct']! as String)..[0] ^= 1;
    final damaged = utf8.encode(jsonEncode({...j, 'ct': base64.encode(ct)}));
    await expectLater(open(damaged), throwsA(isA<ExportUnreadable>()));
    await expectLater(
      open(utf8.encode('garbage')),
      throwsA(isA<ExportUnreadable>()),
    );
  });

  test('an imported event resent by the device is a duplicate', () async {
    // сервер кладёт ручную загрузку в карантин, повтор с устройства —
    // duplicate с исходным статусом (хеш не включает source и lease_id)
    server.decide = (e) => e['source'] == 'manual_import'
        ? ('quarantined', 'manual_import')
        : ('accepted', null);
    final opened = await open(await export());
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
