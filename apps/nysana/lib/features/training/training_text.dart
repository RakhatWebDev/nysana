import 'package:flutter/material.dart';
import 'package:nysana_sync/nysana_sync.dart';

import '../../l10n/generated/nysana_app_localizations.dart';

/// The name of a target of the catalogue ([trainingTargets]); null for
/// none, an unknown key as it is.
String? disciplineName(NysanaAppLocalizations l10n, String? key) =>
    switch (key) {
      null => null,
      'jamby' => l10n.trainingDisciplineJamby,
      'qalqan' => l10n.trainingDisciplineQalqan,
      'qalqan_tr' => l10n.trainingDisciplineQalqanTr,
      'puta' => l10n.trainingDisciplinePuta,
      'orta_asia' => l10n.trainingDisciplineOrtaAsia,
      _ => key,
    };

/// `30 м`, `12,5 м`.
String distanceText(NysanaAppLocalizations l10n, double m) =>
    l10n.trainingDistanceValue(
      m == m.roundToDouble() ? m.toStringAsFixed(0) : m.toString(),
    );

String stanceName(NysanaAppLocalizations l10n, Stance s) => switch (s) {
  Stance.standing => l10n.trainingStanceStanding,
  Stance.turning => l10n.trainingStanceTurning,
  Stance.kneeling => l10n.trainingStanceKneeling,
};

String purposeName(NysanaAppLocalizations l10n, BlockPurpose p) => switch (p) {
  BlockPurpose.warmup => l10n.trainingPurposeWarmup,
  BlockPurpose.sighting => l10n.trainingPurposeSighting,
  BlockPurpose.technique => l10n.trainingPurposeTechnique,
  BlockPurpose.work => l10n.trainingPurposeWork,
};

String scenarioName(NysanaAppLocalizations l10n, MatchScenario s) =>
    switch (s) {
      MatchScenario.catchUp => l10n.trainingScenarioCatchUp,
      MatchScenario.pressure => l10n.trainingScenarioPressure,
      MatchScenario.hold => l10n.trainingScenarioHold,
      MatchScenario.even => l10n.trainingScenarioEven,
    };

/// `+2`, `−3`, `0`.
String signed(int n) => n > 0
    ? '+$n'
    : n < 0
    ? '\u2212${-n}'
    : '0';

/// «Жамбы · 30 м · 5 стрел» — what a setup is, for a block's title and
/// «Как в прошлый раз».
String setupTitle(NysanaAppLocalizations l10n, BlockSetup s) {
  final parts = <String>[
    if (s.kind == BlockKind.count)
      purposeName(l10n, s.purpose ?? BlockPurpose.warmup),
    ?(disciplineName(l10n, s.disciplineKey) ?? s.disciplineLabel),
    if (s.distanceM case final d?) distanceText(l10n, d),
    if (s.kind == BlockKind.ends) ...[
      l10n.trainingArrowsPerEndShort(s.arrowsPerEnd),
      // Old blocks scored 0–10 without a target of their own.
      if (s.scoring == Scoring.zones &&
          (targetOf(s.disciplineKey)?.hitsOnly ?? true))
        l10n.trainingScoringZones,
    ],
  ];
  return parts.join(' · ');
}

/// The date and start time of a training.
String sessionWhen(BuildContext context, DateTime startedAt) {
  final m = MaterialLocalizations.of(context);
  final local = startedAt.toLocal();
  return '${m.formatMediumDate(local)}, '
      '${m.formatTimeOfDay(TimeOfDay.fromDateTime(local), alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context))}';
}

/// «12:10» for a match, «20/25» for an ends block, «48/63 · попаданий: 30» where points differ
/// from hits, «12 стрел» for a count block.
String blockResult(NysanaAppLocalizations l10n, TrainingBlockInfo b) =>
    switch (b) {
      _ when b.kind == BlockKind.count => l10n.trainingArrows(b.arrows),
      _ when b.kind == BlockKind.match => switch (matchScore(b)) {
        final m => '${m.me}:${m.opponent}',
      },
      _ when b.scored =>
        '${b.points}/${b.maxPoints} · ${l10n.trainingHitsCount(b.hits)}',
      _ => '${b.points}/${b.maxPoints}',
    };

/// A tag of «Где поплыл?» (wave 2, match review).
String reflectionTagName(NysanaAppLocalizations l10n, String tag) =>
    switch (tag) {
      'trailing' => l10n.trainingTagTrailing,
      'pressure' => l10n.trainingTagPressure,
      'led_relaxed' => l10n.trainingTagLedRelaxed,
      'target_panic' => l10n.trainingTagTargetPanic,
      'steady' => l10n.trainingTagSteady,
      _ => tag,
    };

String routineHelpedName(NysanaAppLocalizations l10n, RoutineHelped r) =>
    switch (r) {
      RoutineHelped.yes => l10n.trainingRoutineHelpedYes,
      RoutineHelped.no => l10n.trainingRoutineHelpedNo,
      RoutineHelped.skipped => l10n.trainingRoutineHelpedSkipped,
    };
