import 'package:nysana_core/nysana_core.dart';

import 'model.dart';
import 'store.dart';

/// Параметры дисциплины или командного зачёта не проходят проверку ядра
/// (§6, §12): этап получает `error` в `proj_stage_status`, но цикл не падает
/// — вызывающая сторона (`fold`/`loop`) ловит это исключение как обычную
/// ошибку свёртки этапа. Сама сборка снимка — в ядре (общая с клиентом).
typedef SnapshotError = StageSnapshotError;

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
/// `finalRanking` той программы и свёрнутую квалификацию (режим
/// `qualification_total` берёт суммы из неё), и её деление на группы.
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

/// Круговой этап лиги (T23): `proj_final_ranking` пишет он сам, поэтому
/// знает свою программу.
final class LeagueSnap extends StageSnapshot {
  const LeagueSnap(this.core, {required this.competitionId});

  final LeagueSnapshot core;
  final String competitionId;

  @override
  String get stageId => core.stageId;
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
    case 'round_robin':
      return LeagueSnap(
        leagueSnapshotOf(
          stageId: inputs.stageId,
          disciplineParams: inputs.disciplineParams,
          matches: inputs.matches,
          events: [for (final e in inputs.events) e.toCoreEvent()],
        ),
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

TeamStandingParams _teamStandingParams(StageInputs inputs) =>
    teamStandingSnapshotParams(inputs.stageId, inputs.stageParams);

QualificationSnapshot _qualificationSnapshot(StageInputs inputs) =>
    qualificationSnapshotOf(
      stageId: inputs.stageId,
      disciplineParams: inputs.disciplineParams,
      fieldEntryIds: inputs.fieldEntryIds,
    );

EliminationSnapshot _eliminationSnapshot(StageInputs inputs) =>
    eliminationSnapshotOf(
      stageId: inputs.stageId,
      disciplineParams: inputs.disciplineParams,
      matches: inputs.matches,
      events: [for (final e in inputs.events) e.toCoreEvent()],
    );
