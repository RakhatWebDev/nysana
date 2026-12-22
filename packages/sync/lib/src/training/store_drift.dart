import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart';

import 'model.dart';
import 'store.dart';

/// [TrainingStore] на SQLite через `drift`, сырой SQL без кодогенерации —
/// как `DriftStore`. Своя база (свой файл): у неё своя версия схемы, а
/// очередь событий турнира живёт отдельно и от тренировок не зависит.
final class DriftTrainingStore implements TrainingStore {
  DriftTrainingStore._(this._db);

  static Future<DriftTrainingStore> open(QueryExecutor executor) async {
    final store = DriftTrainingStore._(executor);
    await executor.ensureOpen(_schema);
    return store;
  }

  final QueryExecutor _db;
  Future<void> _tail = Future.value();

  /// Транзакции — по одной: внутри [body] только переданный исполнитель.
  Future<T> _tx<T>(Future<T> Function(QueryExecutor tx) body) {
    final result = Completer<T>();
    _tail = _tail.then((_) async {
      final tx = _db.beginTransaction();
      try {
        await tx.ensureOpen(_schema);
        final value = await body(tx);
        await tx.send();
        result.complete(value);
      } catch (e, s) {
        try {
          await tx.rollback();
        } catch (_) {
          // транзакция и так не зафиксирована — наружу исходная ошибка
        }
        result.completeError(e, s);
      }
    });
    return result.future;
  }

  static TrainingRow _decode(Map<String, Object?> r) => TrainingRow(
    table: TrainingTable.fromWire(r['tbl']! as String),
    data: (jsonDecode(r['data']! as String) as Map).cast<String, Object?>(),
    dirty: r['dirty'] == 1,
    rejected: r['rejected'] as String?,
  );

  static Future<TrainingRow?> _get(
    QueryExecutor tx,
    String owner,
    TrainingTable t,
    String key,
  ) async {
    final rows = await tx.runSelect(
      'select * from training_row where owner_id = ? and tbl = ? and key = ?',
      [owner, t.wire, key],
    );
    return rows.isEmpty ? null : _decode(rows.single);
  }

  static Future<void> _put(
    QueryExecutor tx,
    String owner,
    TrainingRow r,
  ) => tx.runInsert(
    'insert or replace into training_row '
    '(owner_id, tbl, ord, key, data, dirty, rejected) values (?, ?, ?, ?, ?, ?, ?)',
    [
      owner,
      r.table.wire,
      r.table.ord,
      r.key,
      jsonEncode(r.data),
      r.dirty ? 1 : 0,
      r.rejected,
    ],
  );

  static Future<Object?> _meta(
    QueryExecutor tx,
    String owner,
    String key,
  ) async {
    final rows = await tx.runSelect(
      'select value from training_meta where owner_id = ? and key = ?',
      [owner, key],
    );
    return rows.isEmpty ? null : jsonDecode(rows.single['value']! as String);
  }

  static Future<void> _putMeta(
    QueryExecutor tx,
    String owner,
    String key,
    Object value,
  ) => tx.runInsert(
    'insert or replace into training_meta (owner_id, key, value) values (?, ?, ?)',
    [owner, key, jsonEncode(value)],
  );

  @override
  Future<List<TrainingRow>> rows(
    String ownerId,
    TrainingTable table, {
    bool includeDeleted = false,
  }) => _tx((tx) async {
    final rows = await tx.runSelect(
      'select * from training_row where owner_id = ? and tbl = ? order by key',
      [ownerId, table.wire],
    );
    return [
      for (final r in rows.map(_decode))
        if (includeDeleted || !r.deleted) r,
    ];
  });

  @override
  Future<TrainingRow?> row(String ownerId, TrainingTable table, String key) =>
      _tx((tx) => _get(tx, ownerId, table, key));

  @override
  Future<TrainingRow> writeLocal(String ownerId, TrainingRow row) => _tx((
    tx,
  ) async {
    final next = localEdit(await _get(tx, ownerId, row.table, row.key), row);
    await _put(tx, ownerId, next);
    return next;
  });

  @override
  Future<List<TrainingRow>> dirty(String ownerId, {int? limit}) =>
      _tx((tx) async {
        final rows = await tx.runSelect(
          'select * from training_row where owner_id = ? and dirty = 1 '
          'and rejected is null order by ord, key limit ?',
          [ownerId, limit ?? -1],
        );
        return rows.map(_decode).toList();
      });

  @override
  Future<void> settle(
    String ownerId,
    List<TrainingRow> sent,
    Map<(TrainingTable, String), String> rejected,
  ) => _tx((tx) async {
    for (final s in sent) {
      final next = settled(
        await _get(tx, ownerId, s.table, s.key),
        s,
        rejected[(s.table, s.key)],
      );
      if (next != null) await _put(tx, ownerId, next);
    }
  });

