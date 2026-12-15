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

Map<String, Object?> _league({
  bool approved = true,
  Map<String, Object?>? league,
}) => consoleCompetitionJson(
  permissions: _headJudge,
  approved: approved,
  league: league ?? leagueJson(),
)..['category'] = 'men_top';

void main() {
  testWidgets('the head judge starts the league: the whole round robin', (
    tester,
  ) async {
    final repo = FakeConsoleRepository(competition: _league());
    await pumpAdmin(
      tester,
      id: FakeIdRepository(operatorSession),
      console: repo,
      location: '/console/c1',
    );
    expect(find.textContaining('Мужчины — Высшая лига'), findsOneWidget);
    // No qualification step: the league goes straight to its own steps.
    expect(find.byKey(const Key('console-step')), findsNothing);
    await _confirm(tester, const Key('league-step'));
    expect(repo.sent, ['stage.started']);
    final payload = repo.payloads.single;
    expect(
      [for (final e in payload['entries']! as List) (e as Map)['entry_id']],
      ['le1', 'le2', 'le3', 'le4'],
    );
    final matches = (payload['matches']! as List).cast<Map<String, Object?>>();
    expect(matches, hasLength(6));
    expect({
      for (final m in matches) (m['round'], m['position']),
    }, hasLength(6));
  });

  testWidgets('before the rules are approved the league waits', (tester) async {
    await pumpAdmin(
      tester,
      id: FakeIdRepository(operatorSession),
      console: FakeConsoleRepository(competition: _league(approved: false)),
      location: '/console/c1',
    );
    // The rules step is shown, the league button is off.
    expect(find.text('Правила'), findsWidgets);
    expect(find.text('Сначала утверди правила.'), findsOneWidget);
    final button = tester.widget<FilledButton>(
      find.byKey(const Key('league-step')),
    );
    expect(button.onPressed, isNull);
  });

  testWidgets('table and tours; a level match is a draw, finished by hand', (
    tester,
  ) async {
    final repo = FakeConsoleRepository(
      competition: _league(
        league: leagueJson(
          started: true,
          matches: [leagueMatchJson()],
          standing: [
            {
              'entry_id': 'le1',
              'name': 'Лучник 1',
              'rank': 1,
              'points': 3,
              'tiebreak': {
                'sets': 3,
                'hits': 15,
                'wins': 1,
                'draws': 0,
                'losses': 0,
                'played': 1,
              },
            },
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
    expect(find.byKey(const Key('league-table')), findsOneWidget);
    expect(find.text('1-0-0'), findsOneWidget);
    expect(find.byKey(const Key('league-tour-1')), findsOneWidget);
    expect(find.textContaining('мишень 1 · ничья'), findsOneWidget);
    await _confirm(tester, const Key('league-complete'));
    expect(repo.sent, ['match.completed']);
    expect(repo.payloads.single, {'match_id': 'lm1'});
    expect(find.byKey(const Key('league-complete')), findsNothing);
  });
}
