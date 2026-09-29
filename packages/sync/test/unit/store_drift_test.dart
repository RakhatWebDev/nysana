import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:nysana_sync/nysana_sync.dart';
import 'package:test/test.dart';

import '../support/fake_server.dart';
import '../support/store_contract.dart';

void main() {
  group('memory database', () {
    storeContract(() => DriftStore.open(NativeDatabase.memory()));
  });

  group('file database', () {
    late Directory dir;
    setUp(() async => dir = await Directory.systemTemp.createTemp('sync'));
    tearDown(() => dir.delete(recursive: true));

    storeContract(
      () => DriftStore.open(NativeDatabase(File('${dir.path}/sync.db'))),
      reopen: (old) async {
        await old.close();
        return DriftStore.open(NativeDatabase(File('${dir.path}/sync.db')));
      },
    );
  });

  group('schema upgrade', () {
    late Directory dir;
    setUp(() async => dir = await Directory.systemTemp.createTemp('sync'));
    tearDown(() => dir.delete(recursive: true));

    test('a version 1 database (cursor per tournament) opens, keeps its '
        'queue and meta, and pulls', () async {
      final file = File('${dir.path}/sync.db');
      final v1 = NativeDatabase(file);
      await v1.ensureOpen(const _Version1());
      await v1.runInsert(
        'insert into sync_cursor (tournament_id, body) values (?, ?)',
        ['t', '{"eff_tx":"105","eff_seq":1,"own_seq":1}'],
      );
      await v1.runInsert('insert into local_meta (key, value) values (?, ?)', [
        'current_user',
        '"u1"',
      ]);
      await v1.runInsert(
        'insert into outbox (event_id, client_seq, tournament_id,'
        ' author_user_id, envelope, send_state) values (?, ?, ?, ?, ?, ?)',
        [
          'q1',
          1,
          't',
          'u1',
          '{"event_id":"q1","tournament_id":"t","author_user_id":"u1",'
              '"client_seq":1}',
          'pending',
        ],
      );
      await v1.runUpdate('update client_seq set next = 2', const []);
      await v1.close();

      final store = await DriftStore.open(NativeDatabase(file));
      addTearDown(store.close);
      // Курсор старого вида не переносится: он был общим на турнир (C2);
      // получение начинается сначала, повтор идемпотентен.
      expect(await store.cursor('t', 'u1'), SyncCursor.start);
      expect(await store.meta('current_user'), 'u1');
      expect((await store.outbox()).single.eventId, 'q1');
      expect(await store.nextClientSeq(), 2);

      final server = FakeServer(ManualClock(DateTime.utc(2026, 9, 27, 10)));
      for (var i = 0; i < 3; i++) {
        server.publish(
          (c) => ServerEvent(
            eventId: 'x$i',
            cursor: c,
            type: 'timer.stopped',
            stageId: 's',
            level: 'stage',
            source: 'device',
            authorPersonId: 'p',
            payload: const {},
            effectiveAt: DateTime.utc(2026, 9, 27, 10),
          ),
        );
      }
      final r = await Receiver(store, server).pull('u1', 't');
      expect(r.failed, isFalse);
      expect(r.events, hasLength(3));
      expect(await store.cursor('t', 'u1'), server.feed.last.$1);
      expect(await store.eventsOfStage('t', 's'), hasLength(3));
    });
  });
}

/// Схема версии 1 (до C2): курсор `sync_cursor` по турниру.
final class _Version1 implements QueryExecutorUser {
  const _Version1();

  @override
  int get schemaVersion => 1;

  @override
  Future<void> beforeOpen(
    QueryExecutor executor,
    OpeningDetails details,
  ) async {
    await executor.ensureOpen(this);
    for (final sql in [
      '''create table outbox (
        event_id text primary key,
        client_seq integer not null unique,
        tournament_id text not null,
        author_user_id text not null,
        lease_id text,
        author_person_id text,
        envelope text not null,
        send_state text not null,
        server_status text
      )''',
      'create table sync_cursor (tournament_id text primary key, body text not null)',
      'create table local_meta (key text primary key, value text not null)',
      '''create table client_seq (
        id integer primary key check (id = 1),
        next integer not null
      )''',
      'insert into client_seq (id, next) values (1, 1)',
    ]) {
      await executor.runCustom(sql);
    }
  }
}
