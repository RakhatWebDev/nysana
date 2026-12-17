import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nysana_club/nysana_club.dart';
import 'package:nysana_club/testing.dart';
import 'package:nysana_id/nysana_id.dart';
import 'package:nysana_id/testing.dart';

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

Future<void> _tapKey(WidgetTester tester, String key) async {
  final f = find.byKey(ValueKey(key));
  await _seek(tester, f);
  await Scrollable.ensureVisible(tester.element(f.last), alignment: 0.5);
  await tester.pumpAndSettle();
  await tester.tap(f.last);
  await tester.pumpAndSettle();
}

/// A club where «Я» (u1) is a plain member, or the head when [head].
FakeClubRepository _club({bool head = false}) => FakeClubRepository()
  ..seed(
    name: 'Жебе',
    members: {
      'u1': (
        'Я',
        head ? {ClubRole.head, ClubRole.leader} : <ClubRole>{},
        MemberStatus.active,
      ),
      'u2': ('Ерлан', {ClubRole.head}, MemberStatus.active),
      'u3': ('Дамир', <ClubRole>{}, MemberStatus.active),
    },
  );

String _text(WidgetTester tester, Key key) =>
    tester.widget<Text>(find.byKey(key)).data!;

/// Starts a board from the club page: «Я» (ticked first), Ерлан and a
/// guest, two ends per round.
Future<AppHarness> _start(WidgetTester tester, {bool head = false}) async {
  final app = await pumpApp(
    tester,
    id: _withId(),
    club: _club(head: head),
    location: '/training/club/club0',
  );
  await tester.pumpAndSettle();
  await _tapKey(tester, 'club-board-new');
  expect(app.location, '/training/club/club0/board');
  await _tapKey(tester, 'board-member-u2');
  await _seek(tester, find.byKey(const ValueKey('board-guest-name')));
  await tester.enterText(
    find.byKey(const ValueKey('board-guest-name')),
    'Айбек',
  );
  await _tapKey(tester, 'board-guest-add');
  for (var i = 0; i < 10; i++) {
    final minus = find.byKey(const ValueKey('board-ends-minus'));
    await _seek(tester, minus);
    if (find.text('Серий в круге: 2').evaluate().isNotEmpty) break;
    await _tapKey(tester, 'board-ends-minus');
  }
  await _tapKey(tester, 'board-start');
  expect(app.location, startsWith('/training/board/'));
  return app;
}

void main() {
  testWidgets('a plain member keeps the board: ends in turn, places, '
      'another round, finish', (tester) async {
    await _start(tester);
    expect(find.text('Серия 1: ввести'), findsOneWidget);

    // The phone goes round: Айбек, Ерлан, Я (rows by name).
    await _tapKey(tester, 'board-enter');
    expect(find.textContaining('1 из 3'), findsOneWidget);
    await _tapKey(tester, 'training-hits-2');
    expect(find.textContaining('2 из 3'), findsOneWidget);
    await _tapKey(tester, 'training-hits-4');
    await _tapKey(tester, 'training-hits-3');
    expect(find.text('Серия 2: ввести'), findsOneWidget);

    final rows = [
      for (final w in tester.widgetList(
        find.byWidgetPredicate(
          (w) =>
              w.key is ValueKey<String> &&
              (w.key! as ValueKey<String>).value.startsWith('board-total-'),
        ),
      ))
        (w.key! as ValueKey<String>).value.substring('board-total-'.length),
    ];
    expect(rows, hasLength(3));
    expect(
      [for (final r in rows) _text(tester, ValueKey('board-total-$r'))],
      ['2', '4', '3'],
    );
    expect(
      [for (final r in rows) _text(tester, ValueKey('board-place-$r'))],
      ['3', '1', '2'],
    );

    // A tap on a cell fixes one end.
    await _tapKey(tester, 'board-cell-${rows[0]}-1');
    await _tapKey(tester, 'training-hits-5');
    expect(_text(tester, ValueKey('board-place-${rows[0]}')), '1');

    // A plain member may play a bracket too (Rakhat, 2026-12-17).
    await _tapKey(tester, 'board-menu');
    expect(find.byKey(const ValueKey('board-bracket')), findsOneWidget);
    Navigator.of(
      tester.element(find.byKey(const ValueKey('board-delete'))),
    ).pop();
    await tester.pumpAndSettle();

    await _tapKey(tester, 'board-more-round');
    expect(find.byKey(const ValueKey('board-round-2')), findsOneWidget);
    expect(find.text('Серия 1: ввести'), findsOneWidget);
    await _tapKey(tester, 'board-enter');
    await _tapKey(tester, 'training-hits-1');
    // The phone is put down: the next pad is closed.
    Navigator.of(tester.element(find.byKey(const ValueKey('board-pad')))).pop();
    await tester.pumpAndSettle();
    await _seek(tester, find.byKey(ValueKey('board-overall-${rows[0]}')));
    expect(find.text('За тренировку'), findsOneWidget);

    await _tapKey(tester, 'board-finish');
    await _seek(tester, find.byKey(const ValueKey('board-header')));
    expect(find.textContaining('Завершено'), findsWidgets);
    expect(find.byKey(const ValueKey('board-enter')), findsNothing);
  });

  testWidgets('a plain member plays a bracket from the last round', (
    tester,
  ) async {
    final app = await _start(tester);
    await _tapKey(tester, 'board-enter');
    await _tapKey(tester, 'training-hits-2');
    await _tapKey(tester, 'training-hits-4');
    await _tapKey(tester, 'training-hits-3');
    await _tapKey(tester, 'board-menu');
    await _tapKey(tester, 'board-bracket');
    await tester.tap(find.text('Сыграть сетку').last);
    await tester.pumpAndSettle();
    expect(app.location, startsWith('/training/comp/'));
  });
}
