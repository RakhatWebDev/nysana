import 'package:flutter/material.dart';

/// One tab of a [NysanaBottomBar].
@immutable
class NysanaBottomBarItem {
  const NysanaBottomBarItem({
    required this.icon,
    required this.label,
    this.selectedIcon,
  });

  final IconData icon;

  /// Shown while the tab is current; defaults to [icon].
  final IconData? selectedIcon;
  final String label;
}

/// The app's bottom navigation (Material 3 navigation bar). The app passes
/// its tabs as [items] and keeps [currentIndex] in its router.
class NysanaBottomBar extends StatelessWidget {
  /// Needs two or more [items] and a [currentIndex] within them (checked in
  /// debug builds when the bar is built).
  const NysanaBottomBar({
    super.key,
    required this.items,
    required this.currentIndex,
    required this.onSelected,
  });

  final List<NysanaBottomBarItem> items;
  final int currentIndex;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    assert(items.length >= 2, 'a bottom bar needs two or more items');
    assert(
      currentIndex >= 0 && currentIndex < items.length,
      'currentIndex $currentIndex is outside 0..${items.length - 1}',
    );
    return NavigationBar(
      selectedIndex: currentIndex,
      onDestinationSelected: onSelected,
      destinations: [
        for (final item in items)
          NavigationDestination(
            icon: Icon(item.icon),
            selectedIcon: Icon(item.selectedIcon ?? item.icon),
            label: item.label,
          ),
      ],
    );
  }
}
