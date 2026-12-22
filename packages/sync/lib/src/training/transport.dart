import 'dart:typed_data';

import 'package:supabase/supabase.dart';

import '../transport.dart';
import '../transport_supabase.dart';
import 'photos.dart';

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

/// Человек вошёл, но ещё не заполнил профиль: серверу некому записать
/// дневник (`no_app_user`). Записи ждут на телефоне.
final class TrainingNeedsProfile implements Exception {
  const TrainingNeedsProfile();

  @override
  String toString() => 'TrainingNeedsProfile';
}

/// [TrainingTransport] через клиент Supabase, в который вошёл владелец.
final class SupabaseTrainingTransport
    implements TrainingTransport, TrainingPhotoTransport {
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
    try {
      final r = await SupabaseTransport.guard(
        ownerId,
        () => _client.rpc<Object?>(
          'training_push',
          params: {'p_changes': changes},
        ),
      );
      return (r! as Map).cast<String, Object?>();
    } on PostgrestException catch (e) {
      if (e.message == 'no_app_user') throw const TrainingNeedsProfile();
      rethrow;
    }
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

  StorageFileApi get _bucket => _client.storage.from('training-photos');

  @override
  Future<void> uploadPhoto(String ownerId, String path, Uint8List bytes) async {
    _check(ownerId);
    try {
      await _bucket.uploadBinary(
        path,
        bytes,
        fileOptions: const FileOptions(contentType: 'image/jpeg'),
      );
    } on StorageException catch (e) {
      // Уже лежит (прошлая отправка дошла, ответ — нет).
      if (e.statusCode == '409' || e.message.contains('exists')) return;
      rethrow;
    }
  }

  @override
  Future<Uint8List> downloadPhoto(String ownerId, String path) {
    _check(ownerId);
    return _bucket.download(path);
  }

  @override
  Future<List<String>> photoPurgeList(String ownerId) async {
    _check(ownerId);
    final r = await SupabaseTransport.guard(
      ownerId,
      () => _client.rpc<Object?>('training_photo_purge_list'),
    );
    return [for (final x in (r as List?) ?? const []) x as String];
  }

  @override
  Future<void> removePhotos(String ownerId, List<String> paths) async {
    _check(ownerId);
    await _bucket.remove(paths);
    await SupabaseTransport.guard(
      ownerId,
      () => _client.rpc<Object?>(
        'training_photo_purged',
        params: {'p_paths': paths},
      ),
    );
  }
}
