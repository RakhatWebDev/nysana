import 'dart:async';

import 'package:nysana_sync/nysana_sync.dart';
import 'package:test/test.dart';

import '../support/fake_server.dart';
import '../support/world.dart';

void main() {
  late ManualClock clock;
  late MemoryStore store;
  late FakeServer server;
  late MemoryVault vault;
  late SyncEngine engine;

  setUp(() {
    clock = ManualClock(DateTime.utc(2026, 9, 27, 10));
    store = MemoryStore();
    server = worldServer(clock);
    vault = MemoryVault();
    engine = engineOf(store, server, clock, vault);
  });

  test('input needs a signed-in author with a lease', () async {
    await expectLater(
      engine.record(type: 'timer.stopped', payload: const {}),
      throwsA(isA<InputClosed>()),
    );
    await signIn(engine, 'u1');
    final e = await engine.record(
      stageId: 's',
      type: 'score.entered',
      payload: scorePayload('a', 1, 5),
    );
    expect(e.authorPersonId, 'p-u1');
    expect(e.leaseId, server.leases.single.id);
  });

  test('a cycle sends, receives and confirms the local state', () async {
    await signIn(engine, 'u1');
    await engine.record(
      stageId: 's',
      type: 'score.entered',
      payload: scorePayload('a', 1, 5),
    );
    var s = (await engine.stage('s'))!;
    expect(unitStatus(s, unitKey('a', 1)), ScreenStatus.notSent);
    final r = await engine.runOnce();
    expect(r.acked, hasLength(1));
    expect(r.stages, {'s'});
    expect(r.clockOffset, Duration.zero);
    s = (await engine.stage('s'))!;
    expect(s.events.single.unitId, 'U:${unitKey("a", 1)}');
    expect(s.unsentEventIds, isEmpty);
    expect(s.unconfirmedEventIds, isEmpty);
    final server0 = ServerUnitScore(
      unitId: 'U:${unitKey("a", 1)}',
      side: 1,
      arrows: [1, 1, 1, 1, 1, 0, 0, 0, 0],
      total: 5,
      flags: const [],
      computedAtSeq: 1,
    );
    expect(
      unitStatus(s, unitKey('a', 1), server: server0),
      ScreenStatus.serverConfirmed,
    );
  });

  test('a skewed device clock is reported', () async {
    await signIn(engine, 'u1');
    server.skew = const Duration(minutes: 3);
    await engine.record(stageId: 's', type: 'timer.stopped', payload: const {});
    final r = await engine.runOnce();
    expect(r.clockSkewed, isTrue);
  });

  test('the previous author queue is sent in the background', () async {
    await signIn(engine, 'u1');
    await engine.record(
      stageId: 's',
      type: 'score.entered',
      payload: scorePayload('a', 1, 5),
    );
    server.offline = true;
    await engine.runOnce();
    server.offline = false;
    await signIn(engine, 'u2', previous: 'jwt-u1');
    expect(vault.secrets.keys, ['u1']);
    clock.advance(Sender.maxDelay);
    final r = await engine.runOnce();
    expect(r.acked.single.authorUserId, 'u1');
    expect(server.calls.single.$1, 'u1');
    // очередь пуста — сохранённая сессия стёрта
    expect(vault.secrets, isEmpty);
  });

  test('a revoked lease closes input but keeps the queue', () async {
    await signIn(engine, 'u1');
    await engine.record(stageId: 's', type: 'timer.stopped', payload: const {});
    server.offline = true;
    await engine.runOnce();
    server.offline = false;
    server.revokeLease(server.leases.single.id);
    clock.advance(Sender.maxDelay);
    final r = await engine.runOnce();
    expect(r.access!.leaseRevoked, isTrue);
    await expectLater(
      engine.record(stageId: 's', type: 'timer.stopped', payload: const {}),
      throwsA(isA<InputClosed>()),
    );
    expect(await store.outbox(), hasLength(1));
  });

  test('device revocation with a live session drains then wipes', () async {
    await signIn(engine, 'u1');
    await engine.record(stageId: 's', type: 'timer.stopped', payload: const {});
    server.revokedDevices[server.devices.keys.single] = 'hj';
    final r = await engine.runOnce();
    expect(r.acked.single.serverStatus!.reason, 'device_revoked');
    expect(r.revocation, {'u1': RevocationStep.wiped});
    expect(await store.outbox(), isEmpty);
  });

  test('I4: after revocation, drain and wipe, the same session registers no '
      'new device; a fresh sign-in does', () async {
    await signIn(engine, 'u1');
    await engine.record(stageId: 's', type: 'timer.stopped', payload: const {});
    // Отзыв при живом JWT: очередь досылается, затем данные стираются.
    server.revokedDevices[server.devices.keys.single] = 'hj';
    final r = await engine.runOnce();
    expect(r.revocation, {'u1': RevocationStep.wiped});
    expect(
      await store.meta(LeaseManager.signingKeyMeta('u1')),
      isNull,
      reason: 'the private signing key of a wiped device is gone',
    );

    // Приложение всё ещё держит ту же сессию — вход без нового ввода
    // учётных данных.
    await expectLater(
      signIn(engine, 'u1'),
      throwsA(isA<FreshSignInRequired>()),
    );
    expect(server.devices, hasLength(1), reason: 'no register_device call');
    await expectLater(
      engine.record(stageId: 's', type: 'timer.stopped', payload: const {}),
      throwsA(isA<InputClosed>()),
    );

    server.freshSignIn('u1');
    await signIn(engine, 'u1');
    expect(server.devices, hasLength(2));
    final device = (await engine.leases.device('u1'))!;
    expect(device.revokedAt, isNull);
    expect(device.deviceId, server.devices.keys.last);
    // Новое устройство подписывает новым ключом, известным серверу (I5).
    final e = await engine.record(
      stageId: 's',
      type: 'timer.stopped',
      payload: const {},
    );
    expect(e.envelope['device_id'], device.deviceId);
    expect(
      await verifyEnvelope(e.envelope, server.deviceKeys[device.deviceId]!),
      isTrue,
    );
    expect(
      await verifyEnvelope(e.envelope, server.deviceKeys['dev-1']!),
      isFalse,
    );
  });

  test(
    'I4: the wiped author\'s saved session secret leaves the vault',
    () async {
      await signIn(engine, 'u1');
      await engine.record(
        stageId: 's',
        type: 'timer.stopped',
        payload: const {},
      );
      server.offline = true;
      await engine.runOnce();
      server.offline = false;
      await signIn(engine, 'u2', previous: 'jwt-u1');
      expect(vault.secrets.keys, ['u1']);
      // Устройство u1 отозвано, его сессия ещё жива: досылка в карантин,
      // затем стирание — сохранённая сессия u1 не должна остаться.
      server.revokedDevices[server.devices.keys.first] = 'hj';
      clock.advance(Sender.maxDelay);
      final r = await engine.runOnce();
      expect(r.revocation['u1'], RevocationStep.wiped);
      expect(await store.sessions(), isEmpty);
      expect(vault.secrets, isEmpty);
    },
  );

  test('C2: a widened area backfills older events of the new area on the '
      'next cycle', () async {
    server.assignments['u1'] = [
      {
        'role': 'judge',
        'scope': {
          'targets': [1],
        },
      },
    ];
    await signIn(engine, 'u1');
    // Событие вне области u1 — в журнале раньше всего, что он получит.
    final area = <String>{};
    server.publish(
      (c) => ServerEvent(
        eventId: 'old',
        cursor: c,
        type: 'timer.stopped',
        stageId: 's',
        level: 'stage',
        source: 'device',
        authorPersonId: 'p-u9',
        payload: const {},
        effectiveAt: clock.now(),
      ),
      visibleTo: area,
    );
    await engine.runOnce();
    expect(await store.event('old'), isNull, reason: 'sanity: out of area');
    expect(await store.cursor('t', 'u1'), server.feed.last.$1);

    // Область расширилась: сервер теперь показывает событие u1.
    area.add('u1');
    server.assignments['u1'] = [
      {
        'role': 'judge',
        'scope': {
          'targets': [1, 2],
        },
      },
    ];
    clock.advance(engine.accessInterval);
    final r = await engine.runOnce();
    expect(r.access!.assignmentsChanged, isTrue);
    expect(
      await store.event('old'),
      isNotNull,
      reason: 'an event older than the cursor, newly in the area, must arrive',
    );
    expect(r.stages, contains('s'));
  });

  group('I3: the scope snapshot reloads after stage.started', () {
    ServerEvent started(SyncCursor c) => ServerEvent(
      eventId: 'started-${c.effTx}',
      cursor: c,
      type: 'stage.started',
      stageId: 's',
      level: 'stage',
      source: 'device',
      authorPersonId: 'p-hj',
      payload: const {},
      effectiveAt: clock.now(),
    );
    const fresh = <String, Object?>{
      'stages': <Object?>[],
      'marker': 'after stage.started',
    };

    test(
      'even when the final empty-page request of that cycle fails',
      () async {
        await signIn(engine, 'u1');
        server
          ..scopeSnapshot = fresh
          ..publish(started)
          ..failEmptyPage = true;
        final r1 = await engine.runOnce();
        expect(r1.offline, isTrue);
        expect(
          await store.event('started-${server.feed.last.$1.effTx}'),
          isNotNull,
        );

        server.failEmptyPage = false;
        clock.advance(Sender.maxDelay);
        final r2 = await engine.runOnce();
        expect(r2.offline, isFalse);
        expect(
          (await store.scope('t'))!['marker'],
          fresh['marker'],
          reason:
              'the stage.started page was stored in the failed cycle; the '
              'next cycle must still reload the snapshot',
        );
        // Перечитан — больше не перечитывается.
        final calls = server.loadScopeCalls;
        await engine.runOnce();
        expect(server.loadScopeCalls, calls);
      },
    );

    test('an unexpected reload error is reported, the cycle goes on, and '
        'the reload is retried', () async {
      await signIn(engine, 'u1');
      await engine.record(
        stageId: 's',
        type: 'score.entered',
        payload: scorePayload('a', 1, 5),
      );
      server
        ..scopeSnapshot = fresh
        ..publish(started)
        ..loadScopeError = StateError('unexpected scope row');
      final r1 = await engine.runOnce();
      expect(r1.scopeError, isA<StateError>());
      expect(r1.acked, hasLength(1));
      expect(r1.access, isNotNull, reason: 'the access refresh still ran');

      server.loadScopeError = null;
      final r2 = await engine.runOnce();
      expect(r2.scopeError, isNull);
      expect((await store.scope('t'))!['marker'], fresh['marker']);
    });

    test('offline during the reload keeps it due', () async {
      await signIn(engine, 'u1');
      server
        ..scopeSnapshot = fresh
        ..publish(started)
        ..loadScopeError = const TransportUnavailable('offline');
      final r1 = await engine.runOnce();
      expect(r1.offline, isTrue);
      expect(r1.scopeError, isNull);
      server.loadScopeError = null;
      await engine.runOnce();
      expect((await store.scope('t'))!['marker'], fresh['marker']);
    });
  });

  test('a store failure in a cycle is reported and the queue kept', () async {
    final e = SyncEngine(
      tournamentId: 't',
      store: store,
      transport: server,
      vault: vault,
      clock: clock,
      pollInterval: const Duration(hours: 1),
    );
    await signIn(e, 'u1');
    await e.record(stageId: 's', type: 'timer.stopped', payload: const {});
    store.faults = (op) => op == 'ack';
    final reports = <CycleReport>[];
    final sub = e.reports.listen(reports.add);
    await e.start();
    await pumpUntil(() => reports.isNotEmpty);
    expect(reports.first.error, isA<SimulatedCrash>());
    expect((await store.outbox()).single.sendState, SendState.pending);
    store.faults = null;
    await e.stop();
    await sub.cancel();
    // следующий цикл досылает: сервер отвечает duplicate с исходным статусом
    final r = await engine.runOnce();
    expect(r.acked.single.serverStatus!.duplicate, isTrue);
  });

  test('start runs cycles on signals and stops cleanly', () async {
    final e = SyncEngine(
      tournamentId: 't',
      store: store,
      transport: server,
      vault: vault,
      clock: clock,
      pollInterval: const Duration(hours: 1),
    );
    await signIn(e, 'u1');
    await store.markSent([
      (await e.outbox.record(
        tournamentId: 't',
        stageId: 's',
        type: 'timer.stopped',
        payload: const {},
        authorUserId: 'u1',
        authorPersonId: 'p-u1',
        deviceId: server.devices.keys.single,
      )).eventId,
    ]);
    final reports = <CycleReport>[];
    final sub = e.reports.listen(reports.add);
    await e.start();
    await pumpUntil(() => reports.isNotEmpty);
    // запись, оставшаяся sent после «падения», досылается после start
    expect(reports.first.acked, hasLength(1));
    server.signal('event');
    await pumpUntil(() => reports.length >= 2);
    await e.stop();
    await sub.cancel();
  });
}

Future<void> pumpUntil(bool Function() done) async {
  for (var i = 0; i < 200 && !done(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
  if (!done()) fail('condition not reached');
}
