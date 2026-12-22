import 'dart:io';

import 'package:drift/native.dart';
import 'package:nysana_sync/nysana_sync.dart';
import 'package:test/test.dart';

import '../support/training_fake_server.dart';

const owner = 'u-a';
const other = 'u-b';

void main() {
  group(
    'memory store',
    () => channelContract(() async => MemoryTrainingStore()),
  );
  group('drift store', () {
    channelContract(
      () async => DriftTrainingStore.open(NativeDatabase.memory()),
    );

    test(
      'a file database keeps rows, cursor and offset after reopening',
      () async {
        final dir = await Directory.systemTemp.createTemp('training');
        addTearDown(() => dir.delete(recursive: true));
        final file = File('${dir.path}/training.db');
        var store = await DriftTrainingStore.open(NativeDatabase(file));
        final clock = ManualClock(DateTime.utc(2026, 12, 11, 10));
        final server = FakeTrainingServer(clock);
        final ch = TrainingChannel(
          ownerId: owner,
          store: store,
          transport: server,
          clock: clock,
        );
        await ch.save(TrainingTable.sessions, session('s1'));
        await ch.save(TrainingTable.sessions, session('s2'));
        await ch.sync();
        await store.close();

        store = await DriftTrainingStore.open(NativeDatabase(file));
        addTearDown(store.close);
        expect(await store.dirty(owner), isEmpty);
        expect(await store.cursor(owner), 2);
        expect(
          (await store.rows(owner, TrainingTable.sessions)).map((r) => r.key),
          ['s1', 's2'],
        );
      },
    );
  });

  group('localEdit', () {
    TrainingRow row(String at, {int? hits}) => TrainingRow(
      table: TrainingTable.ends,
      data: {'id': 'e', 'hits': hits, 'client_updated_at': at},
    );

    test('an edit is always newer than the version it edits', () {
      final current = row('2026-12-11T10:05:00Z', hits: 2);
      for (final at in ['2026-12-11T10:01:00Z', '2026-12-11T10:05:00Z']) {
        final next = localEdit(current, row(at, hits: 5));
        expect(next.data['hits'], 5);
        expect(next.clientUpdatedAt.isAfter(current.clientUpdatedAt), isTrue);
      }
    });

    test('a later edit keeps its own time', () {
      final next = localEdit(
        row('2026-12-11T10:00:00Z'),
        row('2026-12-11T10:01:00Z'),
      );
      expect(next.data['client_updated_at'], '2026-12-11T10:01:00Z');
    });
  });

  group('mergeTrainingRow', () {
    TrainingRow row(String at, {bool dirty = false, String? deleted}) =>
        TrainingRow(
          table: TrainingTable.sessions,
          data: {'id': 's', 'client_updated_at': at, 'deleted_at': deleted},
          dirty: dirty,
        );
    const t1 = '2026-12-11T10:00:00Z';
    const t2 = '2026-12-11T11:00:00Z';

    test('a newer unsent local edit stays and keeps the server cursor', () {
      final local = row(t2, dirty: true);
      final remote = TrainingRow(
        table: TrainingTable.sessions,
        data: {'id': 's', 'client_updated_at': t1, 'server_seq': 7},
      );
      final m = mergeTrainingRow(local, remote);
      expect(m.dirty, isTrue);
      expect(m.data['client_updated_at'], t2);
      expect(m.data['server_seq'], 7);
    });

    test('an equal or older local edit gives way to the server', () {
      expect(mergeTrainingRow(row(t1, dirty: true), row(t1)).dirty, isFalse);
      expect(mergeTrainingRow(row(t1, dirty: true), row(t2)).dirty, isFalse);
    });

    test('a server deletion wins over a newer local edit', () {
      final m = mergeTrainingRow(row(t2, dirty: true), row(t1, deleted: t1));
      expect(m.deleted, isTrue);
      expect(m.dirty, isFalse);
    });
  });
}

