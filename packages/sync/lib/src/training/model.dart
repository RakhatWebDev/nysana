/// Таблица дневника тренировок (T13) так, как её называет канал
/// `training_push`/`training_pull`. Порядок — родители раньше детей:
/// в нём строки уходят на сервер.
enum TrainingTable {
  templates,
  sessions,
  blocks,
  ends,
  goals,
  routines,
  drillLog,
  comps,
  compEntries,
  compEnds,
  compMatches,
  bows,
  arrowSets,
  bowChanges;

  /// Имя раздела в `p_changes` и в ответе `training_pull`.
  String get wire => switch (this) {
    drillLog => 'drill_log',
    compEntries => 'comp_entries',
    compEnds => 'comp_ends',
    compMatches => 'comp_matches',
    arrowSets => 'arrow_sets',
    bowChanges => 'bow_changes',
    _ => name,
  };

  /// Порядок отправки: родители раньше детей. Снаряжение (добавлено
  /// позже) уходит раньше всего — на него ссылаются блоки. У старых таблиц
  /// порядок — их номер, как его уже записала хранилка телефона.
  int get ord => switch (this) {
    bows => -3,
    arrowSets => -2,
    bowChanges => -1,
    _ => index,
  };

  /// Ключ строки: `id` (uuid клиента), у цели месяца — `month`
  /// (`yyyy-MM-01`): цель одна на месяц.
  String get keyField => this == goals ? 'month' : 'id';

  /// Пометка удаления необратима — кроме цели месяца, которую снимают и
  /// ставят снова (как на сервере).
  bool get stickyDelete => this != goals;

  /// Таблица по имени или `null`, если этот клиент её не знает (сервер
  /// новее приложения): такие строки канал пропускает.
  static TrainingTable? tryWire(String s) {
    for (final t in values) {
      if (t.wire == s) return t;
    }
    return null;
  }

  static TrainingTable fromWire(String s) => values.firstWhere(
    (t) => t.wire == s,
    orElse: () => throw FormatException('unknown training table: $s'),
  );
}

/// Таблицы, которые знает этот клиент, через запятую. Хранилка помнит
/// метку последней синхронизации: выросла — канал один раз получает всё с
/// начала, потому что строки новых таблиц прошлая версия пропускала.
final trainingTablesTag = [
  for (final t in TrainingTable.values) t.wire,
].join(',');

/// Строка дневника на телефоне: данные в форме колонок таблицы сервера
/// (`client_updated_at`, `deleted_at` — ISO-8601 в UTC), флаг «не
/// отправлена» и причина отказа сервера, если он её отклонил.
final class TrainingRow {
  TrainingRow({
    required this.table,
    required Map<String, Object?> data,
    this.dirty = false,
    this.rejected,
  }) : data = Map.unmodifiable(data) {
    if (data[table.keyField] is! String) {
      throw ArgumentError('${table.wire}: ${table.keyField} is required');
    }
    if (data['client_updated_at'] is! String) {
      throw ArgumentError('${table.wire}: client_updated_at is required');
    }
  }

  final TrainingTable table;
  final Map<String, Object?> data;

  /// Правка ещё не принята сервером.
  final bool dirty;

  /// Сервер отклонил последнюю отправленную правку (`training_invalid`,
  /// `training_parent_missing` …). Такая строка не отправляется снова, пока
  /// её не поправят на телефоне.
  final String? rejected;

  String get key => data[table.keyField]! as String;

  DateTime get clientUpdatedAt =>
      DateTime.parse(data['client_updated_at']! as String).toUtc();

  bool get deleted => data['deleted_at'] != null;

  TrainingRow copyWith({
    Map<String, Object?>? data,
    bool? dirty,
    String? Function()? rejected,
  }) => TrainingRow(
    table: table,
    data: data ?? this.data,
    dirty: dirty ?? this.dirty,
    rejected: rejected == null ? this.rejected : rejected(),
  );

  @override
  String toString() =>
      'TrainingRow(${table.wire}/$key, dirty: $dirty, rejected: $rejected)';
}

/// Серверные колонки: их ставит сервер, на телефоне они только хранятся.
const trainingServerFields = {'server_seq', 'server_updated_at', 'owner_id'};

/// Что хранить, когда с сервера пришла [remote], а на телефоне лежит
/// [local] (то же правило, что `training_stamp` на сервере):
/// - своей строки нет или она отправлена — берём серверную;
/// - сервер её удалил (кроме цели месяца) — удалена и здесь;
/// - своя неотправленная правка новее серверной — остаётся своя и уйдёт
///   при следующей отправке; равная или старее — берём серверную (равная
///   — это наша же принятая правка).
TrainingRow mergeTrainingRow(TrainingRow? local, TrainingRow remote) {
  final server = remote.copyWith(dirty: false, rejected: () => null);
  if (local == null || !local.dirty) return server;
  if (remote.deleted && remote.table.stickyDelete) return server;
  if (local.clientUpdatedAt.isAfter(remote.clientUpdatedAt)) {
    return local.copyWith(
      data: {
        ...local.data,
        for (final f in trainingServerFields)
          if (remote.data.containsKey(f)) f: remote.data[f],
      },
    );
  }
  return server;
}
