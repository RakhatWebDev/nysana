import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:nysana_ui/nysana_ui.dart';
import 'package:nysana_id/nysana_id.dart';

import '../l10n/generated/nysana_app_localizations.dart';
import 'journey.dart';

String journeyLevelName(NysanaAppLocalizations l, int level) => switch (level) {
  0 => l.journeyLevelStart,
  1 => l.journeyLevelStep,
  2 => l.journeyLevelRhythm,
  3 => l.journeyLevelPractice,
  4 => l.journeyLevelConsistency,
  _ => l.journeyLevelPath,
};

/// Same access point in Home, Training and the private profile, without
/// adding a bottom tab or importing one feature module from another.
class JourneyEntry extends ConsumerWidget {
  const JourneyEntry({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = NysanaAppLocalizations.of(context);
    final owner = ref.watch(sessionProvider.select(journeyOwner));
    final summary = switch (ref.watch(journeyProvider)) {
      AsyncData(value: final snapshot?)
          when snapshot.ownerId == owner && owner != null =>
        snapshot.summary,
      _ => null,
    };
    return NysanaFeatureCard(
      icon: Icons.military_tech_outlined,
      title: l.journeyTitle,
      subtitle: summary == null
          ? l.journeyDescription
          : '${l.journeyLevel} ${summary.level + 1} · ${journeyLevelName(l, summary.level)}',
      onTap: () => context.go('/training/journey'),
    );
  }
}
