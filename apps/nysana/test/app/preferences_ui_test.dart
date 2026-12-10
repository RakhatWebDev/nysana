import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nysana/features/home/home_screen.dart';
import 'package:nysana/features/profile/me_screen.dart';
import 'package:nysana_id/testing.dart';

import '../support/app_harness.dart';
import '../support/strings.dart';

Brightness _brightnessOf<T extends Widget>(WidgetTester tester) =>
    Theme.of(tester.element(find.byType(T))).brightness;

Future<void> _choose(WidgetTester tester, String option) async {
  await tester.ensureVisible(find.text(option));
  await tester.pumpAndSettle();
  await tester.tap(find.text(option));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('9. choosing kk switches the UI, is saved and kept on restart', (
    tester,
  ) async {
    final app = await pumpApp(tester, id: FakeIdRepository(), location: '/me');
    await tester.pumpAndSettle();
    expect(tab('Главная'), findsOneWidget);

    await _choose(tester, 'Қазақша');
    expect(tab('Басты'), findsOneWidget);
    expect(tab('Главная'), findsNothing);
    expect(app.prefs.getString('nysana.language'), 'kk');

    await pumpApp(tester, id: FakeIdRepository(), relaunch: true);
    await tester.pumpAndSettle();
    expect(tab('Басты'), findsOneWidget);
    expect(
      find.text(
        'Садақшылардың турнирлері, лигасы мен жаттығулары — бір қосымшада',
      ),
      findsOneWidget,
    );
  });

  testWidgets('9. choosing en and back to ru', (tester) async {
    final app = await pumpApp(tester, id: FakeIdRepository(), location: '/me');
    await tester.pumpAndSettle();
    await _choose(tester, 'English');
    expect(tab('Home'), findsOneWidget);
    expect(app.prefs.getString('nysana.language'), 'en');
    await _choose(tester, 'Русский');
    expect(tab('Главная'), findsOneWidget);
    expect(app.prefs.getString('nysana.language'), 'ru');
  });

  group('10. the first launch is ru whatever the device language', () {
    for (final device in const [Locale('kk'), Locale('en')]) {
      testWidgets('device $device', (tester) async {
        tester.platformDispatcher.localesTestValue = [device];
        addTearDown(tester.platformDispatcher.clearLocalesTestValue);
        await pumpApp(tester, id: FakeIdRepository());
        await tester.pumpAndSettle();
        for (final label in ruTabs) {
          expect(tab(label), findsOneWidget, reason: label);
        }
        expect(find.text(homePhrase), findsOneWidget);
      });
    }
  });

  testWidgets('11. choosing dark applies, is saved and kept on restart', (
    tester,
  ) async {
    final app = await pumpApp(tester, id: FakeIdRepository(), location: '/me');
    await tester.pumpAndSettle();
    expect(_brightnessOf<MeScreen>(tester), Brightness.light);

    await _choose(tester, 'Тёмная');
    expect(_brightnessOf<MeScreen>(tester), Brightness.dark);
    expect(app.prefs.getString('nysana.theme'), 'dark');

    final relaunched = await pumpApp(
      tester,
      id: FakeIdRepository(),
      relaunch: true,
    );
    await tester.pumpAndSettle();
    expect(_brightnessOf<HomeScreen>(tester), Brightness.dark);

    await tester.tap(tab('Профиль'));
    await tester.pumpAndSettle();
    await _choose(tester, 'Светлая');
    expect(_brightnessOf<MeScreen>(tester), Brightness.light);
    await _choose(tester, 'Как в системе');
    expect(_brightnessOf<MeScreen>(tester), Brightness.light);
    expect(relaunched.prefs.getString('nysana.theme'), 'system');
  });
}
