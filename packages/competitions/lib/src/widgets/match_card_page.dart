import 'package:flutter/material.dart';
import 'package:nysana_ui/nysana_ui.dart';

import '../../l10n/generated/nysana_competitions_localizations.dart';
import '../data/models.dart';
import '../view/match_card.dart';
import 'labels.dart';
import 'records_widgets.dart';
import 'vote_widgets.dart' show MatchVoteSection;

/// The text of a match card fact.
String factText(
  NysanaCompetitionsLocalizations l10n,
  MatchFact f,
) => switch (f.kind) {
  MatchFactKind.bestQualification => l10n.competitionsFactBestQualification,
  MatchFactKind.noRoundLost => l10n.competitionsFactNoRoundLost(f.a),
  MatchFactKind.perfectRounds => l10n.competitionsFactPerfectRounds(f.a),
  MatchFactKind.beatHigherSeed => l10n.competitionsFactBeatHigherSeed(f.a),
  MatchFactKind.betterAccuracy => l10n.competitionsFactBetterAccuracy(f.a, f.b),
  MatchFactKind.headToHead => l10n.competitionsFactHeadToHead(f.a, f.b, f.c),
};

/// The match card: the score, then each athlete (qualification, path,
/// accuracy, trophies, facts), then their past meetings. [big] — the
/// commentator's mode: larger type, both athletes side by side when wide.
/// [preview] is what the server adds (trophies, meetings); null while it
/// loads or when it failed, the rest is shown anyway.
class MatchCardPage extends StatelessWidget {
  const MatchCardPage({
    super.key,
    required this.view,
    required this.entries,
    this.preview,
    this.big = false,
    this.recordHolders = const {},
    this.vote,
  });

  final MatchCardView view;
  final Map<String, EntryInfo> entries;
  final MatchPreview? preview;
  final bool big;

  /// Entries whose person holds a country record now: «Рекордсмен» by the
  /// name.
  final Set<String> recordHolders;

  /// «Кто победит?» under the athletes (the app's [MatchVoteSection]).
  final Widget? vote;

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaCompetitionsLocalizations.of(context);
    final theme = Theme.of(context);
    final lang = languageOf(context);
    final base = theme.textTheme;
    final scale = big ? 1.6 : 1.0;
    final h2h = preview == null ? null : headToHeadFact(preview!);

