import 'package:nysana_sync/nysana_sync.dart';
import 'package:test/test.dart';

import '../support/fake_server.dart';

void main() {
  late ManualClock clock;
  late MemoryStore store;
  late FakeServer server;
  late LeaseManager leases;
  late Revocation revocation;
  late Sender sender;
  late Sessions sessions;
  late String device;
  var n = 0;

  setUp(() async {
    clock = ManualClock(DateTime.utc(2026, 9, 27, 10));
    store = MemoryStore();
    server = FakeServer(clock);
    leases = LeaseManager(store, server, clock);
    revocation = Revocation(store, server, leases, clock);
    sender = Sender(store, server, clock);
    sessions = Sessions(store, MemoryVault(), clock);
    await sessions.switchTo('u1');
    device = (await leases.ensureDevice(
      'u1',
      label: 'T1',
      platform: 'android',
    )).deviceId;
    server.assignments['u1'] = [
      {
        'role': 'judge',
        'scope': {
          'targets': ['1', '2'],
        },
      },
    ];
    await leases.startWork('u1', 't', {
      'targets': ['1', '2'],
    });
    await revocation.refresh('u1', 't');
  });

  Future<OutboxEntry> queue([String user = 'u1']) async {
    final l = await leases.lease(user, 't');
    return Outbox(store, clock, newId: () => 'e${++n}').record(
      tournamentId: 't',
      type: 'timer.stopped',
      payload: const {},
      authorUserId: user,
      authorPersonId: 'p-$user',
      deviceId: (await leases.device(user))!.deviceId,
      leaseId: l?.id,
    );
  }

  test('a revoked lease is marked and the queue is kept', () async {
    await queue();
    server.revokeLease(server.leases.single.id, by: 'hj-7');
    final change = await revocation.refresh('u1', 't');
    expect(change.leaseRevoked, isTrue);
    expect(change.revokedBy, 'hj-7');
    expect(change.deviceRevoked, isFalse);
    expect((await leases.state('u1', 't')).$1, LeaseState.revoked);
    expect(await store.outbox(), hasLength(1));
  });

  test('a narrowed assignment is reported once', () async {
    server.assignments['u1'] = [
      {
        'role': 'judge',
        'scope': {
          'targets': ['1'],
        },
      },
    ];
    final change = await revocation.refresh('u1', 't');
    expect(change.assignmentsChanged, isTrue);
    expect(change.leaseRevoked, isFalse);
    expect((await revocation.assignments('u1', 't')).single['scope'], {
      'targets': ['1'],
    });
    expect((await revocation.refresh('u1', 't')).any, isFalse);
  });

  test(
    'live session: the queue is drained into quarantine, then wiped',
    () async {
      await queue();
      await queue();
      // отзыв без удаления сессии (JWT ещё жив)
      server.revokedDevices[device] = 'hj';
      final report = await sender.flush();
      expect(report.deviceRevoked, {'u1'});
      await revocation.onDeviceRevoked('u1');
      expect(
        [for (final e in await store.outbox()) e.serverStatus!.reason],
        ['device_revoked', 'device_revoked'],
      );
      expect(
        await revocation.step('u1', 't', sessionAlive: true),
        RevocationStep.wiped,
      );
      expect(await store.outbox(), isEmpty);
      expect(await leases.lease('u1', 't'), isNull);
    },
  );

  test(
    'expired session: sending waits for the same author to log in',
    () async {
      await queue();
      server.revokeDevice(device);
      // сессия удалена отзывом — перечитать права нельзя, отзыв узнаётся из
      // ответа приёма после нового входа
      await expectLater(
        revocation.refresh('u1', 't'),
        throwsA(isA<SessionExpired>()),
      );
      final r = await sender.flush();
      expect(r.needsLogin, {'u1'});
      await revocation.onDeviceRevoked('u1');
      expect(
        await revocation.step('u1', 't', sessionAlive: false),
        RevocationStep.waitingForLogin,
      );
      expect(await store.outbox(state: SendState.pending), hasLength(1));
      // тот же автор вошёл снова — только досылка
      server.expired.remove('u1');
      expect(
        await revocation.step('u1', 't', sessionAlive: true),
        RevocationStep.drain,
      );
      await sender.flush();
      expect(
        await revocation.step('u1', 't', sessionAlive: true),
        RevocationStep.wiped,
      );
    },
  );

  test('after device_revoke_grace the data is wiped unsent', () async {
    await queue();
    server.revokeDevice(device);
    await revocation.onDeviceRevoked('u1');
    clock.advance(const Duration(hours: 71));
    expect(
      await revocation.step('u1', 't', sessionAlive: false),
      RevocationStep.waitingForLogin,
    );
    clock.advance(const Duration(hours: 1));
    expect(
      await revocation.step('u1', 't', sessionAlive: false),
      RevocationStep.wiped,
    );
    expect(await store.outbox(), isEmpty);
    // единственный автор на планшете — стёрто и общее
    expect(await store.scope('t'), isNull);
    // с прежней сессией новое устройство не регистрируется (I4)...
    await expectLater(
      leases.ensureDevice('u1', label: 'T1', platform: 'android'),
      throwsA(isA<FreshSignInRequired>()),
    );
    // ...новый вход с учётными данными регистрирует новое устройство
    server.freshSignIn('u1');
    final fresh = await leases.ensureDevice(
      'u1',
      label: 'T1',
      platform: 'android',
    );
    expect(fresh.deviceId, isNot(device));
    expect(
      await revocation.step('u1', 't', sessionAlive: true),
      RevocationStep.none,
    );
  });

  test('the grace comes from the tournament settings in the scope', () async {
    await store.putScope('t', {'device_revoke_grace_s': 3600});
    await queue();
    await revocation.onDeviceRevoked('u1');
    clock.advance(const Duration(hours: 1));
    expect(
      await revocation.step('u1', 't', sessionAlive: false),
      RevocationStep.wiped,
    );
  });

  test('another author on the tablet keeps their queue', () async {
    await leases.ensureDevice('u2', label: 'T1', platform: 'android');
    await sessions.switchTo('u2', previousSecret: 'jwt-u1');
    await queue('u2');
    await revocation.onDeviceRevoked('u1');
    clock.advance(const Duration(hours: 72));
    expect(
      await revocation.step('u1', 't', sessionAlive: false),
      RevocationStep.wiped,
    );
    expect([for (final e in await store.outbox()) e.authorUserId], ['u2']);
    expect(await store.scope('t'), isNotNull);
  });
}
