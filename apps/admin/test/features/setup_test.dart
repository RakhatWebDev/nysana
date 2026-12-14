import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nysana_admin/data/operator_repository.dart';
import 'package:nysana_admin/data/operator_types.dart';
import 'package:nysana_admin/data/participant_list_types.dart';
import 'package:nysana_admin/data/setup_types.dart';
import 'package:nysana_id/testing.dart';

import '../support/fake_operator_repository.dart';
import '../support/fake_participant_lists.dart';
import '../support/fake_setup_repository.dart';
import '../support/harness.dart';

SetupTournament _tournament() => SetupTournament(
  id: 't1',
  slug: 'kubok-2027',
  names: const {'ru': 'Кубок 2027'},
  startsOn: DateTime(2027, 3, 1),
  endsOn: DateTime(2027, 3, 2),
  venue: 'Алматы',
  timezone: 'Asia/Almaty',
  visibility: 'private',
  status: 'draft',
);

SetupEntry _entry(int n, {int? target, String? position}) => SetupEntry(
  entryId: 'e$n',
  personId: 'p$n',
  nysanaNo: 10000 + n,
  name: 'Лучник $n',
  country: 'KZ',
  target: target,
  position: position,
);

SetupProgram _program({
  required List<SetupEntry> entries,
  bool started = false,
}) => SetupProgram(
  competitionId: 'c1',
  presetKey: 'puta',
  presetNames: const {'ru': 'Пута'},
  category: SetupCategory.men,
  started: started,
  entries: entries,
);

FakeSetupRepository _repo(List<SetupEntry> entries, {bool started = false}) =>
    FakeSetupRepository(
      initial: TournamentSetup(
        tournament: _tournament(),
        programs: [_program(entries: entries, started: started)],
        staff: const [],
      ),
    );

