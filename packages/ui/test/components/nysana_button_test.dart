import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nysana_ui/nysana_ui.dart';

import '../support/harness.dart';

void main() {
  testWidgets('each variant fires onPressed on tap', (tester) async {
    for (final variant in NysanaButtonVariant.values) {
      var taps = 0;
      await tester.pumpHarness(
        NysanaButton(label: 'Go', variant: variant, onPressed: () => taps++),
      );
      await tester.tap(find.text('Go'));
      expect(taps, 1, reason: '$variant');
    }
  });

  testWidgets('variants map to filled, outlined and text buttons', (
    tester,
  ) async {
    const expected = {
      NysanaButtonVariant.primary: FilledButton,
      NysanaButtonVariant.secondary: OutlinedButton,
      NysanaButtonVariant.text: TextButton,
    };
    for (final MapEntry(key: variant, value: type) in expected.entries) {
      await tester.pumpHarness(
        NysanaButton(label: 'Go', variant: variant, onPressed: () {}),
      );
      expect(
        find.byWidgetPredicate((w) => w.runtimeType == type),
        findsOneWidget,
        reason: '$variant',
      );
    }
  });

  testWidgets('a null onPressed disables the button', (tester) async {
    await tester.pumpHarness(const NysanaButton(label: 'Go', onPressed: null));
    expect(
      tester.widget<FilledButton>(find.bySubtype<FilledButton>()).enabled,
      isFalse,
    );
  });

  testWidgets('loading disables, shows a spinner and announces it', (
    tester,
  ) async {
    var taps = 0;
    await tester.pumpHarness(
      NysanaButton(label: 'Go', loading: true, onPressed: () => taps++),
      locale: const Locale('ru'),
    );
    await tester.tap(find.text('Go'), warnIfMissed: false);
    expect(taps, 0);
    expect(
      tester.widget<FilledButton>(find.bySubtype<FilledButton>()).enabled,
      isFalse,
    );
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    // The button merges its children: a screen reader hears "Загрузка, Go".
    expect(find.bySemanticsLabel(RegExp('Загрузка')), findsOneWidget);
    expect(
      tester.getSemantics(find.bySubtype<FilledButton>()).label,
      allOf(contains('Загрузка'), contains('Go')),
    );
  });

  testWidgets('the icon is shown unless loading replaces it', (tester) async {
    await tester.pumpHarness(
      NysanaButton(label: 'Go', icon: Icons.add, onPressed: () {}),
    );
    expect(find.byIcon(Icons.add), findsOneWidget);
    await tester.pumpHarness(
      NysanaButton(
        label: 'Go',
        icon: Icons.add,
        loading: true,
        onPressed: () {},
      ),
    );
    expect(find.byIcon(Icons.add), findsNothing);
  });

  testWidgets('expanded fills the available width', (tester) async {
    await tester.pumpHarness(
      NysanaButton(label: 'Go', expanded: true, onPressed: () {}),
    );
    expect(
      tester.getSize(find.byType(FilledButton)).width,
      tester.getSize(find.byType(Scaffold)).width,
    );
  });
}
