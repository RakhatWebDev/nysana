import 'package:nysana_core/nysana_core.dart' as core;

import 'model.dart';
import 'store.dart';

/// Этап в снимке области (§4, `local_scope`): всё, что нужно ядру для
/// свёртки без сервера. Снимок области турнира — `{stages: [...], ...}`.
final class StageScope {
  const StageScope({
    required this.stageId,
    required this.kind,
    required this.disciplineParams,
    this.stageParams = const {},
    this.fieldEntryIds = const [],
    this.matches = const [],
    this.lifecycle = 'open',
  });

  final String stageId;

  /// qualification | elimination | round_robin | aggregate.
  final String kind;
  final Map<String, Object?> disciplineParams;
  final Map<String, Object?> stageParams;
  final List<String> fieldEntryIds;
  final List<core.StageMatch> matches;
  final String lifecycle;

  Map<String, Object?> toJson() => {
    'stage_id': stageId,
    'kind': kind,
    'discipline_params': disciplineParams,
    'stage_params': stageParams,
    'field_entry_ids': fieldEntryIds,
    'matches': [
      for (final m in matches)
        {
          'match_id': m.matchId,
          'kind': m.kind,
          'round': m.round,
          'position': m.position,
        },
    ],
    'lifecycle': lifecycle,
  };

  static StageScope fromJson(Map<String, Object?> j) => StageScope(
    stageId: j['stage_id']! as String,
    kind: j['kind']! as String,
    disciplineParams: (j['discipline_params']! as Map).cast<String, Object?>(),
    stageParams: ((j['stage_params'] ?? const {}) as Map)
        .cast<String, Object?>(),
    fieldEntryIds: ((j['field_entry_ids'] ?? const []) as List).cast<String>(),
    matches: [
      for (final m
          in ((j['matches'] ?? const []) as List).cast<Map<String, Object?>>())
        core.StageMatch(
          matchId: m['match_id']! as String,
          kind: m['kind']! as String,
          round: (m['round']! as num).toInt(),
          position: (m['position']! as num).toInt(),
        ),
    ],
    lifecycle: j['lifecycle'] as String? ?? 'open',
  );

  /// Этап [stageId] из снимка области турнира, `null` — нет в области.
  static StageScope? of(Map<String, Object?>? scope, String stageId) {
    final stages = scope?['stages'];
    if (stages is! List) return null;
    for (final s in stages.cast<Map<String, Object?>>()) {
      if (s['stage_id'] == stageId) return fromJson(s);
    }
    return null;
  }
}

/// Локальное состояние этапа (§4): свёртка ядром событий сервера и своей
/// очереди, с пометками, что из этого ещё не официально.
final class LocalStage {
  LocalStage._({
    required this.scope,
    required this.events,
    required this.unsentEventIds,
    required this.unconfirmedEventIds,
    required this.localUnitKeys,
    required this.unitIdByKey,
    required this.unitSeq,
    this.qualification,
    this.elimination,
    this.league,
    this.error,
  });

  final StageScope scope;

  /// Вход свёртки в порядке ядра (`orderEvents`).
  final List<core.Event> events;

  /// События своей очереди, ещё не получившие ответа (`not_sent`).
  final Set<String> unsentEventIds;

  /// Принятые сервером, но ещё не пришедшие из `events_since`.
  final Set<String> unconfirmedEventIds;

  /// Единицы (ключ ядра), которых касаются [unsentEventIds] и
  /// [unconfirmedEventIds] — ключ → id этих событий.
  final Map<String, Set<String>> localUnitKeys;

  /// Ключ единицы ядра → `result_unit.id` сервера (по полученным событиям).
  final Map<String, String> unitIdByKey;

  /// Ключ единицы → наибольший `seq` полученных событий этой единицы.
  final Map<String, int> unitSeq;

  final core.QualificationState? qualification;
  final core.EliminationState? elimination;

  /// Круговой этап лиги (`round_robin`, T23).
  final core.LeagueState? league;

