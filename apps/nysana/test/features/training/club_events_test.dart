import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nysana/shared/club_calendar.dart';
import 'package:nysana/shared/local_reminders.dart';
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

/// Monday 14 December 2026, 10:00.
final _now = DateTime(2026, 12, 14, 10);

final class _Reminders implements ReminderScheduler {
  final events = <List<ReminderNotice>>[];
  final tapped = StreamController<String>.broadcast();

  @override
  Future<void> replace({
    required int first,
    required int last,
    required List<ReminderNotice> notices,
    required ({String id, String name}) channel,
  }) async {
    if (first == eventReminderIdBase) events.add(notices);
  }

  @override
  Future<bool> requestPermission() async => true;

  @override
  Stream<String> get taps => tapped.stream;

  @override
  Future<String?> launchPayload() async => null;
}

Future<void> _tapKey(WidgetTester tester, String key) async {
  final f = find.byKey(ValueKey(key));
  await tester.ensureVisible(f.last);
  await tester.tap(f.last);
  await tester.pumpAndSettle();
}

(FakeClubRepository, String) _club({bool head = true}) {
  final club = FakeClubRepository()..clock = (() => _now);
  final id = club.seed(
    name: 'Жебе',
    members: {
      if (!head) 'u0': ('Тренер', {ClubRole.head}, MemberStatus.active),
      'u1': (
        'Я',
        head ? {ClubRole.head, ClubRole.leader} : <ClubRole>{},
        MemberStatus.active,
      ),
      'u2': ('Айбек', <ClubRole>{}, MemberStatus.active),
      'u3': ('Дана', <ClubRole>{}, MemberStatus.active),
    },
  );
  return (club, id);
}

