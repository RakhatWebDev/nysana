import 'package:nysana_sync/nysana_sync.dart';
import 'package:test/test.dart';

import '../support/fake_server.dart';

void main() {
  late ManualClock clock;
  late MemoryStore store;
  late FakeServer server;
  late LeaseManager leases;

  setUp(() {
    clock = ManualClock(DateTime.utc(2026, 9, 27, 10));
    store = MemoryStore();
    server = FakeServer(clock);
    leases = LeaseManager(store, server, clock);
  });

  group('device and lease', () {
    test('the device is registered once per user', () async {
      final a = await leases.ensureDevice(
        'u1',
        label: 'T1',
        platform: 'android',
      );
      final again = await leases.ensureDevice(
        'u1',
        label: 'T1',
        platform: 'android',
      );
      final b = await leases.ensureDevice(
        'u2',
        label: 'T1',
        platform: 'android',
      );
      expect(again, a);
      expect(b.deviceId, isNot(a.deviceId));
      expect(server.devices, hasLength(2));
    });

    test('start work stores the lease and the scope snapshot', () async {
      server.scopeSnapshot = {
        'stages': [
          {
            'stage_id': 's',
            'kind': 'qualification',
            'discipline_params': <String, Object?>{},
          },
        ],
        'export_public_key': 'k',
      };
      await leases.ensureDevice('u1', label: 'T1', platform: 'android');
      final l = await leases.startWork('u1', 't', {
        'targets': ['1'],
      });
      expect(await leases.lease('u1', 't'), l);
      expect(l.personId, 'p-u1');
      expect((await store.scope('t'))!['export_public_key'], 'k');
      expect(await leases.state('u1', 't'), (
        LeaseState.active,
        const Duration(hours: 8),
      ));
    });

    test('a refusal such as core_version_too_old is passed on', () async {
      await leases.ensureDevice('u1', label: 'T1', platform: 'android');
      server.refuseStartWork = 'core_version_too_old';
      await expectLater(
        leases.startWork('u1', 't', const {}),
        throwsA(
          isA<StartWorkRefused>().having(
            (e) => e.code,
            'code',
            'core_version_too_old',
          ),
        ),
      );
      expect(await leases.lease('u1', 't'), isNull);
    });

    test('renews 30 minutes before the end, only when online', () async {
      await leases.ensureDevice('u1', label: 'T1', platform: 'android');
      final first = await leases.startWork('u1', 't', {
        'targets': ['1'],
      });
      clock.advance(const Duration(hours: 7));
      expect(await leases.renewIfDue('u1', 't'), isNull);
      clock.advance(const Duration(minutes: 31));
      expect((await leases.state('u1', 't')).$1, LeaseState.expiring);
      server.offline = true;
      expect(await leases.renewIfDue('u1', 't'), isNull);
      clock.advance(const Duration(hours: 1));
      // истекла без сети — ввод не блокируется, состояние видно на экране
      expect((await leases.state('u1', 't')).$1, LeaseState.expired);
      server.offline = false;
      final renewed = (await leases.renewIfDue('u1', 't'))!;
      expect(renewed.id, isNot(first.id));
      expect(renewed.scope, first.scope);
      expect((await leases.state('u1', 't')).$1, LeaseState.active);
    });

    test('the remaining time uses the server clock', () async {
      await leases.ensureDevice('u1', label: 'T1', platform: 'android');
      server.skew = const Duration(minutes: 10);
      await leases.startWork('u1', 't', const {});
      // часы устройства отстают на 10 минут — без поправки остаток завышен
      await recordServerTime(store, clock, clock.now().add(server.skew));
      expect((await leases.state('u1', 't')).$2, const Duration(hours: 8));
    });

    test('a revoked lease or device', () async {
      await leases.ensureDevice('u1', label: 'T1', platform: 'android');
      await leases.startWork('u1', 't', const {});
      await leases.markRevoked('u1', 't');
      expect((await leases.state('u1', 't')).$1, LeaseState.revoked);
      expect(await leases.renewIfDue('u1', 't'), isNull);
      await leases.markDeviceRevoked('u1', clock.now());
      await expectLater(
        leases.startWork('u1', 't', const {}),
        throwsA(isA<StartWorkRefused>()),
      );
    });
  });

  test('server time sets the clock offset used for recorded times', () async {
    final offset = await recordServerTime(
      store,
      clock,
      clock.now().subtract(const Duration(minutes: 3)),
    );
    expect(offset, const Duration(minutes: -3));
    expect(offset.abs() > clockSkewWarning, isTrue);
    expect(await clockOffset(store), const Duration(minutes: -3));
    final e = await Outbox(store, clock).record(
      tournamentId: 't',
      type: 'timer.stopped',
      payload: const {},
      authorUserId: 'u1',
      authorPersonId: 'p1',
      deviceId: 'd',
    );
    expect(e.envelope['client_recorded_at'], '2026-09-27T09:57:00.000Z');
  });

  group('shared tablet', () {
    late MemoryVault vault;
    late Sessions sessions;
    late Outbox outbox;

    setUp(() {
      vault = MemoryVault();
      sessions = Sessions(store, vault, clock);
      outbox = Outbox(store, clock);
    });

    Future<OutboxEntry> queue(String user) => outbox.record(
      tournamentId: 't',
      type: 'timer.stopped',
      payload: const {},
      authorUserId: user,
      authorPersonId: 'p-$user',
      deviceId: 'd-$user',
    );

    test('a switch keeps the session of an author with a queue', () async {
      await sessions.switchTo('u1');
      await queue('u1');
      await sessions.switchTo('u2', previousSecret: 'jwt-u1');
      expect(await sessions.current(), 'u2');
      expect(await sessions.saved(), {'u1'});
      expect(vault.secrets, {'u1': 'jwt-u1'});
      // без очереди сессия не сохраняется
      await sessions.switchTo('u3', previousSecret: 'jwt-u2');
      expect(await sessions.saved(), {'u1'});
    });

    test('a fifth saved session refuses the switch', () async {
      for (final u in ['u1', 'u2', 'u3', 'u4']) {
        await sessions.switchTo(u, previousSecret: 'jwt-prev');
        await queue(u);
      }
      await sessions.switchTo('u5', previousSecret: 'jwt-u4');
      expect(await sessions.saved(), hasLength(4));
      await queue('u5');
      await expectLater(
        sessions.switchTo('u6', previousSecret: 'jwt-u5'),
        throwsA(isA<TooManySessions>()),
      );
      expect(await sessions.current(), 'u5');
      // вернувшийся автор сохранённой сессии не требует места
      await sessions.switchTo('u1', previousSecret: 'jwt-u5');
      expect(await sessions.current(), 'u1');
      expect(await sessions.saved(), {'u2', 'u3', 'u4', 'u5'});
    });

    test('a drained queue erases the saved session', () async {
      await sessions.switchTo('u1');
      final e = await queue('u1');
      await sessions.switchTo('u2', previousSecret: 'jwt-u1');
      expect(await sessions.dropDrained(), isEmpty);
      await store.ack(e.eventId, const ServerStatus(IngestStatus.accepted));
      expect(await sessions.dropDrained(), ['u1']);
      expect(await sessions.saved(), isEmpty);
      expect(vault.secrets, isEmpty);
    });
  });
}
