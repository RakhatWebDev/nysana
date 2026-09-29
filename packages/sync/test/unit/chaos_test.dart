import 'dart:io';
import 'dart:math';

import 'package:nysana_sync/nysana_sync.dart';
import 'package:test/test.dart';

import '../support/world.dart';

/// Хаос-тест (§10): обрывы, потеря ответа, частичный ответ, повторы,
/// истёкшие сессии, падение процесса между вставкой и отправкой и внутри
/// записи статусов, смена авторов на общем планшете, разные и частично
/// пересекающиеся области видимости авторов и их расширение (C2).
/// Инварианты Review Focus 1–4 и сходимость по каждому автору.
void main() {
  final runs = int.parse(Platform.environment['CHAOS_RUNS'] ?? '400');
  test('invariants hold over $runs random runs', () async {
    for (var seed = 0; seed < runs; seed++) {
      await _run(seed);
    }
  });
}

/// Заявка (короткое имя) события оценки.
final _entryOf = {for (final e in ids.entries) e.value: e.key};

String? _entry(ServerEvent e) => switch (e.payload['subject']) {
  {'entry_id': final String id} => _entryOf[id],
  _ => null,
};

Future<void> _run(int seed) async {
  final rnd = Random(seed);
  final clock = ManualClock(DateTime.utc(2026, 9, 27, 10));
  final store = MemoryStore();
  final server = worldServer(clock);
  final vault = MemoryVault();
  const users = ['u1', 'u2', 'u3'];

  // Области авторов — частично пересекаются; сервер показывает событие
  // только тем, в чью область (сейчас) входит его заявка, как covers_area.
  final areas = {
    'u1': {'a', 'b'},
    'u2': {'b', 'c'},
    'u3': {'c'},
  };
  void assign(String u) => server.assignments[u] = [
    {
      'role': 'judge',
      'scope': {'entries': areas[u]!.toList()..sort()},
    },
  ];
  users.forEach(assign);
  server.canSee = (u, e) => areas[u]?.contains(_entry(e)) ?? false;

  var engine = engineOf(
    store,
    server,
    clock,
    vault,
    signer: const NoopSigner(),
  );
  var current = 'u1';
  await signIn(engine, current);

  final recorded = <String>{};
  final firstStatus = <String, ServerStatus>{};

  Future<void> crash() async {
    store.faults = null;
    engine = engineOf(store, server, clock, vault, signer: const NoopSigner());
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

  // Автор вводит только в своей области (вне её сервер ответил бы
  // out_of_scope).
  List<String> myArea() => areas[current]!.toList()..sort();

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
            payload: scorePayload(myArea().first, 1, 1),
          ),
          throwsA(isA<SimulatedCrash>()),
        );
        await crash();
        continue;
      }
      final area = myArea();
      final entry = area[rnd.nextInt(area.length)];
      final e = await engine.record(
        stageId: 's',
        type: 'score.entered',
        payload: scorePayload(entry, 1 + rnd.nextInt(3), rnd.nextInt(10)),
      );
      recorded.add(e.eventId);
    } else if (roll < 0.8) {
      faults();
      // падение посреди записи статусов пачки или страницы получения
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
    } else if (roll < 0.91) {
      // область автора расширяется (новое назначение)
      final u = users[rnd.nextInt(users.length)];
      final missing = [
        for (final x in ['a', 'b', 'c'])
          if (!areas[u]!.contains(x)) x,
      ];
      if (missing.isNotEmpty) {
        areas[u]!.add(missing[rnd.nextInt(missing.length)]);
        assign(u);
      }
    } else if (roll < 0.95) {
      clock.advance(Duration(seconds: 1 + rnd.nextInt(40)));
    } else if (!server.offline) {
      // смена пользователя на общем планшете
      final next = users[rnd.nextInt(users.length)];
      if (next != current) {
        server.expired.remove(next);
        await signIn(engine, next, previous: 'jwt-$current');
        current = next;
      }
    }
  }

  // Сеть вернулась: каждый автор по очереди входит на планшете и догоняет
  // до конца — очереди досылаются, получение идёт от имени каждого.
  server
    ..offline = false
    ..loseResponse = false
    ..truncateResults = null
    ..expired.clear();
  for (final u in [...users.where((u) => u != current), current]) {
    if (u != current) {
      await signIn(engine, u, previous: 'jwt-$current');
      current = u;
    }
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
  final eventIds = {for (final e in outbox) e.eventId};
  expect(eventIds.containsAll(recorded), isTrue, reason: 'seed $seed: lost');
  for (final e in outbox) {
    expect(e.sendState, SendState.acked, reason: 'seed $seed: ${e.eventId}');
  }
  final onServer = [for (final r in server.log) r.envelope['event_id']];
  expect(onServer.toSet().length, onServer.length);
  expect(onServer.toSet(), eventIds, reason: 'seed $seed: server rows');
  // 1. статус — исходный статус сервера
  final byId = {for (final r in server.log) r.envelope['event_id']: r};
  for (final e in outbox) {
    expect(
      e.serverStatus!.status.wire,
      byId[e.eventId]!.status,
      reason: 'seed $seed: ${e.eventId}',
    );
  }
  // 5. сходимость по каждому автору (C2): каждому пришло ровно то, что
  // сейчас показывает ему его область на сервере, и всё это есть в
  // локальном хранилище — даже если другой автор тянул журнал на этом
  // планшете раньше, а область расширилась позже курсора.
  for (final u in users) {
    final visible = {
      for (final r in server.feed)
        if (server.visible(u, r)) r.$2!.eventId,
    };
    expect(
      server.delivered[u] ?? const <String>{},
      visible,
      reason: 'seed $seed: $u received exactly its area (${areas[u]})',
    );
    final local = {
      for (final id in visible)
        if (await store.event(id) != null) id,
    };
    expect(local, visible, reason: 'seed $seed: $u local view');
  }
  // 4. локальная свёртка = свёртка принятых сервером событий (каждое
  // событие видно хотя бы своему автору, и все авторы догнали журнал)
  final local = (await engine.stage('s'))!;
  final serverFold = buildLocalStage(stageScope, [
    for (final f in server.feed) f.$2!,
  ], const []);
  expect(local.unsentEventIds, isEmpty);
  expect(local.unconfirmedEventIds, isEmpty, reason: 'seed $seed');
  expect(scores(local), scores(serverFold), reason: 'seed $seed: fold');
  expect(local.events.length, serverFold.events.length);
}
