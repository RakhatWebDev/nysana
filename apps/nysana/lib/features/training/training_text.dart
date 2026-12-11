import 'package:flutter/material.dart';
import 'package:nysana_sync/nysana_sync.dart';

import '../../l10n/generated/nysana_app_localizations.dart';

/// The name of a discipline key of the catalogue; null for none.
String? disciplineName(NysanaAppLocalizations l10n, String? key) =>
    switch (key) {
      null => null,
      'jamby' => l10n.trainingDisciplineJamby,
      'qalqan' => l10n.trainingDisciplineQalqan,
      'puta' => l10n.trainingDisciplinePuta,
      _ => key,
    };

/// `30 м`, `12,5 м`.
String distanceText(NysanaAppLocalizations l10n, double m) =>
    l10n.trainingDistanceValue(
      m == m.roundToDouble() ? m.toStringAsFixed(0) : m.toString(),
    );

String purposeName(NysanaAppLocalizations l10n, BlockPurpose p) => switch (p) {
  BlockPurpose.warmup => l10n.trainingPurposeWarmup,
  BlockPurpose.sighting => l10n.trainingPurposeSighting,
  BlockPurpose.technique => l10n.trainingPurposeTechnique,
  BlockPurpose.work => l10n.trainingPurposeWork,
};

String moodName(NysanaAppLocalizations l10n, Mood m) => switch (m) {
  Mood.good => l10n.trainingMoodGood,
  Mood.ok => l10n.trainingMoodOk,
  Mood.bad => l10n.trainingMoodBad,
};

/// «Жамбы · 30 м · 5 стрел» — what a setup is, for a block's title and
/// «Как в прошлый раз».
String setupTitle(NysanaAppLocalizations l10n, BlockSetup s) {
  final parts = <String>[
    if (s.kind == BlockKind.count)
      purposeName(l10n, s.purpose ?? BlockPurpose.warmup),
    ?disciplineName(l10n, s.disciplineKey),
    if (s.distanceM case final d?) distanceText(l10n, d),
    if (s.kind == BlockKind.ends) ...[
      l10n.trainingArrowsPerEndShort(s.arrowsPerEnd),
      if (s.scoring == Scoring.zones) l10n.trainingScoringZones,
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

/// «20/25» for an ends block, «12 стрел» for a count block.
String blockResult(NysanaAppLocalizations l10n, TrainingBlockInfo b) =>
    b.kind == BlockKind.count
    ? l10n.trainingArrows(b.arrows)
    : '${b.points}/${b.maxPoints}';
