import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:nysana_ui/nysana_ui.dart';

import '../l10n/generated/nysana_app_localizations.dart';

/// The five tabs around the shell's current branch: Home, Tournaments,
/// League, Training and Profile. The same for everyone, guests included.
class ShellScaffold extends StatelessWidget {
  const ShellScaffold({super.key, required this.navigationShell});

  final StatefulNavigationShell navigationShell;

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaAppLocalizations.of(context);
    final current = navigationShell.currentIndex;
    return Scaffold(
      // System back on the root of another tab goes to Home; on Home it
      // leaves the app as usual. A PopScope on the shell page is asked
      // only while that page is on top, so back from a pushed /sign-in
      // still pops to where it was opened.
      body: PopScope(
        canPop: current == 0,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) navigationShell.goBranch(0);
        },
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: NysanaSizes.contentMaxWidth,
            ),
            child: navigationShell,
          ),
        ),
      ),
      bottomNavigationBar: NysanaBottomBar(
        currentIndex: current,
        onSelected: (i) =>
            navigationShell.goBranch(i, initialLocation: i == current),
        items: [
          NysanaBottomBarItem(
            icon: Icons.home_outlined,
            selectedIcon: Icons.home,
            label: l10n.shellTabHome,
          ),
          NysanaBottomBarItem(
            icon: Icons.emoji_events_outlined,
            selectedIcon: Icons.emoji_events,
            label: l10n.shellTabTournaments,
          ),
          NysanaBottomBarItem(
            icon: Icons.leaderboard_outlined,
            selectedIcon: Icons.leaderboard,
            label: l10n.shellTabLeague,
          ),
          NysanaBottomBarItem(
            icon: Icons.fitness_center_outlined,
            selectedIcon: Icons.fitness_center,
            label: l10n.shellTabTraining,
          ),
          NysanaBottomBarItem(
            icon: Icons.person_outline,
            selectedIcon: Icons.person,
            label: l10n.shellTabProfile,
          ),
        ],
      ),
    );
  }
}
