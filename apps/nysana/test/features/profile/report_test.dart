import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nysana/features/profile/report_screen.dart';
import 'package:nysana/shared/pilot.dart';
import 'package:nysana_id/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../shared/pilot_test.dart' show FakePilotTransport;
import '../../support/app_harness.dart';

/// A 1×1 PNG.
final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
);

void main() {
  late FakePilotTransport transport;

  Future<PilotTelemetry> telemetry() async {
    final prefs = await SharedPreferences.getInstance();
    return PilotTelemetry(
      prefs: prefs,
      transport: transport,
      meta: const PilotMeta(
        installId: '00000000-0000-4000-8000-000000000000',
        version: '0.1.0+1',
        platform: 'android',
      ),
    );
  }

  setUp(() => transport = FakePilotTransport());

  testWidgets('Profile → «Сообщить о проблеме» → text and screenshot sent', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final pilot = await telemetry();
    await pumpApp(
      tester,
      id: FakeIdRepository(),
      location: '/me',
      overrides: [
        pilotProvider.overrideWithValue(pilot),
        reportShotPickerProvider.overrideWithValue(() async => _png),
      ],
    );
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Сообщить о проблеме'),
      200,
      // The page's own list: an empty state inside it scrolls too.
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Сообщить о проблеме'));
    await tester.pumpAndSettle();

    expect(find.text('Отправить'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Не открывается турнир');
    await tester.tap(find.text('Приложить снимок экрана'));
    await tester.pumpAndSettle();
    expect(find.text('Убрать снимок'), findsOneWidget);
    await tester.ensureVisible(find.text('Отправить'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Отправить'));
    await tester.pumpAndSettle();

    expect(transport.reports.single.text, 'Не открывается турнир');
    expect(transport.reports.single.shot, isNotNull);
    expect(find.text('Спасибо! Сообщение отправлено'), findsOneWidget);
  });

  testWidgets('offline: the report waits on the phone', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final pilot = await telemetry();
    transport.offline = true;
    await pumpApp(
      tester,
      id: FakeIdRepository(),
      location: '/me/report',
      overrides: [pilotProvider.overrideWithValue(pilot)],
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'x');
    await tester.pump();
    await tester.tap(find.text('Отправить'));
    await tester.pumpAndSettle();
    expect(
      find.text('Сохранено: уйдёт, когда появится интернет'),
      findsOneWidget,
    );
    expect(pilot.pendingReports, 1);
  });

  testWidgets('a file that is not a picture is refused', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final pilot = await telemetry();
    await pumpApp(
      tester,
      id: FakeIdRepository(),
      location: '/me/report',
      overrides: [
        pilotProvider.overrideWithValue(pilot),
        reportShotPickerProvider.overrideWithValue(
          () async => Uint8List.fromList([1, 2, 3, 4, 5]),
        ),
      ],
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Приложить снимок экрана'));
    await tester.pumpAndSettle();
    expect(find.text('Это не картинка: выбери снимок экрана'), findsOneWidget);
  });
}
