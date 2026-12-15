import '../events/event.dart';
import '../formats/bracket_params.dart';
import '../formats/discipline_params.dart';
import '../formats/param_error.dart';
import '../formats/registry.dart';
import '../formats/team_params.dart';
import 'elimination.dart';
import '../league/schedule.dart';
import 'league.dart';
import 'qualification.dart';

/// Сборка снимка этапа для свёртки — общая для воркера и клиента
/// (подпроект 4, §4: локальная свёртка тем же ядром, что у сервера). Только
/// из данных этапа, без счёта.

/// Параметры дисциплины или зачёта не проходят проверку ядра, либо таблица
/// матчей сетки испорчена: этап нельзя свернуть, но это не падение цикла.
final class StageSnapshotError implements Exception {
  const StageSnapshotError(this.stageId, this.message);

  final String stageId;
  final String message;

  @override
  String toString() => 'SnapshotError($stageId): $message';
}

/// Матч сетки этапа (таблица `match`).
final class StageMatch {
  const StageMatch({
    required this.matchId,
    required this.kind,
    required this.round,
    required this.position,
  });

  final String matchId;

  /// main | third.
  final String kind;
  final int round;
  final int position;
}

DisciplineParams _disciplineParams(String stageId, Map<String, Object?> raw) =>
    switch (parseDisciplineParams(raw)) {
      ParamsOk<DisciplineParams>(:final value) => value,
      ParamsInvalid<DisciplineParams>(:final errors) =>
        throw StageSnapshotError(stageId, errors.join('; ')),
    };

/// Параметры командного зачёта этапа `aggregate`.
TeamStandingParams teamStandingSnapshotParams(
  String stageId,
  Map<String, Object?> stageParams,
) => switch (parseTeamStandingParams(stageParams)) {
  ParamsOk<TeamStandingParams>(:final value) => value,
  ParamsInvalid<TeamStandingParams>(:final errors) => throw StageSnapshotError(
    stageId,
    errors.join('; '),
  ),
};

/// Снимок квалификации: параметры дисциплины и заморожённый состав.
QualificationSnapshot qualificationSnapshotOf({
  required String stageId,
  required Map<String, Object?> disciplineParams,
  required List<String> fieldEntryIds,
}) {
  final discipline = _disciplineParams(stageId, disciplineParams);
  final bracket = discipline.bracket;
  final qualification = discipline.qualificationOrNull;
  if (qualification == null) {
    throw StageSnapshotError(
      stageId,
      'discipline params have no qualification stage',
    );
  }
  return QualificationSnapshot(
    stageId: stageId,
    params: qualification,
    entryIds: fieldEntryIds,
    advanceCount: bracket?.size.resolve(fieldEntryIds.length),
    dsqEffect: bracket?.dsqEffect ?? DsqEffect.annulAll,
  );
}

/// Снимок сетки: размер — из матчей круга 1 (сетка построена на
/// `stage.started` и не меняется), посев — из действующего `stage.started`
/// среди [events].
EliminationSnapshot eliminationSnapshotOf({
  required String stageId,
  required Map<String, Object?> disciplineParams,
  required List<StageMatch> matches,
  required Iterable<Event> events,
}) {
  final discipline = _disciplineParams(stageId, disciplineParams);
  final bracket = discipline.bracket;
  if (bracket == null) {
    throw StageSnapshotError(
      stageId,
      'discipline params have no bracket stage',
    );
  }
  final round1 = matches.where((m) => m.kind == 'main' && m.round == 1).length;
  if (round1 <= 0) {
    throw StageSnapshotError(
      stageId,
      'no round-1 matches found for elimination stage',
    );
  }
  final size = round1 * 2;
  // assert BracketStructure (степень двойки, >= 2) снимается в релизной
  // сборке — испорченная таблица матчей проверяется явно.
  if (size < 2 || (size & (size - 1)) != 0) {
    throw StageSnapshotError(
      stageId,
      'bracket size $size (from $round1 round-1 matches) is not a power of '
      'two',
    );
  }
  return EliminationSnapshot(
    stageId: stageId,
    params: bracket,
    size: size,
    seeds: _startedSeeds(events),
    matchSlots: {for (final m in matches) m.matchId: _slotKey(m)},
  );
}

String _slotKey(StageMatch m) =>
    m.kind == 'third' ? 'third' : 'r${m.round}:p${m.position}';

/// `seeds` действующего `stage.started`. Пусто, если его ещё нет —
/// `foldElimination` считает недостающие места непосеянными.
List<String?> _startedSeeds(Iterable<Event> events) {
  for (final e in events) {
    if (e.type == 'stage.started') {
      final seeds = e.payload['seeds'] as List?;
      return seeds == null ? const [] : seeds.cast<String?>();
    }
  }
  return const [];
}

/// Снимок кругового этапа лиги: параметры, порядок участников из
/// действующего `stage.started` среди [events] (он задаёт расписание),
/// матчи этапа по (тур, позиция).
LeagueSnapshot leagueSnapshotOf({
  required String stageId,
  required Map<String, Object?> disciplineParams,
  required List<StageMatch> matches,
  required Iterable<Event> events,
}) {
  final discipline = _disciplineParams(stageId, disciplineParams);
  final league = discipline.league;
  if (league == null) {
    throw StageSnapshotError(stageId, 'discipline params have no league stage');
  }
  final entries = <String>[];
  for (final e in events) {
    if (e.type == 'stage.started') {
      for (final x in (e.payload['entries']! as List)) {
        entries.add((x! as Map)['entry_id']! as String);
      }
      break;
    }
  }
  final places = <String, (int, int)>{};
  final seen = <(int, int)>{};
  for (final m in matches) {
    if (m.kind != 'main' || !seen.add((m.round, m.position))) {
      throw StageSnapshotError(
        stageId,
        'league match table is broken at round ${m.round} position '
        '${m.position}',
      );
    }
    places[m.matchId] = (m.round, m.position);
  }
  // Матчи должны совпасть с расписанием Бергера по порядку участников:
  // иначе свёртка — ошибка снимка, а не падение (у клиента тоже).
  final fixtures = roundRobinSchedule(entries);
  final scheduled = {for (final f in fixtures) (f.tour, f.pairIndex + 1)};
  if (scheduled.length != places.length ||
      !places.values.every(scheduled.contains)) {
    throw StageSnapshotError(
      stageId,
      'league matches (${places.length}) do not fit the round robin of '
      '${entries.length} entries',
    );
  }
  return LeagueSnapshot(
    stageId: stageId,
    params: league,
    entries: entries,
    matches: places,
  );
}