Map<String, Object?> session(String id, {String? note}) => {
  'id': id,
  'started_at': '2026-12-11T10:00:00Z',
  'note': ?note,
};

void channelContract(Future<TrainingStore> Function() open) {
  late TrainingStore store;
  late ManualClock clock;
  late FakeTrainingServer server;
  late TrainingChannel ch;

  setUp(() async {
    store = await open();
    clock = ManualClock(DateTime.utc(2026, 12, 11, 10));
    server = FakeTrainingServer(clock);
    ch = TrainingChannel(
      ownerId: owner,
      store: store,
      transport: server,
      clock: clock,
    );
  });
  tearDown(() => store.close());

  TrainingChannel device(TrainingStore s, {String id = owner}) =>
      TrainingChannel(ownerId: id, store: s, transport: server, clock: clock);

  test(
    'a training recorded offline is kept and goes out when online',
    () async {
      server.offline = true;
      await ch.save(TrainingTable.sessions, session('s1'));
      await ch.save(TrainingTable.blocks, {
        'id': 'b1',
        'session_id': 's1',
        'position': 1,
        'kind': 'ends',
        'scoring': 'hits',
        'arrows_per_end': 5,
      });
      await ch.save(TrainingTable.ends, {
        'id': 'e1',
        'block_id': 'b1',
        'position': 1,
        'arrows': 5,
        'hits': 4,
      });
      final r1 = await ch.sync();
      expect(r1.offline, isTrue);
      expect(await store.dirty(owner), hasLength(3));

      server.offline = false;
      clock.advance(const Duration(minutes: 1));
      final r2 = await ch.sync();
      expect(r2.offline, isFalse);
      expect(r2.pushed, 3);
      expect(await store.dirty(owner), isEmpty);
      expect(server.of(owner).keys, contains(('ends', 'e1')));
    },
  );

  test('pull skips rows of unknown tables and moves the cursor', () async {
    server.putForeign(owner, 'x_future', 'r1');
    await device(store).save(TrainingTable.sessions, session('s1'));
    await ch.sync();
    final r = await ch.sync();
    expect(r.offline, isFalse);
    expect(await store.rows(owner, TrainingTable.sessions), hasLength(1));
    final calls = server.pullCalls;
    expect((await ch.sync()).pulled, 0);
    expect(server.pullCalls - calls, 1);
  });

  test(
    'a client that learned a new table pulls everything once more',
    () async {
      await ch.save(TrainingTable.sessions, session('s1'));
      await ch.sync();
      // Как будто прошлая версия приложения не знала целей месяца: строку
      // цели она пропустила, а курсор ушёл дальше.
      final phone2 = await open();
      addTearDown(phone2.close);
      await device(phone2).sync();
      await ch.save(TrainingTable.goals, {
        'month': '2026-12-01',
        'arrows': 3000,
      });
      await ch.sync();
      await phone2.applyRemote(owner, const [], await server.lastSeq(owner));
      await phone2.putTablesSeen(owner, 'templates,sessions,blocks,ends');
      expect(await phone2.rows(owner, TrainingTable.goals), isEmpty);

      await device(phone2).sync();
      expect(await phone2.rows(owner, TrainingTable.goals), hasLength(1));
      expect(await phone2.tablesSeen(owner), trainingTablesTag);

      final calls = server.pullCalls;
      await device(phone2).sync();
      expect(server.pullCalls - calls, 1);
    },
  );

  test('push ignores rejections of unknown tables', () async {
    server.extraRejection = (
      table: 'x_future',
      id: 'r1',
      reason: 'training_invalid',
    );
    await ch.save(TrainingTable.sessions, session('s1'));
    final r = await ch.sync();
    expect(r.pushed, 1);
    expect(r.rejected, isEmpty);
    expect(await store.dirty(owner), isEmpty);
  });

  test('rows go out parents first', () async {
    await ch.save(TrainingTable.ends, {'id': 'e1', 'block_id': 'b1'});
    await ch.save(TrainingTable.goals, {'month': '2026-12-01', 'arrows': 3000});
    await ch.save(TrainingTable.blocks, {'id': 'b1', 'session_id': 's1'});
    await ch.save(TrainingTable.sessions, session('s1'));
    await ch.save(TrainingTable.templates, {'id': 't1', 'name': 'x'});
    expect((await store.dirty(owner)).map((r) => r.table), [
      TrainingTable.templates,
      TrainingTable.sessions,
      TrainingTable.blocks,
      TrainingTable.ends,
      TrainingTable.goals,
    ]);
  });

  test('a second phone of the same person receives the training', () async {
    await ch.save(TrainingTable.sessions, session('s1', note: 'ветер'));
    await ch.sync();
    final phone2 = await open();
    addTearDown(phone2.close);
    final r = await device(phone2).sync();
    expect(r.pulled, 1);
    final got = await phone2.row(owner, TrainingTable.sessions, 's1');
    expect(got!.data['note'], 'ветер');
    expect(got.dirty, isFalse);
  });

  test('the newer edit wins across two phones', () async {
    final phone2 = await open();
    addTearDown(phone2.close);
    final ch2 = device(phone2);
    await ch.save(TrainingTable.sessions, session('s1', note: 'first'));
    await ch.sync();
    await ch2.sync();

    // оба правят без связи; второй — позже
    clock.advance(const Duration(minutes: 1));
    await ch.save(TrainingTable.sessions, session('s1', note: 'phone 1'));
    clock.advance(const Duration(minutes: 1));
    await ch2.save(TrainingTable.sessions, session('s1', note: 'phone 2'));
    // второй отправляет первым, первый — потом, со старой правкой
    await ch2.sync();
    await ch.sync();
    await ch2.sync();

    for (final s in [store, phone2]) {
      final r = await s.row(owner, TrainingTable.sessions, 's1');
      expect(r!.data['note'], 'phone 2');
      expect(r.dirty, isFalse);
    }
  });

  test('a deletion reaches the other phone and is not undone', () async {
    final phone2 = await open();
    addTearDown(phone2.close);
    final ch2 = device(phone2);
    await ch.save(TrainingTable.sessions, session('s1'));
    await ch.sync();
    await ch2.sync();

    clock.advance(const Duration(minutes: 1));
    await ch.delete(TrainingTable.sessions, 's1');
    await ch.sync();
    clock.advance(const Duration(minutes: 1));
    // второй телефон, не зная об удалении, правит строку позже
    await ch2.save(TrainingTable.sessions, session('s1', note: 'late'));
    await ch2.sync();

    expect(await phone2.rows(owner, TrainingTable.sessions), isEmpty);
    expect(
      (await phone2.row(owner, TrainingTable.sessions, 's1'))!.deleted,
      isTrue,
    );
    // и локальная правка удалённой строки не «воскрешает» её
    await ch.save(TrainingTable.sessions, session('s1', note: 'again'));
    expect(
      (await store.row(owner, TrainingTable.sessions, 's1'))!.deleted,
      isTrue,
    );
  });

  test('a monthly goal can be removed and set again', () async {
    await ch.save(TrainingTable.goals, {'month': '2026-12-01', 'arrows': 3000});
    clock.advance(const Duration(seconds: 1));
    await ch.delete(TrainingTable.goals, '2026-12-01');
    clock.advance(const Duration(seconds: 1));
    await ch.save(TrainingTable.goals, {'month': '2026-12-01', 'arrows': 2500});
    await ch.sync();
    final g = await store.row(owner, TrainingTable.goals, '2026-12-01');
    expect(g!.deleted, isFalse);
    expect(g.data['arrows'], 2500);
  });

  test(
    'a rejected row is reported, kept, and not sent again until edited',
    () async {
      await ch.save(TrainingTable.sessions, session('ok'));
      await ch.save(TrainingTable.sessions, {
        ...session('bad'),
        'reject': 'training_invalid',
      });
      final r = await ch.sync();
      expect(r.pushed, 1);
      expect(r.rejected, [(TrainingTable.sessions, 'bad', 'training_invalid')]);
      final bad = await store.row(owner, TrainingTable.sessions, 'bad');
      expect(bad!.rejected, 'training_invalid');
      expect(await store.dirty(owner), isEmpty);

      final calls = server.pushCalls;
      await ch.sync();
      expect(server.pushCalls, calls, reason: 'nothing to send');

      await ch.save(TrainingTable.sessions, session('bad'));
      expect(
        (await store.row(owner, TrainingTable.sessions, 'bad'))!.rejected,
        isNull,
      );
      expect((await ch.sync()).pushed, 1);
    },
  );

  test('an edit made while a push was in flight stays unsent', () async {
    final row = await ch.save(TrainingTable.sessions, session('s1'));
    clock.advance(const Duration(seconds: 1));
    await ch.save(TrainingTable.sessions, session('s1', note: 'newer'));
    await store.settle(owner, [row], const {});
    expect((await store.dirty(owner)).single.data['note'], 'newer');
  });

  test('big diaries go in batches and come back in pages', () async {
    for (var i = 0; i < 1203; i++) {
      await ch.save(TrainingTable.ends, {
        'id': 'e${i.toString().padLeft(4, '0')}',
      });
    }
    final r = await ch.sync();
    expect(r.pushed, 1203);
    expect(server.pushCalls, 3);
    final phone2 = await open();
    addTearDown(phone2.close);
    final calls = server.pullCalls;
    expect((await device(phone2).sync()).pulled, 1203);
    expect(server.pullCalls - calls, 3);
  });

  test(
    'offline backs off and does not call the server before the delay',
    () async {
      server.offline = true;
      await ch.sync();
      final calls = server.pushCalls + server.pullCalls;
      final r = await ch.sync();
      expect(r.offline, isTrue);
      expect(ch.notBefore, isNotNull);
      server.offline = false;
      expect(server.pushCalls + server.pullCalls, calls);
      clock.advance(TrainingChannel.maxDelay);
      expect((await ch.sync()).offline, isFalse);
      expect(ch.notBefore, isNull);
    },
  );

  test('an expired session asks for sign-in and keeps the data', () async {
    await ch.save(TrainingTable.sessions, session('s1'));
    server.expired = true;
    final r = await ch.sync();
    expect(r.needsLogin, isTrue);
    expect(await store.dirty(owner), hasLength(1));
  });

  test('the clock offset from the server stamps later edits', () async {
    // сервер спешит на 10 минут относительно телефона
    final serverClock = ManualClock(
      clock.now().add(const Duration(minutes: 10)),
    );
    final s = FakeTrainingServer(serverClock);
    final c = TrainingChannel(
      ownerId: owner,
      store: store,
      transport: s,
      clock: clock,
    );
    await c.sync();
    final r = await c.save(TrainingTable.sessions, session('s1'));
    expect(r.clientUpdatedAt, serverClock.now());
  });

  test('two accounts on one phone do not see each other', () async {
    await ch.save(TrainingTable.sessions, session('s1'));
    final b = device(store, id: other);
    await b.save(TrainingTable.sessions, session('s2'));
    expect(
      (await store.rows(owner, TrainingTable.sessions)).map((r) => r.key),
      ['s1'],
    );
    expect(
      (await store.rows(other, TrainingTable.sessions)).map((r) => r.key),
      ['s2'],
    );
    await store.purgeOwner(other);
    expect(await store.rows(other, TrainingTable.sessions), isEmpty);
    expect(await store.rows(owner, TrainingTable.sessions), hasLength(1));
  });
}
