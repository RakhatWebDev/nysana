import 'package:flutter/material.dart';
import 'package:nysana_ui/nysana_ui.dart';

import '../../l10n/generated/nysana_competitions_localizations.dart';
import '../view/my_tournament.dart';
import 'labels.dart';

/// A one-line summary of where the athlete stands («2 место», «Дальше:
/// полуфинал»…).
String standingText(NysanaCompetitionsLocalizations l10n, MyProgram p) =>
    switch (p.standing) {
      PlacedStanding(:final place) => l10n.competitionsMePlace(place),
      InBracketStanding(:final next) =>
        next.outcome == MatchOutcome.live
            ? l10n.competitionsMeShootingNow(roundText(l10n, next.label))
            : l10n.competitionsMeNext(roundText(l10n, next.label)),
      EliminatedStanding(:final match) => l10n.competitionsMeOut(
        roundText(l10n, match.label),
      ),
      QualificationStanding(:final rank) =>
        rank == null
            ? l10n.competitionsMeQualificationNoRank
            : l10n.competitionsMeQualification(rank, p.fieldSize),
      NotStartedStanding() => l10n.competitionsMeNotStarted,
    };

/// The athlete in one programme: place, qualification, matches, numbers.
class MyProgramCard extends StatelessWidget {
  const MyProgramCard({super.key, required this.program});

  final MyProgram program;

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaCompetitionsLocalizations.of(context);
    final theme = Theme.of(context);
    final lang = languageOf(context);
    final p = program;
    final q = p.qualification;
    return NysanaCard(
      key: ValueKey('my-program-${p.program.competitionId}'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(p.program.label(lang), style: theme.textTheme.titleMedium),
          const SizedBox(height: NysanaSpacing.xs),
          Text(
            standingText(l10n, p),
            style: theme.textTheme.headlineSmall?.copyWith(
              color: theme.colorScheme.primary,
              fontWeight: FontWeight.w700,
            ),
          ),
          if (q?.rank != null && p.standing is! QualificationStanding) ...[
            const SizedBox(height: NysanaSpacing.xs),
            Text(
              l10n.competitionsMeQualification(q!.rank!, p.fieldSize),
              style: theme.textTheme.bodyMedium,
            ),
          ],
          if (p.matches.isNotEmpty) ...[
            const SizedBox(height: NysanaSpacing.lg),
            Text(l10n.competitionsMePath, style: theme.textTheme.titleSmall),
            const SizedBox(height: NysanaSpacing.sm),
            for (final m in p.matches) _MyMatchTile(match: m),
          ],
          const SizedBox(height: NysanaSpacing.lg),
          Text(l10n.competitionsMeStats, style: theme.textTheme.titleSmall),
          const SizedBox(height: NysanaSpacing.sm),
          _StatsGrid(stats: p.stats),
        ],
      ),
    );
  }
}

class _MyMatchTile extends StatelessWidget {
  const _MyMatchTile({required this.match});

  final MyMatch match;

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaCompetitionsLocalizations.of(context);
    final theme = Theme.of(context);
    final lang = languageOf(context);
    final m = match;
    final kind = switch (m.outcome) {
      MatchOutcome.won => StatusKind.success,
      MatchOutcome.lost => StatusKind.neutral,
      MatchOutcome.live => StatusKind.error,
      MatchOutcome.upcoming => StatusKind.info,
      MatchOutcome.voided => StatusKind.warning,
    };
    final opponent = m.isBye
        ? l10n.competitionsBye
        : m.opponent == null
        ? l10n.competitionsTbd
        : entryText(l10n, m.opponent, lang);
    final method =
        m.outcome == MatchOutcome.won || m.outcome == MatchOutcome.lost
        ? methodText(l10n, m.match.method)
        : null;
    final mine = m.myRounds.whereType<int>().toList();
    final theirs = m.opponentRounds.whereType<int>().toList();
    final score = m.myTotal != null && m.opponentTotal != null && !m.isBye
        ? '${m.myTotal} : ${m.opponentTotal}'
        : null;
    return Padding(
      key: ValueKey('my-match-${m.match.id}'),
      padding: const EdgeInsets.only(bottom: NysanaSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  roundText(l10n, m.label),
                  style: theme.textTheme.labelLarge,
                ),
              ),
              StatusChip(label: outcomeText(l10n, m.outcome), kind: kind),
            ],
          ),
          const SizedBox(height: NysanaSpacing.xxs),
          Text(
            l10n.competitionsMeOpponent(opponent),
            style: theme.textTheme.bodyMedium,
          ),
          if (score != null || method != null)
            Text(
              [?score, ?method].join(' · '),
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
          if (mine.isNotEmpty)
            Text(
              '${mine.join(' ')}  /  ${theirs.join(' ')}',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
        ],
      ),
    );
  }
}

class _StatsGrid extends StatelessWidget {
  const _StatsGrid({required this.stats});

  final MyStats stats;

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaCompetitionsLocalizations.of(context);
    final avg = stats.averageRound;
    final cells = <(String, String)>[
      (
        l10n.competitionsStatQualificationTotal,
        stats.qualificationTotal?.toString() ?? '—',
      ),
      (
        l10n.competitionsStatMatches,
        '${stats.matchesWon} / ${stats.matchesLost}',
      ),
      (
        l10n.competitionsStatAverageRound,
        avg == null ? '—' : avg.toStringAsFixed(1),
      ),
      (l10n.competitionsStatBestRound, stats.bestRound?.toString() ?? '—'),
      (l10n.competitionsStatRoundsWon, stats.roundsWonCount.toString()),
    ];
    final theme = Theme.of(context);
    return Wrap(
      spacing: NysanaSpacing.lg,
      runSpacing: NysanaSpacing.md,
      children: [
        for (final (label, value) in cells)
          SizedBox(
            width: 140,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  value,
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                Text(
                  label,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
