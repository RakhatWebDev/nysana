import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nysana_id/testing.dart';

import '../support/fake_console_repository.dart';
import '../support/harness.dart';

const _headJudge = [
  'stage.start',
  'stage.validate',
  'result.certify',
  'score.correct',
];

Future<void> _confirm(WidgetTester tester, Key key) async {
  await tester.ensureVisible(find.byKey(key));
  await tester.tap(find.byKey(key));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const Key('console-confirm')));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('the head judge builds the bracket from the seeds', (
    tester,
  ) async {
    final repo = FakeConsoleRepository(
      competition: consoleCompetitionJson(
        permissions: _headJudge,
        approved: true,
        lifecycle: 'certified',
        startedAt: '2027-03-06T05:00:00Z',
        seeded: true,
        bracket: bracketJson(),
      ),
    );
    await pumpAdmin(
      tester,
      id: FakeIdRepository(operatorSession),
      console: repo,
      location: '/console/c1',
    );
    expect(find.text('Сетка'), findsOneWidget);
    await _confirm(tester, const Key('bracket-step'));
    expect(repo.sent, ['stage.started']);
    expect(repo.payloads.single['seeds'], ['e1', 'e2', null, null]);
    expect(find.text('Пока нет матчей с двумя лучниками.'), findsOneWidget);
  });

  testWidgets('the bracket waits for the certified qualification', (
    tester,
  ) async {
    await pumpAdmin(
      tester,
      id: FakeIdRepository(operatorSession),
      console: FakeConsoleRepository(
        competition: consoleCompetitionJson(
          permissions: _headJudge,
          approved: true,
          lifecycle: 'validated',
          startedAt: '2027-03-06T05:00:00Z',
          seeded: true,
          bracket: bracketJson(),
        ),
      ),
      location: '/console/c1',
    );
    expect(find.text('Сначала утверди квалификацию.'), findsOneWidget);
    final button = tester.widget<FilledButton>(
      find.byKey(const Key('bracket-step')),
    );
    expect(button.onPressed, isNull);
  });

  testWidgets('a level match: the head judge picks closest to centre', (
    tester,
  ) async {
    final repo = FakeConsoleRepository(
      competition: consoleCompetitionJson(
        permissions: _headJudge,
        approved: true,
        lifecycle: 'published',
        startedAt: '2027-03-06T05:00:00Z',
        seeded: true,
        bracket: bracketJson(
          started: true,
          matches: [
            bracketMatchJson(rounds1: [6, 6, 6], rounds2: [5, 6, 7]),
          ],
        ),
      ),
    );
    await pumpAdmin(
      tester,
      id: FakeIdRepository(operatorSession),
      console: repo,
      location: '/console/c1',
    );
    expect(find.textContaining('1/2 · идёт'), findsOneWidget);
    await _confirm(tester, const Key('bracket-judged-2'));
    expect(repo.sent, ['shootoff.judged']);
    expect(repo.payloads.single, {
      'match_id': 'm1',
      'winner_side': 2,
      'reason_code': 'closest_to_center',
    });
    expect(find.textContaining('завершён · ближе к центру'), findsOneWidget);
    expect(find.byKey(const Key('bracket-judged-2')), findsNothing);
  });

  testWidgets('a match decided by points waits to be finished', (tester) async {
    final repo = FakeConsoleRepository(
      competition: consoleCompetitionJson(
        permissions: _headJudge,
        approved: true,
        lifecycle: 'published',
        startedAt: '2027-03-06T05:00:00Z',
        seeded: true,
        bracket: bracketJson(
          started: true,
          matches: [
            bracketMatchJson(
              status: 'decided',
              flags: ['match_completion_missing'],
            ),
          ],
        ),
      ),
    );
    await pumpAdmin(
      tester,
      id: FakeIdRepository(operatorSession),
      console: repo,
      location: '/console/c1',
    );
    await _confirm(tester, const Key('bracket-complete'));
    expect(repo.sent, ['match.completed']);
    expect(find.byKey(const Key('bracket-complete')), findsNothing);
  });

  testWidgets('a judge without score.correct only sees the matches', (
    tester,
  ) async {
    await pumpAdmin(
      tester,
      id: FakeIdRepository(operatorSession),
      console: FakeConsoleRepository(
        competition: consoleCompetitionJson(
          permissions: const ['stage.start'],
          approved: true,
          lifecycle: 'published',
          startedAt: '2027-03-06T05:00:00Z',
          seeded: true,
          bracket: bracketJson(
            started: true,
            matches: [
              bracketMatchJson(rounds1: [6, 6, 6], rounds2: [5, 6, 7]),
            ],
          ),
        ),
      ),
      location: '/console/c1',
    );
    expect(find.text('Лучник 2'), findsWidgets);
    expect(find.byKey(const Key('bracket-judged-1')), findsNothing);
  });
}
