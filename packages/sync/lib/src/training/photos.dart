/// Фото мишени к подходу (T20, часть 2): файлы в закрытом хранилище
/// `training-photos`. Снимок сначала ложится на телефон и уходит, когда
/// появится связь; ненужные файлы сервер ставит в очередь, телефон их
/// удаляет.
library;

import 'dart:typed_data';

/// Наибольший размер снимка (так же ограничено хранилище).
const trainingPhotoMaxBytes = 1024 * 1024;

/// Сервер файлов фото. Реализация на Supabase —
/// `SupabaseTrainingTransport`; без неё фото живут только на телефоне.
abstract interface class TrainingPhotoTransport {
  /// Кладёт файл; уже лежащий с тем же путём — не ошибка.
  Future<void> uploadPhoto(String ownerId, String path, Uint8List bytes);

  Future<Uint8List> downloadPhoto(String ownerId, String path);

  /// Свои файлы, которые сервер просит удалить.
  Future<List<String>> photoPurgeList(String ownerId);

  /// Удаляет файлы и снимает их из очереди сервера.
  Future<void> removePhotos(String ownerId, List<String> paths);
}

/// Путь снимка подхода [endId] владельца [ownerId], снятого в [at].
String trainingPhotoPath(String ownerId, String endId, DateTime at) =>
    '$ownerId/$endId-${at.millisecondsSinceEpoch}.jpg';

/// Подход, к которому относится путь [path]; не путь снимка — `null`.
String? trainingPhotoEnd(String path) {
  final m = RegExp(r'^[^/]+/(.+)-\d+\.jpg$').firstMatch(path);
  return m?.group(1);
}
