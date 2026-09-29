import 'package:nysana_core/nysana_core.dart' as core;

import 'clock.dart';
import 'lease.dart';
import 'model.dart';
import 'store.dart';
import 'transport.dart';

/// Что изменилось в правах автора (§6.5: экран показывает что и кем).
final class AccessChange {
  const AccessChange({
    required this.leaseRevoked,
    required this.assignmentsChanged,
    required this.deviceRevoked,
    this.revokedBy,
    this.cursorReset = false,
  });

  final bool leaseRevoked;
  final bool assignmentsChanged;
  final bool deviceRevoked;
  final String? revokedBy;

  /// Курсор получения автора возвращён к началу (назначения изменились):
  /// события новой части области нужно дотянуть.
  final bool cursorReset;

  bool get any => leaseRevoked || assignmentsChanged || deviceRevoked;
}

/// Шаг обработки отзыва устройства автора (§6.6).
enum RevocationStep {
  /// Устройство автора не отозвано.
  none,

  /// Сессия жива, очередь не пуста: досылать (сервер кладёт в карантин).
  drain,

  /// Сессия истекла: досылка только после входа того же автора; до срока
  /// `device_revoke_grace` доступна ручная выгрузка.
  waitingForLogin,

  /// Данные автора стёрты (очередь пуста или срок истёк).
  wiped,
}

String _accessKey(String userId, String tournamentId) =>
    'access:$userId:$tournamentId';

/// Смена прав и отзыв устройства (§6). Очередь при смене прав не удаляется:
/// ввод в изъятой части области закрывает экран по [AccessChange].
final class Revocation {
  Revocation(
    this._store,
    this._transport,
    this._leases,
    this._clock, {
    this.defaultGrace = const Duration(hours: 72),
  });

  final SyncStore _store;
  final SyncTransport _transport;
  final LeaseManager _leases;
  final Clock _clock;

  /// `device_revoke_grace` по умолчанию (§6.6); настройка турнира — в
  /// снимке области (`device_revoke_grace_s`).
  final Duration defaultGrace;

  /// Назначения автора, как их видел клиент последний раз.
  Future<List<Map<String, Object?>>> assignments(
    String userId,
    String tournamentId,
  ) async => switch (await _store.meta(_accessKey(userId, tournamentId))) {
    final List<Object?> l => l.cast<Map<String, Object?>>(),
    _ => const [],
  };

  /// Перечитывает права после сигнала `lease`/`assignment` или ответа
  /// `not_authorized`/`out_of_scope`. [TransportUnavailable] — наружу:
  /// перечитать при следующей связи.
  Future<AccessChange> refresh(String userId, String tournamentId) async {
    final device = await _leases.device(userId);
    if (device == null) {
      return const AccessChange(
        leaseRevoked: false,
        assignmentsChanged: false,
        deviceRevoked: false,
      );
    }
    final access = await _transport.readAccess(
      userId,
      tournamentId,
      device.deviceId,
    );
    final before = await _store.meta(_accessKey(userId, tournamentId));
    final changed =
        core.canonicalJson(before ?? const []) !=
        core.canonicalJson(access.assignments);
    // Видимость `events_since` — область назначений автора: при её
    // расширении события новой части, лежащие позади курсора, иначе не
    // пришли бы никогда (C2). Курсор — к началу; повтор получения
    // идемпотентен. Первое чтение прав (назначения ещё неизвестны) курсор
    // не трогает: иначе каждый первый вход тянул бы журнал дважды.
    final cursorReset = changed && before != null;
    await _store.transaction((tx) async {
      await tx.putMeta(_accessKey(userId, tournamentId), access.assignments);
      if (cursorReset) await tx.resetCursor(tournamentId, userId);
    });
    final known = await _leases.lease(userId, tournamentId);
    final server = access.lease;
    final leaseRevoked =
        known != null &&
        !known.revoked &&
        (server == null || (server.id == known.id && server.revoked));
    if (leaseRevoked) await _leases.markRevoked(userId, tournamentId);
    if (access.deviceRevoked) await onDeviceRevoked(userId);
    return AccessChange(
      leaseRevoked: leaseRevoked,
      assignmentsChanged: changed,
      deviceRevoked: access.deviceRevoked,
      revokedBy: access.revokedBy,
      cursorReset: cursorReset,
    );
  }

  /// `device_revoked` получен (ответ приёма или перечитанные права):
  /// начинается отсчёт `device_revoke_grace`.
  Future<void> onDeviceRevoked(String userId) =>
      _leases.markDeviceRevoked(userId, _clock.now());

  /// Следующий шаг по отзыву устройства автора. [sessionAlive] — есть ли у
  /// автора живая сессия (текущая или сохранённая).
  Future<RevocationStep> step(
    String userId,
    String tournamentId, {
    required bool sessionAlive,
  }) async {
    final device = await _leases.device(userId);
    final revokedAt = device?.revokedAt;
    if (revokedAt == null) return RevocationStep.none;
    final queued = (await _store.outbox(
      authorUserId: userId,
    )).any((e) => e.sendState != SendState.acked);
    final grace = await _grace(tournamentId);
    if (!queued || !_clock.now().isBefore(revokedAt.add(grace))) {
      await _wipe(userId, tournamentId);
      return RevocationStep.wiped;
    }
    return sessionAlive ? RevocationStep.drain : RevocationStep.waitingForLogin;
  }

  Future<Duration> _grace(String tournamentId) async {
    final s = (await _store.scope(tournamentId))?['device_revoke_grace_s'];
    return s is num ? Duration(seconds: s.toInt()) : defaultGrace;
  }

  Future<void> _wipe(String userId, String tournamentId) async {
    await _store.transaction((tx) async {
      await tx.purgeAuthor(userId);
      await tx.putMeta('lease:$userId:$tournamentId', null);
      await tx.putMeta(_accessKey(userId, tournamentId), null);
      // Закрытый ключ подписи отозванного устройства больше не нужен.
      await tx.putMeta(LeaseManager.signingKeyMeta(userId), null);
      // Отметка об отзыве остаётся: устройство автора больше не работает,
      // новый вход требует нового устройства (`register_device`).
      // Никого больше на планшете — стираются и общие данные.
      if ((await tx.outbox()).isEmpty &&
          (await tx.sessions()).isEmpty &&
          await tx.meta('current_user') == userId) {
        final device = await tx.meta('device:$userId');
        await tx.wipe();
        await tx.putMeta('device:$userId', device);
      }
    });
  }
}