  /// Снимок этапа не собрался ([core.StageSnapshotError]).
  final String? error;

  String get stageId => scope.stageId;

  bool get published =>
      scope.lifecycle == 'published' ||
      events.any((e) => e.type == 'stage.published');

  core.SubjectLedger? get ledger =>
      qualification?.ledger ?? elimination?.ledger ?? league?.ledger;

  List<core.StageFlag> get flags =>
      qualification?.flags ?? elimination?.flags ?? league?.flags ?? const [];

  /// Счёт единиц по локальной свёртке — то же, что воркер пишет в
  /// `proj_unit_score` (`core.unitScores`).
  List<core.UnitScore> get unitScores {
    final l = ledger;
    return l == null ? const [] : core.unitScores(l, flags);
  }
}

/// Сборка [LocalStage] из хранилища (§4): `fold(snapshot, local_events +
/// своя очередь)` тем же ядром, что у сервера.
final class LocalState {
  LocalState(this._store);

  final SyncStore _store;

  /// Локальное состояние этапа; `null` — этапа нет в снимке области.
  Future<LocalStage?> stage(String tournamentId, String stageId) async {
    final (scopeJson, received, outbox) = await _store.transaction(
      (tx) async => (
        await tx.scope(tournamentId),
        await tx.eventsOfStage(tournamentId, stageId),
        await tx.outbox(tournamentId: tournamentId),
      ),
    );
    final scope = StageScope.of(scopeJson, stageId);
    if (scope == null) return null;
    return buildLocalStage(scope, received, outbox);
  }
}