void main() {
  testWidgets('the head adds a tournament, answers «Иду», ticks the packing '
      'list; reminders follow', (tester) async {
    tester.view.physicalSize = const Size(800, 2400);
    addTearDown(tester.view.reset);
    final (club, id) = _club();
    final reminders = _Reminders();
    await pumpApp(
      tester,
      id: _withId(),
      club: club,
      location: '/training/club/$id',
      overrides: [
        clockProvider.overrideWithValue(() => _now),
        reminderSchedulerProvider.overrideWithValue(reminders),
      ],
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('club-events-empty')), findsOneWidget);

    await _tapKey(tester, 'club-event-add');
    await _tapKey(tester, 'club-event-save');
    expect(find.byKey(const ValueKey('club-event-invalid')), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('club-event-title')),
      'Кубок клуба',
    );
    await _tapKey(tester, 'club-event-date');
    await tester.tap(find.text('16'));
    await tester.pumpAndSettle();
    // «ОК» of the date picker (its last button).
    await tester.tap(find.byType(TextButton).last);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('club-event-time')),
      '10:00',
    );
    await tester.enterText(
      find.byKey(const ValueKey('club-event-place')),
      'Манеж',
    );
    await tester.enterText(
      find.byKey(const ValueKey('club-event-packing')),
      'Лук\n\nСтрелы 12',
    );
    await tester.pumpAndSettle();
    await _tapKey(tester, 'club-event-save');
    expect(club.calls.last, 'saveEvent(new, tournament, Кубок клуба)');
    final eventId = (await club.events(id)).single.id;
    expect(find.byKey(ValueKey('club-event-$eventId')), findsOneWidget);

    await _tapKey(tester, 'club-event-$eventId');
    expect(find.text('Кубок клуба'), findsOneWidget);
    await _tapKey(tester, 'club-event-going');
    expect(club.calls.last, 'rsvp($eventId, true)');
    expect(find.text('Идут: 1 · Не идут: 0'), findsOneWidget);
    expect(find.byKey(const ValueKey('club-event-person-u1')), findsOneWidget);

    await _tapKey(tester, 'club-event-pack-1');
    expect(
      tester
          .widget<CheckboxListTile>(
            find.byKey(const ValueKey('club-event-pack-1')),
          )
          .value,
      isTrue,
    );

    // The eve at 19:00 and an hour before; a tap opens the event.
    expect(
      [for (final n in reminders.events.last) n.fireAt],
      [DateTime(2026, 12, 15, 19), DateTime(2026, 12, 16, 9)],
    );
    expect(reminders.events.last.first.title, 'Кубок клуба · Жебе');
    expect(reminders.events.last.first.body, 'Завтра в 10:00 · Манеж');
    expect(
      reminders.events.last.first.payload,
      '/training/club/$id/event/$eventId',
    );

    // «Не иду»: no reminders for it.
    await _tapKey(tester, 'club-event-not-going');
    expect(reminders.events.last, isEmpty);
  });

  testWidgets('a tournament starts the club competition with those going', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 2400);
    addTearDown(tester.view.reset);
    final (club, id) = _club();
    final ev = club.seedEvent(
      id,
      ClubEventDraft(
        kind: ClubEventKind.tournament,
        title: 'Кубок',
        startsAt: DateTime(2026, 12, 20, 10),
      ),
      answers: {'u2': true, 'u3': false},
    );
    final app = await pumpApp(
      tester,
      id: _withId(),
      club: club,
      location: '/training/club/$id/event/$ev',
      overrides: [clockProvider.overrideWithValue(() => _now)],
    );
    await tester.pumpAndSettle();
    await _tapKey(tester, 'club-event-comp');
    expect(app.location, '/training/club/$id/comp?event=$ev');
    bool ticked(String u) => tester
        .widget<CheckboxListTile>(find.byKey(ValueKey('comp-member-$u')))
        .value!;
    expect([ticked('u1'), ticked('u2'), ticked('u3')], [false, true, false]);
    await _tapKey(tester, 'comp-member-u1');
    expect(ticked('u1'), isTrue);
  });

  testWidgets('a member reads the pinned announcement, cannot add events; '
      'the dot goes after a visit', (tester) async {
    tester.view.physicalSize = const Size(800, 2400);
    addTearDown(tester.view.reset);
    final (club, id) = _club(head: false);
    club
      ..seedPost(id, 'Старое', at: DateTime(2026, 12, 10))
      ..seedPost(id, 'Взносы до пятницы', pinned: true, author: 'Тренер')
      ..seedNews(id, post: DateTime(2026, 12, 14, 9));
    final app = await pumpApp(
      tester,
      id: _withId(),
      club: club,
      location: '/training',
      overrides: [clockProvider.overrideWithValue(() => _now)],
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('training-club-news')), findsOneWidget);

    await _tapKey(tester, 'training-club');
    expect(find.byKey(ValueKey('club-news-$id')), findsOneWidget);
    await _tapKey(tester, 'club-$id');
    expect(app.location, '/training/club/$id');
    expect(find.text('Взносы до пятницы'), findsOneWidget);
    expect(find.text('Закреплено'), findsOneWidget);
    expect(find.byKey(const ValueKey('club-post-add')), findsNothing);
    expect(find.byKey(const ValueKey('club-event-add')), findsNothing);

    app.router.go('/training/club');
    await tester.pumpAndSettle();
    expect(find.byKey(ValueKey('club-news-$id')), findsNothing);
  });

  testWidgets('a coach writes and pins an announcement', (tester) async {
    tester.view.physicalSize = const Size(800, 2400);
    addTearDown(tester.view.reset);
    final club = FakeClubRepository()..clock = (() => _now);
    final id = club.seed(
      name: 'Жебе',
      members: {
        'u0': ('Глава', {ClubRole.head}, MemberStatus.active),
        'u1': ('Я', {ClubRole.coach}, MemberStatus.active),
      },
    );
    await pumpApp(
      tester,
      id: _withId(),
      club: club,
      location: '/training/club/$id',
      overrides: [clockProvider.overrideWithValue(() => _now)],
    );
    await tester.pumpAndSettle();
    // A coach writes announcements but does not lead events.
    expect(find.byKey(const ValueKey('club-event-add')), findsNothing);
    await _tapKey(tester, 'club-post-add');
    await tester.enterText(
      find.byKey(const ValueKey('club-post-body')),
      'В субботу сбор в 9:00',
    );
    await _tapKey(tester, 'club-post-pin');
    await _tapKey(tester, 'club-post-save');
    expect(club.calls.last, 'savePost(new, true)');
    expect(find.text('В субботу сбор в 9:00'), findsOneWidget);
    expect(find.text('Закреплено'), findsOneWidget);
  });
}
