import 'model.dart';
import 'screen_status.dart';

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

/// Сервер отказал в «Начать работу» (§5): `core_version_too_old`,
/// `not_authorized`, `scope_not_assigned`, `tournament_ended`,
/// `not_enabled_in_v1`.
final class StartWorkRefused implements Exception {
  const StartWorkRefused(this.code);
  final String code;
  @override
  String toString() => 'StartWorkRefused($code)';
}

/// Устройство автора отозвано, а приложение держит ту же сессию, что была
/// при отзыве (I4): новое устройство регистрируется только после нового
/// входа с учётными данными — сервер эту сессию уже не принимает.
final class FreshSignInRequired implements Exception {
  const FreshSignInRequired(this.userId);
  final String userId;
  @override
  String toString() => 'FreshSignInRequired($userId)';
}

/// Права автора на устройстве в турнире, перечитанные после сигнала
/// `lease`/`assignment` или ответа `not_authorized`/`out_of_scope` (§6).
final class AccessSnapshot {
  const AccessSnapshot({
    required this.deviceRevoked,
    required this.assignments,
    this.lease,
    this.revokedBy,
  });

  final bool deviceRevoked;

  /// Действующие назначения автора в турнире: `{role, scope}`.
  final List<Map<String, Object?>> assignments;

  /// Последняя аренда устройства в турнире (с `revoked`), `null` — нет.
  final Lease? lease;

  /// Кто отозвал аренду или устройство (для экрана «что изменилось и кем»).
  final String? revokedBy;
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

  /// Сессия Auth, от имени которой транспорт сейчас работает за [userId]
  /// (`session_id` токена): обновление её сохраняет, новый вход с учётными
  /// данными даёт новую. `null` — неизвестна (нет сессии, токен без неё).
  /// Не ходит в сеть.
  Future<String?> sessionId(String userId);

  /// `events_since` от имени [userId] после [after], не больше [limit] строк.
  /// Бросает [TransportUnavailable] или [SessionExpired].
  Future<EventsPage> eventsSince(
    String userId,
    String tournamentId,
    SyncCursor after, {
    int limit = 1000,
  });

  /// `register_device` от имени [userId]: устройство принадлежит
  /// пользователю, на общем планшете у каждого автора своё. [signingKey] —
  /// открытый ключ Ed25519 устройства (base64), которым проверяются его
  /// подписи событий (I5).
  Future<String> registerDevice(
    String userId,
    String label,
    String platform, {
    required String signingKey,
  });

  /// `start_work` (§5): новая аренда. Бросает [StartWorkRefused],
  /// [TransportUnavailable], [SessionExpired].
  Future<Lease> startWork(
    String userId,
    String tournamentId,
    String deviceId,
    Map<String, Object?> scope,
    String coreVersion,
  );

  /// Снимок области турнира для свёртки без сети (§4): `{stages: [...],
  /// export_public_key}` (см. `StageScope`).
  Future<Map<String, Object?>> loadScope(String userId, String tournamentId);

  /// Перечитывает назначения автора, аренду устройства и отзыв (§6).
  Future<AccessSnapshot> readAccess(
    String userId,
    String tournamentId,
    String deviceId,
  );

  /// Строки `proj_unit_score` единиц [unitIds] — сверка статусов экрана
  /// (§9).
  Future<List<ServerUnitScore>> unitScores(
    String userId,
    String tournamentId,
    List<String> unitIds,
  );

  /// Сообщения служебного канала турнира. Поток живёт до отмены подписки;
  /// пропуск сообщения не теряет данных (§4).
  Stream<StaffSignal> staffSignals(String tournamentId);
}

/// Страница `events_since` (§4): видимые события и курсор последней строки
/// (события или маркера). Пустая страница — клиент догнал журнал.
final class EventsPage {
  const EventsPage(this.events, this.last);
  static const empty = EventsPage([], null);

  final List<ServerEvent> events;
  final SyncCursor? last;

  bool get isEmpty => last == null;
}

/// Сообщение служебного канала `t:{tid}:staff` (§4, §7 п. 1): только сигнал,
/// данные клиент перечитывает сам.
final class StaffSignal {
  const StaffSignal(this.kind, this.payload);

  /// `event`, `lease`, `assignment` или другое (игнорируется).
  final String kind;
  final Map<String, Object?> payload;
}
