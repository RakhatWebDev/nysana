import 'clock.dart';
import 'model.dart';
import 'store.dart';

/// Хранилище секретов сессий (§2): Keystore/Keychain в приложении, память
/// в тестах. Движок кладёт и стирает, транспорт читает для фоновой досылки.
abstract interface class SessionVault {
  Future<void> save(String userId, String secret);
  Future<String?> load(String userId);
  Future<void> remove(String userId);
}

final class MemoryVault implements SessionVault {
  final Map<String, String> secrets = {};

  @override
  Future<void> save(String userId, String secret) async =>
      secrets[userId] = secret;

  @override
  Future<String?> load(String userId) async => secrets[userId];

  @override
  Future<void> remove(String userId) async => secrets.remove(userId);
}

/// Смена пользователя отклонена: сохранённых сессий уже [Sessions.maxSaved]
/// (§5: пятая — отказ с объяснением).
final class TooManySessions implements Exception {
  const TooManySessions(this.waiting);

  /// Авторы, чьи очереди ещё не досланы.
  final List<String> waiting;
  @override
  String toString() => 'TooManySessions($waiting)';
}

const _currentUserKey = 'current_user';

/// Текущий автор и сохранённые сессии общего планшета (§5). Сохранённая
/// сессия нужна только для фоновой досылки очереди её автора и стирается,
/// когда очередь пуста; интерфейс от её имени не работает.
final class Sessions {
  Sessions(this._store, this._vault, this._clock, {this.maxSaved = 4});

  final SyncStore _store;
  final SessionVault _vault;
  final Clock _clock;
  final int maxSaved;

  Future<String?> current() async =>
      await _store.meta(_currentUserKey) as String?;

  /// Вход пользователя [userId] (после входа в приложении). Если у
  /// предыдущего автора есть недосланная очередь, его сессия [previousSecret]
  /// сохраняется; при переполнении — [TooManySessions], смены нет.
  Future<void> switchTo(String userId, {String? previousSecret}) async {
    final previous = await current();
    if (previous == userId) return;
    if (previous != null && await _hasQueue(previous)) {
      final saved = await _store.sessions();
      final already = saved.any((s) => s.userId == previous);
      // Вошедший автор сохранённой сессии освобождает её место.
      final taken = saved.where((s) => s.userId != userId).length;
      if (!already && taken >= maxSaved) {
        throw TooManySessions([
          for (final s in saved)
            if (s.userId != userId) s.userId,
        ]);
      }
      if (previousSecret == null) {
        throw ArgumentError('the previous author has a queue to send');
      }
      await _vault.save(previous, previousSecret);
      await _store.putSession(
        SavedSession(userId: previous, savedAt: _clock.now()),
      );
    }
    // Вошедший снова автор работает сам — его сохранённая сессия не нужна.
    await forget(userId);
    await _store.putMeta(_currentUserKey, userId);
  }

  /// Выход без смены пользователя (очередь автора остаётся на устройстве).
  Future<void> signOut() => _store.putMeta(_currentUserKey, null);

  /// Авторы сохранённых сессий — для фоновой досылки.
  Future<Set<String>> saved() async => {
    for (final s in await _store.sessions()) s.userId,
  };

  /// Стирает сохранённые сессии, чья очередь опустела (§5).
  Future<List<String>> dropDrained() async {
    final dropped = <String>[];
    for (final s in await _store.sessions()) {
      if (!await _hasQueue(s.userId)) {
        await forget(s.userId);
        dropped.add(s.userId);
      }
    }
    return dropped;
  }

  /// Стирает сохранённую сессию автора: строку в хранилище и секрет.
  Future<void> forget(String userId) async {
    await _store.removeSession(userId);
    await _vault.remove(userId);
  }

  Future<bool> _hasQueue(String userId) async => (await _store.outbox(
    authorUserId: userId,
  )).any((e) => e.sendState != SendState.acked);
}
