import 'package:nysana_worker/src/model.dart';
import 'package:nysana_worker/src/store.dart';

/// [WorkerStore] поверх списков в памяти, для модульных тестов (§14): без
/// Postgres, детерминированная, с ручным управлением горизонтом видимости.
final class MemoryStore implements WorkerStore {
  final Map<String, List<StoredEvent>> _events = {};
  final Map<String, Cursor> _cursors = {};
  final Map<String, String> _coreVersions = {};

  /// Заранее заданные ответы `stageInputs`/`currentProjections` — тест кладёт
  /// сюда то, что должно быть видно этапу; по умолчанию `null`/пусто.
  final Map<String, StageInputs?> stageInputsByStage = {};
  final Map<String, ProjectionSet> projectionsByStage = {};

  /// Этапы турнира (`stagesOfTournament`) — тест описывает программы и
  /// дисциплины турнира; по умолчанию пусто (нет меж-этапной сборки).
  final Map<String, List<StageMeta>> stagesByTournament = {};

  /// Этапы, отпущенные резолюцией `quarantine.resolved` (`releasedStagesOf`),
  /// по `event_id` резолюции.
  final Map<String, List<String>> releasedStagesByResolution = {};

  /// `entryGroups`, по `'$tournamentId:$groupBy'` — тест кладёт сюда карту
  /// заявок в группы, которую в БД дал бы join `entry`/`delegation`.
  final Map<String, Map<String, String>> entryGroupsByTournamentAndGroupBy = {};

  /// Всё, что записал `writeStage`, по порядку вызовов — для проверки в
  /// тестах.
  final List<(int epoch, StageWrite write)> writes = [];

  /// Верхняя граница видимости, исключая её саму (аналог `tx_id <
  /// pg_snapshot_xmin(...)` в БД): курсоры `>= horizon` ещё не отдаются.
  /// `null` — горизонта нет, видно всё добавленное.
  Cursor? horizon;

  void addEvent(StoredEvent e) {
    (_events[e.tournamentId] ??= []).add(e);
  }

  bool _visible(Cursor c) => horizon == null || c < horizon!;

  @override
  Future<List<String>> tournamentsWithWork() async => [
    for (final t in _events.keys)
      if (_hasWork(t)) t,
  ];

  @override
  Future<Cursor?> currentCursor(String tournamentId) async =>
      _cursors[tournamentId];

  bool _hasWork(String tournamentId) {
    final cursor = _cursors[tournamentId];
    final events = _events[tournamentId] ?? const [];
    return events.any((e) {
      final c = e.cursor;
      if (!_visible(c)) return false;
      return cursor == null || c > cursor;
    });
  }

  @override
  Future<(List<StoredEvent>, Cursor?)> readAbove(
    String tournamentId,
    Cursor? after, {
    int limit = 500,
  }) async {
    final events = _events[tournamentId] ?? const [];
    final visible = events.where((e) {
      final c = e.cursor;
      if (!_visible(c)) return false;
      if (after != null && c <= after) return false;
      return true;
    }).toList()..sort((a, b) => a.cursor.compareTo(b.cursor));
    final page = visible.take(limit).toList();
    return (page, page.isEmpty ? null : page.last.cursor);
  }

  @override
  Future<List<StoredEvent>> admittedEventsOfStage(String stageId) async {
    final all = [for (final list in _events.values) ...list]
      ..sort((a, b) => a.cursor.compareTo(b.cursor));
    return [
      for (final e in all)
        if (e.stageId == stageId && e.admitted) e,
    ];
  }

  @override
  Future<StageInputs?> stageInputs(String stageId) async =>
      stageInputsByStage[stageId];

  @override
  Future<ProjectionSet> currentProjections(String stageId) async =>
      projectionsByStage[stageId] ?? const ProjectionSet();

  @override
  Future<void> writeStage(int epoch, StageWrite w) async {
    writes.add((epoch, w));
  }

  @override
  Future<void> advanceCursor(
    int epoch,
    String tournamentId,
    Cursor c,
    String coreVersion,
  ) async {
    _cursors[tournamentId] = c;
    _coreVersions[tournamentId] = coreVersion;
  }

  @override
  Future<List<StageMeta>> stagesOfTournament(String tournamentId) async =>
      stagesByTournament[tournamentId] ?? const [];

  @override
  Future<List<String>> releasedStagesOf(String resolutionEventId) async =>
      releasedStagesByResolution[resolutionEventId] ?? const [];

  @override
  Future<Map<String, String>> entryGroups(
    String tournamentId,
    String groupBy,
  ) async =>
      entryGroupsByTournamentAndGroupBy['$tournamentId:$groupBy'] ?? const {};
}
