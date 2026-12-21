import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nysana_ui/nysana_ui.dart';

import '../support/harness.dart';

void main() {
  for (final brightness in Brightness.values) {
    testWidgets(
      'hero and feature cards work at large text scale: $brightness',
      (tester) async {
        var taps = 0;
        await tester.pumpHarness(
          MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(1.6)),
            child: Center(
              child: SizedBox(
                width: 320,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const NysanaHeroCard(
                      child: NysanaMeter(value: .6, onHero: true),
                    ),
                    NysanaFeatureCard(
                      icon: Icons.groups_outlined,
                      title: 'Мой клуб',
                      subtitle: 'Алматы',
                      trailing: const Text('Продолжить тренировку'),
                      onTap: () => taps++,
                    ),
                  ],
                ),
              ),
            ),
          ),
          brightness: brightness,
        );
        expect(tester.takeException(), isNull);
        await tester.tap(find.text('Мой клуб'));
        expect(taps, 1);
        expect(
          tester
              .widget<LinearProgressIndicator>(
                find.byType(LinearProgressIndicator),
              )
              .value,
          .6,
        );
      },
    );
  }

  testWidgets('meter clamps values without changing the source', (
    tester,
  ) async {
    await tester.pumpHarness(const NysanaMeter(value: 1.5));
    expect(
      tester
          .widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator))
          .value,
      1,
    );
    await tester.pumpHarness(const NysanaMeter(value: -0.1));
    expect(
      tester
          .widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator))
          .value,
      0,
    );
  });
}
