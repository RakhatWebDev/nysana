import 'model.dart';

/// Сеть недоступна, таймаут или ошибка сервера (5xx): пачка остаётся в
/// очереди, повтор с задержкой (§3 п. 3).
final class TransportUnavailable implements Exception {
  const TransportUnavailable(this.message);
  final String message;
  @override
  String toString() => 'TransportUnavailable: $message';
}

/// Сессия автора истекла (JWT) или её нет: нужна [SyncTransport.refreshSession],
/// а если и она не удалась — повторный вход автора.
final class SessionExpired implements Exception {
  const SessionExpired(this.userId);
  final String userId;
  @override
  String toString() => 'SessionExpired($userId)';
}

/// Ответ `submit_events` на одно событие, как его прислал сервер.
final class SubmitResult {
  const SubmitResult(this.json);
  final Map<String, Object?> json;

  String get eventId => json['event_id']! as String;
  String get status => json['status']! as String;
  String? get reason => json['reason'] as String?;
  int? get retryAfterMs => (json['retry_after_ms'] as num?)?.toInt();
  DateTime? get serverNow => switch (json['server_now']) {
    final String s => DateTime.parse(s).toUtc(),
    _ => null,
  };

  /// Окончательный статус для записи в очередь; `null` — повтор (`retry`) или
  /// неизвестный ответ: событие остаётся в очереди.
  ServerStatus? get finalStatus => switch (status) {
    'accepted' ||
    'quarantined' ||
    'rejected' ||
    'duplicate_mismatch' => ServerStatus(
      IngestStatus.fromWire(status),
      reason: reason,
      quarantineOutcome: json['quarantine_outcome'] as String?,
    ),
    // Повтор своего события: исходный статус пришёл вместе с ответом (§7
    // п. 2). Без него — сервер старше 4.0; событие точно записано, но итог
    // неизвестен — считаем принятым повтором.
    'duplicate' => ServerStatus(
      switch (json['original_status']) {
        final String s => IngestStatus.fromWire(s),
        _ => IngestStatus.accepted,
      },
      reason: json['original_reason'] as String?,
      duplicate: true,
      quarantineOutcome: json['quarantine_outcome'] as String?,
    ),
    _ => null,
  };
}

/// Связь движка с сервером (§2 `transport`). Реализации: Supabase и
/// подменная для тестов.
abstract interface class SyncTransport {
  /// `submit_events` от имени [authorUserId] (его сессия — в `SessionVault`
  /// приложения). Бросает [TransportUnavailable] или [SessionExpired].
  Future<List<SubmitResult>> submit(
    String authorUserId,
    List<Map<String, Object?>> envelopes,
  );

  /// Обновляет сессию автора. `false` — обновить нельзя, нужен вход.
  Future<bool> refreshSession(String userId);
}