Future<void> _openTab(WidgetTester tester, String tab) async {
  await tester.tap(find.text(tab));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('new tournament: the dialog creates it and opens its page', (
    tester,
  ) async {
    final setup = FakeSetupRepository();
    await pumpAdmin(
      tester,
      id: FakeIdRepository(operatorSession),
      operator: FakeOperatorRepository(people: const [], cards: const {}),
      setup: setup,
      location: '/tournaments',
    );
    await tester.tap(find.byKey(const Key('setup-new-tournament')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('setup-name-ru')),
      'Кубок 2027',
    );
    await tester.enterText(find.byKey(const Key('setup-slug')), 'kubok-2027');
    await tester.enterText(find.byKey(const Key('setup-starts')), '2027-03-01');
    await tester.enterText(find.byKey(const Key('setup-ends')), '2027-03-02');
    await tester.tap(find.byKey(const Key('setup-create')));
    await tester.pumpAndSettle();
    expect(setup.calls, contains('createTournament(kubok-2027)'));
    expect(find.text('Кубок 2027'), findsOneWidget);
    expect(find.textContaining('черновик'), findsOneWidget);
  });

  testWidgets('new tournament: a missing date is refused before the server', (
    tester,
  ) async {
    final setup = FakeSetupRepository();
    await pumpAdmin(
      tester,
      id: FakeIdRepository(operatorSession),
      operator: FakeOperatorRepository(people: const [], cards: const {}),
      setup: setup,
      location: '/tournaments',
    );
    await tester.tap(find.byKey(const Key('setup-new-tournament')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('setup-name-ru')), 'Кубок');
    await tester.enterText(find.byKey(const Key('setup-starts')), '2027-02-30');
    await tester.tap(find.byKey(const Key('setup-create')));
    await tester.pumpAndSettle();
    expect(setup.calls, isEmpty);
    expect(
      find.text('Заполни название, имя в ссылке и обе даты.'),
      findsOneWidget,
    );
  });

  testWidgets('programs: add Пута for men', (tester) async {
    final setup = FakeSetupRepository(
      initial: TournamentSetup(
        tournament: _tournament(),
        programs: const [],
        staff: const [],
      ),
    );
    await pumpAdmin(
      tester,
      id: FakeIdRepository(operatorSession),
      setup: setup,
      location: '/tournaments/t1',
    );
    await tester.tap(find.byKey(const Key('setup-add-program')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('setup-add-program-ok')));
    await tester.pumpAndSettle();
    expect(setup.calls, contains('addProgram(puta, men)'));
    expect(find.text('Пута · Мужчины'), findsOneWidget);
  });

  testWidgets('participants: from a list shows the four numbers', (
    tester,
  ) async {
    final setup = _repo(const []);
    await pumpAdmin(
      tester,
      id: FakeIdRepository(operatorSession),
      setup: setup,
      lists: FakeParticipantListsRepository(
        stored: [
          ParticipantListSummary(
            id: 'l1',
            title: 'Кубок — мужчины',
            createdAt: DateTime(2027, 2, 1),
            rows: 5,
            claimed: 0,
          ),
        ],
      ),
      location: '/tournaments/t1',
    );
    await _openTab(tester, 'Участники');
    await tester.tap(find.byKey(const Key('setup-from-list')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Кубок — мужчины · 5'));
    await tester.pumpAndSettle();
    expect(setup.calls, contains('addFromList(c1, l1)'));
    expect(
      find.text('Добавлено 5, уже были 1, другой пол 2, без пола в списке 3.'),
      findsOneWidget,
    );
  });

  testWidgets('targets: place in order puts 5 people on targets 1–2', (
    tester,
  ) async {
    final setup = _repo([for (var n = 1; n <= 5; n++) _entry(n)]);
    await pumpAdmin(
      tester,
      id: FakeIdRepository(operatorSession),
      setup: setup,
      location: '/tournaments/t1',
    );
    await _openTab(tester, 'Мишени');
    expect(find.text('Без мишени'), findsOneWidget);
    await tester.tap(find.byKey(const Key('setup-targets-auto')));
    await tester.pumpAndSettle();
    expect(setup.calls, contains('placeInOrder(c1, 4)'));
    expect(find.text('Мишень 1'), findsOneWidget);
    expect(find.text('Мишень 2'), findsOneWidget);
    expect(find.text('Мишень 3'), findsNothing);
    expect(find.text('A · Лучник 5'), findsOneWidget);
    expect(find.text('Без мишени'), findsNothing);
  });

  testWidgets('targets: moving onto a taken place swaps the two', (
    tester,
  ) async {
    final setup = _repo([
      _entry(1, target: 1, position: 'A'),
      _entry(2, target: 1, position: 'B'),
    ]);
    await pumpAdmin(
      tester,
      id: FakeIdRepository(operatorSession),
      setup: setup,
      location: '/tournaments/t1',
    );
    await _openTab(tester, 'Мишени');
    await tester.tap(find.byKey(const Key('setup-place-e1')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('B').last);
    await tester.tap(find.byKey(const Key('setup-place-ok')));
    await tester.pumpAndSettle();
    expect(setup.calls, contains('setPlace(e1, 1B)'));
    expect(find.text('B · Лучник 1'), findsOneWidget);
    expect(find.text('A · Лучник 2'), findsOneWidget);
  });

  testWidgets('judges: a target the programme does not use is refused', (
    tester,
  ) async {
    final setup = _repo([
      for (var n = 1; n <= 5; n++)
        _entry(n, target: (n - 1) ~/ 4 + 1, position: 'ABCD'[(n - 1) % 4]),
    ]);
    final ops = FakeOperatorRepository(
      people: const [
        PersonBrief(id: 'j1', nysanaNo: 'KZ-10500', displayName: 'Судья Один'),
      ],
      cards: const {},
    );
    await pumpAdmin(
      tester,
      id: FakeIdRepository(operatorSession),
      operator: ops,
      setup: setup,
      location: '/tournaments/t1',
    );
    await _openTab(tester, 'Судьи');
    await tester.tap(find.byKey(const Key('setup-add-staff')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('setup-person-query')),
      'KZ-10500',
    );
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('setup-person-j1')));
    await tester.pumpAndSettle();
    // Only targets 1 and 2 are on offer; the server refuses anything else.
    expect(find.byKey(const Key('setup-judge-target-3')), findsNothing);
    await tester.tap(find.byKey(const Key('setup-judge-target-2')));
    await tester.tap(find.byKey(const Key('setup-staff-ok')));
    await tester.pumpAndSettle();
    expect(setup.calls, contains('assignStaff(j1, judge, [2])'));
    expect(find.text('Судья · Судья j1'), findsOneWidget);

    final refused = await setup.assignStaff(
      't1',
      'j2',
      'judge',
      competitionId: 'c1',
      targets: const [3],
    );
    expect(
      refused,
      isA<OpFailed<String>>().having(
        (f) => f.error,
        'error',
        OpError.badTargets,
      ),
    );
  });

  testWidgets('a started programme is read only', (tester) async {
    final setup = _repo([_entry(1, target: 1, position: 'A')], started: true);
    await pumpAdmin(
      tester,
      id: FakeIdRepository(operatorSession),
      setup: setup,
      location: '/tournaments/t1',
    );
    expect(find.textContaining('началась'), findsOneWidget);
    await _openTab(tester, 'Участники');
    expect(
      find.text('Квалификация началась: программу менять нельзя.'),
      findsOneWidget,
    );
    expect(find.byKey(const Key('setup-from-list')), findsNothing);
    expect(find.byKey(const Key('setup-add-person')), findsNothing);
    await _openTab(tester, 'Мишени');
    expect(find.byKey(const Key('setup-targets-auto')), findsNothing);
  });
}
