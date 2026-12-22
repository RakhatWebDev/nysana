import 'package:flutter_test/flutter_test.dart';
import 'package:nysana_admin/data/pilot_repository.dart';
import 'package:nysana_id/testing.dart';

import '../support/fake_pilot_repository.dart';
import '../support/harness.dart';

void main() {
  final report = PilotReport(
    id: 'r1',
    text: 'Не сохраняется серия',
    screen: '/training/s/:id',
    appVersion: '0.1.0+1',
    platform: 'android',
    device: 'Google Pixel 7',
    createdAt: DateTime.utc(2026, 12, 17, 9),
    email: 'archer@example.kz',
    nysanaNo: 'KZ-10001',
    personId: 'p1',
  );

  testWidgets('a new report: who, what, where; «Разобрано» moves it', (
    tester,
  ) async {
    final pilot = FakePilotRepository(reports: [report]);
    await pumpAdmin(
      tester,
      id: FakeIdRepository(operatorSession),
      pilot: pilot,
      location: '/pilot',
    );
    expect(find.text('Не сохраняется серия'), findsOneWidget);
    expect(find.textContaining('KZ-10001 · archer@example.kz'), findsOneWidget);
    expect(find.textContaining('Google Pixel 7'), findsOneWidget);
    expect(find.textContaining('с экрана /training/s/:id'), findsOneWidget);
    expect(find.text('Новые · 1'), findsOneWidget);

    await tester.tap(find.text('Разобрано'));
    await tester.pumpAndSettle();
    expect(pilot.resolved, {'r1'});
    expect(find.text('Новых сообщений нет'), findsOneWidget);

    await tester.tap(find.text('Разобранные'));
    await tester.pumpAndSettle();
    expect(find.text('Не сохраняется серия'), findsOneWidget);
    expect(find.text('Вернуть в новые'), findsOneWidget);
  });

  testWidgets('crashes grouped, weeks counted', (tester) async {
    final pilot = FakePilotRepository(
      groups: [
        PilotErrorGroup(
          fingerprint: 'f',
          errorType: 'StateError',
          stack: '#0 a (package:nysana/x.dart:1:1)',
          count: 4,
          installs: 2,
          firstAt: DateTime.utc(2026, 12, 16),
          lastAt: DateTime.utc(2026, 12, 17),
          versions: const ['0.1.0+1'],
        ),
      ],
      weeks: [
        PilotWeek(
          week: DateTime(2026, 12, 14),
          active: 7,
          trained: 3,
          events: const {'training_finished': 5},
          screens: const [(name: '/training', views: 40, installs: 6)],
        ),
      ],
      cohorts: [
        PilotCohort(
          week: DateTime(2026, 11, 30),
          size: 10,
          back: const {1: (active: 6, trained: 4), 2: (active: 5, trained: 3)},
        ),
      ],
    );
    await pumpAdmin(
      tester,
      id: FakeIdRepository(operatorSession),
      pilot: pilot,
      location: '/pilot?tab=errors',
    );
    expect(find.text('StateError · ×4'), findsOneWidget);
    expect(find.textContaining('на 2 телефонах'), findsOneWidget);

    await tester.tap(find.text('По неделям'));
    await tester.pumpAndSettle();
    expect(find.text('Неделя с 14.12.2026'), findsOneWidget);
    expect(
      find.text('Открывали приложение: 7 · записали тренировку: 3'),
      findsOneWidget,
    );
    expect(find.textContaining('/training — телефонов: 6'), findsOneWidget);

    // The same phones after 1, 2 and 4 weeks; the fourth is not over yet.
    expect(find.text('Возвращаются ли'), findsOneWidget);
    expect(
      find.text('Первый запуск на неделе с 30.11.2026 · телефонов: 10'),
      findsOneWidget,
    );
    expect(
      find.text('Через 1 нед.: открывали 6, записали тренировку 4'),
      findsOneWidget,
    );
    expect(find.text('Через 4 нед.: ещё рано'), findsOneWidget);
  });

  test('a cohort from the server: an unfinished week is missing', () {
    final c = PilotCohort.fromJson(const {
      'week': '2026-11-30',
      'size': 10,
      'back': [
        {'after': 1, 'active': 6, 'trained': 4},
      ],
    });
    expect(c.back[1], (active: 6, trained: 4));
    expect(c.back[2], isNull);
  });
}
