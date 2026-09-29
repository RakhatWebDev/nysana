import 'package:nysana_core/nysana_core.dart';

import 'model.dart';
import 'store.dart';

/// Параметры дисциплины или командного зачёта не проходят проверку ядра
/// (§6, §12): этап получает `error` в `proj_stage_status`, но цикл не падает
/// — вызывающая сторона (`fold`/`loop`) ловит это исключение как обычную
/// ошибку свёртки этапа.
final class SnapshotError implements Exception {
  const SnapshotError(this.stageId, this.message);

  final String stageId;
  final String message;

  @override
  String toString() => 'SnapshotError($stageId): $message';
}

/// Всё, что нужно, чтобы свернуть квалификацию другого этапа той же
/// программы ради `finalRanking` (§7: `proj_final_ranking` сетки нуждается в
/// местах квалификации). Не сама свёртка — только сырьё для неё: `fold`
/// вызывает `foldQualification` сам, `snapshot` считает только из ядра.
final class QualificationStateRef {
  const QualificationStateRef({required this.snapshot, required this.events});

  final QualificationSnapshot snapshot;
  final List<StoredEvent> events;
}

/// Одна программа турнира для командного зачёта (§6: «источники — итоговые
/// места программ турнира»): сырьё, из которого `fold` получает
/// `finalRanking` той программы, и её деление на группы.
final class FinalRankingSource {
  const FinalRankingSource({
    required this.qualification,
    this.elimination,
    this.eliminationEvents = const [],
    required this.dsqEffect,
    required this.groupOfEntry,
  });

  final QualificationStateRef qualification;

  /// `null` — у программы нет сетки (только квалификация).
  final EliminationSnapshot? elimination;
  final List<StoredEvent> eliminationEvents;
  final DsqEffect dsqEffect;

  /// entry_id → ключ группы (`group_by`: делегация или страна).
  final Map<String, String> groupOfEntry;
}

/// Снимок этапа для ядра (§6): один из трёх видов этапа, готовый для
/// `fold.foldStage`. Сборка — только из [StageInputs], без обращения к ядру
/// для счёта (это работа `fold`).
sealed class StageSnapshot {
  const StageSnapshot();

  String get stageId;
}

final class QualSnap extends StageSnapshot {
  const QualSnap(this.core);

  final QualificationSnapshot core;

  @override
  String get stageId => core.stageId;
}

final class ElimSnap extends StageSnapshot {
  const ElimSnap(this.core, this.feeding, {required this.competitionId});

  final EliminationSnapshot core;

  /// `proj_final_ranking.competition_id` (§7): не часть ядра, но нужен, чтобы
  /// записать места программы, а не только этапа.
  final String competitionId;

  /// Квалификация, из которой этот этап отбирал (§6, §7): заполняется
  /// оркестратором, у которого есть входные данные обоих этапов —
  /// [buildSnapshot] видит только один этап за раз и оставляет `null`.
  final QualificationStateRef? feeding;

  @override
  String get stageId => core.stageId;
}

final class AggregateSnap extends StageSnapshot {
  const AggregateSnap(this.stageId, this.params, this.sources);

  @override
  final String stageId;
  final TeamStandingParams params;

  /// Итоговые места программ турнира (§6) — как и [ElimSnap.feeding],
  /// собираются оркестратором из нескольких этапов; [buildSnapshot] отдаёт
  /// пустой список.
  final List<FinalRankingSource> sources;
}

/// Снимок этапа [inputs] для ядра (§6). `null` — этап неизвестного вида
/// (ни один из трёх текущих `stage.kind`); параметры дисциплины/зачёта, не
/// прошедшие проверку ядра, — [SnapshotError], не падение.
StageSnapshot? buildSnapshot(StageInputs inputs) {
  switch (inputs.stageKind) {
    case 'qualification':
      return QualSnap(_qualificationSnapshot(inputs));
    case 'elimination':
      return ElimSnap(
        _eliminationSnapshot(inputs),
        null,
        competitionId: inputs.competitionId,
      );
    case 'aggregate':
      return AggregateSnap(
        inputs.stageId,
        _teamStandingParams(inputs),
        const [],
      );
    default:
      return null;
  }
}

DisciplineParams _disciplineParams(StageInputs inputs) {
  final result = parseDisciplineParams(inputs.disciplineParams);
  return switch (result) {
    ParamsOk<DisciplineParams>(:final value) => value,
    ParamsInvalid<DisciplineParams>(:final errors) => throw SnapshotError(
      inputs.stageId,
      errors.join('; '),
    ),
  };
}

TeamStandingParams _teamStandingParams(StageInputs inputs) {
  final result = parseTeamStandingParams(inputs.stageParams);
  return switch (result) {
    ParamsOk<TeamStandingParams>(:final value) => value,
    ParamsInvalid<TeamStandingParams>(:final errors) => throw SnapshotError(
      inputs.stageId,
      errors.join('; '),
    ),
  };
}

QualificationSnapshot _qualificationSnapshot(StageInputs inputs) {
  final discipline = _disciplineParams(inputs);
  final bracket = discipline.bracket;
  return QualificationSnapshot(
    stageId: inputs.stageId,
    params: discipline.qualification,
    entryIds: inputs.fieldEntryIds,
    advanceCount: bracket?.size.resolve(inputs.fieldEntryIds.length),
    dsqEffect: bracket?.dsqEffect ?? DsqEffect.annulAll,
  );
}

EliminationSnapshot _eliminationSnapshot(StageInputs inputs) {
  final discipline = _disciplineParams(inputs);
  final bracket = discipline.bracket;
  if (bracket == null) {
    throw SnapshotError(
      inputs.stageId,
      'discipline params have no bracket stage',
    );
  }
  // Круг 1 несёт ровно size/2 основных матчей — размер сетки читается из
  // самой сетки (§6: «matchSlots — из … таблицы match»), а не пересчитан из
  // числа участников: сетка уже построена на stage.started и не меняется.
  final round1 = inputs.matches
      .where((m) => m.kind == 'main' && m.round == 1)
      .length;
  if (round1 <= 0) {
    throw SnapshotError(
      inputs.stageId,
      'no round-1 matches found for elimination stage',
    );
  }
  final size = round1 * 2;
  // BracketStructure's own assert (power of two, >= 2) is stripped in
  // release builds — a corrupt match table must not silently build a
  // nonsensical bracket, so this is checked explicitly here.
  if (size < 2 || (size & (size - 1)) != 0) {
    throw SnapshotError(
      inputs.stageId,
      'bracket size $size (from $round1 round-1 matches) is not a power of '
      'two',
    );
  }
  return EliminationSnapshot(
    stageId: inputs.stageId,
    params: bracket,
    size: size,
    seeds: _startedSeeds(inputs),
    matchSlots: {for (final m in inputs.matches) m.matchId: _slotKey(m)},
  );
}

String _slotKey(StageMatch m) =>
    m.kind == 'third' ? 'third' : 'r${m.round}:p${m.position}';

/// `seeds` действующего `stage.started` этапа (§6). Пусто, если событие ещё
/// не найдено среди действующих событий этапа — `foldElimination` считает
/// недостающие места непосеянными (`null`).
List<String?> _startedSeeds(StageInputs inputs) {
  for (final e in inputs.events) {
    if (e.type == 'stage.started') {
      final seeds = e.payload['seeds'] as List?;
      return seeds == null ? const [] : seeds.cast<String?>();
    }
  }
  return const [];
}
