import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:nysana_ui/nysana_ui.dart';

import '../l10n/generated/nysana_app_localizations.dart';

/// The five tabs around the shell's current branch, in the design pack's
/// order: Home, Tournaments, Training (the round central button), My Club,
/// Profile. The same for everyone, guests included.
///
/// The router's branches keep their order (home, tournaments, league,
/// training, profile); the club branch is appended. League shares the club
/// tab highlight, but tapping that tab opens My Club.
/// Bar position → router branch, and back.
const _branchOfTab = [0, 1, 3, 5, 4];
const _tabOfBranch = [0, 1, 3, 2, 4, 3];

/// Pages whose content scrolls under the glass bottom bar: each adds the
/// body's bottom padding (the bar's height) to the end of its scroll
/// view. Every other page stops above the bar, as before glass.
const _underGlass = {'/', '/training'};

class ShellScaffold extends StatelessWidget {
  const ShellScaffold({
    super.key,
    required this.navigationShell,
    this.location = '/',
  });

  final StatefulNavigationShell navigationShell;

  /// The current path, to tell pages that scroll under the bar.
  final String location;

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaAppLocalizations.of(context);
    final current = navigationShell.currentIndex;
    return Scaffold(
      // The bar is a floating glass capsule: the page goes on under it.
      extendBody: true,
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
            child: _underGlass.contains(location)
                ? navigationShell
                : _AboveBar(child: navigationShell),
          ),
        ),
      ),
      bottomNavigationBar: NysanaBottomBar(
        currentIndex: _tabOfBranch[current],
        onSelected: (tab) {
          final branch = _branchOfTab[tab];
          navigationShell.goBranch(branch, initialLocation: branch == current);
        },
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
            icon: Icons.track_changes,
            label: l10n.shellTabTraining,
            prominent: true,
          ),
          NysanaBottomBarItem(
            icon: Icons.groups_outlined,
            selectedIcon: Icons.groups,
            label: l10n.clubMine,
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

/// Keeps a page that does not scroll under the glass bar above it, with
/// no bottom padding left for the page to add again.
class _AboveBar extends StatelessWidget {
  const _AboveBar({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom),
    child: MediaQuery.removePadding(
      context: context,
      removeBottom: true,
      child: child,
    ),
  );
}
