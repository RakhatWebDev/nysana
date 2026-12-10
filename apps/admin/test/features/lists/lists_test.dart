import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nysana_admin/data/operator_repository.dart';
import 'package:nysana_admin/data/operator_types.dart';
import 'package:nysana_admin/data/participant_list_types.dart';
import 'package:nysana_admin/features/lists/import_screen.dart';
import 'package:nysana_admin/features/lists/qr_sheet.dart';
import 'package:nysana_admin/shared/config.dart';
import 'package:nysana_id/testing.dart';

import '../../support/fake_participant_lists.dart';
import '../../support/harness.dart';

const _existing = PersonBrief(
  id: 'existing',
  nysanaNo: 'KZ-10002',
  displayName: 'Тестов Арман',
  birthYear: 1990,
);
const _other = PersonBrief(
  id: 'other',
  nysanaNo: 'KZ-10003',
  displayName: 'Тестов Арман',
  birthYear: 1979,
);

final _main = find
    .byWidgetPredicate(
      (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
    )
    .last;

Uint8List _csv(String text) => Uint8List.fromList(utf8.encode(text));

final _stored = ParticipantList(
  id: 'l1',
  title: 'Чемпионат РК 2027',
  createdAt: DateTime.utc(2026, 12, 10),
  rows: const [
    ParticipantRow(
      rowNo: 2,
      created: false,
      person: _existing,
      birthYear: 1990,
      region: 'Атырау',
      team: 'Атырау-1',
      consent: ListConsent.granted,
      claimCode: 'ABCDE-FGHJK',
    ),
    ParticipantRow(
      rowNo: 3,
      created: true,
      person: PersonBrief(
        id: 'kid',
        nysanaNo: 'KZ-10010',
        displayName: 'Тестова Дана',
        isMinor: true,
      ),
      birthYear: 2014,
      region: 'Алматы',
      claimCode: 'MNPQR-STUVW',
    ),
    ParticipantRow(
      rowNo: 4,
      created: true,
      person: PersonBrief(
        id: 'taken',
        nysanaNo: 'KZ-10011',
        displayName: 'Тестов Ерлан',
        owned: true,
      ),
      birthYear: 1995,
      claimed: true,
    ),
  ],
);

void main() {
  test('default choice: new, the one same-year look-alike, or ask', () {
    expect(defaultChoice(null), (personId: null));
    expect(
      defaultChoice(const [
        MatchCandidate(person: _existing, yearMatch: true),
        MatchCandidate(person: _other, yearMatch: false),
      ]),
      (personId: 'existing'),
    );
    expect(
      defaultChoice(const [MatchCandidate(person: _other, yearMatch: false)]),
      isNull,
    );
  });

  testWidgets('upload: check rows, compare, decide, create', (tester) async {
    final lists = FakeParticipantListsRepository(
      matches: {
        3: const [
          MatchCandidate(person: _existing, yearMatch: true),
          MatchCandidate(person: _other, yearMatch: false),
        ],
        4: const [MatchCandidate(person: _other, yearMatch: false)],
      },
    );
    final files = FakeFileAccess(
      picked: (
        name: 'Чемпионат РК.csv',
        bytes: _csv(
          'Фамилия;Имя;Дата рождения;Пол;Регион;Согласие\n'
          'Тестов;Бек;;м;Алматы;\n'
          'Тестов;Арман;05.03.1990;м;Атырау;да\n'
          'Тестов;Арман;1985;м;Астана;нет\n'
          'Тестова;Дана;2014;ж;Алматы;\n',
        ),
      ),
    );
    final router = await pumpAdmin(
      tester,
      id: FakeIdRepository(operatorSession),
      lists: lists,
      files: files,
      location: '/lists/new',
    );
    await tester.tap(find.text('Выбрать файл'));
    await tester.pumpAndSettle();
    expect(find.text('Строк: 4 · готово: 3 · с ошибками: 1'), findsOneWidget);
    expect(find.text('нет даты рождения'), findsOneWidget);
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      'Чемпионат РК',
    );

    await tester.tap(find.text('Сверить 3 строк с реестром'));
    await tester.pumpAndSettle();
    expect(lists.calls, ['match(3)']);
    // Row 4 has only a look-alike of another year: the operator decides.
    final unresolved = find.text(
      'Выберите для 1 строк: тот же человек или новый профиль.',
    );
    await tester.scrollUntilVisible(unresolved, 200, scrollable: _main);
    expect(unresolved, findsOneWidget);
    final create = find.text('Создать ID и коды (3)');
    await tester.scrollUntilVisible(create, 200, scrollable: _main);
    await tester.tap(create);
    await tester.pumpAndSettle();
    expect(lists.calls, ['match(3)'], reason: 'disabled until all decided');

    final anotherPerson = find.text('Другой человек — новый профиль').last;
    await tester.scrollUntilVisible(anotherPerson, -200, scrollable: _main);
    await tester.tap(anotherPerson);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(create, 200, scrollable: _main);
    await tester.tap(create);
    await tester.pumpAndSettle();
    expect(lists.calls.last, 'import(Чемпионат РК, 3)');
    final rows = lists.importedRows!;
    expect(rows[0]['action'], 'link');
    expect(rows[0]['person_id'], 'existing');
    expect(rows[0]['consent'], true);
    expect(rows[1]['action'], 'create');
    expect(rows[1]['consent'], false);
    expect(rows[2]['action'], 'create');
    expect(rows[2]['birth_year'], 2014);
    expect(router.state.uri.path, '/lists/new-list');
  });

  testWidgets('an import refused on a row names the row', (tester) async {
    final lists = FakeParticipantListsRepository()
      ..importResult = const OpFailed(OpError.rowPersonInvalid, row: 3);
    await pumpAdmin(
      tester,
      id: FakeIdRepository(operatorSession),
      lists: lists,
      files: FakeFileAccess(
        picked: (
          name: 'x.csv',
          bytes: _csv('ФИО;Год рождения\nТестов Арман;1990\n'),
        ),
      ),
      location: '/lists/new',
    );
    await tester.tap(find.text('Выбрать файл'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Сверить 1 строк с реестром'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Создать ID и коды (1)'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('стр. 3: Выбранной записи реестра'),
      findsOneWidget,
    );
  });

  testWidgets('a stored list: codes, consent, QR sheet and CSV', (
    tester,
  ) async {
    final lists = FakeParticipantListsRepository(lists: {'l1': _stored});
    final files = FakeFileAccess();
    await pumpAdmin(
      tester,
      id: FakeIdRepository(operatorSession),
      lists: lists,
      files: files,
      location: '/lists/l1',
      config: const AppConfig(
        apiUrl: 'http://127.0.0.1:54321',
        anonKey: 'k',
        publicUrl: 'https://nysana.kz',
      ),
    );
    expect(
      find.textContaining('3 чел. · вошли 1 · согласие 1'),
      findsOneWidget,
    );
    expect(find.text('Код ABCDE-FGHJK'), findsOneWidget);
    expect(find.text('Профиль забран'), findsOneWidget);
    expect(find.text('Имя: публикуется'), findsOneWidget);

    await tester.tap(find.text('CSV с Nysana ID'));
    await tester.pump();
    final csv = utf8.decode(files.saved['Чемпионат РК 2027 — Nysana ID.csv']!);
    expect(csv, contains('2;KZ-10002;Тестов Арман;;1990;Атырау;Атырау-1;+'));

    await tester.tap(find.text('Лист QR, PDF (2 карточек)'));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(seconds: 2)),
    );
    await tester.pumpAndSettle();
    final pdf = files.saved['Чемпионат РК 2027 — QR.pdf'];
    expect(pdf, isNotNull);
    expect(String.fromCharCodes(pdf!.take(5)), '%PDF-');

    await tester.tap(find.byTooltip('Действия').at(1));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Согласие на бумаге: да'));
    await tester.pumpAndSettle();
    expect(lists.calls, contains('consent(kid, true)'));
  });

  testWidgets('without the app address the QR sheet is off', (tester) async {
    await pumpAdmin(
      tester,
      id: FakeIdRepository(operatorSession),
      lists: FakeParticipantListsRepository(lists: {'l1': _stored}),
      location: '/lists/l1',
    );
    expect(find.textContaining('NYSANA_PUBLIC_URL'), findsOneWidget);
  });

  test('cards: free profiles only, by region and team', () {
    expect(cardRows(_stored).map((r) => r.person.id), ['kid', 'existing']);
  });

  test('the claim address drops the dash', () {
    const config = AppConfig(publicUrl: 'https://nysana.kz/app/');
    expect(
      config.claimUri('ABCDE-FGHJK').toString(),
      'https://nysana.kz/app/c/ABCDEFGHJK',
    );
    expect(const AppConfig().claimUri('ABCDE-FGHJK'), isNull);
  });
}
