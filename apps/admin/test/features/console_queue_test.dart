import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nysana_id/testing.dart';

import '../support/fake_console_repository.dart';
import '../support/harness.dart';

const _headJudge = [
  'stage.start',
  'stage.validate',
  'result.certify',
  'quarantine.resolve',
  'score.correct',
];

Map<String, Object?> _queue() => {
  'quarantined': [
    {
      'event_id': 'q1',
      'type': 'score.entered',
      'stage_id': 's1',
      'stage_kind': 'qualification',
      'reason': 'outside_assignment',
      'author': 'Судья Один',
      'subject': {'subject': 'end', 'entry_id': 'e1', 'end': 3},
      'value': {'kind': 'total', 'total': 7},
      'unit_kind': 'end',
      'seq': 3,
      'side': 1,
      'entry_name': 'Лучник 1',
    },
  ],
  'conflicts': [
    {
      'unit_id': 'u1',
      'stage_id': 's1',
      'stage_kind': 'qualification',
      'unit_kind': 'end',
      'seq': 2,
      'side': 1,
      'flags': [
        {'code': 'score_conflict', 'ref': 'end:e2:2'},
      ],
      'entry_name': 'Лучник 2',
      'candidates': [
        {
          'event_id': 'v1',
          'author': 'Судья Один',
          'value': {'kind': 'total', 'total': 5},
          'subject': {'subject': 'end', 'entry_id': 'e2', 'end': 2},
        },
        {
          'event_id': 'v2',
          'author': 'Судья Два',
          'value': {'kind': 'total', 'total': 6},
          'subject': {'subject': 'end', 'entry_id': 'e2', 'end': 2},
        },
      ],
    },
  ],
};

Future<FakeConsoleRepository> _pump(
  WidgetTester tester, {
  List<String> permissions = _headJudge,
}) async {
  tester.view.physicalSize = const Size(1200, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final repo = FakeConsoleRepository(
    competition: consoleCompetitionJson(
      permissions: permissions,
      approved: true,
      startedAt: '2027-03-06T05:00:00Z',
      computed: true,
    ),
    queueJson: _queue(),
  );
  await pumpAdmin(
    tester,
    id: FakeIdRepository(operatorSession),
    console: repo,
    location: '/console/c1',
  );
  return repo;
}

Future<void> _confirm(WidgetTester tester, Key key) async {
  await tester.ensureVisible(find.byKey(key));
  await tester.tap(find.byKey(key));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const Key('console-confirm')));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('the head judge sees what waits: conflicts and quarantine', (
    tester,
  ) async {
    await _pump(tester);
    expect(find.text('Спорное'), findsOneWidget);
    expect(find.text('Лучник 2 · подход 2'), findsOneWidget);
    expect(find.text('5 · ввёл Судья Один'), findsOneWidget);
    expect(find.text('6 · ввёл Судья Два'), findsOneWidget);
    expect(find.text('Лучник 1 · подход 3 · 7'), findsOneWidget);
    expect(
      find.text('score.entered · ввёл Судья Один · вне назначения судьи'),
      findsOneWidget,
    );
  });

  testWidgets('a quarantined event is accepted', (tester) async {
    final repo = await _pump(tester);
    await _confirm(tester, const Key('queue-accept'));
    expect(repo.sent, ['quarantine.resolved']);
    expect(repo.payloads.single, {
      'outcome': 'accept',
      'event_ids': ['q1'],
    });
    expect(find.text('Спорное'), findsNothing);
  });

  testWidgets('a conflict is settled by taking one value', (tester) async {
    final repo = await _pump(tester);
    await _confirm(tester, const Key('queue-take-v2'));
    expect(repo.sent, ['score.corrected']);
    expect(repo.supersedes, ['v2']);
    expect(repo.payloads.single, {
      'value': {'kind': 'total', 'total': 6},
      'reason_code': 'head_judge_decision',
    });
  });

  testWidgets('or by another value', (tester) async {
    final repo = await _pump(tester);
    await tester.tap(find.byKey(const Key('queue-other')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('queue-value')), '8');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('queue-value-ok')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('console-confirm')));
    await tester.pumpAndSettle();
    expect(repo.supersedes, ['v1']);
    expect(repo.payloads.single['value'], {'kind': 'total', 'total': 8});
  });

  testWidgets('without the head judge\'s rights the buttons are off', (
    tester,
  ) async {
    await _pump(tester, permissions: const ['stage.start']);
    expect(find.text('Решает главный судья.'), findsOneWidget);
    final accept = tester.widget<FilledButton>(
      find.byKey(const Key('queue-accept')),
    );
    expect(accept.onPressed, isNull);
  });
}
