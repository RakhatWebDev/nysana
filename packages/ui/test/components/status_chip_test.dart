import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nysana_ui/nysana_ui.dart';

import '../support/harness.dart';

void main() {
  for (final brightness in Brightness.values) {
    testWidgets('$brightness: each kind uses its semantic container', (
      tester,
    ) async {
      final theme = NysanaTheme.of(brightness);
      final c = theme.extension<NysanaColors>()!;
      final s = theme.colorScheme;
      final expected = {
        StatusKind.neutral: (s.surfaceContainerHighest, s.onSurfaceVariant),
        StatusKind.success: (c.success.container, c.success.onContainer),
        StatusKind.warning: (c.warning.container, c.warning.onContainer),
        StatusKind.error: (c.error.container, c.error.onContainer),
        StatusKind.info: (c.info.container, c.info.onContainer),
      };
      for (final MapEntry(key: kind, value: (bg, fg)) in expected.entries) {
        await tester.pumpHarness(
          StatusChip(label: kind.name, kind: kind, icon: Icons.circle),
          brightness: brightness,
        );
        final box = tester.widget<DecoratedBox>(
          find.descendant(
            of: find.byType(StatusChip),
            matching: find.byType(DecoratedBox),
          ),
        );
        expect((box.decoration as BoxDecoration).color, bg, reason: '$kind');
        final text = tester.widget<Text>(find.text(kind.name));
        expect(text.style?.color, fg, reason: '$kind');
        final icon = tester.widget<Icon>(find.byIcon(Icons.circle));
        expect(icon.color, fg, reason: '$kind');
      }
    });
  }

  testWidgets('the label is exposed to screen readers', (tester) async {
    await tester.pumpHarness(
      const StatusChip(label: 'Confirmed', kind: StatusKind.success),
    );
    expect(find.bySemanticsLabel('Confirmed'), findsOneWidget);
  });
}
