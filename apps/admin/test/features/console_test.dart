import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nysana_admin/data/console_types.dart';
import 'package:nysana_admin/data/setup_types.dart';
import 'package:nysana_id/nysana_id.dart';
import 'package:nysana_id/testing.dart';

import '../support/fake_console_repository.dart';
import '../support/harness.dart';

const _headJudge = [
  'stage.start',
  'stage.validate',
  'result.certify',
  'quarantine.resolve',
];
const _all = [..._headJudge, 'rules.approve', 'result.publish'];

/// A head judge who is not an operator.
const _staffSession = SignedInSession(
  userId: 'hj',
  email: 'hj@example.kz',
  profile: ProfileNone(),
);

ConsoleTournament _tournament() => ConsoleTournament(
  id: 't1',
  slug: 'kubok-2027',
  names: const {'ru': 'Кубок Алматы 2027'},
  startsOn: DateTime(2027, 3, 6),
  roles: const ['head_judge'],
  programs: const [
    ConsoleProgram(
      competitionId: 'c1',
      presetNames: {'ru': 'Пута'},
      category: SetupCategory.men,
    ),
  ],
);

Future<void> _press(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key('console-step')));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const Key('console-confirm')));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('a head judge without operator rights gets only the console', (
    tester,
  ) async {
    final console = FakeConsoleRepository(
      tournamentList: [_tournament()],
      competition: consoleCompetitionJson(permissions: _headJudge),
    );
    await pumpAdmin(
      tester,
      id: FakeIdRepository(_staffSession),
      console: console,
    );
    expect(find.text('Пульт главного судьи'), findsOneWidget);
    expect(find.text('Заявки'), findsNothing);
    await tester.tap(find.byKey(const Key('console-open-c1')));
    await tester.pumpAndSettle();
    // Rules are the technical delegate's step.
    expect(find.byKey(const Key('console-step')), findsNothing);
    expect(find.text('Этот шаг делает: Технический делегат'), findsOneWidget);
  });

  testWidgets('all the steps from rules to publication', (tester) async {
    final console = FakeConsoleRepository(
      competition: consoleCompetitionJson(permissions: _all),
    );
    await pumpAdmin(
      tester,
      id: FakeIdRepository(operatorSession),
      console: console,
      location: '/console/c1',
    );
    for (final step in [
      'Утвердить правила',
      'Начать квалификацию',
      'Закрыть ввод',
      'Отметить проверенным',
      'Утвердить итоги',
      'Опубликовать итоги',
    ]) {
      expect(find.widgetWithText(FilledButton, step), findsOneWidget);
      await _press(tester);
    }
    expect(console.sent, [
      'rules.approve',
      'stage.started',
      'stage.scoring_closed',
      'stage.validated',
      'stage.certified',
      'stage.published',
    ]);
    expect(console.eventIds.toSet(), hasLength(6));
    expect(find.text('Квалификация завершена.'), findsOneWidget);
  });

  testWidgets('a refusal is shown with its reason', (tester) async {
    final console = FakeConsoleRepository(
      competition: consoleCompetitionJson(permissions: _all, approved: true),
    )..reject = 'previous_stage_not_certified';
    await pumpAdmin(
      tester,
      id: FakeIdRepository(operatorSession),
      console: console,
      location: '/console/c1',
    );
    await _press(tester);
    expect(
      find.text('Отклонено: предыдущий этап не утверждён.'),
      findsOneWidget,
    );
    expect(
      find.widgetWithText(FilledButton, 'Начать квалификацию'),
      findsOneWidget,
    );
  });

  testWidgets('start waits until everyone is on a target', (tester) async {
    await pumpAdmin(
      tester,
      id: FakeIdRepository(operatorSession),
      console: FakeConsoleRepository(
        competition: consoleCompetitionJson(
          permissions: _all,
          approved: true,
          placed: false,
        ),
      ),
      location: '/console/c1',
    );
    final button = tester.widget<FilledButton>(
      find.byKey(const Key('console-step')),
    );
    expect(button.onPressed, isNull);
    expect(
      find.text('Сначала расставь всех по мишеням (конструктор, «Мишени»).'),
      findsOneWidget,
    );
  });

  testWidgets('rules the worker has not checked wait for the worker', (
    tester,
  ) async {
    await pumpAdmin(
      tester,
      id: FakeIdRepository(operatorSession),
      console: FakeConsoleRepository(
        competition: consoleCompetitionJson(permissions: _all, hash: null),
      ),
      location: '/console/c1',
    );
    expect(
      find.text('Воркер ещё не проверил правила. Он запущен?'),
      findsOneWidget,
    );
  });

  testWidgets('after the start: the worker flags a tie, lots settle it', (
    tester,
  ) async {
    await pumpAdmin(
      tester,
      id: FakeIdRepository(operatorSession),
      console: FakeConsoleRepository(
        competition: consoleCompetitionJson(
          permissions: [..._all, 'tie.resolve'],
          approved: true,
          startedAt: '2027-03-06T05:00:00Z',
          computed: true,
          flags: const ['tie_unresolved:2-3'],
        ),
      ),
      location: '/console/c1',
    );
    expect(
      find.text('Равенство на границе выхода: нужен жребий.'),
      findsOneWidget,
    );
    expect(find.text('1A'), findsOneWidget);
    await tester.tap(find.byKey(const Key('console-draw-lots')));
    await tester.pumpAndSettle();
    expect(find.text('Жребий проведён: воркер обновит места.'), findsOneWidget);
    expect(find.byKey(const Key('console-draw-lots')), findsNothing);
  });

  testWidgets('the check waits for the protest window', (tester) async {
    final json = consoleCompetitionJson(
      permissions: _all,
      approved: true,
      startedAt: '2027-03-06T05:00:00Z',
    );
    ((json['stages']! as List).first
            as Map<String, Object?>)['scoring_closed_at'] =
        '2027-03-06T09:00:00Z';
    json['protest_deadline'] = DateTime.now()
        .add(const Duration(minutes: 20))
        .toUtc()
        .toIso8601String();
    await pumpAdmin(
      tester,
      id: FakeIdRepository(operatorSession),
      console: FakeConsoleRepository(competition: json),
      location: '/console/c1',
    );
    expect(find.textContaining('Окно протестов открыто до'), findsOneWidget);
    final button = tester.widget<FilledButton>(
      find.byKey(const Key('console-step')),
    );
    expect(button.onPressed, isNull);
  });

  testWidgets('an operator without a role only looks', (tester) async {
    await pumpAdmin(
      tester,
      id: FakeIdRepository(operatorSession),
      console: FakeConsoleRepository(competition: consoleCompetitionJson()),
      location: '/console/c1',
    );
    expect(find.byKey(const Key('console-step')), findsNothing);
  });
}
