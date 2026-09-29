import 'dart:async';

import 'model.dart';
import 'store.dart';

/// Имитация падения процесса внутри транзакции (см. [MemoryStore.faults]).
final class SimulatedCrash implements Exception {
  const SimulatedCrash(this.op);
  final String op;
  @override
  String toString() => 'SimulatedCrash($op)';
}

/// [SyncStore] в памяти — для модульных и хаос-тестов. Транзакция работает на
/// копии состояния и подменяет его только при успехе. Состояние переживает
/// «перезапуск» движка: новый движок получает тот же объект хранилища.
final class MemoryStore implements SyncStore {
  _State _state = _State();
  Future<void> _tail = Future.value();

  /// Вызывается перед каждой операцией записи с её именем; `true` — операция
  /// падает с [SimulatedCrash], а транзакция откатывается.
  bool Function(String op)? faults;

  @override
  Future<T> transaction<T>(Future<T> Function(SyncWriter tx) body) {
    final result = Completer<T>();
    _tail = _tail.then((_) async {
      final work = _Tx(_state.copy(), faults);
      try {
        final value = await body(work);
        work.closed = true;
        _state = work.state;
        result.complete(value);
      } catch (e, s) {
        work.closed = true;
        result.completeError(e, s);
      }
    });
    return result.future;
  }

  Future<T> _read<T>(T Function(_State s) f) =>
      transaction((_) async => f(_state));

  @override
  Future<void> close() => _tail;

  @override
  Future<List<OutboxEntry>> outbox({
    String? tournamentId,
    String? authorUserId,
    SendState? state,
    int? limit,
  }) => _read((s) => s.outboxWhere(tournamentId, authorUserId, state, limit));

  @override
  Future<OutboxEntry?> outboxEntry(String eventId) =>
      _read((s) => s.outbox[eventId]);

  @override
  Future<int> nextClientSeq() => _read((s) => s.nextClientSeq);

  @override
  Future<SyncCursor> cursor(String tournamentId, String userId) =>
      _read((s) => s.cursors[(tournamentId, userId)] ?? SyncCursor.start);

  @override
  Future<List<ServerEvent>> eventsOfStage(
    String tournamentId,
    String stageId,
  ) => _read((s) => s.eventsOfStage(tournamentId, stageId));

  @override
  Future<ServerEvent?> event(String eventId) =>
      _read((s) => s.events[eventId]?.event);

  @override
  Future<Map<String, Object?>?> scope(String tournamentId) =>
      _read((s) => s.scopes[tournamentId]);

  @override
  Future<Object?> meta(String key) => _read((s) => s.meta[key]);

  @override
  Future<List<SavedSession>> sessions() => _read((s) => s.sessionList());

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
  Future<void> putScope(String tournamentId, Map<String, Object?> scope) =>
      transaction((tx) => tx.putScope(tournamentId, scope));

  @override
  Future<void> resetCursor(String tournamentId, String userId) =>
      transaction((tx) => tx.resetCursor(tournamentId, userId));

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

final class _StoredEvent {
  _StoredEvent(this.tournamentId, this.event);
  final String tournamentId;
  final ServerEvent event;
}

final class _State {
  int nextClientSeq = 1;
  Map<String, OutboxEntry> outbox = {};
  Map<String, _StoredEvent> events = {};
  // Ключ — (турнир, пользователь): курсор per user, не только per
  // tournament (C2) — видимость events_since зависит от области автора.
  Map<(String, String), SyncCursor> cursors = {};
  Map<String, Map<String, Object?>> scopes = {};
  Map<String, Object?> meta = {};
  Map<String, SavedSession> sessions = {};

  // Значения неизменяемые, копируются только словари.
  _State copy() => _State()
    ..nextClientSeq = nextClientSeq
    ..outbox = {...outbox}
    ..events = {...events}
    ..cursors = {...cursors}
    ..scopes = {...scopes}
    ..meta = {...meta}
    ..sessions = {...sessions};

  List<OutboxEntry> outboxWhere(
    String? tournamentId,
    String? authorUserId,
    SendState? state,
    int? limit,
  ) {
    final list =
        outbox.values
            .where(
              (e) =>
                  (tournamentId == null || e.tournamentId == tournamentId) &&
                  (authorUserId == null || e.authorUserId == authorUserId) &&
                  (state == null || e.sendState == state),
            )
            .toList()
          ..sort((a, b) => a.clientSeq.compareTo(b.clientSeq));
    return limit == null || list.length <= limit
        ? list
        : list.sublist(0, limit);
  }

  List<ServerEvent> eventsOfStage(String tournamentId, String stageId) =>
      [
        for (final s in events.values)
          if (s.tournamentId == tournamentId && s.event.stageId == stageId)
            s.event,
      ]..sort((a, b) {
        final c = a.cursor.compareTo(b.cursor);
        return c != 0 ? c : a.eventId.compareTo(b.eventId);
      });