    Widget sides(BoxConstraints c) {
      final s1 = _SideColumn(
        side: view.side1,
        trophies: preview?.trophies1,
        big: big,
        fieldSize: view.qualificationSize,
        recordHolder: recordHolders.contains(view.side1.entry?.id),
      );
      final s2 = _SideColumn(
        side: view.side2,
        trophies: preview?.trophies2,
        big: big,
        fieldSize: view.qualificationSize,
        recordHolder: recordHolders.contains(view.side2.entry?.id),
      );
      if (c.maxWidth >= 720) {
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: s1),
            const SizedBox(width: NysanaSpacing.lg),
            Expanded(child: s2),
          ],
        );
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          s1,
          const SizedBox(height: NysanaSpacing.md),
          s2,
        ],
      );
    }

    return MediaQuery(
      data: MediaQuery.of(
        context,
      ).copyWith(textScaler: TextScaler.linear(scale)),
      child: LayoutBuilder(
        builder: (context, c) => ListView(
          padding: const EdgeInsets.all(NysanaSpacing.lg),
          children: [
            Text(
              [
                view.program.label(lang),
                roundText(l10n, view.label),
              ].join(' · '),
              style: base.titleMedium,
            ),
            const SizedBox(height: NysanaSpacing.sm),
            _Score(match: view.match, entries: entries, big: big),
            const SizedBox(height: NysanaSpacing.lg),
            sides(c),
            const SizedBox(height: NysanaSpacing.lg),
            if (vote case final v?) ...[
              v,
              const SizedBox(height: NysanaSpacing.lg),
            ],
            NysanaCard(
              key: const ValueKey('match-h2h'),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    l10n.competitionsMatchCardHeadToHead,
                    style: base.titleSmall,
                  ),
                  const SizedBox(height: NysanaSpacing.xs),
                  if (preview == null)
                    const LinearProgressIndicator()
                  else if (h2h == null)
                    Text(l10n.competitionsMatchCardHeadToHeadNone)
                  else ...[
                    Text(factText(l10n, h2h)),
                    if (preview!.headToHead.lastTournamentSlug != null)
                      Text(
                        l10n.competitionsMatchCardHeadToHeadLast(
                          preview!.headToHead.lastTournamentName.resolve(lang),
                        ),
                        style: base.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Both athletes with their round scores and totals.
class _Score extends StatelessWidget {
  const _Score({required this.match, required this.entries, required this.big});

  final BracketMatch match;
  final Map<String, EntryInfo> entries;
  final bool big;

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaCompetitionsLocalizations.of(context);
    final theme = Theme.of(context);
    final lang = languageOf(context);
    final m = match;
    Widget line(int side) {
      final id = side == 1 ? m.entry1 : m.entry2;
      final rounds = side == 1 ? m.rounds1 : m.rounds2;
      final total = side == 1 ? m.total1 : m.total2;
      final winner = id != null && m.winnerEntry == id;
      final name = id == null
          ? (m.method == MatchMethod.bye
                ? l10n.competitionsBye
                : l10n.competitionsTbd)
          : entryText(l10n, entries[id], lang);
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: NysanaSpacing.xs),
        child: Row(
          children: [
            Expanded(
              child: Text(
                name,
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: winner ? FontWeight.w700 : null,
                ),
              ),
            ),
            for (final r in rounds)
              SizedBox(
                width: 32,
                child: Text(
                  r?.toString() ?? '·',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.titleMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            SizedBox(
              width: 56,
              child: Text(
                total?.toString() ?? '',
                textAlign: TextAlign.end,
                style: theme.textTheme.headlineMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ],
        ),
      );
    }

    return NysanaCard(
      key: ValueKey('match-score-${m.id}'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (m.status == MatchStatus.inProgress)
            Align(
              alignment: Alignment.centerRight,
              child: StatusChip(
                label: m.liveRound == null
                    ? l10n.competitionsOutcomeLive
                    : l10n.competitionsMatchLive(m.liveRound!),
                kind: StatusKind.error,
                icon: Icons.circle,
              ),
            ),
          line(1),
          line(2),
          if (m.status == MatchStatus.decided &&
              methodText(l10n, m.method) != null)
            Text(
              methodText(l10n, m.method)!,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
        ],
      ),
    );
  }
}

/// One athlete's column of the card.
class _SideColumn extends StatelessWidget {
  const _SideColumn({
    required this.side,
    required this.trophies,
    required this.big,
    required this.fieldSize,
    this.recordHolder = false,
  });

  final MatchSideView side;
  final bool recordHolder;

  /// Participants of the qualification table.
  final int fieldSize;
  final List<Trophy>? trophies;
  final bool big;

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaCompetitionsLocalizations.of(context);
    final theme = Theme.of(context);
    final lang = languageOf(context);
    final muted = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final entry = side.entry;
    if (entry == null) {
      return NysanaCard(child: Text(l10n.competitionsTbd, style: muted));
    }
    final q = side.qualification;
    final region = entry.delegationName.resolve(lang);
    final acc = side.accuracy;
    final shownTrophies = trophies ?? const <Trophy>[];
    return NysanaCard(
      key: ValueKey('match-side-${side.side}'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            entryText(l10n, entry, lang),
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          if (recordHolder)
            Row(
              key: ValueKey('match-record-holder-${side.side}'),
              mainAxisSize: MainAxisSize.min,
              children: [
                const RecordBadge(),
                const SizedBox(width: NysanaSpacing.xs),
                Flexible(
                  child: Text(
                    l10n.recordsHolderTitle,
                    style: theme.textTheme.labelLarge?.copyWith(
                      color: NysanaColors.of(context).accent,
                    ),
                  ),
                ),
              ],
            ),
          if (region.isNotEmpty || (entry.country ?? '').isNotEmpty)
            Text(
              [
                if (region.isNotEmpty) region,
                if ((entry.country ?? '').isNotEmpty) entry.country!,
              ].join(' · '),
              style: muted,
            ),
          const SizedBox(height: NysanaSpacing.sm),
          if (q?.total != null)
            Text(
              q!.rank == null
                  ? l10n.competitionsMatchCardQualNoRank(q.total!)
                  : l10n.competitionsMatchCardQual(
                      q.total!,
                      q.rank!,
                      fieldSize,
                    ),
            ),
          if (side.seed != null) Text(l10n.competitionsSeed(side.seed!)),
          if (acc != null)
            Text(
              l10n.competitionsMatchCardAccuracy(
                acc.percent,
                acc.hits,
                acc.possible,
              ),
            ),
          const SizedBox(height: NysanaSpacing.sm),
          Text(
            l10n.competitionsMatchCardPath,
            style: theme.textTheme.titleSmall,
          ),
          if (side.path.isEmpty)
            Text(l10n.competitionsMatchCardPathEmpty, style: muted)
          else
            for (final step in side.path)
              Text(
                step.isBye
                    ? '${roundText(l10n, step.label)}: ${l10n.competitionsBye}'
                    : '${roundText(l10n, step.label)}: '
                          '${entryText(l10n, step.opponent, lang)} '
                          '${step.myTotal ?? ''}:${step.opponentTotal ?? ''}',
              ),
          if (side.facts.isNotEmpty) ...[
            const SizedBox(height: NysanaSpacing.sm),
            for (final f in side.facts)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.star_outline,
                    size: big ? 22 : 16,
                    color: theme.colorScheme.primary,
                  ),
                  const SizedBox(width: NysanaSpacing.xs),
                  Expanded(child: Text(factText(l10n, f))),
                ],
              ),
          ],
          if (shownTrophies.isNotEmpty) ...[
            const SizedBox(height: NysanaSpacing.sm),
            Text(
              l10n.competitionsMatchCardTrophies,
              style: theme.textTheme.titleSmall,
            ),
            for (final t in shownTrophies.take(big ? 3 : 5))
              Text(
                [
                  if (t.place != null) '🏅 ${t.place}',
                  t.tournamentName.resolve(lang),
                  if (!t.disciplineName.isEmpty) t.disciplineName.resolve(lang),
                ].join(' · '),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
          ],
        ],
      ),
    );
  }
}
