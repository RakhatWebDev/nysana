import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nysana_admin/data/operator_types.dart';
import 'package:nysana_id/testing.dart';
import 'package:nysana_ui/nysana_ui.dart';

import '../support/fake_operator_repository.dart';
import '../support/harness.dart';

const _dup = PersonBrief(
  id: 'dup',
  nysanaNo: 'KZ-13500',
  displayName: 'Тестова Айгерим',
  birthYear: 1995,
);
const _merged = PersonBrief(
  id: 'old',
  nysanaNo: 'KZ-13501',
  displayName: 'Тестова Айгерим',
  mergedInto: 'x',
);

void main() {
  late FakeOperatorRepository ops;
  late PersonCard card;

  setUp(() {
    card = fixtureCard();
    ops = FakeOperatorRepository(
      people: [card.brief, _dup, _merged],
      cards: {card.brief.id: card},
    );
  });

  testWidgets('search puts the query in the address and lists people', (
    tester,
  ) async {
    final router = await pumpAdmin(
      tester,
      id: FakeIdRepository(operatorSession),
      operator: ops,
      location: '/people',
    );
    expect(
      find.text('Введите хотя бы две буквы имени или номер'),
      findsOneWidget,
    );
    await tester.enterText(find.byType(TextField), 'тестова');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(
      router.state.uri.toString(),
      '/people?q=%D1%82%D0%B5%D1%81%D1%82%D0%BE%D0%B2%D0%B0',
    );
    expect(ops.calls, contains('findPeople(тестова)'));
    expect(find.text('KZ-13458 · Тестова Айгерим'), findsOneWidget);
    expect(find.text('Слит'), findsOneWidget);
  });

  testWidgets('the card shows the operator-only fields', (tester) async {
    await pumpAdmin(
      tester,
      id: FakeIdRepository(operatorSession),
      operator: ops,
      location: '/people/${card.brief.id}',
    );
    expect(find.text('Дата рождения: 04.03.1995'), findsOneWidget);
    expect(find.text('Аккаунт: Аккаунт не привязан'), findsOneWidget);
    expect(find.text('kk: Тестова Әйгерім'), findsOneWidget);
  });

  testWidgets('merge: pick the survivor, confirm, merge', (tester) async {
    await pumpAdmin(
      tester,
      id: FakeIdRepository(operatorSession),
      operator: ops,
      location: '/people/${card.brief.id}',
    );
    await tester.tap(find.text('Слить с другой записью…'));
    await tester.pumpAndSettle();
    final dialog = find.byType(AlertDialog);
    await tester.enterText(
      find.descendant(of: dialog, matching: find.byType(TextField)),
      'тестова',
    );
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    // The record itself is not offered; a merged one is shown but inert.
    expect(
      find.descendant(
        of: dialog,
        matching: find.text('KZ-13458 · Тестова Айгерим'),
      ),
      findsNothing,
    );
    await tester.tap(
      find.descendant(
        of: dialog,
        matching: find.text('KZ-13501 · Тестова Айгерим'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget, reason: 'still picking');
    await tester.tap(
      find.descendant(
        of: dialog,
        matching: find.text('KZ-13500 · Тестова Айгерим'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(ConfirmSheet), findsOneWidget);
    await tester.tap(find.text('Слить'));
    await tester.pumpAndSettle();
    expect(ops.calls, contains('merge(${card.brief.id} -> dup)'));
    expect(find.text('Записи слиты'), findsOneWidget);
  });

  testWidgets('a merged record offers Undo the merge', (tester) async {
    final merged = PersonCard(
      brief: const PersonBrief(
        id: 'old',
        nysanaNo: 'KZ-13501',
        displayName: 'Тестова Айгерим',
        mergedInto: 'x',
      ),
      familyName: 'Тестова',
      givenName: 'Айгерим',
      createdAt: DateTime(2026),
      mergedIntoPerson: _dup,
    );
    ops.cards['old'] = merged;
    await pumpAdmin(
      tester,
      id: FakeIdRepository(operatorSession),
      operator: ops,
      location: '/people/old',
    );
    expect(find.text('Слить с другой записью…'), findsNothing);
    await tester.tap(find.text('Разъединить'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(ConfirmSheet),
        matching: find.text('Разъединить'),
      ),
    );
    await tester.pumpAndSettle();
    expect(ops.calls, contains('unmerge(old)'));
  });

  testWidgets('hide the name: note, confirm, hide', (tester) async {
    await pumpAdmin(
      tester,
      id: FakeIdRepository(operatorSession),
      operator: ops,
      location: '/people/${card.brief.id}',
    );
    expect(
      find.textContaining('Показывается по общим правилам'),
      findsOneWidget,
    );
    expect(find.text('Показать имя'), findsNothing);
    await tester.tap(find.text('Скрыть имя'));
    await tester.pumpAndSettle();
    final dialog = find.byType(AlertDialog);
    await tester.enterText(
      find.descendant(of: dialog, matching: find.byType(TextField)),
      ' попросила мама ',
    );
    await tester.tap(
      find.descendant(of: dialog, matching: find.text('Скрыть имя')),
    );
    await tester.pumpAndSettle();
    expect(
      ops.calls,
      contains(
        'setNameHidden(${card.brief.id}, hidden: true, note: попросила мама)',
      ),
    );
    expect(find.text('Имя скрыто'), findsOneWidget);
  });

  testWidgets('a hidden name shows who and when, and offers Show the name', (
    tester,
  ) async {
    final hidden = PersonCard(
      brief: card.brief,
      familyName: card.familyName,
      givenName: card.givenName,
      createdAt: card.createdAt,
      nameHide: NameHide(
        hiddenAt: DateTime(2026, 12, 11),
        note: 'попросила мама',
        email: 'op@example.kz',
      ),
    );
    ops.cards[card.brief.id] = hidden;
    await pumpAdmin(
      tester,
      id: FakeIdRepository(operatorSession),
      operator: ops,
      location: '/people/${card.brief.id}',
    );
    expect(
      find.text('Скрыто по просьбе с 11.12.2026 · op@example.kz'),
      findsOneWidget,
    );
    expect(find.text('Заметка: попросила мама'), findsOneWidget);
    expect(find.text('Скрыть имя'), findsNothing);
    await tester.tap(find.text('Показать имя'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(ConfirmSheet),
        matching: find.text('Показать имя'),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      ops.calls,
      contains('setNameHidden(${card.brief.id}, hidden: false, note: null)'),
    );
    expect(find.text('Имя снова показывается'), findsOneWidget);
  });

  testWidgets('a merged duplicate has no hide button', (tester) async {
    ops.cards['old'] = PersonCard(
      brief: _merged,
      familyName: 'Тестова',
      givenName: 'Айгерим',
      createdAt: DateTime(2026),
      mergedIntoPerson: _dup,
    );
    await pumpAdmin(
      tester,
      id: FakeIdRepository(operatorSession),
      operator: ops,
      location: '/people/old',
    );
    expect(find.text('Скрыть имя'), findsNothing);
    expect(find.text('Показать имя'), findsNothing);
  });

  testWidgets('anonymize: reason, typed number, then anonymize', (
    tester,
  ) async {
    await pumpAdmin(
      tester,
      id: FakeIdRepository(operatorSession),
      operator: ops,
      location: '/people/${card.brief.id}',
    );
    await tester.ensureVisible(find.text('Обезличить'));
    await tester.tap(find.text('Обезличить'));
    await tester.pumpAndSettle();
    final dialog = find.byType(AlertDialog);
    expect(
      find.descendant(of: dialog, matching: find.textContaining('нельзя')),
      findsOneWidget,
    );
    final fields = find.descendant(
      of: dialog,
      matching: find.byType(TextField),
    );
    final button = find.descendant(
      of: dialog,
      matching: find.widgetWithText(NysanaButton, 'Обезличить'),
    );
    await tester.enterText(fields.at(0), ' WhatsApp 14.12 ');
    await tester.enterText(fields.at(1), 'KZ-1');
    await tester.pump();
    expect(tester.widget<NysanaButton>(button).onPressed, isNull);
    await tester.enterText(fields.at(1), card.brief.nysanaNo.toLowerCase());
    await tester.pump();
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(
      ops.calls,
      contains(
        'anonymize(${card.brief.id}, reason: WhatsApp 14.12, '
        'confirm: ${card.brief.nysanaNo.toLowerCase()})',
      ),
    );
    expect(find.text('Человек обезличен'), findsOneWidget);
  });

  testWidgets('an anonymized person shows the journal and no actions', (
    tester,
  ) async {
    ops.cards[card.brief.id] = PersonCard(
      brief: PersonBrief(
        id: card.brief.id,
        nysanaNo: card.brief.nysanaNo,
        displayName: '— —',
        anonymized: true,
      ),
      familyName: '—',
      givenName: '—',
      createdAt: card.createdAt,
      anonymization: Anonymization(
        at: DateTime(2026, 12, 14),
        reason: 'WhatsApp 14.12',
        email: 'op@example.kz',
      ),
    );
    await pumpAdmin(
      tester,
      id: FakeIdRepository(operatorSession),
      operator: ops,
      location: '/people/${card.brief.id}',
    );
    expect(find.text('Обезличен 14.12.2026 · op@example.kz'), findsOneWidget);
    expect(find.text('Основание: WhatsApp 14.12'), findsOneWidget);
    expect(find.text('Обезличить'), findsNothing);
    expect(find.text('Скрыть имя'), findsNothing);
  });
}
