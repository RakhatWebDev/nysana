import 'package:nysana_sync/nysana_sync.dart';
import 'package:test/test.dart';

/// Контрактные тесты [SyncStore] — один набор для всех реализаций (§10).
/// [reopen] закрывает хранилище и открывает его заново на тех же данных.
void storeContract(
  Future<SyncStore> Function() open, {
  Future<SyncStore> Function(SyncStore store)? reopen,
}) {
  late SyncStore store;
  setUp(() async => store = await open());
  tearDown(() => store.close());

  test('the outbox issues client_seq from 1 without gaps', () async {
    expect(await store.nextClientSeq(), 1);
    final a = await store.appendOutbox(envelope('a'));
    final b = await store.appendOutbox(
      envelope('b', lease: 'l1'),
      authorPersonId: 'p1',
    );
    expect([a.clientSeq, b.clientSeq], [1, 2]);
    expect(b.envelope['client_seq'], 2);
    expect(b.leaseId, 'l1');
    expect(b.authorPersonId, 'p1');
    expect(b.sendState, SendState.pending);
    expect(await store.nextClientSeq(), 3);
    expect(await store.outboxEntry('b'), b);
  });

  test('a rejected append does not consume a client_seq', () async {
    await expectLater(
      store.appendOutbox({'event_id': 'x', 'tournament_id': 't'}),
      throwsArgumentError,
    );
    await store.appendOutbox(envelope('a'));
    await expectLater(store.appendOutbox(envelope('a')), throwsStateError);
    expect((await store.appendOutbox(envelope('b'))).clientSeq, 2);
  });

  test('a failed transaction applies nothing', () async {
    await store.appendOutbox(envelope('a'));
    await expectLater(
      store.transaction((tx) async {
        await tx.appendOutbox(envelope('b'));
        await tx.markSent(['a']);
        await tx.putMeta('k', 1);
        throw StateError('crash');
      }),
      throwsStateError,
    );
    expect((await store.outbox()).map((e) => e.eventId), ['a']);
    expect((await store.outboxEntry('a'))!.sendState, SendState.pending);
    expect(await store.meta('k'), isNull);
    expect((await store.appendOutbox(envelope('c'))).clientSeq, 2);
  });

  test('a transaction sees its own writes and commits them together', () async {
    final seqs = await store.transaction((tx) async {
      final a = await tx.appendOutbox(envelope('a'));
      final b = await tx.appendOutbox(envelope('b'));
      expect(await tx.nextClientSeq(), 3);
      expect((await tx.outbox()).length, 2);
      return [a.clientSeq, b.clientSeq];
    });
    expect(seqs, [1, 2]);
    expect((await store.outbox()).length, 2);
  });

  test('concurrent appends get distinct consecutive numbers', () async {
    final entries = await Future.wait([
      for (var i = 0; i < 40; i++) store.appendOutbox(envelope('e$i')),
    ]);
    expect(entries.map((e) => e.clientSeq).toSet(), {
      for (var i = 1; i <= 40; i++) i,
    });
  });

  test(
    'the outbox filters by tournament, author and state, in order',
    () async {
      await store.appendOutbox(envelope('a', author: 'u1'));
      await store.appendOutbox(envelope('b', author: 'u2'));
      await store.appendOutbox(envelope('c', author: 'u1', tournament: 't2'));
      await store.appendOutbox(envelope('d', author: 'u1'));
      await store.markSent(['d']);
      List<String> ids(List<OutboxEntry> l) => [for (final e in l) e.eventId];
      expect(ids(await store.outbox()), ['a', 'b', 'c', 'd']);
      expect(ids(await store.outbox(authorUserId: 'u1')), ['a', 'c', 'd']);
      expect(ids(await store.outbox(tournamentId: 't')), ['a', 'b', 'd']);
      expect(
        ids(await store.outbox(authorUserId: 'u1', state: SendState.pending)),
        ['a', 'c'],
      );
      expect(ids(await store.outbox(limit: 2)), ['a', 'b']);
    },
  );

  test('a status is recorded exactly once', () async {
    await store.appendOutbox(envelope('a'));
    await store.appendOutbox(envelope('b'));
    await store.markSent(['a', 'b', 'missing']);
    const ok = ServerStatus(IngestStatus.accepted);
    const late = ServerStatus(IngestStatus.rejected, reason: 'x');
    expect(await store.ack('a', ok), isTrue);
    expect(await store.ack('a', late), isFalse);
    expect(await store.ack('missing', ok), isFalse);
    final a = (await store.outboxEntry('a'))!;
    expect(a.sendState, SendState.acked);
    expect(a.serverStatus, ok);
    // acked не возвращается в pending и не помечается sent
    await store.markSent(['a']);
    expect(await store.resetSent(), 1);
    expect((await store.outboxEntry('a'))!.sendState, SendState.acked);
    expect((await store.outboxEntry('b'))!.sendState, SendState.pending);
  });

  test('a pending entry can be acked without being marked sent', () async {
    await store.appendOutbox(envelope('a'));
    expect(
      await store.ack('a', const ServerStatus(IngestStatus.accepted)),
      isTrue,
    );
  });

  test('resetSent resets the listed entries only', () async {
    for (final id in ['a', 'b', 'c']) {
      await store.appendOutbox(envelope(id));
    }
    await store.markSent(['a', 'b', 'c']);
    expect(await store.resetSent(['a', 'c', 'missing']), 2);
    expect(
      [for (final e in await store.outbox()) e.sendState],
      [SendState.pending, SendState.sent, SendState.pending],
    );
  });

  test('events and the cursor move together, forward only', () async {
    expect(await store.cursor('t', 'u1'), SyncCursor.start);
    await store.putEvents('t', 'u1', [
      event('e2', const SyncCursor('10', 2, 2)),
      event('e1', const SyncCursor('10', 1, 1)),
      event('x', const SyncCursor('10', 3, 3), stage: 's2'),
    ], const SyncCursor('10', 3, 3));
    await store.putEvents('t2', 'u1', [
      event('y', const SyncCursor('5', 1, 1)),
    ], const SyncCursor('5', 1, 1));
    expect(await store.cursor('t', 'u1'), const SyncCursor('10', 3, 3));
    expect(await store.cursor('t2', 'u1'), const SyncCursor('5', 1, 1));
    expect(
      [for (final e in await store.eventsOfStage('t', 's')) e.eventId],
      ['e1', 'e2'],
    );
    expect(await store.eventsOfStage('t2', 's2'), isEmpty);
    // курсор назад — отказ, ничего не записано
    await expectLater(
      store.putEvents('t', 'u1', [
        event('z', const SyncCursor('9', 1, 1)),
      ], const SyncCursor('9', 1, 1)),
      throwsStateError,
    );
    expect(await store.event('z'), isNull);
    // пустая страница (маркер) двигает только курсор
    await store.putEvents('t', 'u1', const [], const SyncCursor('11', 1, 1));
    expect(await store.cursor('t', 'u1'), const SyncCursor('11', 1, 1));
    // событие, пришедшее снова (карантин принят), заменяется
    final again = event('e1', const SyncCursor('12', 1, 1));
    await store.putEvents('t', 'u1', [again], const SyncCursor('12', 1, 1));
    expect(await store.event('e1'), again);
    expect(
      [for (final e in await store.eventsOfStage('t', 's')) e.eventId],
      ['e2', 'e1'],
    );
  });

  test('the cursor is kept per (tournament, user), not shared (C2)', () async {
    // Разная область видимости разных пользователей (§4, C2): один
    // курсор на турнир скрыл бы от одного автора события, мимо которых
    // уже прошёл курсор другого. Курсор — сам по себе, независимо от
    // набора событий (общий для устройства local_events — не в этом
    // раунде правок).
    await store.putEvents('t', 'u1', [
      event('e1', const SyncCursor('10', 1, 1)),
    ], const SyncCursor('10', 1, 1));
    expect(await store.cursor('t', 'u1'), const SyncCursor('10', 1, 1));
    expect(
      await store.cursor('t', 'u2'),
      SyncCursor.start,
      reason: 'u1 pulling first must not move u2\'s own cursor',
    );
    await store.putEvents('t', 'u2', [
      event('e2', const SyncCursor('5', 1, 1)),
    ], const SyncCursor('5', 1, 1));
    expect(await store.cursor('t', 'u2'), const SyncCursor('5', 1, 1));
    expect(
      await store.cursor('t', 'u1'),
      const SyncCursor('10', 1, 1),
      reason: 'u2 pulling afterwards must not move u1\'s own cursor',
    );
  });

  test('resetCursor rewinds one user in one tournament only', () async {
    await store.putEvents('t', 'u1', [
      event('e1', const SyncCursor('10', 1, 1)),
    ], const SyncCursor('10', 1, 1));
    await store.putEvents('t', 'u2', const [], const SyncCursor('10', 1, 1));
    await store.putEvents('t2', 'u1', const [], const SyncCursor('7', 1, 1));
    await store.resetCursor('t', 'u1');
    expect(await store.cursor('t', 'u1'), SyncCursor.start);
    expect(await store.cursor('t', 'u2'), const SyncCursor('10', 1, 1));
    expect(await store.cursor('t2', 'u1'), const SyncCursor('7', 1, 1));
    // события остаются; повторное получение той же страницы — не ошибка
    expect(await store.event('e1'), isNotNull);
    await store.putEvents('t', 'u1', [
      event('e1', const SyncCursor('10', 1, 1)),
    ], const SyncCursor('10', 1, 1));
    expect(await store.cursor('t', 'u1'), const SyncCursor('10', 1, 1));
  });

  test('scope, meta and sessions', () async {
    expect(await store.scope('t'), isNull);
    await store.putScope('t', {
      'stage': {
        'id': 's',
        'targets': [1, 2],
      },
    });
    expect(await store.scope('t'), {
      'stage': {
        'id': 's',
        'targets': [1, 2],
      },
    });
    await store.putMeta('device', {'id': 'd', 'n': 1.5});
    await store.putMeta('flag', true);
    expect(await store.meta('device'), {'id': 'd', 'n': 1.5});
    await store.putMeta('flag', null);
    expect(await store.meta('flag'), isNull);

    final t0 = DateTime.utc(2026, 9, 27, 10);
    await store.putSession(
      SavedSession(userId: 'u2', savedAt: t0.add(const Duration(minutes: 1))),
    );
    await store.putSession(SavedSession(userId: 'u1', savedAt: t0));
    expect([for (final s in await store.sessions()) s.userId], ['u1', 'u2']);
    await store.removeSession('u1');
    expect([for (final s in await store.sessions()) s.userId], ['u2']);
  });

  test(
    'stored values cannot be changed through what the store returns',
    () async {
      final env = envelope('a');
      await store.appendOutbox(env);
      env['type'] = 'changed';
      final a = (await store.outboxEntry('a'))!;
      expect(a.envelope['type'], 'timer.stopped');
      expect(() => a.envelope['type'] = 'x', throwsUnsupportedError);
      await store.putScope('t', {
        'k': <Object?>[1],
      });
      final scope = (await store.scope('t'))!;
      expect(
        () => (scope['k']! as List<Object?>).add(2),
        throwsUnsupportedError,
      );
    },
  );

  test('purging an author keeps the others and the counter', () async {
    await store.appendOutbox(envelope('a', author: 'u1'));
    await store.appendOutbox(envelope('b', author: 'u2'));
    final t = DateTime.utc(2026);
    await store.putSession(SavedSession(userId: 'u1', savedAt: t));
    await store.putSession(SavedSession(userId: 'u2', savedAt: t));
    await store.purgeAuthor('u1');
    expect([for (final e in await store.outbox()) e.eventId], ['b']);
    expect([for (final s in await store.sessions()) s.userId], ['u2']);
    expect(await store.nextClientSeq(), 3);
  });

  test('wipe erases everything', () async {
    await store.appendOutbox(envelope('a'));
    await store.putEvents('t', 'u1', [
      event('e', const SyncCursor('1', 1, 1)),
    ], const SyncCursor('1', 1, 1));
    await store.putScope('t', const {});
    await store.putMeta('k', 1);
    await store.putSession(
      SavedSession(userId: 'u', savedAt: DateTime.utc(2026)),
    );
    await store.wipe();
    expect(await store.outbox(), isEmpty);
    expect(await store.nextClientSeq(), 1);
    expect(await store.event('e'), isNull);
    expect(await store.cursor('t', 'u1'), SyncCursor.start);
    expect(await store.scope('t'), isNull);
    expect(await store.meta('k'), isNull);
    expect(await store.sessions(), isEmpty);
  });

  if (reopen != null) {
    test('everything survives a reopen', () async {
      await store.appendOutbox(envelope('a'), authorPersonId: 'p1');
      await store.appendOutbox(envelope('b'));
      await store.markSent(['a', 'b']);
      await store.ack(
        'b',
        const ServerStatus(
          IngestStatus.quarantined,
          reason: 'lease_expired',
          duplicate: true,
        ),
      );
      final e = event('e', const SyncCursor('7', 1, 2));
      await store.putEvents('t', 'u1', [e], const SyncCursor('7', 1, 2));
      await store.putScope('t', const {'a': 1});
      await store.putMeta('k', 'v');
      final session = SavedSession(userId: 'u', savedAt: DateTime.utc(2026));
      await store.putSession(session);
      final before = await store.outbox();

      store = await reopen(store);
      expect(await store.outbox(), before);
      expect((await store.outboxEntry('a'))!.sendState, SendState.sent);
      expect(await store.nextClientSeq(), 3);
      expect(await store.event('e'), e);
      expect(await store.cursor('t', 'u1'), const SyncCursor('7', 1, 2));
      expect(await store.scope('t'), const {'a': 1});
      expect(await store.meta('k'), 'v');
      expect(await store.sessions(), [session]);
      expect(await store.resetSent(), 1);
      expect((await store.appendOutbox(envelope('c'))).clientSeq, 3);
    });
  }
}

Map<String, Object?> envelope(
  String id, {
  String author = 'u1',
  String tournament = 't',
  String? lease,
}) => {
  'event_id': id,
  'tournament_id': tournament,
  'stage_id': 's',
  'author_user_id': author,
  'lease_id': lease,
  'type': 'timer.stopped',
  'payload': <String, Object?>{},
};

ServerEvent event(String id, SyncCursor cursor, {String stage = 's'}) =>
    ServerEvent(
      eventId: id,
      cursor: cursor,
      type: 'timer.stopped',
      stageId: stage,
      level: 'stage',
      source: 'device',
      authorPersonId: 'p',
      payload: const {},
      effectiveAt: DateTime.utc(2026, 9, 27, 10),
    );
