import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nysana_ui/nysana_ui.dart';

import '../support/harness.dart';

void main() {
  testWidgets('a tappable card fires onTap', (tester) async {
    var taps = 0;
    await tester.pumpHarness(
      NysanaCard(onTap: () => taps++, child: const Text('Body')),
    );
    await tester.tap(find.text('Body'));
    expect(taps, 1);
    expect(find.byType(InkWell), findsOneWidget);
  });

  testWidgets('a static card has no ink and pads its child', (tester) async {
    await tester.pumpHarness(const NysanaCard(child: Text('Body')));
    expect(find.byType(InkWell), findsNothing);
    final card = tester.getRect(find.byType(Card));
    final text = tester.getRect(find.text('Body'));
    expect(text.left - card.left, NysanaSpacing.lg);
    expect(text.top - card.top, NysanaSpacing.lg);
  });
}
