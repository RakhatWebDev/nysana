import 'package:supabase/supabase.dart';

import '../transport.dart';
import '../transport_supabase.dart';

/// Сервер дневника тренировок для канала (T14): `training_push` и
/// `training_pull` (миграция `20261211001000_training.sql`). Сеть и 5xx —
/// [TransportUnavailable], истёкшая или чужая сессия — [SessionExpired].
abstract interface class TrainingTransport {
  /// `p_changes` → `{server_now, rejected: [{table, id, reason}]}`.
  Future<Map<String, Object?>> push(
    String ownerId,
    Map<String, List<Map<String, Object?>>> changes,
  );

  /// → `{server_now, cursor, more, rows: [{table, row}]}`.
  Future<Map<String, Object?>> pull(String ownerId, int after, int limit);
}

/// [TrainingTransport] через клиент Supabase, в который вошёл владелец.
final class SupabaseTrainingTransport implements TrainingTransport {
  SupabaseTrainingTransport(this._client);

  final SupabaseClient _client;

  /// Дневник пишется только от имени его владельца: клиент, в который
  /// вошёл другой человек, — не его сессия.
  void _check(String ownerId) {
    if (_client.auth.currentUser?.id != ownerId) throw SessionExpired(ownerId);
  }

  @override
  Future<Map<String, Object?>> push(
    String ownerId,
    Map<String, List<Map<String, Object?>>> changes,
  ) async {
    _check(ownerId);
    final r = await SupabaseTransport.guard(
      ownerId,
      () =>
          _client.rpc<Object?>('training_push', params: {'p_changes': changes}),
    );
    return (r! as Map).cast<String, Object?>();
  }

  @override
  Future<Map<String, Object?>> pull(
    String ownerId,
    int after,
    int limit,
  ) async {
    _check(ownerId);
    final r = await SupabaseTransport.guard(
      ownerId,
      () => _client.rpc<Object?>(
        'training_pull',
        params: {'p_after': after, 'p_limit': limit},
      ),
    );
    return (r! as Map).cast<String, Object?>();
  }
}
