import 'package:nysana_sync/nysana_sync.dart';

/// Сервер дневника в памяти по правилам `training_push`/`training_pull`:
/// построчно, последний по `client_updated_at` выигрывает, пометка удаления
/// необратима (кроме целей), курсор `server_seq` общий на все таблицы.
/// Проверяет только то, что нужно тестам канала: отказ — строка с
/// `reject: <причина>` в данных.
final class FakeTrainingServer implements TrainingTransport {
  FakeTrainingServer(this.clock);

  final Clock clock;
  final _rows = <String, Map<(String, String), Map<String, Object?>>>{};
  int _seq = 0;

  /// Сеть «выключена»: каждый вызов — [TransportUnavailable].
  bool offline = false;

  /// Сессия владельца истекла.
  bool expired = false;

  /// Отправка падает с этой ошибкой.
  Object? pushError;

  /// Отклонять все строки этих таблиц с этой причиной (`club_not_leader`).
  final rejectTables = <String, String>{};

  int pushCalls = 0;
  int pullCalls = 0;

  Map<(String, String), Map<String, Object?>> of(String owner) =>
      _rows[owner] ??= {};

  /// Наибольший `server_seq` владельца.
  Future<int> lastSeq(String owner) async => [
    0,
    for (final r in of(owner).values) r['server_seq']! as int,
  ].reduce((a, b) => a > b ? a : b);

  /// Строка таблицы, которой этот клиент не знает (новая версия сервера).
  void putForeign(String owner, String table, String id) {
    of(owner)[(table, id)] = {
      'id': id,
      'client_updated_at': clock.now().toIso8601String(),
      'server_seq': ++_seq,
    };
  }

  /// Ответ `training_push` дополнительно отклоняет строку таблицы, которой
  /// клиент не знает.
  ({String table, String id, String reason})? extraRejection;

  void _gate(String owner) {
    if (offline) throw const TransportUnavailable('offline');
    if (expired) throw SessionExpired(owner);
  }

  @override
  Future<Map<String, Object?>> push(
    String ownerId,
    Map<String, List<Map<String, Object?>>> changes,
  ) async {
    _gate(ownerId);
    pushCalls++;
    if (pushError case final e?) throw e;
    final rejected = <Map<String, Object?>>[];
    final rows = of(ownerId);
    for (final t in TrainingTable.values) {
      for (final r in changes[t.wire] ?? const <Map<String, Object?>>[]) {
        final key = r[t.keyField]! as String;
        if ((r['reject'] ?? rejectTables[t.wire]) case final String reason) {
          rejected.add({'table': t.wire, 'id': key, 'reason': reason});
          continue;
        }
        final old = rows[(t.wire, key)];
        if (old != null &&
            DateTime.parse(
              r['client_updated_at']! as String,
            ).isBefore(DateTime.parse(old['client_updated_at']! as String))) {
          continue;
        }
        rows[(t.wire, key)] = {
          ...r,
          if (old != null && t.stickyDelete && old['deleted_at'] != null)
            'deleted_at': old['deleted_at'],
          'server_seq': ++_seq,
        };
      }
    }
    if (extraRejection case final x?) {
      rejected.add({'table': x.table, 'id': x.id, 'reason': x.reason});
    }
    return {'server_now': clock.now().toIso8601String(), 'rejected': rejected};
  }

  @override
  Future<Map<String, Object?>> pull(
    String ownerId,
    int after,
    int limit,
  ) async {
    _gate(ownerId);
    pullCalls++;
    final all =
        [
          for (final e in of(ownerId).entries)
            if ((e.value['server_seq']! as int) > after) e,
        ]..sort(
          (a, b) => (a.value['server_seq']! as int).compareTo(
            b.value['server_seq']! as int,
          ),
        );
    final page = all.take(limit).toList();
    return {
      'server_now': clock.now().toIso8601String(),
      'cursor': page.isEmpty ? after : page.last.value['server_seq'],
      'more': all.length > limit,
      'rows': [
        for (final e in page) {'table': e.key.$1, 'row': e.value},
      ],
    };
  }
}
