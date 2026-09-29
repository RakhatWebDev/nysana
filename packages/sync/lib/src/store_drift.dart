import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart';

import 'model.dart';
import 'store.dart';

/// [SyncStore] на SQLite через `drift` (§2 `store_drift`). Без кодогенерации:
/// сырой SQL на [QueryExecutor]. Соединение даёт приложение — в том числе
/// зашифрованное (`sqlcipher`); ключ базы хранит приложение, не пакет.
final class DriftStore implements SyncStore {
  DriftStore._(this._db);

  /// Открывает хранилище на [executor] и создаёт схему, если её нет.
  static Future<DriftStore> open(QueryExecutor executor) async {
    final store = DriftStore._(executor);
    await executor.ensureOpen(_schema);
    return store;
  }

  final QueryExecutor _db;
  Future<void> _tail = Future.value();

  @override
  Future<T> transaction<T>(Future<T> Function(SyncWriter tx) body) {
    final result = Completer<T>();
    _tail = _tail.then((_) async {
      final tx = _db.beginTransaction();
      final writer = _SqlWriter(tx);
      try {
        await tx.ensureOpen(_schema);
        final value = await body(writer);
        writer.closed = true;
        await tx.send();
        result.complete(value);
      } catch (e, s) {
        writer.closed = true;
        try {
          await tx.rollback();
        } catch (_) {
          // Откат не удался — транзакция и так не зафиксирована; наружу идёт
          // исходная ошибка.
        }
        result.completeError(e, s);
      }
    });
    return result.future;
  }

  @override
  Future<void> close() async {
    await _tail;
    await _db.close();
  }

  @override
  Future<List<OutboxEntry>> outbox({
    String? tournamentId,
    String? authorUserId,
    SendState? state,
    int? limit,
  }) => transaction(
    (tx) => tx.outbox(
      tournamentId: tournamentId,
      authorUserId: authorUserId,
      state: state,
      limit: limit,
    ),
  );

  @override
  Future<OutboxEntry?> outboxEntry(String eventId) =>
      transaction((tx) => tx.outboxEntry(eventId));

  @override
  Future<int> nextClientSeq() => transaction((tx) => tx.nextClientSeq());

  @override
  Future<SyncCursor> cursor(String tournamentId, String userId) =>
      transaction((tx) => tx.cursor(tournamentId, userId));

  @override
  Future<List<ServerEvent>> eventsOfStage(
    String tournamentId,
    String stageId,
  ) => transaction((tx) => tx.eventsOfStage(tournamentId, stageId));

  @override
  Future<ServerEvent?> event(String eventId) =>
      transaction((tx) => tx.event(eventId));

  @override
  Future<Map<String, Object?>?> scope(String tournamentId) =>
      transaction((tx) => tx.scope(tournamentId));

  @override
  Future<Object?> meta(String key) => transaction((tx) => tx.meta(key));

  @override
  Future<List<SavedSession>> sessions() => transaction((tx) => tx.sessions());

  @override
  Future<OutboxEntry> appendOutbox(
    Map<String, Object?> envelope, {
    String? authorPersonId,
  }) => transaction(
    (tx) => tx.appendOutbox(envelope, authorPersonId: authorPersonId),
  );

  @override
  Future<void> markSent(Iterable<String> eventIds) =>
      transaction((tx) => tx.markSent(eventIds));

  @override
  Future<bool> ack(String eventId, ServerStatus status) =>
      transaction((tx) => tx.ack(eventId, status));

  @override
  Future<int> resetSent([Iterable<String>? eventIds]) =>
      transaction((tx) => tx.resetSent(eventIds));

  @override
  Future<void> putEvents(
    String tournamentId,
    String userId,
    List<ServerEvent> events,
    SyncCursor cursor,
  ) => transaction((tx) => tx.putEvents(tournamentId, userId, events, cursor));

  @override
  Future<void> resetCursor(String tournamentId, String userId) =>
      transaction((tx) => tx.resetCursor(tournamentId, userId));

