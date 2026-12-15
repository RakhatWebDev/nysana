import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:nysana_ui/nysana_ui.dart';

import '../../l10n/generated/nysana_app_localizations.dart';
import '../../shared/judge_work.dart';
import 'judge_text.dart';

/// `/judge`: «Судейство», the judge's assignments: tournament, targets and
/// the programmes to score in.
class JudgeHomeScreen extends ConsumerWidget {
  const JudgeHomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = NysanaAppLocalizations.of(context);
    final work = ref.watch(judgeWorkProvider);
    final language = Localizations.localeOf(context).languageCode;
    return Scaffold(
      appBar: AppBar(title: Text(l10n.judgeTitle)),
      body: RefreshIndicator(
        onRefresh: () => ref.refresh(judgeWorkProvider.future),
        child: ListView(
          padding: const EdgeInsets.all(NysanaSpacing.lg),
          children: [
            switch (work) {
              AsyncData(:final value) when value.isEmpty => EmptyState(
                icon: Icons.sports_outlined,
                title: l10n.judgeEmpty,
                message: l10n.judgeEmptyHint,
              ),
              AsyncData(:final value) => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final a in value) ...[
                    _AssignmentCard(assignment: a, language: language),
                    const SizedBox(height: NysanaSpacing.md),
                  ],
                ],
              ),
              AsyncError() => ErrorBanner(
                onRetry: () => ref.invalidate(judgeWorkProvider),
              ),
              _ => const Center(child: CircularProgressIndicator()),
            },
          ],
        ),
      ),
    );
  }
}

class _AssignmentCard extends StatelessWidget {
  const _AssignmentCard({required this.assignment, required this.language});

  final JudgeAssignment assignment;
  final String language;

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaAppLocalizations.of(context);
    final text = Theme.of(context).textTheme;
    return NysanaCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(assignment.nameIn(language), style: text.titleMedium),
          const SizedBox(height: NysanaSpacing.xs),
          Text(
            assignment.targets.isEmpty
                ? l10n.judgeWholeProgram
                : l10n.judgeTargets(assignment.targets.join(', ')),
            style: text.bodyMedium,
          ),
          const SizedBox(height: NysanaSpacing.sm),
          if (assignment.programs.isEmpty)
            Text(l10n.judgeNoPrograms, style: text.bodySmall),
          for (final p in assignment.programs)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(p.titleIn(language)),
              subtitle: Text(
                (p.bracket?.isLeague ?? false)
                    ? l10n.judgeLeagueMatches(p.bracket!.playable.length)
                    : l10n.judgeArchersCount(p.archers.length),
              ),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [stageChip(l10n, p), const Icon(Icons.chevron_right)],
              ),
              onTap: () => unawaited(
                context.push(
                  '/judge/${assignment.assignmentId}/${p.competitionId}',
                ),
              ),
            ),
        ],
      ),
    );
  }
}
