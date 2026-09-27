import 'package:nysana_core/nysana_core.dart' as core;
import 'package:nysana_sync/nysana_sync.dart';

/// Строка журнала подменного сервера.
final class FakeRow {
  FakeRow(this.envelope, this.author, this.status, this.reason);
  final Map<String, Object?> envelope;
  final String author;
  final String status;
  final String? reason;
}

/// Подменный сервер: приём `submit_events` по контракту подпроекта 2 и §7
/// (повтор своего — `duplicate` с исходным статусом, чужого —
/// `duplicate_mismatch`) и управляемые сбои.
final class FakeServer implements SyncTransport {
  FakeServer(this.clock);

  final Clock clock;

  /// Журнал в порядке записи.
  final List<FakeRow> log = [];
  final Map<String, FakeRow> _byId = {};
  final Map<String, String> _bySeq = {};

  /// Статус и причина для нового события; по умолчанию `accepted`.
  (String, String?) Function(Map<String, Object?> envelope) decide = (_) =>
      ('accepted', null);

  /// Сеть недоступна: вызов падает до сервера.
  bool offline = false;

  /// Ответ теряется: сервер записал пачку, клиент получил ошибку.
  bool loseResponse = false;

  /// Сколько элементов ответа отдать (частичный ответ), `null` — все.
  int? truncateResults;

  /// Событие получает `retry` столько раз, сколько указано.
  final Map<String, int> retries = {};
  int retryAfterMs = 700;

  /// Авторы с истёкшей сессией и те, чью сессию можно обновить.
  final Set<String> expired = {};
  final Set<String> refreshable = {};

  /// Сдвиг часов сервера относительно [clock].
  Duration skew = Duration.zero;

  /// Все вызовы `submit`: автор и `event_id` пачки.
  final List<(String, List<String>)> calls = [];

  static String _identity(Map<String, Object?> e) => core.canonicalJson(
    {...e}
      ..remove('source')
      ..remove('lease_id'),
  );

  @override
  Future<List<SubmitResult>> submit(
    String authorUserId,
    List<Map<String, Object?>> envelopes,
  ) async {
    if (offline) throw const TransportUnavailable('offline');
    if (expired.contains(authorUserId)) throw SessionExpired(authorUserId);
    if (envelopes.length > 100) throw StateError('batch over 100');
    calls.add((
      authorUserId,
      [for (final e in envelopes) e['event_id']! as String],
    ));
    final now = clock.now().add(skew).toIso8601String();
    final out = <SubmitResult>[];
    for (final e in envelopes) {
      out.add(SubmitResult({..._one(authorUserId, e), 'server_now': now}));
    }
    if (loseResponse) throw const TransportUnavailable('response lost');
    final n = truncateResults;
    return n == null ? out : out.take(n).toList();
  }

  Map<String, Object?> _one(String caller, Map<String, Object?> e) {
    final id = e['event_id']! as String;
    final left = retries[id] ?? 0;
    if (left > 0) {
      retries[id] = left - 1;
      return {
        'event_id': id,
        'status': 'retry',
        'reason': 'lock_timeout',
        'retry_after_ms': retryAfterMs,
      };
    }
    final author = e['author_user_id'] as String? ?? caller;
    final existing = _byId[id];
    if (existing != null) {
      if (existing.author == caller &&
          _identity(existing.envelope) == _identity(e)) {
        return {
          'event_id': id,
          'status': 'duplicate',
          'original_status': existing.status,
          'original_reason': ?existing.reason,
        };
      }
      return {'event_id': id, 'status': 'duplicate_mismatch'};
    }
    final seqKey = '${e['device_id']}/${e['client_seq']}';
    if (_bySeq.containsKey(seqKey)) {
      return {'event_id': id, 'status': 'duplicate_mismatch'};
    }
    if (author != caller && e['source'] != 'manual_import') {
      return {'event_id': id, 'status': 'rejected', 'reason': 'not_authorized'};
    }
    final (status, reason) = decide(e);
    final row = FakeRow(Map.of(e), author, status, reason);
    log.add(row);
    _byId[id] = row;
    _bySeq[seqKey] = id;
    return {'event_id': id, 'status': status, 'reason': ?reason};
  }

  @override
  Future<bool> refreshSession(String userId) async {
    if (offline) throw const TransportUnavailable('offline');
    if (!refreshable.contains(userId)) return false;
    expired.remove(userId);
    return true;
  }
}
