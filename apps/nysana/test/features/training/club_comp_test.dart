import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nysana_club/nysana_club.dart';
import 'package:nysana_club/testing.dart';
import 'package:nysana_id/nysana_id.dart';
import 'package:nysana_id/testing.dart';
import 'package:nysana_ui/nysana_ui.dart';

import '../../support/app_harness.dart';

const _profile = Profile(
  personId: 'p1',
  nysanaNo: 10001,
  names: PersonNames(
    base: NameForm(familyName: 'Ахметов', givenName: 'Арман'),
  ),
);

FakeIdRepository _withId() => FakeIdRepository(
  const SignedInSession(userId: 'u1', profile: ProfileLoaded(_profile)),
);

/// Scrolls the screen's list until [f] is built.
Future<void> _seek(WidgetTester tester, Finder f) async {
  for (final delta in [200.0, -200.0]) {
    if (f.evaluate().isNotEmpty) return;
    try {
      await tester.scrollUntilVisible(
        f,
        delta,
        scrollable: find.byType(Scrollable).first,
        maxScrolls: 40,
      );
    } on StateError {
      // Not that way: try the other.
    }
  }
}

/// Scrolls [f] to the middle of its list: never under the bottom bar.
Future<void> _centre(WidgetTester tester, Finder f) async {
  await Scrollable.ensureVisible(tester.element(f), alignment: 0.5);
  await tester.pumpAndSettle();
}

Future<void> _tapKey(WidgetTester tester, String key) async {
  final f = find.byKey(ValueKey(key));
  await _seek(tester, f);
  await _centre(tester, f.last);
  await tester.tap(f.last);
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, Finder f) async {
  await _seek(tester, f);
  await _centre(tester, f.first);
  await tester.tap(f.first);
  await tester.pumpAndSettle();
}

/// The qualification row of [name] (a ListTile; the table rows are not).
Finder _entry(String name) => find.ancestor(
  of: find.textContaining(name),
  matching: find.byType(ListTile),
);

/// Keys of chips/buttons whose key starts with [prefix].
List<String> _keys(WidgetTester tester, String prefix) => [
  for (final w in tester.widgetList(
    find.byWidgetPredicate(
      (w) =>
          w.key is ValueKey<String> &&
          (w.key! as ValueKey<String>).value.startsWith(prefix),
    ),
  ))
    (w.key! as ValueKey<String>).value,
];

FakeClubRepository _club(int members) {
  final club = FakeClubRepository();
  club.seed(
    name: 'Жебе',
    members: {
      'u1': ('Я', {ClubRole.head, ClubRole.leader}, MemberStatus.active),
      for (var i = 2; i <= members; i++)
        'u$i': ('Лучник $i', <ClubRole>{}, MemberStatus.active),
    },
  );
  return club;
}

