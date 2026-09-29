import 'dart:io';
import 'dart:math';

import 'package:nysana_sync/nysana_sync.dart';
import 'package:test/test.dart';

import '../support/world.dart';

/// Хаос-тест (§10): обрывы, потеря ответа, частичный ответ, повторы,
/// истёкшие сессии, падение процесса между вставкой и отправкой и внутри
/// записи статусов, смена авторов. Инварианты Review Focus 1–4.
void main() {
  final runs = int.parse(Platform.environment['CHAOS_RUNS'] ?? '400');
  test('invariants hold over $runs random runs', () async {
    for (var seed = 0; seed < runs; seed++) {
      await _run(seed);
    }
  });
}

Future<void> _run(int seed) async {
  final rnd = Random(seed);
  final clock = ManualClock(DateTime.utc(2026, 9, 27, 10));
  final store = MemoryStore();
  final server = worldServer(clock);
  final vault = MemoryVault();
  var engine = engineOf(store, server, clock, vault);
  const users = ['u1', 'u2', 'u3'];
  var current = 'u1';
  await signIn(engine, current);

  final recorded = <String>{};
  final firstStatus = <String, ServerStatus>{};

  Future<void> crash() async {
    store.faults = null;
    engine = engineOf(store, server, clock, vault);
    await engine.recover();
  }

  Future<void> checkStatuses() async {
    for (final e in await store.outbox()) {
      final s = e.serverStatus;
      if (s == null) continue;
      final before = firstStatus.putIfAbsent(e.eventId, () => s);
      expect(s, before, reason: 'seed $seed: status of ${e.eventId} changed');
    }
  }

  void faults() {
    server
      ..offline = rnd.nextDouble() < 0.15
      ..loseResponse = rnd.nextDouble() < 0.15
      ..truncateResults = rnd.nextDouble() < 0.1 ? rnd.nextInt(3) : null;
    if (rnd.nextDouble() < 0.1) {
      server
        ..expired.add(current)
        ..refreshable.add(current);
    }
  }

  final steps = 20 + rnd.nextInt(30);
  for (var step = 0; step < steps; step++) {
    final roll = rnd.nextDouble();
    if (roll < 0.45) {
      // запись; иногда падение между вставкой и счётчиком
      if (rnd.nextDouble() < 0.05) {
        store.faults = (op) => op == 'appendOutbox.seq';
        await expectLater(
          engine.record(
            stageId: 's',
            type: 'score.entered',
            payload: scorePayload('a', 1, 1),
          ),
          throwsA(isA<SimulatedCrash>()),
        );
        await crash();
        continue;
      }
      final entry = ['a', 'b', 'c'][rnd.nextInt(3)];
      final e = await engine.record(
        stageId: 's',
        type: 'score.entered',
        payload: scorePayload(entry, 1 + rnd.nextInt(3), rnd.nextInt(10)),
      );
      recorded.add(e.eventId);
    } else if (roll < 0.8) {
      faults();
      // падение посреди записи статусов пачки
      if (rnd.nextDouble() < 0.08) {
        store.faults = (op) => op == 'ack' || op == 'putEvents';
        try {
          await engine.runOnce();
        } on SimulatedCrash {
          await crash();
        }
        store.faults = null;
      } else {
        await engine.runOnce();
      }
      await checkStatuses();
    } else if (roll < 0.87) {
      await crash();
    } else if (roll < 0.95) {
      clock.advance(Duration(seconds: 1 + rnd.nextInt(40)));
    } else if (!server.offline) {
      final next = users[rnd.nextInt(users.length)];
      if (next != current) {
        server.expired.remove(next);
        await signIn(engine, next, previous: 'jwt-$current');
        current = next;
      }
    }
  }

  // Сеть вернулась: догоняем до конца.
  server
    ..offline = false
    ..loseResponse = false
    ..truncateResults = null
    ..expired.clear();
  for (var i = 0; i < 60; i++) {
    clock.advance(Sender.maxDelay);
    await engine.runOnce();
    await checkStatuses();
    if ((await store.outbox()).every((e) => e.sendState == SendState.acked) &&
        (await store.cursor('t', current)) ==
            (server.feed.lastOrNull?.$1 ?? SyncCursor.start)) {
      break;
    }
  }

  final outbox = await store.outbox();
  // 2. client_seq без пропусков и повторов
  expect(
    [for (final e in outbox) e.clientSeq],
    [for (var i = 1; i <= outbox.length; i++) i],
    reason: 'seed $seed: client_seq',
  );
  // 3. ничего не потеряно: каждое записанное событие подтверждено и на
  // сервере ровно одна строка
  final ids = {for (final e in outbox) e.eventId};
  expect(ids.containsAll(recorded), isTrue, reason: 'seed $seed: lost');
  for (final e in outbox) {
    expect(e.sendState, SendState.acked, reason: 'seed $seed: ${e.eventId}');
  }
  final onServer = [for (final r in server.log) r.envelope['event_id']];
  expect(onServer.toSet().length, onServer.length);
  expect(onServer.toSet(), ids, reason: 'seed $seed: server rows');
  // 1. статус — исходный статус сервера
  final byId = {for (final r in server.log) r.envelope['event_id']: r};
  for (final e in outbox) {
    expect(
      e.serverStatus!.status.wire,
      byId[e.eventId]!.status,
      reason: 'seed $seed: ${e.eventId}',
    );
  }
  // 4. локальная свёртка = свёртка принятых сервером событий
  final local = (await engine.stage('s'))!;
  final serverFold = buildLocalStage(stageScope, [
    for (final f in server.feed) f.$2!,
  ], const []);
  expect(local.unsentEventIds, isEmpty);
  expect(local.unconfirmedEventIds, isEmpty);
  expect(scores(local), scores(serverFold), reason: 'seed $seed: fold');
  expect(local.events.length, serverFold.events.length);
}
