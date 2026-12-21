import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nysana_ui/nysana_ui.dart';

import '../support/harness.dart';

void main() {
  // Logical pixels. The app still needs tests on its real target devices.
  const languages = {
    'kk': ('Алғашқы садақты таңдау', 'Екінші садақты таңдау'),
    'ru': ('Выбрать первый лук', 'Выбрать второй лук'),
    'en': ('Choose the first bow', 'Choose the second bow'),
  };
  for (final width in [320.0, 390.0, 430.0]) {
    for (final scale in [1.0, 1.6]) {
      for (final brightness in Brightness.values) {
        for (final entry in languages.entries) {
          testWidgets('pair: ${width}px x$scale $brightness ${entry.key}', (
            tester,
          ) async {
            var first = 0;
            var second = 0;
            await tester.pumpHarness(
              MediaQuery(
                data: MediaQueryData(textScaler: TextScaler.linear(scale)),
                child: Center(
                  child: SizedBox(
                    width: width,
                    child: NysanaAdaptivePair(
                      first: TextButton(
                        key: const ValueKey('first'),
                        onPressed: () => first++,
                        child: Text(entry.value.$1),
                      ),
                      second: TextButton(
                        key: const ValueKey('second'),
                        onPressed: () => second++,
                        child: Text(entry.value.$2),
                      ),
                    ),
                  ),
                ),
              ),
              brightness: brightness,
              locale: Locale(entry.key),
            );
            final a = find.byKey(const ValueKey('first'));
            final b = find.byKey(const ValueKey('second'));
            final ra = tester.getRect(a);
            final rb = tester.getRect(b);
            if (width < 360 || scale > 19 / 14) {
              expect(rb.top, greaterThanOrEqualTo(ra.bottom));
            } else {
              expect(rb.left, greaterThanOrEqualTo(ra.right));
            }
            expect(tester.takeException(), isNull);
            await tester.tap(a);
            await tester.tap(b);
            expect(first, 1);
            expect(second, 1);
          });
        }
      }
    }
  }
}
