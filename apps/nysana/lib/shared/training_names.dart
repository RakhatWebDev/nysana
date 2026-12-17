// Names of training targets, distances and stances, shared by Training
// and Home (the week's lines, the weekly summary). Training re-exports them.

import 'package:nysana_sync/nysana_sync.dart';

import '../l10n/generated/nysana_app_localizations.dart';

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

/// «Жамбы · 30 м», ««Орта Азия» · 40 м · С колена».
String progressTitle(NysanaAppLocalizations l10n, ProgressKey k) => [
  ?(disciplineName(l10n, k.targetKey) ?? k.label),
  if (k.distanceM case final d?) distanceText(l10n, d),
  if (k.stance case final s?) stanceName(l10n, s),
].join(' · ');
