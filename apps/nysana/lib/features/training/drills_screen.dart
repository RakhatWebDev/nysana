import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:nysana_ui/nysana_ui.dart';

import '../../l10n/generated/nysana_app_localizations.dart';
import 'drills.dart';

String situationName(NysanaAppLocalizations l10n, DrillSituation s) =>
    switch (s) {
      DrillSituation.trailing => l10n.trainingSituationTrailing,
      DrillSituation.pressure => l10n.trainingSituationPressure,
      DrillSituation.leading => l10n.trainingSituationLeading,
      DrillSituation.targetPanic => l10n.trainingSituationTargetPanic,
      DrillSituation.beforeCompetition =>
        l10n.trainingSituationBeforeCompetition,
      DrillSituation.everyTraining => l10n.trainingSituationEveryTraining,
    };

/// «Упражнения» (`/training/drills`, T30): tabs «Голова» and «Техника», a
/// situation filter, the note that the cards come from open sources.
class DrillsScreen extends ConsumerStatefulWidget {
  const DrillsScreen({super.key});

  @override
  ConsumerState<DrillsScreen> createState() => _DrillsScreenState();
}

class _DrillsScreenState extends ConsumerState<DrillsScreen> {
  DrillSituation? _situation;

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaAppLocalizations.of(context);
    final theme = Theme.of(context);
    final drills = ref.watch(drillsProvider).value;
    final lang = Localizations.localeOf(context).languageCode;

    Widget list(DrillKind kind) {
      final shown = [
        for (final d in drills ?? const <Drill>[])
          if (d.kind == kind &&
              (_situation == null || d.situations.contains(_situation)))
            d,
      ];
      return ListView(
        padding: const EdgeInsets.all(NysanaSpacing.lg),
        children: [
          Text(
            l10n.trainingDrillsUnverified,
            key: const ValueKey('drills-unverified'),
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: NysanaSpacing.sm),
          Wrap(
            spacing: NysanaSpacing.sm,
            runSpacing: NysanaSpacing.sm,
            children: [
              for (final s in DrillSituation.values)
                FilterChip(
                  key: ValueKey('drills-filter-${s.name}'),
                  label: Text(situationName(l10n, s)),
                  selected: _situation == s,
                  onSelected: (on) =>
                      setState(() => _situation = on ? s : null),
                ),
            ],
          ),
          const SizedBox(height: NysanaSpacing.md),
          for (final d in shown) ...[
            NysanaCard(
              key: ValueKey('drill-${d.id}'),
              onTap: () => context.go('/training/drills/${d.id}'),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(d.titleIn(lang), style: theme.textTheme.titleMedium),
                  Text(
                    [
                      l10n.trainingDrillMinutes(d.minutes),
                      l10n.trainingDrillLevel(d.level),
                      for (final s in d.situations) situationName(l10n, s),
                    ].join(' · '),
                    style: theme.textTheme.bodySmall,
                  ),
                ],
              ),
            ),
            const SizedBox(height: NysanaSpacing.sm),
          ],
        ],
      );
    }

    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: Text(l10n.trainingDrills),
          bottom: TabBar(
            tabs: [
              Tab(
                key: const ValueKey('drills-tab-mind'),
                text: l10n.trainingDrillsMind,
              ),
              Tab(
                key: const ValueKey('drills-tab-technique'),
                text: l10n.trainingDrillsTechnique,
              ),
            ],
          ),
        ),
        body: drills == null
            ? const Center(child: CircularProgressIndicator())
            : TabBarView(
                children: [list(DrillKind.mind), list(DrillKind.technique)],
              ),
      ),
    );
  }
}
