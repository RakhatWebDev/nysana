import 'dart:typed_data';

import 'model.dart';

/// Локальная копия дневника тренировок (T14). Данные каждого владельца
/// (аккаунта) отдельно: на телефоне, где входили двое, один не видит
/// тренировок другого. Реализации: [MemoryTrainingStore] (тесты) и
/// `DriftTrainingStore`.
abstract interface class TrainingStore {
  /// Строки таблицы владельца по ключу; удалённые — только с
  /// [includeDeleted].
  Future<List<TrainingRow>> rows(
    String ownerId,
    TrainingTable table, {
    bool includeDeleted = false,
  });

  Future<TrainingRow?> row(String ownerId, TrainingTable table, String key);

  /// Правка на телефоне: строка помечается «не отправлена», прежний отказ
  /// сервера снимается. Удалённая строка (кроме цели месяца) остаётся
  /// удалённой — как на сервере.
  Future<TrainingRow> writeLocal(String ownerId, TrainingRow row);

  /// Неотправленные строки без отказа: родители раньше детей
  /// ([TrainingTable] по порядку), не больше [limit].
  Future<List<TrainingRow>> dirty(String ownerId, {int? limit});

  /// Итог отправки [sent]: строка, которую с тех пор не правили (то же
  /// `client_updated_at`), становится отправленной, а отклонённая —
  /// получает причину из [rejected] (ключ — `(таблица, ключ строки)`).
  /// Правка, сделанная во время отправки, остаётся неотправленной.
  Future<void> settle(
    String ownerId,
    List<TrainingRow> sent,
    Map<(TrainingTable, String), String> rejected,
  );

  /// Снимает отказы сервера («Повторить»): строки снова ждут отправки, их
  /// данные и время правки не меняются.
  Future<void> clearRejected(String ownerId);

  /// Страница `training_pull`: строки по [mergeTrainingRow] и новый курсор —
  /// атомарно.
  Future<void> applyRemote(
    String ownerId,
    List<TrainingRow> remote,
    int cursor,
  );

  /// Курсор `training_pull` владельца (0 — ничего не получали).
  Future<int> cursor(String ownerId);

  /// Поправка часов телефона к серверу (ноль, пока сервер не отвечал).
  Future<Duration> clockOffset(String ownerId);

  Future<void> putClockOffset(String ownerId, Duration offset);

  /// [trainingTablesTag] клиента, который последним получал строки
  /// владельца; `null` — ещё не записан.
  Future<String?> tablesSeen(String ownerId);

  Future<void> putTablesSeen(String ownerId, String tag);

  /// Стирает всё владельца (выход из аккаунта с удалением данных).
  Future<void> purgeOwner(String ownerId);

  /// Снимок мишени, ещё не отправленный на сервер (T20).
  Future<void> putPhoto(String ownerId, String path, Uint8List bytes);
  Future<Uint8List?> photo(String ownerId, String path);

  /// Пути снимков, которые ждут отправки.
  Future<List<String>> photoPaths(String ownerId);
  Future<void> dropPhoto(String ownerId, String path);

  Future<void> close();
}

/// Общая логика [TrainingStore.writeLocal] и [TrainingStore.settle] для
/// реализаций: что записать, когда на телефоне правят [next], а лежит
/// [current].
///
/// Правка всегда новее того, что она правит: часы телефона могли спешить,
/// когда писалась [current] (или её писал другой телефон), и потом стать
/// правильными. Без этого сервер счёл бы правку устаревшей
/// (`training_stamp`) и молча её отбросил.
TrainingRow localEdit(TrainingRow? current, TrainingRow next) {
  var data = next.data;
  if (current != null &&
      current.deleted &&
      current.table.stickyDelete &&
      !next.deleted) {
    data = {...data, 'deleted_at': current.data['deleted_at']};
  }
  if (current != null &&
      !next.clientUpdatedAt.isAfter(current.clientUpdatedAt)) {
    data = {
      ...data,
      'client_updated_at': current.clientUpdatedAt
          .add(const Duration(milliseconds: 1))
          .toIso8601String(),
    };
  }
  return TrainingRow(table: next.table, data: data, dirty: true);
}

/// Строка после отправки: [current] — что лежит сейчас, [sent] — что ушло.
TrainingRow? settled(TrainingRow? current, TrainingRow sent, String? reason) {
  if (current == null || !current.dirty) return null;
  if (current.data['client_updated_at'] != sent.data['client_updated_at']) {
    return null;
  }
  return reason == null
      ? current.copyWith(dirty: false, rejected: () => null)
      : current.copyWith(rejected: () => reason);
}

