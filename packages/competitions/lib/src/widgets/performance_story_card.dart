import 'package:flutter/material.dart';
import 'package:nysana_ui/nysana_ui.dart';

import '../../l10n/generated/nysana_competitions_localizations.dart';
import '../view/performance_story.dart';
import 'labels.dart';
import 'my_program_card.dart' show standingText;
import 'story_image.dart';

/// The templated story: qualification, rounds won, how it ended, place.
String storyText(NysanaCompetitionsLocalizations l10n, PerformanceStory s) {
  final parts = <String>[];
  final total = s.qualTotal, rank = s.qualRank;
  if (total != null && rank != null) {
    parts.add(
      s.qualMax == null
          ? l10n.competitionsStoryQualNoMax(total, rank)
          : l10n.competitionsStoryQual(total, s.qualMax!, rank),
    );
  }
  if (s.wonRounds.isNotEmpty) {
    parts.add(
      l10n.competitionsStoryWon(
        s.wonRounds.map((r) => roundText(l10n, r)).join(', '),
      ),
    );
  }
  switch (s.ending) {
    case ChampionEnding():
      parts.add(l10n.competitionsStoryChampion);
    case BronzeEnding():
      parts.add(l10n.competitionsStoryBronze);
    case LostEnding(:final round, :final toChampion):
      final r = roundText(l10n, round);
      parts.add(
        toChampion
            ? l10n.competitionsStoryLostToChampion(r)
            : l10n.competitionsStoryLost(r),
      );
    case NoBracketEnding():
      break;
  }
  if (s.place != null) parts.add(l10n.competitionsStoryPlace(s.place!));
  return parts.join(' ');
}

/// One line per match: «1/8 финала: Ахметов Нурлан 14:11».
List<String> storyMatchLines(
  NysanaCompetitionsLocalizations l10n,
  PerformanceStory s,
  String languageCode,
) => [
  for (final m in s.matches)
    '${roundText(l10n, m.label)}: '
        '${entryText(l10n, m.opponent, languageCode)} '
        '${m.myTotal ?? '–'}:${m.opponentTotal ?? '–'} · '
        '${outcomeText(l10n, m.outcome)}',
];

/// The share picture's content for [s].
StoryImageContent storyImageContent(
  NysanaCompetitionsLocalizations l10n,
  PerformanceStory s, {
  required String tournamentName,
  required String languageCode,
  required String url,
}) {
  final p = s.program;
  final acc = s.accuracy;
  return StoryImageContent(
    tournament: tournamentName,
    program: p.program.label(languageCode),
    name: entryText(l10n, p.entry, languageCode),
    headline: standingText(l10n, p),
    stats: [
      if (s.qualTotal != null)
        (
          l10n.competitionsTabQualification,
          s.qualMax == null ? '${s.qualTotal}' : '${s.qualTotal}/${s.qualMax}',
        ),
      if (acc != null)
        (l10n.competitionsStoryAccuracyLabel, '${acc.percent} %'),
      if (s.bestRound != null)
        (
          l10n.competitionsStatBestRound,
          s.roundMax == null
              ? '${s.bestRound}'
              : '${s.bestRound}/${s.roundMax}',
        ),
    ],
    matches: storyMatchLines(l10n, s, languageCode),
    story: storyText(l10n, s),
    footer: url,
  );
}

/// «Моё выступление» inside «Я в турнире»: the story, the numbers and a
/// «Поделиться» button. [onShare] makes and shares the picture; null hides
/// the button.
class PerformanceStoryCard extends StatefulWidget {
  const PerformanceStoryCard({super.key, required this.story, this.onShare});

  final PerformanceStory story;
  final Future<void> Function()? onShare;

  @override
  State<PerformanceStoryCard> createState() => _PerformanceStoryCardState();
}

class _PerformanceStoryCardState extends State<PerformanceStoryCard> {
  bool _busy = false;

  Future<void> _share() async {
    final l10n = NysanaCompetitionsLocalizations.of(context);
    final messenger = ScaffoldMessenger.maybeOf(context);
    setState(() => _busy = true);
    try {
      await widget.onShare!();
    } catch (_) {
      messenger?.showSnackBar(
        SnackBar(content: Text(l10n.competitionsStoryShareFailed)),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaCompetitionsLocalizations.of(context);
    final theme = Theme.of(context);
    final s = widget.story;
    final acc = s.accuracy;
    return NysanaCard(
      key: ValueKey('story-${s.program.program.competitionId}'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.auto_stories_outlined,
                color: theme.colorScheme.primary,
              ),
              const SizedBox(width: NysanaSpacing.sm),
              Expanded(
                child: Text(
                  l10n.competitionsStoryTitle,
                  style: theme.textTheme.titleMedium,
                ),
              ),
            ],
          ),
          const SizedBox(height: NysanaSpacing.sm),
          Text(storyText(l10n, s), style: theme.textTheme.bodyLarge),
          const SizedBox(height: NysanaSpacing.sm),
          Wrap(
            spacing: NysanaSpacing.md,
            runSpacing: NysanaSpacing.xs,
            children: [
              if (acc != null)
                Text(l10n.competitionsStoryAccuracy(acc.percent)),
              if (s.bestRound != null && s.roundMax != null)
                Text(
                  l10n.competitionsStoryBestRound(s.bestRound!, s.roundMax!),
                ),
            ],
          ),
          if (widget.onShare != null) ...[
            const SizedBox(height: NysanaSpacing.md),
            Align(
              alignment: Alignment.centerLeft,
              child: FilledButton.icon(
                key: const ValueKey('story-share'),
                onPressed: _busy ? null : _share,
                icon: _busy
                    ? const SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.ios_share),
                label: Text(l10n.competitionsStoryShare),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