  @override
  Future<void> clearRejected(String ownerId) => _tx(
    (tx) => tx.runUpdate(
      'update training_row set rejected = null '
      'where owner_id = ? and rejected is not null',
      [ownerId],
    ),
  );

  @override
  Future<void> applyRemote(
    String ownerId,
    List<TrainingRow> remote,
    int cursor,
  ) => _tx((tx) async {
    final old = (await _meta(tx, ownerId, 'cursor') as num?)?.toInt() ?? 0;
    if (cursor < old) throw StateError('training cursor moved back');
    for (final r in remote) {
      await _put(
        tx,
        ownerId,
        mergeTrainingRow(await _get(tx, ownerId, r.table, r.key), r),
      );
    }
    await _putMeta(tx, ownerId, 'cursor', cursor);
  });

  @override
  Future<int> cursor(String ownerId) => _tx(
    (tx) async => (await _meta(tx, ownerId, 'cursor') as num?)?.toInt() ?? 0,
  );

  @override
  Future<Duration> clockOffset(String ownerId) => _tx(
    (tx) async => Duration(
      milliseconds:
          (await _meta(tx, ownerId, 'clock_offset_ms') as num?)?.toInt() ?? 0,
    ),
  );

  @override
  Future<void> putClockOffset(String ownerId, Duration offset) => _tx(
    (tx) => _putMeta(tx, ownerId, 'clock_offset_ms', offset.inMilliseconds),
  );

  @override
  Future<String?> tablesSeen(String ownerId) =>
      _tx((tx) async => await _meta(tx, ownerId, 'tables_seen') as String?);

  @override
  Future<void> putTablesSeen(String ownerId, String tag) =>
      _tx((tx) => _putMeta(tx, ownerId, 'tables_seen', tag));

  @override
  Future<void> purgeOwner(String ownerId) => _tx((tx) async {
    await tx.runDelete('delete from training_row where owner_id = ?', [
      ownerId,
    ]);
    await tx.runDelete('delete from training_meta where owner_id = ?', [
      ownerId,
    ]);
    await tx.runDelete('delete from training_photo where owner_id = ?', [
      ownerId,
    ]);
  });

  @override
  Future<void> putPhoto(String ownerId, String path, Uint8List bytes) => _tx(
    (tx) => tx.runInsert(
      'insert or replace into training_photo (owner_id, path, bytes) '
      'values (?, ?, ?)',
      [ownerId, path, bytes],
    ),
  );

  @override
  Future<Uint8List?> photo(String ownerId, String path) => _tx((tx) async {
    final rows = await tx.runSelect(
      'select bytes from training_photo where owner_id = ? and path = ?',
      [ownerId, path],
    );
    if (rows.isEmpty) return null;
    final b = rows.single['bytes'];
    return b is Uint8List ? b : Uint8List.fromList((b! as List).cast<int>());
  });

  @override
  Future<List<String>> photoPaths(String ownerId) => _tx((tx) async {
    final rows = await tx.runSelect(
      'select path from training_photo where owner_id = ? order by path',
      [ownerId],
    );
    return [for (final r in rows) r['path']! as String];
  });

  @override
  Future<void> dropPhoto(String ownerId, String path) => _tx(
    (tx) => tx.runDelete(
      'delete from training_photo where owner_id = ? and path = ?',
      [ownerId, path],
    ),
  );

  @override
  Future<void> close() async {
    await _tail;
    await _db.close();
  }
}

const _tables = [
  // ord — порядок таблицы (родители раньше детей) для выборки отправки.
  '''create table if not exists training_row (
    owner_id text not null,
    tbl text not null,
    ord integer not null,
    key text not null,
    data text not null,
    dirty integer not null,
    rejected text,
    primary key (owner_id, tbl, key)
  )''',
  '''create index if not exists training_row_dirty
    on training_row (owner_id, dirty, ord, key)''',
  // Снимки мишени, ещё не отправленные на сервер (T20).
  '''create table if not exists training_photo (
    owner_id text not null,
    path text not null,
    bytes blob not null,
    primary key (owner_id, path)
  )''',
  '''create table if not exists training_meta (
    owner_id text not null,
    key text not null,
    value text not null,
    primary key (owner_id, key)
  )''',
];

const _schema = _Schema();

final class _Schema implements QueryExecutorUser {
  const _Schema();

  @override
  int get schemaVersion => 1;

  @override
  Future<void> beforeOpen(
    QueryExecutor executor,
    OpeningDetails details,
  ) async {
    await executor.ensureOpen(this);
    for (final sql in _tables) {
      await executor.runCustom(sql);
    }
  }
}