/// [TrainingStore] в памяти — для тестов.
final class MemoryTrainingStore implements TrainingStore {
  final _rows = <String, Map<TrainingTable, Map<String, TrainingRow>>>{};
  final _cursor = <String, int>{};
  final _offset = <String, Duration>{};
  final _seen = <String, String>{};
  final _photos = <String, Map<String, Uint8List>>{};

  Map<String, TrainingRow> _of(String owner, TrainingTable t) =>
      (_rows[owner] ??= {})[t] ??= {};

  @override
  Future<List<TrainingRow>> rows(
    String ownerId,
    TrainingTable table, {
    bool includeDeleted = false,
  }) async {
    final m = _of(ownerId, table);
    return [
      for (final k in m.keys.toList()..sort())
        if (includeDeleted || !m[k]!.deleted) m[k]!,
    ];
  }

  @override
  Future<TrainingRow?> row(
    String ownerId,
    TrainingTable table,
    String key,
  ) async => _of(ownerId, table)[key];

  @override
  Future<TrainingRow> writeLocal(String ownerId, TrainingRow row) async {
    final m = _of(ownerId, row.table);
    return m[row.key] = localEdit(m[row.key], row);
  }

  @override
  Future<List<TrainingRow>> dirty(String ownerId, {int? limit}) async {
    final out = <TrainingRow>[];
    final tables = [...TrainingTable.values]
      ..sort((a, b) => a.ord.compareTo(b.ord));
    for (final t in tables) {
      final m = _of(ownerId, t);
      for (final k in m.keys.toList()..sort()) {
        final r = m[k]!;
        if (r.dirty && r.rejected == null) out.add(r);
        if (limit != null && out.length >= limit) return out;
      }
    }
    return out;
  }

  @override
  Future<void> settle(
    String ownerId,
    List<TrainingRow> sent,
    Map<(TrainingTable, String), String> rejected,
  ) async {
    for (final s in sent) {
      final m = _of(ownerId, s.table);
      final next = settled(m[s.key], s, rejected[(s.table, s.key)]);
      if (next != null) m[s.key] = next;
    }
  }

  @override
  Future<void> clearRejected(String ownerId) async {
    for (final m in (_rows[ownerId] ?? const {}).values) {
      m.updateAll(
        (_, r) => r.rejected == null ? r : r.copyWith(rejected: () => null),
      );
    }
  }

  @override
  Future<void> applyRemote(
    String ownerId,
    List<TrainingRow> remote,
    int cursor,
  ) async {
    final old = _cursor[ownerId] ?? 0;
    if (cursor < old) throw StateError('training cursor moved back');
    for (final r in remote) {
      final m = _of(ownerId, r.table);
      m[r.key] = mergeTrainingRow(m[r.key], r);
    }
    _cursor[ownerId] = cursor;
  }

  @override
  Future<int> cursor(String ownerId) async => _cursor[ownerId] ?? 0;

  @override
  Future<Duration> clockOffset(String ownerId) async =>
      _offset[ownerId] ?? Duration.zero;

  @override
  Future<void> putClockOffset(String ownerId, Duration offset) async =>
      _offset[ownerId] = offset;

  @override
  Future<String?> tablesSeen(String ownerId) async => _seen[ownerId];

  @override
  Future<void> putTablesSeen(String ownerId, String tag) async =>
      _seen[ownerId] = tag;

  @override
  Future<void> purgeOwner(String ownerId) async {
    _photos.remove(ownerId);
    _rows.remove(ownerId);
    _cursor.remove(ownerId);
    _seen.remove(ownerId);
    _offset.remove(ownerId);
  }

  @override
  Future<void> putPhoto(String ownerId, String path, Uint8List bytes) async =>
      (_photos[ownerId] ??= {})[path] = bytes;

  @override
  Future<Uint8List?> photo(String ownerId, String path) async =>
      _photos[ownerId]?[path];

  @override
  Future<List<String>> photoPaths(String ownerId) async => [
    ...?_photos[ownerId]?.keys,
  ];

  @override
  Future<void> dropPhoto(String ownerId, String path) async =>
      _photos[ownerId]?.remove(path);

  @override
  Future<void> close() async {}
}
