import 'package:nysana_core/nysana_core.dart' as core;
import 'package:uuid/uuid.dart';

import 'clock.dart';
import 'model.dart';
import 'signing.dart';
import 'store.dart';

/// Событие не прошло проверку ядра до постановки в очередь: сервер его всё
/// равно отклонил бы, а экрану нужна причина сразу.
final class InvalidEvent implements Exception {
  const InvalidEvent(this.reasons);
  final List<String> reasons;
  @override
  String toString() => 'InvalidEvent($reasons)';
}

/// Запись события в очередь (§3 п. 1).
final class Outbox {
  Outbox(
    this._store,
    this._clock, {
    String Function()? newId,
    EventSigner signer = const Ed25519Signer(),
  }) : _newId = newId ?? const Uuid().v4,
       _signer = signer;

  final SyncStore _store;
  final Clock _clock;
  final String Function() _newId;
  final EventSigner _signer;

  /// Ставит событие в очередь: `event_id` (uuid v4), `client_seq` и вставка —
  /// одной транзакцией; `client_recorded_at` — часы устройства с поправкой.
  /// С [signingSeed] (закрытый ключ устройства автора) конверт с выданным
  /// `client_seq` подписывается (`sig`, I5): подпись хранится в конверте
  /// очереди и уходит в файл ручной выгрузки; `submit_events` лишние поля
  /// конверта не читает.
  Future<OutboxEntry> record({
    required String tournamentId,
    required String type,
    required Map<String, Object?> payload,
    required String authorUserId,
    required String authorPersonId,
    required String deviceId,
    String? stageId,
    String? leaseId,
    String source = 'device',
    String? supersedesEventId,
    String? onBehalfOfPersonId,
    String? authorityRef,
    List<int>? signingSeed,
  }) async {
    final reasons = [...core.validatePayload(type, payload)];
    final spec = core.eventCatalog[type];
    if (spec != null && !spec.enabledInV1) reasons.add('not_enabled_in_v1');
    if (reasons.isNotEmpty) throw InvalidEvent(reasons);
    return _store.transaction((tx) async {
      final recordedAt = _clock.now().add(await clockOffset(tx));
      // Подписывается ровно то, что будет храниться (JSON туда и обратно).
      final envelope =
          frozenJson({
                'event_id': _newId(),
                'tournament_id': tournamentId,
                'stage_id': ?stageId,
                'device_id': deviceId,
                'lease_id': leaseId,
                'author_user_id': authorUserId,
                'source': source,
                'type': type,
                'payload': payload,
                'supersedes_event_id': ?supersedesEventId,
                'on_behalf_of_person_id': ?onBehalfOfPersonId,
                'authority_ref': ?authorityRef,
                'client_recorded_at': recordedAt.toUtc().toIso8601String(),
                'client_seq': await tx.nextClientSeq(),
              })!
              as Map<String, Object?>;
      return tx.appendOutbox({
        ...envelope,
        if (signingSeed != null)
          signatureField: await _signer.sign(envelope, signingSeed),
      }, authorPersonId: authorPersonId);
    });
  }
}
