import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nysana_ui/nysana_ui.dart';

import '../support/harness.dart';

/// A page whose button opens the sheet and stores its answer in [results].
Widget _opener(
  List<bool> results, {
  String? confirmLabel,
  String? cancelLabel,
}) => Builder(
  builder: (context) => TextButton(
    onPressed: () async => results.add(
      await showConfirmSheet(
        context,
        title: 'Leave the team?',
        message: 'You can join again later.',
        confirmLabel: confirmLabel,
        cancelLabel: cancelLabel,
      ),
    ),
    child: const Text('open'),
  ),
);

void main() {
  testWidgets('confirm returns true', (tester) async {
    final results = <bool>[];
    await tester.pumpHarness(_opener(results, confirmLabel: 'Leave'));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('Leave the team?'), findsOneWidget);
    expect(find.text('You can join again later.'), findsOneWidget);
    await tester.tap(find.text('Leave'));
    await tester.pumpAndSettle();
    expect(results, [true]);
    expect(find.text('Leave the team?'), findsNothing);
  });

  testWidgets('cancel returns false', (tester) async {
    final results = <bool>[];
    await tester.pumpHarness(_opener(results, cancelLabel: 'Stay'));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Stay'));
    await tester.pumpAndSettle();
    expect(results, [false]);
  });

  testWidgets('dismissing by the barrier returns false', (tester) async {
    final results = <bool>[];
    await tester.pumpHarness(_opener(results));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(20, 20));
    await tester.pumpAndSettle();
    expect(results, [false]);
  });

  testWidgets('default labels come from localisation', (tester) async {
    const expected = {
      'kk': ('Растау', 'Бас тарту'),
      'ru': ('Подтвердить', 'Отмена'),
      'en': ('Confirm', 'Cancel'),
    };
    for (final MapEntry(key: lang, value: (confirm, cancel))
        in expected.entries) {
      final results = <bool>[];
      await tester.pumpHarness(_opener(results), locale: Locale(lang));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.text(confirm), findsOneWidget, reason: lang);
      expect(find.text(cancel), findsOneWidget, reason: lang);
      await tester.tap(find.text(cancel));
      await tester.pumpAndSettle();
      expect(results, [false], reason: lang);
    }
  });
}
