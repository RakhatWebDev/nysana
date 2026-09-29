import 'dart:math';

import 'package:nysana_core/nysana_core.dart' show canonicalJson;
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

  /// Очередь пересчёта (§9) — тест кладёт задания через [enqueueRecomputeJob]
  /// (тем же путём, каким это в БД для `rules_reapproved` делает триггер
  /// приёма, а для `core_version`/`self_check` — сам воркер) и читает
  /// результат отсюда же после `recomputeStep`.
  final List<Map<String, Object?>> jobs = [];
  int _jobSeq = 0;

  /// `tournament.status`, по умолчанию `'running'` (не архив) — тест
  /// переопределяет для сценария с архивным турниром.
  final Map<String, String> tournamentStatuses = {};

  /// Очередь непроверенных `tournament_discipline` (§10, задача 12) — тест
  /// кладёт сюда строки через [seedDiscipline]; [nextUnvalidatedDiscipline]
  /// берёт первую и не удаляет её саму (условная запись имитируется в
  /// [setParamsValidated]/[setParamsErrors] — сверкой [params] с тем, что
  /// сейчас лежит в этой карте).
  final Map<String, Map<String, Object?>> disciplineParamsById = {};

  void seedDiscipline(String id, Map<String, Object?> params) {
    disciplineParamsById[id] = params;
  }

  /// Записанные `params_validated_hash`/`params_errors`, по id дисциплины —
  /// для проверки в тестах, зеркалит `tournament_discipline`'s две колонки.
  final Map<String, String> paramsValidatedHash = {};
  final Map<String, List<Map<String, Object?>>> paramsErrors = {};

  /// Протесты этапа (§7, задача 13), по `stage_id` — тест кладёт сюда то, что
  /// `protestsOfStage` должна вернуть; по умолчанию пусто (нет протестов).
  final Map<String, List<ProtestCase>> protestsByStage = {};

  final Random _rnd = Random();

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
        if (e.stageId == stageId && e.admitted && _visible(e.cursor)) e,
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

  @override
  Future<RecomputeJob?> claimRecomputeJob(int epoch) async {
    final queued =
        [
          for (final j in jobs)
            if (j['status'] == 'queued') j,
        ]..sort((a, b) {
          final byPriority = (b['priority']! as int).compareTo(
            a['priority']! as int,
          );
          if (byPriority != 0) return byPriority;
          return (a['createdAt']! as int).compareTo(b['createdAt']! as int);
        });
    if (queued.isEmpty) return null;
    final job = queued.first;
    job['status'] = 'running';
    return RecomputeJob(
      id: job['id']! as String,
      scope: job['scope']! as Map<String, Object?>,
      reason: job['reason']! as String,
      priority: job['priority']! as int,
    );
  }

  @override
  Future<void> requeueRecomputeJob(String jobId) async {
    for (final j in jobs) {
      if (j['id'] == jobId && j['status'] == 'running') j['status'] = 'queued';
    }
  }

  @override
  Future<void> completeRecomputeJob(
    String jobId,
    Map<String, Object?> report,
  ) async {
    final job = jobs.firstWhere((j) => j['id'] == jobId);
    job['status'] = 'done';
    job['report'] = report;
  }

  @override
  Future<void> failRecomputeJob(
    String jobId,
    String error, {
    List<Map<String, Object?>> changes = const [],
  }) async {
    final job = jobs.firstWhere((j) => j['id'] == jobId);
    job['status'] = 'failed';
    job['report'] = {'error': error, 'changes': changes};
  }

  @override
  Future<String> enqueueRecomputeJob({
    required Map<String, Object?> scope,
    required String reason,
    int priority = 0,
  }) async {
    final id = 'job-${_jobSeq++}';
    jobs.add({
      'id': id,
      'scope': scope,
      'reason': reason,
      'priority': priority,
      'status': 'queued',
      'report': null,
      'createdAt': _jobSeq,
    });
    return id;
  }

  @override
  Future<int> requeueRunningJobs() async {
    var count = 0;
    for (final job in jobs) {
      if (job['status'] == 'running') {
        job['status'] = 'queued';
        count++;
      }
    }
    return count;
  }

  @override
  Future<String> tournamentStatus(String tournamentId) async =>
      tournamentStatuses[tournamentId] ?? 'running';

  @override
  Future<String?> cursorCoreVersion(String tournamentId) async =>
      _coreVersions[tournamentId];

  @override
  Future<void> setCursorCoreVersion(
    int epoch,
    String tournamentId,
    String coreVersion,
  ) async {
    _coreVersions[tournamentId] = coreVersion;
  }

  @override
  Future<List<String>> openStagesOf(String tournamentId) async => [
    for (final s in stagesByTournament[tournamentId] ?? const <StageMeta>[])
      if (stageInputsByStage[s.stageId] != null) s.stageId,
  ];

  @override
  Future<String?> randomOpenStage() async {
    final open = [
      for (final entry in stageInputsByStage.entries)
        if (entry.value != null) entry.key,
    ];
    if (open.isEmpty) return null;
    return open[_rnd.nextInt(open.length)];
  }

  @override
  Future<DisciplineParamsRow?> nextUnvalidatedDiscipline() async {
    for (final entry in disciplineParamsById.entries) {
      if (paramsValidatedHash.containsKey(entry.key) ||
          paramsErrors.containsKey(entry.key)) {
        continue;
      }
      return DisciplineParamsRow(id: entry.key, params: entry.value);
    }
    return null;
  }

  @override
  Future<void> setParamsValidated(
    int epoch,
    String id,
    Map<String, Object?> params,
    String hash,
  ) async {
    // Условная запись (§10, задача 12): `where … and params = …` — здесь
    // сверка того же значения [params] с тем, что сейчас лежит в карте
    // (тест мог поменять его между чтением и записью, как конкурентное
    // изменение в БД).
    if (canonicalJson(disciplineParamsById[id]) != canonicalJson(params)) {
      return;
    }
    paramsValidatedHash[id] = hash;
  }

  @override
  Future<void> setParamsErrors(
    int epoch,
    String id,
    Map<String, Object?> params,
    List<Map<String, Object?>> errors,
  ) async {
    if (canonicalJson(disciplineParamsById[id]) != canonicalJson(params)) {
      return;
    }
    paramsErrors[id] = errors;
  }

  @override
  Future<List<ProtestCase>> protestsOfStage(String stageId) async =>
      protestsByStage[stageId] ?? const [];

  /// `platform_setting('schema_version')` — тест задаёт своё значение.
  String? schemaVersionValue;

  /// Ответ [healthStats]; `null` — «БД недоступна», бросает.
  HealthStats? health;

  @override
  Future<String?> schemaVersion() async => schemaVersionValue;

  @override
  Future<List<String>> cursorTournaments() async =>
      _cursors.keys.toList()..sort();

  @override
  Future<HealthStats> healthStats() async =>
      health ?? (throw StateError('MemoryStore: no database'));
}
