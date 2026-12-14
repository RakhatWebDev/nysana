import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:nysana_sync/nysana_sync.dart';
import 'package:nysana_ui/nysana_ui.dart';

import '../../l10n/generated/nysana_app_localizations.dart';
import 'drills.dart';
import 'mood_scale.dart';
import 'training_providers.dart';
import 'training_text.dart';

/// «Журнал» (`/training/journal`, T31): trainings with mood before and
/// after, each match with its review, drills marked «Сделал»; newest first.
class JournalScreen extends ConsumerWidget {
  const JournalScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = NysanaAppLocalizations.of(context);
    final async = ref.watch(trainingJournalProvider);
    final entries = async.value;
    return Scaffold(
      appBar: AppBar(title: Text(l10n.trainingJournal)),
      body: entries == null
          ? async.hasError
                ? EmptyState(
                    icon: Icons.error_outline,
                    title: l10n.trainingLoadError,
                    actionLabel: l10n.trainingRetry,
                    onAction: () => ref.invalidate(trainingJournalProvider),
                  )
                : const Center(child: CircularProgressIndicator())
          : entries.isEmpty
          ? EmptyState(
              icon: Icons.menu_book_outlined,
              title: l10n.trainingJournalEmpty,
            )
          : ListView(
              padding: const EdgeInsets.all(NysanaSpacing.lg),
              children: [
                for (final e in entries) ...[
                  switch (e) {
                    JournalSession() => _SessionTile(entry: e),
                    JournalMatch() => _MatchTile(entry: e),
                    JournalDrill() => _DrillTile(entry: e),
                  },
                  const SizedBox(height: NysanaSpacing.sm),
                ],
              ],
            ),
    );
  }
}

class _SessionTile extends StatelessWidget {
  const _SessionTile({required this.entry});

  final JournalSession entry;

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaAppLocalizations.of(context);
    final theme = Theme.of(context);
    final s = entry.view.session;
    final mood = s.moodAfter ?? s.moodBefore;
    return NysanaCard(
      key: ValueKey('journal-session-${s.id}'),
      onTap: () => context.go('/training/s/${s.id}'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  sessionWhen(context, s.startedAt),
                  style: theme.textTheme.titleSmall,
                ),
              ),
              Text(l10n.trainingArrows(entry.view.arrows)),
            ],
          ),
          if (mood != null) ...[
            const SizedBox(height: NysanaSpacing.xs),
            StatusChip(
              label: moodBeforeAfter(l10n, s.moodBefore, s.moodAfter),
              kind: moodKind(mood),
            ),
          ],
          if (s.note case final note?) ...[
            const SizedBox(height: NysanaSpacing.xs),
            Text(note, style: theme.textTheme.bodyMedium),
          ],
        ],
      ),
    );
  }
}

class _MatchTile extends StatelessWidget {
  const _MatchTile({required this.entry});

  final JournalMatch entry;

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaAppLocalizations.of(context);
    final theme = Theme.of(context);
    final b = entry.block;
    final score = matchScore(b);
    final who = b.opponentKind == OpponentKind.virtual
        ? l10n.trainingVirtualVs(
            scenarioName(l10n, b.scenario ?? MatchScenario.even),
          )
        : l10n.trainingVs(b.opponentName ?? b.opponentPersonId ?? '—');
    final review = [
      for (final t in b.reflectionTags) reflectionTagName(l10n, t),
      if (b.routineHelped case final r?)
        '${l10n.trainingReflectRoutine} ${routineHelpedName(l10n, r)}',
      ?b.reflectionNote,
    ];
    return Padding(
      padding: const EdgeInsets.only(left: NysanaSpacing.xl),
      child: NysanaCard(
        key: ValueKey('journal-match-${b.id}'),
        onTap: () => context.go('/training/s/${entry.session.session.id}'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.sports_kabaddi_outlined),
                const SizedBox(width: NysanaSpacing.sm),
                Expanded(child: Text(who, style: theme.textTheme.titleSmall)),
                StatusChip(
                  label:
                      '${blockResult(l10n, b)} · ${switch (score.winner) {
                        MatchSide.me => l10n.trainingMatchWon,
                        MatchSide.opponent => l10n.trainingMatchLost,
                        null => l10n.trainingMatchUnfinished,
                      }}',
                  kind: switch (score.winner) {
                    MatchSide.me => StatusKind.success,
                    MatchSide.opponent => StatusKind.error,
                    null => StatusKind.neutral,
                  },
                ),
              ],
            ),
            if (review.isNotEmpty) ...[
              const SizedBox(height: NysanaSpacing.xs),
              Text(review.join(' · '), style: theme.textTheme.bodySmall),
            ],
          ],
        ),
      ),
    );
  }
}

class _DrillTile extends ConsumerWidget {
  const _DrillTile({required this.entry});

  final JournalDrill entry;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = NysanaAppLocalizations.of(context);
    final theme = Theme.of(context);
    final lang = Localizations.localeOf(context).languageCode;
    final id = entry.drill.drillId;
    final drill = ref
        .watch(drillsProvider)
        .value
        ?.where((d) => d.id == id)
        .firstOrNull;
    return NysanaCard(
      key: ValueKey('journal-drill-${entry.drill.id}'),
      onTap: drill == null ? null : () => context.go('/training/drills/$id'),
      child: Row(
        children: [
          const Icon(Icons.psychology_outlined),
          const SizedBox(width: NysanaSpacing.sm),
          Expanded(
            child: Text(
              l10n.trainingJournalDrill(drill?.titleIn(lang) ?? id),
              style: theme.textTheme.bodyLarge,
            ),
          ),
          Text(
            MaterialLocalizations.of(context).formatShortDate(entry.at),
            style: theme.textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}
