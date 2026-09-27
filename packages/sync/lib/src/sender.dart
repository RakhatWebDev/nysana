import 'dart:math';

import 'clock.dart';
import 'model.dart';
import 'store.dart';
import 'transport.dart';

/// Итог одного [Sender.flush] — для движка и экрана (§3, §6, §9).
final class FlushReport {
  /// Записи, получившие серверный статус в этом проходе.
  final List<OutboxEntry> acked = [];

  /// Авторы, чья сессия истекла и не обновилась: нужен их вход (§5).
  final Set<String> needsLogin = {};

  /// Авторы с ответами `not_authorized`/`out_of_scope`: права изменились (§6).
  final Set<String> permissionsChanged = {};

  /// Авторы, чьё событие ушло в карантин с причиной `device_revoked` (§6).
  final Set<String> deviceRevoked = {};

  /// Время сервера из последнего ответа (§7 п. 3).
  DateTime? serverNow;

  /// Сеть или сервер недоступны, либо сервер попросил повторить.
  bool failed = false;
}

/// Отправка очереди (§3 п. 2–4): пачки до 100 по `client_seq` от имени
/// каждого автора, разбор ответа по каждому событию, задержка повторов.
final class Sender {
  Sender(this._store, this._transport, this._clock);

  static const batchSize = 100;
  static const minDelay = Duration(milliseconds: 500);
  static const maxDelay = Duration(seconds: 30);

  final SyncStore _store;
  final SyncTransport _transport;
  final Clock _clock;

  int _failures = 0;
  DateTime? _notBefore;

  /// Раньше этого времени [flush] не отправляет (задержка повтора).
  DateTime? get notBefore => _notBefore;

  /// Отправляет всё `pending` (или только очередь [authors]). Не бросает:
  /// сбои — в отчёте и в задержке следующей попытки.
  Future<FlushReport> flush({Set<String>? authors}) async {
    final report = FlushReport();
    final wait = _notBefore;
    if (wait != null && _clock.now().isBefore(wait)) {
      report.failed = true;
      return report;
    }
    Duration? retryAfter;
    var failed = false;
    final done = <String>{};
    while (true) {
      final next = await _nextAuthor(authors, done);
      if (next == null) break;
      // Один заход на автора: после сбоя, повтора или истёкшей сессии его
      // очередь ждёт следующего прохода.
      done.add(next);
      final outcome = await _flushAuthor(next, report);
      if (outcome.failed) {
        failed = true;
        final r = outcome.retryAfter;
        if (r != null && (retryAfter == null || r > retryAfter)) retryAfter = r;
      }
    }
    report.failed = failed;
    if (failed) {
      final backoff = minDelay * pow(2, _failures).toInt();
      _failures++;
      var delay = retryAfter ?? backoff;
      if (delay > maxDelay) delay = maxDelay;
      _notBefore = _clock.now().add(delay);
    } else {
      _failures = 0;
      _notBefore = null;
    }
    return report;
  }

  /// Автор первой по `client_seq` записи `pending`, ещё не отправлявший в
  /// этом проходе.
  Future<String?> _nextAuthor(Set<String>? authors, Set<String> done) async {
    for (final e in await _store.outbox(state: SendState.pending)) {
      if (done.contains(e.authorUserId)) continue;
      if (authors != null && !authors.contains(e.authorUserId)) continue;
      return e.authorUserId;
    }
    return null;
  }

  Future<({bool failed, Duration? retryAfter})> _flushAuthor(
    String author,
    FlushReport report,
  ) async {
    var refreshed = false;
    while (true) {
      final batch = await _store.outbox(
        authorUserId: author,
        state: SendState.pending,
        limit: batchSize,
      );
      if (batch.isEmpty) return (failed: false, retryAfter: null);
      final ids = [for (final e in batch) e.eventId];
      await _store.markSent(ids);
      final List<SubmitResult> results;
      try {
        results = await _transport.submit(author, [
          for (final e in batch) e.envelope,
        ]);
      } on SessionExpired {
        await _store.resetSent(ids);
        if (!refreshed && await _refresh(author)) {
          refreshed = true;
          continue;
        }
        report.needsLogin.add(author);
        return (failed: false, retryAfter: null);
      } on TransportUnavailable {
        await _store.resetSent(ids);
        return (failed: true, retryAfter: null);
      }
      final retry = await _apply(batch, results, report);
      if (retry.pending) {
        return (failed: true, retryAfter: retry.after);
      }
    }
  }

  Future<bool> _refresh(String author) async {
    try {
      return await _transport.refreshSession(author);
    } on TransportUnavailable {
      return false;
    }
  }

  /// Записывает статусы пачки одной транзакцией. Событие без окончательного
  /// ответа (повтор, неизвестный статус, нет в ответе) возвращается в
  /// `pending`.
  Future<({bool pending, Duration? after})> _apply(
    List<OutboxEntry> batch,
    List<SubmitResult> results,
    FlushReport report,
  ) async {
    final byId = <String, SubmitResult>{
      for (final r in results)
        if (r.json['event_id'] is String) r.eventId: r,
    };
    var pending = false;
    Duration? after;
    await _store.transaction((tx) async {
      for (final e in batch) {
        final r = byId[e.eventId];
        final status = r?.finalStatus;
        if (r?.serverNow != null) report.serverNow = r!.serverNow;
        if (status == null) {
          pending = true;
          final ms = r?.retryAfterMs;
          if (ms != null) {
            final d = Duration(milliseconds: ms);
            if (after == null || d > after!) after = d;
          }
          await tx.resetSent([e.eventId]);
          continue;
        }
        if (await tx.ack(e.eventId, status)) {
          report.acked.add(
            e.copyWith(sendState: SendState.acked, serverStatus: status),
          );
        }
        if (status.reason == 'not_authorized' ||
            status.reason == 'out_of_scope') {
          report.permissionsChanged.add(e.authorUserId);
        }
        if (status.reason == 'device_revoked') {
          report.deviceRevoked.add(e.authorUserId);
        }
      }
    });
    return (pending: pending, after: after);
  }
}
