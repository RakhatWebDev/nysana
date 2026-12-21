import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nysana_ui/nysana_ui.dart';

import '../support/harness.dart';

const _items = [
  NysanaBottomBarItem(
    icon: Icons.home_outlined,
    selectedIcon: Icons.home,
    label: 'Home',
  ),
  NysanaBottomBarItem(icon: Icons.emoji_events_outlined, label: 'Tournaments'),
  NysanaBottomBarItem(icon: Icons.leaderboard_outlined, label: 'League'),
];

Widget _bar(int index, ValueChanged<int> onSelected) => Align(
  alignment: Alignment.bottomCenter,
  child: NysanaBottomBar(
    items: _items,
    currentIndex: index,
    onSelected: onSelected,
  ),
);

void main() {
  testWidgets('shows every item and reports the tapped index', (tester) async {
    final taps = <int>[];
    await tester.pumpHarness(_bar(0, taps.add));
    for (final item in _items) {
      expect(find.text(item.label), findsOneWidget);
    }
    await tester.tap(find.text('League'));
    await tester.tap(find.text('Tournaments'));
    expect(taps, [2, 1]);
  });

  testWidgets('the current item shows its selected icon', (tester) async {
    await tester.pumpHarness(_bar(0, (_) {}));
    expect(find.byIcon(Icons.home), findsOneWidget);
    expect(find.byIcon(Icons.home_outlined), findsNothing);
    await tester.pumpHarness(_bar(1, (_) {}));
    expect(find.byIcon(Icons.home_outlined), findsOneWidget);
    final bar = tester.widget<NavigationBar>(find.byType(NavigationBar));
    expect(bar.selectedIndex, 1);
  });

  testWidgets('a prominent item sits in a round primary button', (
    tester,
  ) async {
    final taps = <int>[];
    await tester.pumpHarness(
      Align(
        alignment: Alignment.bottomCenter,
        child: NysanaBottomBar(
          items: const [
            NysanaBottomBarItem(icon: Icons.home_outlined, label: 'Home'),
            NysanaBottomBarItem(
              icon: Icons.track_changes,
              label: 'Training',
              prominent: true,
            ),
            NysanaBottomBarItem(icon: Icons.person_outline, label: 'Profile'),
          ],
          currentIndex: 0,
          onSelected: taps.add,
        ),
      ),
    );
    final circle = tester.widget<Container>(
      find
          .ancestor(
            of: find.byIcon(Icons.track_changes),
            matching: find.byType(Container),
          )
          .first,
    );
    final box = circle.decoration! as BoxDecoration;
    final scheme = Theme.of(
      tester.element(find.byIcon(Icons.track_changes)),
    ).colorScheme;
    expect(box.shape, BoxShape.circle);
    expect(box.color, scheme.primary);
    await tester.tap(find.text('Training'));
    expect(taps, [1]);
  });

  testWidgets('needs at least two items and a valid index', (tester) async {
    await tester.pumpHarness(_barOf(_items.sublist(0, 1), 0));
    expect(tester.takeException(), isAssertionError);
    await tester.pumpHarness(_barOf(_items, 3));
    expect(tester.takeException(), isAssertionError);
  });
}

Widget _barOf(List<NysanaBottomBarItem> items, int index) =>
    NysanaBottomBar(items: items, currentIndex: index, onSelected: (_) {});
