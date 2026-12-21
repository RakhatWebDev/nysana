import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:nysana_ui/nysana_ui.dart';

import '../../l10n/generated/nysana_app_localizations.dart';

/// League hub. Links to existing sections; a separate club league catalogue
/// is not available yet.
class LeagueScreen extends StatelessWidget {
  const LeagueScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaAppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(l10n.shellTabLeague)),
      body: ListView(
        padding: const EdgeInsets.all(NysanaSpacing.lg),
        children: [
          NysanaHeroCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Club League',
                  style: Theme.of(
                    context,
                  ).textTheme.titleLarge?.copyWith(color: NysanaBrand.heroInk),
                ),
                const SizedBox(height: NysanaSpacing.sm),
                Text(l10n.leagueEmpty),
              ],
            ),
          ),
          const SizedBox(height: NysanaSpacing.lg),
          NysanaFeatureCard(
            icon: Icons.emoji_events_outlined,
            title: l10n.shellTabTournaments,
            onTap: () => context.go('/tournaments'),
          ),
          const SizedBox(height: NysanaSpacing.md),
          NysanaFeatureCard(
            icon: Icons.track_changes,
            title: l10n.openRoundTitle,
            onTap: () => context.go('/training/open-round'),
          ),
          const SizedBox(height: NysanaSpacing.md),
          NysanaFeatureCard(
            icon: Icons.leaderboard_outlined,
            title: l10n.regionCupTitle,
            onTap: () => context.go('/training/open-round/cup'),
          ),
        ],
      ),
    );
  }
}
