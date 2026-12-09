import 'package:flutter/widgets.dart';

import '../../l10n/generated/nysana_competitions_localizations.dart';
import '../data/models.dart';
import '../view/my_tournament.dart';
import '../view/program_view.dart';

/// The screen's language code (kk, ru, en).
String languageOf(BuildContext context) =>
    Localizations.localeOf(context).languageCode;

/// The round's name.
String roundText(NysanaCompetitionsLocalizations l10n, RoundLabel label) =>
    switch (label) {
      FinalRound() => l10n.competitionsRoundFinal,
      SemifinalRound() => l10n.competitionsRoundSemifinal,
      BronzeMatch() => l10n.competitionsRoundBronze,
      FractionRound(:final denominator) => l10n.competitionsRoundFraction(
        denominator,
      ),
    };

/// The athlete's name, or «Участник № 12» when it is not published.
String entryText(
  NysanaCompetitionsLocalizations l10n,
  EntryInfo? entry,
  String languageCode,
) {
  if (entry == null) return l10n.competitionsAthleteUnknown;
  final name = entry.display.name(languageCode);
  if (name != null) return name;
  final bib = entry.display.bib ?? entry.bib;
  return bib == null || bib.isEmpty
      ? l10n.competitionsAthleteUnknown
      : l10n.competitionsAthleteHidden(bib);
}

/// How a decided match was decided; null when there is nothing to say.
String? methodText(NysanaCompetitionsLocalizations l10n, MatchMethod m) =>
    switch (m) {
      MatchMethod.score => l10n.competitionsMethodScore,
      MatchMethod.shootoff => l10n.competitionsMethodShootoff,
      MatchMethod.measured => l10n.competitionsMethodMeasured,
      MatchMethod.judged => l10n.competitionsMethodJudged,
      MatchMethod.bye => l10n.competitionsMethodBye,
      MatchMethod.walkover => l10n.competitionsMethodWalkover,
      MatchMethod.legacy => l10n.competitionsMethodLegacy,
      MatchMethod.doubleWalkover || MatchMethod.none => null,
    };

String outcomeText(NysanaCompetitionsLocalizations l10n, MatchOutcome o) =>
    switch (o) {
      MatchOutcome.won => l10n.competitionsOutcomeWon,
      MatchOutcome.lost => l10n.competitionsOutcomeLost,
      MatchOutcome.live => l10n.competitionsOutcomeLive,
      MatchOutcome.upcoming => l10n.competitionsOutcomeUpcoming,
      MatchOutcome.voided => l10n.competitionsOutcomeVoided,
    };
