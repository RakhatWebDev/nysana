import 'dart:convert';

import 'package:nysana_core/nysana_core.dart' as core;

import 'clock.dart';
import 'model.dart';
import 'signing.dart';
import 'store.dart';
import 'transport.dart';

/// Состояние аренды на экране (§9: «действует / истекает / истекла»).
enum LeaseState { none, active, expiring, expired, revoked }

String _deviceKey(String userId) => 'device:$userId';
String _leaseKey(String userId, String tournamentId) =>
    'lease:$userId:$tournamentId';

/// Устройство и аренда (§5): первый вход, «Начать работу», автопродление,
/// истёкшая аренда без сети.
final class LeaseManager {
  LeaseManager(
    this._store,
    this._transport,
    this._clock, {
    this.coreVersion = core.coreVersion,
    this.renewBefore = const Duration(minutes: 30),
    EventSigner signer = const Ed25519Signer(),
  }) : _signer = signer;

  final SyncStore _store;
  final SyncTransport _transport;
  final Clock _clock;
  final String coreVersion;
  final EventSigner _signer;

  /// Автопродление при сети за этот срок до конца аренды (§11: 30 мин).
  final Duration renewBefore;

  /// Устройство пользователя; при первом входе — `register_device`.
  Future<DeviceMeta> ensureDevice(
    String userId, {
    required String label,
    required String platform,
  }) async {
    final known = await device(userId);
    if (known != null && known.revokedAt == null) return known;
    // Отозванное устройство служит только досылке своей очереди; когда она
    // пуста (данные стёрты), новое регистрируется — но только после нового
    // входа с учётными данными (I4): сессия, бывшая при отзыве, удалена
    // сервером, а её ещё живой JWT сервер для register_device не примет.
    if (known != null &&
        (await _store.outbox(
          authorUserId: userId,
        )).any((e) => e.sendState != SendState.acked)) {
      return known;
    }
    final stale = known?.revokedSession;
    if (stale != null && await _transport.sessionId(userId) == stale) {
      throw FreshSignInRequired(userId);
    }
    // Ключ подписи событий устройства (I5): открытый — на сервер при
    // регистрации, закрытый — в хранилище рядом с устройством, той же
    // транзакцией.
    final key = await _signer.newKey();
    final id = await _transport.registerDevice(
      userId,
      label,
      platform,
      signingKey: key.publicKey,
    );
    final meta = DeviceMeta(deviceId: id, label: label, platform: platform);
    await _store.transaction((tx) async {
      await tx.putMeta(_deviceKey(userId), meta.toJson());
      await tx.putMeta(signingKeyMeta(userId), {
        'device_id': id,
        'seed': base64.encode(key.seed),
      });
    });
    return meta;
  }

  /// Ключ `local_meta` закрытого ключа подписи устройства автора. Стирается
  /// вместе с данными автора при отзыве устройства.
  static String signingKeyMeta(String userId) => 'device_key:$userId';

  Future<DeviceMeta?> device(String userId) async =>
      switch (await _store.meta(_deviceKey(userId))) {
        final Map<String, Object?> j => DeviceMeta.fromJson(j),
        _ => null,
      };

  /// Закрытый ключ подписи (зерно Ed25519) устройства [deviceId] автора;
  /// `null` — ключа нет (события такого устройства не пройдут проверку
  /// ручной загрузки, §8).
  Future<List<int>?> signingSeed(String userId, String deviceId) async =>
      switch (await _store.meta(signingKeyMeta(userId))) {
        {'device_id': final String d, 'seed': final String s}
            when d == deviceId =>
          base64.decode(s),
        _ => null,
      };

  /// Отметка об отзыве устройства (отсчёт `device_revoke_grace`, §6) и
  /// сессия автора в этот момент (I4).
  Future<void> markDeviceRevoked(String userId, DateTime at) async {
    final d = await device(userId);
    if (d == null || d.revokedAt != null) return;
    String? session;
    try {
      session = await _transport.sessionId(userId);
    } on Object {
      session = null; // неизвестна — решит сервер
    }
    await _store.putMeta(
      _deviceKey(userId),
      d.withRevokedAt(at, session: session).toJson(),
    );
  }

  /// «Начать работу» (§5): аренда и снимок области для работы без сети.
  /// [StartWorkRefused] (`core_version_too_old` и др.) — наружу: экран
  /// показывает понятный текст.
  Future<Lease> startWork(
    String userId,
    String tournamentId,
    Map<String, Object?> scope,
  ) async {
    final d = await device(userId);
    if (d == null) throw StateError('no device registered for $userId');
    if (d.revokedAt != null) throw const StartWorkRefused('device_revoked');
    final lease = await _transport.startWork(
      userId,
      tournamentId,
      d.deviceId,
      scope,
      coreVersion,
    );
    final snapshot = await _transport.loadScope(userId, tournamentId);
    await _store.transaction((tx) async {
      await tx.putScope(tournamentId, snapshot);
      await tx.putMeta(_leaseKey(userId, tournamentId), lease.toJson());
    });
    return lease;
  }

  Future<Lease?> lease(String userId, String tournamentId) async =>
      switch (await _store.meta(_leaseKey(userId, tournamentId))) {
        final Map<String, Object?> j => Lease.fromJson(j),
        _ => null,
      };

  /// Помечает аренду отозванной (сигнал `lease` канала, §6).
  Future<void> markRevoked(String userId, String tournamentId) async {
    final l = await lease(userId, tournamentId);
    if (l == null || l.revoked) return;
    await _store.putMeta(
      _leaseKey(userId, tournamentId),
      l.copyWith(revoked: true).toJson(),
    );
  }

  Future<void> forget(String userId, String tournamentId) =>
      _store.putMeta(_leaseKey(userId, tournamentId), null);

  /// Остаток и состояние по часам сервера (с поправкой).
  Future<(LeaseState, Duration)> state(
    String userId,
    String tournamentId,
  ) async {
    final l = await lease(userId, tournamentId);
    if (l == null) return (LeaseState.none, Duration.zero);
    if (l.revoked) return (LeaseState.revoked, Duration.zero);
    final now = _clock.now().add(await clockOffset(_store));
    final left = l.expiresAt.difference(now);
    if (left <= Duration.zero) return (LeaseState.expired, Duration.zero);
    return (
      left <= renewBefore ? LeaseState.expiring : LeaseState.active,
      left,
    );
  }

  /// Автопродление (§5): при сети и сроке меньше [renewBefore] — новая
  /// аренда той же области. Без сети — ничего: ввод не блокируется, события
  /// после конца срока уйдут в карантин (решает сервер). Отказ сервера
  /// ([StartWorkRefused]) — наружу.
  Future<Lease?> renewIfDue(String userId, String tournamentId) async {
    final l = await lease(userId, tournamentId);
    if (l == null || l.revoked) return null;
    final (st, _) = await state(userId, tournamentId);
    if (st != LeaseState.expiring && st != LeaseState.expired) return null;
    try {
      return await startWork(userId, tournamentId, l.scope);
    } on TransportUnavailable {
      return null;
    }
  }
}