/// Чистая часть [LocalState.stage] — для тестов и хаос-проверки.
LocalStage buildLocalStage(
  StageScope scope,
  List<ServerEvent> received,
  List<OutboxEntry> outbox,
) {
  final stageId = scope.stageId;
  final receivedIds = {for (final e in received) e.eventId};
  final events = <core.Event>[for (final e in received) e.toCoreEvent()];

  // Нумерация как у приёма (ingest_counters): счётчик этапа и единиц
  // продолжает полученное, своя очередь — в порядке client_seq.
  var stageNo = 0;
  final unitNo = <String, int>{};
  final unitIdByKey = <String, String>{};
  final unitSeq = <String, int>{};
  final unitOfEvent = <String, String>{};
  final keyOfEvent = <String, String>{};
  for (final e in received) {
    final n = e.stageEventNo;
    if (n != null && n > stageNo) stageNo = n;
    final unit = e.unitId;
    if (unit != null) {
      unitOfEvent[e.eventId] = unit;
      final u = e.unitEventNo ?? 0;
      if (u > (unitNo[unit] ?? 0)) unitNo[unit] = u;
    }
    final key = _subjectKey(e.payload);
    if (key != null) {
      keyOfEvent[e.eventId] = key;
      if (unit != null) unitIdByKey[key] = unit;
    }
  }
  final seqByUnit = <String, int>{};
  for (final e in received) {
    final unit = e.unitId;
    if (unit != null && e.cursor.ownSeq > (seqByUnit[unit] ?? 0)) {
      seqByUnit[unit] = e.cursor.ownSeq;
    }
  }
  for (final MapEntry(:key, value: unit) in unitIdByKey.entries) {
    unitSeq[key] = seqByUnit[unit] ?? 0;
  }

  final unsent = <String>{};
  final unconfirmed = <String>{};
  final localUnitKeys = <String, Set<String>>{};
  for (final o in outbox) {
    if (o.stageId != stageId || receivedIds.contains(o.eventId)) continue;
    final status = o.serverStatus;
    if (o.sendState == SendState.acked) {
      // В свёртку идёт только принятое; карантин — после решения «принять»
      // придёт из events_since.
      if (status == null || status.status != IngestStatus.accepted) continue;
      unconfirmed.add(o.eventId);
    } else {
      unsent.add(o.eventId);
    }
    final env = o.envelope;
    final type = env['type']! as String;
    final payload = (env['payload'] as Map?)?.cast<String, Object?>() ?? {};
    final target = env['supersedes_event_id'] as String?;
    final level = core.eventTypeRules[type]?.level;
    String? unitId;
    int? unitEventNo;
    int? stageEventNo;
    int? stageEventNoSeen;
    var key = _subjectKey(payload);
    if (level == core.EventLevel.byTarget && target != null) {
      unitId = unitOfEvent[target];
      key ??= keyOfEvent[target];
    }
    if (level == core.EventLevel.stage) {
      stageEventNo = ++stageNo;
    } else if (level != core.EventLevel.tournament) {
      final matchId = payload['match_id'] as String?;
      unitId ??= key != null
          ? unitIdByKey[key] ?? 'local:$key'
          : matchId != null
          ? _matchUnit(received, matchId) ?? 'local:match:$matchId'
          : 'local:${o.eventId}';
      unitEventNo = unitNo[unitId] = (unitNo[unitId] ?? 0) + 1;
      stageEventNoSeen = stageNo;
    }
    if (unitId != null) unitOfEvent[o.eventId] = unitId;
    if (key != null) {
      keyOfEvent[o.eventId] = key;
      (localUnitKeys[key] ??= {}).add(o.eventId);
    }
    events.add(
      core.Event(
        eventId: o.eventId,
        type: type,
        stageId: stageId,
        unitId: unitId,
        authorPersonId: o.authorPersonId ?? 'user:${o.authorUserId}',
        onBehalfOfPersonId: env['on_behalf_of_person_id'] as String?,
        source: env['source'] as String? ?? 'device',
        supersedesEventId: target,
        authorityRef: env['authority_ref'] as String?,
        unitEventNo: unitEventNo,
        stageEventNo: stageEventNo,
        stageEventNoSeen: stageEventNoSeen,
        effectiveAtMs: DateTime.parse(
          env['client_recorded_at']! as String,
        ).millisecondsSinceEpoch,
        payload: payload,
      ),
    );
  }

  final ordered = core.orderEvents(events);
  core.QualificationState? qualification;
  core.EliminationState? elimination;
  core.LeagueState? league;
  String? error;
  try {
    switch (scope.kind) {
      case 'qualification':
        qualification = core.foldQualification(
          core.qualificationSnapshotOf(
            stageId: stageId,
            disciplineParams: scope.disciplineParams,
            fieldEntryIds: scope.fieldEntryIds,
          ),
          ordered,
        );
      case 'elimination':
        elimination = core.foldElimination(
          core.eliminationSnapshotOf(
            stageId: stageId,
            disciplineParams: scope.disciplineParams,
            matches: scope.matches,
            events: ordered,
          ),
          ordered,
        );
      case 'round_robin':
        league = core.foldLeague(
          core.leagueSnapshotOf(
            stageId: stageId,
            disciplineParams: scope.disciplineParams,
            matches: scope.matches,
            events: ordered,
          ),
          ordered,
        );
    }
  } on core.StageSnapshotError catch (e) {
    error = e.message;
  }
  return LocalStage._(
    scope: scope,
    events: ordered,
    unsentEventIds: unsent,
    unconfirmedEventIds: unconfirmed,
    localUnitKeys: localUnitKeys,
    unitIdByKey: unitIdByKey,
    unitSeq: unitSeq,
    qualification: qualification,
    elimination: elimination,
    league: league,
    error: error,
  );
}

String? _subjectKey(Map<String, Object?> payload) {
  final s = payload['subject'];
  if (s is! Map<String, Object?>) return null;
  try {
    return core.unitKeyOf(core.parseSubject(s));
  } on Object {
    return null;
  }
}

String? _matchUnit(List<ServerEvent> received, String matchId) {
  for (final e in received) {
    if (e.level == 'match' && e.payload['match_id'] == matchId) {
      return e.unitId;
    }
  }
  return null;
}