  @override
  Future<void> putScope(String tournamentId, Map<String, Object?> scope) =>
      transaction((tx) => tx.putScope(tournamentId, scope));

  @override
  Future<void> putMeta(String key, Object? value) =>
      transaction((tx) => tx.putMeta(key, value));

  @override
  Future<void> putSession(SavedSession session) =>
      transaction((tx) => tx.putSession(session));

  @override
  Future<void> removeSession(String userId) =>
      transaction((tx) => tx.removeSession(userId));

  @override
  Future<void> purgeAuthor(String authorUserId) =>
      transaction((tx) => tx.purgeAuthor(authorUserId));

  @override
  Future<void> wipe() => transaction((tx) => tx.wipe());
}

const _tables = [
  // client_seq уникален: повтор номера — ошибка хранилища, не тихая запись.
  '''create table if not exists outbox (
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
  'create index if not exists outbox_author on outbox (author_user_id, client_seq)',
  // eff_tx — xid8 десятичной строкой (шире int64 SQLite): порядок — по
  // длине, затем по строке.
  '''create table if not exists local_events (
    event_id text primary key,
    tournament_id text not null,
    stage_id text not null,
    eff_tx text not null,
    eff_seq integer not null,
    own_seq integer not null,
    body text not null
  )''',
  'create index if not exists local_events_stage on local_events (tournament_id, stage_id)',
  // Курсор — по (турнир, пользователь), не по турниру одному (C2):
  // видимость events_since зависит от области автора запроса, общий курсор
  // скрыл бы от одного автора события, мимо которых уже пробежал курсор
  // другого.
  '''create table if not exists sync_cursor (
    tournament_id text not null,
    user_id text not null,
    body text not null,
    primary key (tournament_id, user_id)
  )''',
  'create table if not exists local_scope (tournament_id text primary key, body text not null)',
  'create table if not exists local_meta (key text primary key, value text not null)',
  '''create table if not exists saved_session (
    user_id text primary key,
    saved_at text not null,
    body text not null
  )''',
  '''create table if not exists client_seq (
    id integer primary key check (id = 1),
    next integer not null
  )''',
  'insert or ignore into client_seq (id, next) values (1, 1)',
];

const _schema = _Schema();

final class _Schema implements QueryExecutorUser {
  const _Schema();

  /// 1 — курсор `sync_cursor` по турниру; 2 — по (турнир, пользователь), C2.
  @override
  int get schemaVersion => 2;

  @override
  Future<void> beforeOpen(
    QueryExecutor executor,
    OpeningDetails details,
  ) async {
    // Исполнитель «до открытия» требует ensureOpen, как у GeneratedDatabase.
    await executor.ensureOpen(this);
    final before = details.versionBefore;
    if (before != null && before < 2) {
      // Курсор версии 1 был общим на турнир и мог уже пробежать мимо
      // событий чужой области (C2): не переносится, получение начинается
      // сначала — повтор идемпотентен (`local_events` по `event_id`).
      await executor.runCustom('drop table if exists sync_cursor');
    }
    for (final sql in _tables) {
      await executor.runCustom(sql);
    }
  }
}

final class _SqlWriter implements SyncWriter {
  _SqlWriter(this._e);

  final QueryExecutor _e;
  bool closed = false;

  QueryExecutor get e {
    if (closed) throw StateError('transaction is closed');
    return _e;
  }

  static String _json(Object? v) => jsonEncode(v);
  static Map<String, Object?> _map(Object? text) =>
      (jsonDecode(text! as String) as Map).cast<String, Object?>();

  static OutboxEntry _entry(Map<String, Object?> r) => OutboxEntry(
    eventId: r['event_id']! as String,
    clientSeq: r['client_seq']! as int,
    tournamentId: r['tournament_id']! as String,
    authorUserId: r['author_user_id']! as String,
    leaseId: r['lease_id'] as String?,
    authorPersonId: r['author_person_id'] as String?,
    envelope: frozenJson(_map(r['envelope']))! as Map<String, Object?>,
    sendState: SendState.values.byName(r['send_state']! as String),
    serverStatus: r['server_status'] == null
        ? null
        : ServerStatus.fromJson(_map(r['server_status'])),
  );

  @override
  Future<List<OutboxEntry>> outbox({
    String? tournamentId,
    String? authorUserId,
    SendState? state,
    int? limit,
  }) async {
    final where = <String>[];
    final args = <Object?>[];
    if (tournamentId != null) {
      where.add('tournament_id = ?');
      args.add(tournamentId);
    }
    if (authorUserId != null) {
      where.add('author_user_id = ?');
      args.add(authorUserId);
    }
    if (state != null) {
      where.add('send_state = ?');
      args.add(state.name);
    }
    if (limit != null) args.add(limit);
    final rows = await e.runSelect(
      'select * from outbox'
      '${where.isEmpty ? '' : ' where ${where.join(' and ')}'}'
      ' order by client_seq${limit == null ? '' : ' limit ?'}',
      args,
    );
    return [for (final r in rows) _entry(r)];
  }

  @override
  Future<OutboxEntry?> outboxEntry(String eventId) async {
    final rows = await e.runSelect('select * from outbox where event_id = ?', [
      eventId,
    ]);
    return rows.isEmpty ? null : _entry(rows.single);
  }

  @override
  Future<int> nextClientSeq() async =>
      (await e.runSelect(
            'select next from client_seq',
            const [],
          )).single['next']!
          as int;

  @override
  Future<SyncCursor> cursor(String tournamentId, String userId) async {
    final rows = await e.runSelect(
      'select body from sync_cursor where tournament_id = ? and user_id = ?',
      [tournamentId, userId],
    );
    return rows.isEmpty
        ? SyncCursor.start
        : SyncCursor.fromJson(_map(rows.single['body']));
  }

  @override
  Future<List<ServerEvent>> eventsOfStage(
    String tournamentId,
    String stageId,
  ) async {
    final rows = await e.runSelect(
      'select body from local_events where tournament_id = ? and stage_id = ?'
      ' order by length(eff_tx), eff_tx, eff_seq, own_seq, event_id',
      [tournamentId, stageId],
    );
    return [for (final r in rows) ServerEvent.fromJson(_map(r['body']))];
  }

  @override
  Future<ServerEvent?> event(String eventId) async {
    final rows = await e.runSelect(
      'select body from local_events where event_id = ?',
      [eventId],
    );
    return rows.isEmpty
        ? null
        : ServerEvent.fromJson(_map(rows.single['body']));
  }

  @override
  Future<Map<String, Object?>?> scope(String tournamentId) async {
    final rows = await e.runSelect(
      'select body from local_scope where tournament_id = ?',
      [tournamentId],
    );
    return rows.isEmpty
        ? null
        : frozenJson(_map(rows.single['body']))! as Map<String, Object?>;
  }

  @override
  Future<Object?> meta(String key) async {
    final rows = await e.runSelect(
      'select value from local_meta where key = ?',
      [key],
    );
    return rows.isEmpty
        ? null
        : frozenJson(jsonDecode(rows.single['value']! as String));
  }

  @override
  Future<List<SavedSession>> sessions() async {
    final rows = await e.runSelect(
      'select body from saved_session order by saved_at, user_id',
      const [],
    );
    return [for (final r in rows) SavedSession.fromJson(_map(r['body']))];
  }

  @override
  Future<OutboxEntry> appendOutbox(
    Map<String, Object?> envelope, {
    String? authorPersonId,
  }) async {
    final seq = await nextClientSeq();
    final entry = OutboxEntry.forEnvelope(
      envelope,
      seq,
      authorPersonId: authorPersonId,
    );
    if (await outboxEntry(entry.eventId) != null) {
      throw StateError('event ${entry.eventId} is already in the outbox');
    }
    await e.runInsert(
      'insert into outbox (event_id, client_seq, tournament_id, author_user_id,'
      ' lease_id, author_person_id, envelope, send_state)'
      ' values (?, ?, ?, ?, ?, ?, ?, ?)',
      [
        entry.eventId,
        entry.clientSeq,
        entry.tournamentId,
        entry.authorUserId,
        entry.leaseId,
        entry.authorPersonId,
        _json(entry.envelope),
        entry.sendState.name,
      ],
    );
    await e.runUpdate('update client_seq set next = next + 1', const []);
    return entry;
  }

  @override
  Future<void> markSent(Iterable<String> eventIds) async {
    for (final id in eventIds) {
      await e.runUpdate(
        "update outbox set send_state = 'sent'"
        " where event_id = ? and send_state = 'pending'",
        [id],
      );
    }
  }

  @override
  Future<bool> ack(String eventId, ServerStatus status) async {
    final n = await e.runUpdate(
      "update outbox set send_state = 'acked', server_status = ?"
      " where event_id = ? and send_state <> 'acked'",
      [_json(status.toJson()), eventId],
    );
    return n == 1;
  }

  @override
  Future<int> resetSent([Iterable<String>? eventIds]) async {
    const sql =
        "update outbox set send_state = 'pending' where send_state = 'sent'";
    if (eventIds == null) return e.runUpdate(sql, const []);
    var n = 0;
    for (final id in eventIds) {
      n += await e.runUpdate('$sql and event_id = ?', [id]);
    }
    return n;
  }

  @override
  Future<void> putEvents(
    String tournamentId,
    String userId,
    List<ServerEvent> events,
    SyncCursor cursor,
  ) async {
    final current = await this.cursor(tournamentId, userId);
    if (current > cursor) {
      throw StateError('cursor moves back: $current → $cursor');
    }
    for (final ev in events) {
      await e.runInsert(
        'insert or replace into local_events (event_id, tournament_id, stage_id,'
        ' eff_tx, eff_seq, own_seq, body) values (?, ?, ?, ?, ?, ?, ?)',
        [
          ev.eventId,
          tournamentId,
          ev.stageId,
          ev.cursor.effTx,
          ev.cursor.effSeq,
          ev.cursor.ownSeq,
          _json(ev.toJson()),
        ],
      );
    }
    await e.runInsert(
      'insert or replace into sync_cursor (tournament_id, user_id, body)'
      ' values (?, ?, ?)',
      [tournamentId, userId, _json(cursor.toJson())],
    );
  }

  @override
  Future<void> resetCursor(String tournamentId, String userId) => e.runDelete(
    'delete from sync_cursor where tournament_id = ? and user_id = ?',
    [tournamentId, userId],
  );

  @override
  Future<void> putScope(
    String tournamentId,
    Map<String, Object?> scope,
  ) => e.runInsert(
    'insert or replace into local_scope (tournament_id, body) values (?, ?)',
    [tournamentId, _json(scope)],
  );

  @override
  Future<void> putMeta(String key, Object? value) async {
    if (value == null) {
      await e.runDelete('delete from local_meta where key = ?', [key]);
    } else {
      await e.runInsert(
        'insert or replace into local_meta (key, value) values (?, ?)',
        [key, _json(value)],
      );
    }
  }

  @override
  Future<void> putSession(SavedSession session) => e.runInsert(
    'insert or replace into saved_session (user_id, saved_at, body)'
    ' values (?, ?, ?)',
    [
      session.userId,
      session.savedAt.toUtc().toIso8601String(),
      _json(session.toJson()),
    ],
  );

  @override
  Future<void> removeSession(String userId) =>
      e.runDelete('delete from saved_session where user_id = ?', [userId]);

  @override
  Future<void> purgeAuthor(String authorUserId) async {
    await e.runDelete('delete from outbox where author_user_id = ?', [
      authorUserId,
    ]);
    await e.runDelete('delete from saved_session where user_id = ?', [
      authorUserId,
    ]);
  }

  @override
  Future<void> wipe() async {
    for (final table in [
      'outbox',
      'local_events',
      'sync_cursor',
      'local_scope',
      'local_meta',
      'saved_session',
    ]) {
      await e.runDelete('delete from $table', const []);
    }
    await e.runUpdate('update client_seq set next = 1', const []);
  }
}