  List<SavedSession> sessionList() => sessions.values.toList()
    ..sort((a, b) {
      final c = a.savedAt.compareTo(b.savedAt);
      return c != 0 ? c : a.userId.compareTo(b.userId);
    });
}

final class _Tx implements SyncWriter {
  _Tx(this.state, this.faults);

  final _State state;
  final bool Function(String op)? faults;
  bool closed = false;

  void _write(String op) {
    if (closed) throw StateError('transaction is closed');
    if (faults?.call(op) ?? false) throw SimulatedCrash(op);
  }

  @override
  Future<List<OutboxEntry>> outbox({
    String? tournamentId,
    String? authorUserId,
    SendState? state,
    int? limit,
  }) async => this.state.outboxWhere(tournamentId, authorUserId, state, limit);

  @override
  Future<OutboxEntry?> outboxEntry(String eventId) async =>
      state.outbox[eventId];

  @override
  Future<int> nextClientSeq() async => state.nextClientSeq;

  @override
  Future<SyncCursor> cursor(String tournamentId, String userId) async =>
      state.cursors[(tournamentId, userId)] ?? SyncCursor.start;

  @override
  Future<List<ServerEvent>> eventsOfStage(
    String tournamentId,
    String stageId,
  ) async => state.eventsOfStage(tournamentId, stageId);

  @override
  Future<ServerEvent?> event(String eventId) async =>
      state.events[eventId]?.event;

  @override
  Future<Map<String, Object?>?> scope(String tournamentId) async =>
      state.scopes[tournamentId];

  @override
  Future<Object?> meta(String key) async => state.meta[key];

  @override
  Future<List<SavedSession>> sessions() async => state.sessionList();

  @override
  Future<OutboxEntry> appendOutbox(
    Map<String, Object?> envelope, {
    String? authorPersonId,
  }) async {
    _write('appendOutbox');
    final entry = OutboxEntry.forEnvelope(
      envelope,
      state.nextClientSeq,
      authorPersonId: authorPersonId,
    );
    if (state.outbox.containsKey(entry.eventId)) {
      throw StateError('event ${entry.eventId} is already in the outbox');
    }
    state.outbox[entry.eventId] = entry;
    _write('appendOutbox.seq');
    state.nextClientSeq++;
    return entry;
  }

  @override
  Future<void> markSent(Iterable<String> eventIds) async {
    _write('markSent');
    for (final id in eventIds) {
      final e = state.outbox[id];
      if (e != null && e.sendState == SendState.pending) {
        state.outbox[id] = e.copyWith(sendState: SendState.sent);
      }
    }
  }

  @override
  Future<bool> ack(String eventId, ServerStatus status) async {
    _write('ack');
    final e = state.outbox[eventId];
    if (e == null || e.sendState == SendState.acked) return false;
    state.outbox[eventId] = e.copyWith(
      sendState: SendState.acked,
      serverStatus: status,
    );
    return true;
  }

  @override
  Future<int> resetSent([Iterable<String>? eventIds]) async {
    _write('resetSent');
    final ids = eventIds ?? state.outbox.keys.toList();
    var n = 0;
    for (final id in ids) {
      final e = state.outbox[id];
      if (e != null && e.sendState == SendState.sent) {
        state.outbox[id] = e.copyWith(sendState: SendState.pending);
        n++;
      }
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
    _write('putEvents');
    final key = (tournamentId, userId);
    final current = state.cursors[key] ?? SyncCursor.start;
    if (current > cursor) {
      throw StateError('cursor moves back: $current → $cursor');
    }
    for (final e in events) {
      state.events[e.eventId] = _StoredEvent(tournamentId, e);
    }
    _write('putEvents.cursor');
    state.cursors[key] = cursor;
  }

  @override
  Future<void> resetCursor(String tournamentId, String userId) async {
    _write('resetCursor');
    state.cursors.remove((tournamentId, userId));
  }

  @override
  Future<void> putScope(String tournamentId, Map<String, Object?> scope) async {
    _write('putScope');
    state.scopes[tournamentId] = frozenJson(scope)! as Map<String, Object?>;
  }

  @override
  Future<void> putMeta(String key, Object? value) async {
    _write('putMeta');
    if (value == null) {
      state.meta.remove(key);
    } else {
      state.meta[key] = frozenJson(value);
    }
  }

  @override
  Future<void> putSession(SavedSession session) async {
    _write('putSession');
    state.sessions[session.userId] = session;
  }

  @override
  Future<void> removeSession(String userId) async {
    _write('removeSession');
    state.sessions.remove(userId);
  }

  @override
  Future<void> purgeAuthor(String authorUserId) async {
    _write('purgeAuthor');
    state.outbox.removeWhere((_, e) => e.authorUserId == authorUserId);
    state.sessions.remove(authorUserId);
  }

  @override
  Future<void> wipe() async {
    _write('wipe');
    final fresh = _State();
    state
      ..nextClientSeq = fresh.nextClientSeq
      ..outbox = fresh.outbox
      ..events = fresh.events
      ..cursors = fresh.cursors
      ..scopes = fresh.scopes
      ..meta = fresh.meta
      ..sessions = fresh.sessions;
  }
}
