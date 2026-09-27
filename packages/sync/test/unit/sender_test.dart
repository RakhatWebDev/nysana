import 'package:nysana_sync/nysana_sync.dart';
import 'package:test/test.dart';

import '../support/fake_server.dart';

void main() {
  late ManualClock clock;
  late MemoryStore store;
  late FakeServer server;
  late Outbox outbox;
  late Sender sender;
  var ids = 0;

  setUp(() {
    clock = ManualClock(DateTime.utc(2026, 9, 27, 10));
    store = MemoryStore();
    server = FakeServer(clock);
    ids = 0;
    outbox = Outbox(store, clock, newId: () => 'e${++ids}');
    sender = Sender(store, server, clock);
  });

  Future<OutboxEntry> record({String author = 'u1', String? lease = 'l1'}) =>
      outbox.record(
        tournamentId: 't',
        stageId: 's',
        type: 'timer.stopped',
        payload: const {},
        authorUserId: author,
        authorPersonId: 'p-$author',
        deviceId: 'd',
        leaseId: lease,
      );

  Future<SendState> stateOf(String id) async =>
      (await store.outboxEntry(id))!.sendState;

  group('record', () {
    test('builds the envelope with client_seq and corrected time', () async {
      await store.putMeta(clockOffsetKey, -1500);
      final e = await record();
      expect(e.clientSeq, 1);
      expect(e.envelope, {
        'event_id': 'e1',
        'tournament_id': 't',
        'stage_id': 's',
        'device_id': 'd',
        'lease_id': 'l1',
        'author_user_id': 'u1',
        'source': 'device',
        'type': 'timer.stopped',
        'payload': <String, Object?>{},
        'client_recorded_at': '2026-09-27T09:59:58.500Z',
        'client_seq': 1,
      });
    });

    test('an invalid event is refused before it takes a number', () async {
      await expectLater(
        outbox.record(
          tournamentId: 't',
          type: 'no.such.type',
          payload: const {},
          authorUserId: 'u1',
          authorPersonId: 'p-u1',
          deviceId: 'd',
        ),
        throwsA(isA<InvalidEvent>()),
      );
      expect((await record()).clientSeq, 1);
    });
  });

  test('sends in client_seq order in batches of at most 100', () async {
    for (var i = 0; i < 250; i++) {
      await record();
    }
    final report = await sender.flush();
    expect(report.failed, isFalse);
    expect(report.acked.length, 250);
    expect([for (final c in server.calls) c.$2.length], [100, 100, 50]);
    expect(
      [for (final c in server.calls) ...c.$2],
      [for (var i = 1; i <= 250; i++) 'e$i'],
    );
    expect(await store.outbox(state: SendState.acked), hasLength(250));
    expect(report.serverNow, clock.now());
  });

  test('every final answer is recorded with its reason', () async {
    server.decide = (e) => switch (e['event_id']) {
      'e1' => ('accepted', null),
      'e2' => ('quarantined', 'lease_expired'),
      _ => ('rejected', 'invalid_value'),
    };
    for (var i = 0; i < 3; i++) {
      await record();
    }
    await sender.flush();
    expect(
      [for (final e in await store.outbox()) e.serverStatus],
      const [
        ServerStatus(IngestStatus.accepted),
        ServerStatus(IngestStatus.quarantined, reason: 'lease_expired'),
        ServerStatus(IngestStatus.rejected, reason: 'invalid_value'),
      ],
    );
  });

  test(
    'a lost response ends in one server row and the original status',
    () async {
      server.decide = (_) => ('quarantined', 'lease_expired');
      await record();
      server.loseResponse = true;
      final lost = await sender.flush();
      expect(lost.failed, isTrue);
      expect(await stateOf('e1'), SendState.pending);
      expect(server.log, hasLength(1));

      server.loseResponse = false;
      clock.advance(Sender.maxDelay);
      final again = await sender.flush();
      expect(
        again.acked.single.serverStatus,
        const ServerStatus(
          IngestStatus.quarantined,
          reason: 'lease_expired',
          duplicate: true,
        ),
      );
      expect(server.log, hasLength(1));
    },
  );

  test('duplicate_mismatch is final and not retried', () async {
    await record();
    // другой клиент уже занял этот event_id
    server.log.clear();
    await server.submit('u2', [
      {
        'event_id': 'e1',
        'author_user_id': 'u2',
        'device_id': 'x',
        'client_seq': 1,
        'type': 'timer.stopped',
      },
    ]);
    server.calls.clear();
    await sender.flush();
    expect(
      (await store.outboxEntry('e1'))!.serverStatus,
      const ServerStatus(IngestStatus.duplicateMismatch),
    );
    await sender.flush();
    expect(server.calls, hasLength(1));
  });

  test(
    'network failures back off from 0.5 s to 30 s and reset on success',
    () async {
      await record();
      server.offline = true;
      final delays = <int>[];
      for (var i = 0; i < 8; i++) {
        final before = clock.now();
        final r = await sender.flush();
        expect(r.failed, isTrue);
        expect(await stateOf('e1'), SendState.pending);
        delays.add(sender.notBefore!.difference(before).inMilliseconds);
        // до срока отправки нет
        expect((await sender.flush()).failed, isTrue);
        clock.time = sender.notBefore!;
      }
      expect(delays, [500, 1000, 2000, 4000, 8000, 16000, 30000, 30000]);
      server.offline = false;
      expect((await sender.flush()).acked, hasLength(1));
      expect(sender.notBefore, isNull);
      await record();
      server.offline = true;
      final before = clock.now();
      await sender.flush();
      expect(sender.notBefore!.difference(before), Sender.minDelay);
    },
  );

  test('a retry answer keeps the event and uses retry_after_ms', () async {
    await record();
    await record();
    server.retries['e1'] = 1;
    final r = await sender.flush();
    expect(r.failed, isTrue);
    expect(await stateOf('e1'), SendState.pending);
    expect(await stateOf('e2'), SendState.acked);
    expect(
      sender.notBefore,
      clock.now().add(const Duration(milliseconds: 700)),
    );
    clock.advance(const Duration(milliseconds: 700));
    expect((await sender.flush()).acked.single.eventId, 'e1');
  });

  test('events missing from a partial answer stay in the queue', () async {
    for (var i = 0; i < 3; i++) {
      await record();
    }
    server.truncateResults = 1;
    await sender.flush();
    expect(
      [for (final e in await store.outbox()) e.sendState],
      [SendState.acked, SendState.pending, SendState.pending],
    );
    server.truncateResults = null;
    clock.advance(Sender.maxDelay);
    await sender.flush();
    expect(await store.outbox(state: SendState.acked), hasLength(3));
    expect(server.log, hasLength(3));
  });

  test('each author sends only their own queue, in order', () async {
    await record(author: 'u1');
    await record(author: 'u2');
    await record(author: 'u1');
    await record(author: 'u2');
    await sender.flush();
    expect(
      [for (final (a, ids) in server.calls) '$a:${ids.join(',')}'],
      ['u1:e1,e3', 'u2:e2,e4'],
    );
    await record(author: 'u2');
    await sender.flush(authors: {'u1'});
    expect(await stateOf('e5'), SendState.pending);
  });

  test('an expired session is refreshed once and the batch resent', () async {
    await record();
    server.expired.add('u1');
    server.refreshable.add('u1');
    final r = await sender.flush();
    expect(r.acked, hasLength(1));
    expect(r.needsLogin, isEmpty);
  });

  test('an author who must log in again does not hold the others', () async {
    await record(author: 'u1');
    await record(author: 'u2');
    server.expired.add('u1');
    final r = await sender.flush();
    expect(r.needsLogin, {'u1'});
    expect(r.failed, isFalse);
    expect(await stateOf('e1'), SendState.pending);
    expect(await stateOf('e2'), SendState.acked);
  });

  test('reports revocation and permission changes', () async {
    server.decide = (e) => e['event_id'] == 'e1'
        ? ('quarantined', 'device_revoked')
        : ('rejected', 'out_of_scope');
    await record();
    await record();
    final r = await sender.flush();
    expect(r.deviceRevoked, isTrue);
    expect(r.permissionsChanged, isTrue);
  });

  test('a sent entry left by a crash is sent again after resetSent', () async {
    await record();
    await store.markSent(['e1']);
    expect((await sender.flush()).acked, isEmpty);
    expect(await store.resetSent(), 1);
    expect((await sender.flush()).acked, hasLength(1));
  });
}
