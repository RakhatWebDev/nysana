import 'package:flutter/material.dart';

import '../tokens.dart';

/// One tab of a [NysanaBottomBar].
@immutable
class NysanaBottomBarItem {
  const NysanaBottomBarItem({
    required this.icon,
    required this.label,
    this.selectedIcon,
    this.prominent = false,
  });

  final IconData icon;

  /// The central action tab (Training): its icon sits in a round primary
  /// button. At most one item of a bar should be prominent.
  final bool prominent;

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
      // The round button already marks a prominent tab: no pill under it.
      indicatorColor: items[currentIndex].prominent
          ? const Color(0x00000000)
          : null,
      onDestinationSelected: onSelected,
      destinations: [
        for (final item in items)
          NavigationDestination(
            icon: item.prominent ? _ProminentIcon(item.icon) : Icon(item.icon),
            selectedIcon: item.prominent
                ? _ProminentIcon(item.selectedIcon ?? item.icon)
                : Icon(item.selectedIcon ?? item.icon),
            label: item.label,
          ),
      ],
    );
  }
}

/// The round primary button of a prominent tab. Same look selected or not:
/// the label shows which tab is current. It takes the layout room of a
/// plain icon, so its label lines up with the others, and rises above the
/// bar's top edge instead.
class _ProminentIcon extends StatelessWidget {
  const _ProminentIcon(this.icon);

  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    const lift = (NysanaSizes.prominentTab - NysanaSizes.iconLg) / 2;
    return SizedBox.square(
      dimension: NysanaSizes.iconLg,
      child: OverflowBox(
        maxWidth: NysanaSizes.prominentTab,
        maxHeight: NysanaSizes.prominentTab,
        child: Transform.translate(
          offset: const Offset(0, -lift + 2),
          child: Container(
            width: NysanaSizes.prominentTab,
            height: NysanaSizes.prominentTab,
            decoration: BoxDecoration(
              color: scheme.primary,
              shape: BoxShape.circle,
            ),
            child: Icon(
              icon,
              color: scheme.onPrimary,
              size: NysanaSizes.iconLg,
            ),
          ),
        ),
      ),
    );
  }
}
