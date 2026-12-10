import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nysana_ui/nysana_ui.dart';

import '../support/harness.dart';

void main() {
  testWidgets('shows icon, title, message and fires the action', (
    tester,
  ) async {
    var taps = 0;
    await tester.pumpHarness(
      EmptyState(
        icon: Icons.emoji_events_outlined,
        title: 'No tournaments yet',
        message: 'They will appear here.',
        actionLabel: 'Create',
        onAction: () => taps++,
      ),
    );
    expect(find.byIcon(Icons.emoji_events_outlined), findsOneWidget);
    expect(find.text('No tournaments yet'), findsOneWidget);
    expect(find.text('They will appear here.'), findsOneWidget);
    await tester.tap(find.text('Create'));
    expect(taps, 1);
  });

  testWidgets('without an action there is no button', (tester) async {
    await tester.pumpHarness(
      const EmptyState(icon: Icons.inbox_outlined, title: 'Empty'),
    );
    expect(find.byType(NysanaButton), findsNothing);
  });

  test('an action label needs a callback and vice versa', () {
    expect(
      () => EmptyState(icon: Icons.inbox, title: 'x', actionLabel: 'Go'),
      throwsAssertionError,
    );
    expect(
      () => EmptyState(icon: Icons.inbox, title: 'x', onAction: () {}),
      throwsAssertionError,
    );
  });
}