void main() {
  testWidgets('setup suggests 1/2 for 8 and 1/4 for 12', (tester) async {
    final club = _club(8);
    final app = await pumpApp(
      tester,
      id: _withId(),
      club: club,
      location: '/training/club/club0',
    );
    await tester.pumpAndSettle();
    await _tapKey(tester, 'club-comp-new');
    expect(app.location, '/training/club/club0/comp');
    await _seek(tester, find.byKey(const ValueKey('comp-bracket-hint')));
    expect(find.text('Для 8 участников предлагаем 1/2'), findsOneWidget);
    for (var i = 1; i <= 4; i++) {
      await _seek(tester, find.byKey(const ValueKey('comp-guest-name')));
      await tester.enterText(
        find.byKey(const ValueKey('comp-guest-name')),
        'Гость $i',
      );
      await _tapKey(tester, 'comp-guest-add');
    }
    await _seek(tester, find.byKey(const ValueKey('comp-bracket-hint')));
    expect(find.text('Для 12 участников предлагаем 1/4'), findsOneWidget);
    final chip = tester.widget<ChoiceChip>(
      find.byKey(const ValueKey('comp-bracket-8')),
    );
    expect(chip.selected, isTrue);
  });

  testWidgets('an evening offline: ends, a shoot-off at the cut, a match', (
    tester,
  ) async {
    final club = _club(4);
    final app = await pumpApp(
      tester,
      id: _withId(),
      club: club,
      location: '/training/club/club0',
    );
    await tester.pumpAndSettle();
    await _tapKey(tester, 'club-comp-new');
    await _seek(tester, find.byKey(const ValueKey('comp-guest-name')));
    await tester.enterText(
      find.byKey(const ValueKey('comp-guest-name')),
      'Гость Асет',
    );
    await _tapKey(tester, 'comp-guest-add');
    // One end of five arrows.
    for (var i = 0; i < 10; i++) {
      final minus = find.byKey(const ValueKey('comp-ends-minus'));
      await _seek(tester, minus);
      if (tester.widget<IconButton>(minus).onPressed == null) break;
      await _tap(tester, minus);
    }
    await _seek(tester, find.text('Подходов: 1'));
    expect(find.text('Подходов: 1'), findsOneWidget);
    await _tapKey(tester, 'comp-start');
    expect(app.location, startsWith('/training/comp/'));
    expect(find.text('Подход 1 из 1'), findsOneWidget);

    // 5, 4, 3, 2, 2: the last two tie at the cut (4 places).
    for (final (name, hits) in [
      ('Я', 5),
      ('Лучник 2', 4),
      ('Лучник 3', 3),
      ('Лучник 4', 2),
      ('Гость Асет', 2),
    ]) {
      await _tap(tester, _entry(name));
      await _tapKey(tester, 'training-hits-$hits');
    }
    await _seek(tester, find.byKey(const ValueKey('comp-cut-line')));
    expect(find.byKey(const ValueKey('comp-cut-line')), findsOneWidget);
    // A tie at the cut: the shoot-off comes instead of «Построить сетку».
    await _seek(tester, find.byKey(const ValueKey('comp-shootoff')));
    expect(find.byKey(const ValueKey('comp-build')), findsNothing);
    expect(find.text('Перестрелка: 2 человека на 1 место'), findsOneWidget);

    await _tapKey(tester, 'comp-shootoff');
    final ones = _keys(tester, 'comp-so-').where((k) => k.endsWith('-1'));
    final zeros = _keys(tester, 'comp-so-').where((k) => k.endsWith('-0'));
    await _tapKey(tester, ones.first);
    final other = zeros.firstWhere(
      (k) =>
          k.substring(0, k.length - 2) !=
          ones.first.substring(0, ones.first.length - 2),
    );
    await _tapKey(tester, other);
    await _tapKey(tester, 'comp-so-save');

    await _seek(tester, find.byKey(const ValueKey('comp-match-0-0')));
    expect(find.byKey(const ValueKey('comp-match-0-0')), findsOneWidget);
    await _seek(tester, find.byKey(const ValueKey('comp-finish')));
    final finish = tester.widget<NysanaButton>(
      find.byKey(const ValueKey('comp-finish')),
    );
    expect(finish.onPressed, isNull);

    // The first semi-final: three ends each.
    await _tapKey(tester, 'comp-match-0-0');
    for (var e = 1; e <= 3; e++) {
      await _tapKey(tester, 'comp-m-a-$e');
      await _tapKey(tester, 'training-hits-4');
      await _tapKey(tester, 'comp-m-b-$e');
      await _tapKey(tester, 'training-hits-2');
    }
    expect(find.byKey(const ValueKey('comp-m-done')), findsOneWidget);
    await _tapKey(tester, 'comp-m-done');
    await _seek(tester, find.text('12 : 6'));
    expect(find.text('12 : 6'), findsOneWidget);
  });

  testWidgets('a ladder of 3: build it and see seed 1 waiting on top', (
    tester,
  ) async {
    final club = _club(3);
    await pumpApp(
      tester,
      id: _withId(),
      club: club,
      location: '/training/club/club0',
    );
    await tester.pumpAndSettle();
    await _tapKey(tester, 'club-comp-new');
    for (var i = 0; i < 10; i++) {
      final minus = find.byKey(const ValueKey('comp-ends-minus'));
      await _seek(tester, minus);
      if (tester.widget<IconButton>(minus).onPressed == null) break;
      await _tap(tester, minus);
    }
    await _tapKey(tester, 'comp-ladder');
    expect(find.byKey(const ValueKey('comp-bronze')), findsNothing);
    await _seek(tester, find.text('Мест в лесенке: 3'));
    expect(find.text('Мест в лесенке: 3'), findsOneWidget);
    await _tapKey(tester, 'comp-start');
    expect(find.textContaining('Лесенка'), findsWidgets);

    for (final (name, hits) in [('Я', 5), ('Лучник 2', 4), ('Лучник 3', 3)]) {
      await _tap(tester, _entry(name));
      await _tapKey(tester, 'training-hits-$hits');
    }
    await _seek(tester, find.text('Построить лесенку'));
    await _tapKey(tester, 'comp-build');
    await _seek(tester, find.byKey(const ValueKey('comp-ladder-hint')));
    // Step 0: seeds 2 and 3; the final waits for its winner.
    await _seek(tester, find.byKey(const ValueKey('comp-match-0-0')));
    expect(find.text('Лучник 2 — Лучник 3'), findsOneWidget);
    expect(find.text('Я — ждёт соперника'), findsOneWidget);
    expect(find.text('Финал'), findsOneWidget);
    expect(find.text('№2'), findsOneWidget);
  });
}
