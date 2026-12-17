import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nysana/features/training/club/club_schedule_section.dart';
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
  final replaced = <List<ReminderNotice>>[];
  var asked = 0;
  final tapped = StreamController<String>.broadcast();

  List<ReminderNotice> get last => replaced.last;

  @override
  Future<void> replace({
    required int first,
    required int last,
    required List<ReminderNotice> notices,
    required ({String id, String name}) channel,
  }) async {
    // The weekly summary has its own id; only club reminders here.
    if (first != reminderIdBase) return;
    replaced.add(notices);
  }

  @override
  Future<bool> requestPermission() async {
    asked++;
    return true;
  }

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
  final club = FakeClubRepository();
  final id = club.seed(
    name: 'Жебе',
    members: {
      if (!head) 'u0': ('Тренер', {ClubRole.head}, MemberStatus.active),
      'u1': (
        'Я',
        head ? {ClubRole.head, ClubRole.leader} : <ClubRole>{},
        MemberStatus.active,
      ),
    },
  );
  return (club, id);
}

void main() {
  test('a typed time becomes HH:MM', () {
    expect(parseClubTime('19:00'), '19:00');
    expect(parseClubTime(' 7.30 '), '07:30');
    expect(parseClubTime('24:00'), isNull);
    expect(parseClubTime('19'), isNull);
  });

  testWidgets('the head adds a training and cancels one day', (tester) async {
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
    expect(find.byKey(const ValueKey('club-schedule-empty')), findsOneWidget);

    await _tapKey(tester, 'club-schedule-add');
    // Nothing picked: the form says what is missing.
    await _tapKey(tester, 'club-schedule-save');
    expect(find.byKey(const ValueKey('club-schedule-invalid')), findsOneWidget);
    await _tapKey(tester, 'club-schedule-day-2');
    await _tapKey(tester, 'club-schedule-day-4');
    await tester.enterText(
      find.byKey(const ValueKey('club-schedule-time')),
      '19.00',
    );
    await tester.enterText(
      find.byKey(const ValueKey('club-schedule-place')),
      'Манеж',
    );
    await tester.pumpAndSettle();
    await _tapKey(tester, 'club-schedule-save');
    expect(club.calls.last, 'saveSchedule(new, [2, 4], 19:00)');
    expect(find.textContaining('19:00'), findsWidgets);
    expect(find.text('Манеж'), findsOneWidget);

    // Tue 15 and Thu 17 are next; cancelling the 15th.
    await _tapKey(tester, 'club-session-toggle-sch1-12-15');
    expect(club.calls.last, 'skipDay(sch1, 12-15, true)');
    expect(find.text('отменена'), findsOneWidget);

    // The reminders follow: Thu 17, Tue 22, Thu 24, an hour before.
    expect(
      [for (final n in reminders.last) n.fireAt],
      [
        DateTime(2026, 12, 17, 18),
        DateTime(2026, 12, 22, 18),
        DateTime(2026, 12, 24, 18),
      ],
    );
    expect(reminders.last.first.title, 'Тренировка клуба · Жебе');
    expect(reminders.last.first.body, 'Сегодня в 19:00 · Манеж');
    expect(reminders.last.first.payload, '/training/club/$id');
    expect(reminders.asked, 1);
  });

  testWidgets('a plain member sees the schedule but cannot change it', (
    tester,
  ) async {
    final (club, id) = _club(head: false);
    club.seedSchedule(
      ClubTraining(
        id: 's1',
        clubId: id,
        weekdays: const {2},
        hour: 19,
        minute: 0,
        note: 'Жамбы 30 м',
      ),
    );
    await pumpApp(
      tester,
      id: _withId(),
      club: club,
      location: '/training/club/$id',
      overrides: [clockProvider.overrideWithValue(() => _now)],
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('club-schedule-s1')), findsOneWidget);
    expect(find.text('Жамбы 30 м'), findsOneWidget);
    expect(find.byKey(const ValueKey('club-schedule-add')), findsNothing);
    expect(
      find.byKey(const ValueKey('club-session-toggle-s1-12-15')),
      findsNothing,
    );
  });

  testWidgets('reminders are set at launch, turned off in Profile, and a tap '
      'opens the club', (tester) async {
    final (club, id) = _club(head: false);
    club.seedSchedule(
      ClubTraining(
        id: 's1',
        clubId: id,
        weekdays: const {1},
        hour: 10,
        minute: 30,
      ),
    );
    final reminders = _Reminders();
    final app = await pumpApp(
      tester,
      id: _withId(),
      club: club,
      overrides: [
        clockProvider.overrideWithValue(() => _now),
        reminderSchedulerProvider.overrideWithValue(reminders),
      ],
    );
    await tester.pumpAndSettle();
    // Today 10:30 is too close (10:00 now, reminder at 9:30): Mon 21 only.
    expect(
      [for (final n in reminders.last) n.fireAt],
      [DateTime(2026, 12, 21, 9, 30)],
    );

    await tester.tap(tab('Профиль'));
    await tester.pumpAndSettle();
    await _tapKey(tester, 'settings-club-reminders');
    expect(reminders.last, isEmpty);
    expect(app.prefs.getBool(ClubRemindersEnabled.storageKey), isFalse);

    reminders.tapped.add('/training/club/$id');
    await tester.pumpAndSettle();
    expect(app.location, '/training/club/$id');
  });

  testWidgets('offline, the saved schedule still plans reminders', (
    tester,
  ) async {
    final (club, id) = _club(head: false);
    club.seedSchedule(
      ClubTraining(
        id: 's1',
        clubId: id,
        weekdays: const {3},
        hour: 19,
        minute: 0,
      ),
    );
    await pumpApp(
      tester,
      id: _withId(),
      club: club,
      overrides: [clockProvider.overrideWithValue(() => _now)],
    );
    await tester.pumpAndSettle();

    club.offline = true;
    final reminders = _Reminders();
    await pumpApp(
      tester,
      id: _withId(),
      club: club,
      relaunch: true,
      overrides: [
        clockProvider.overrideWithValue(() => _now),
        reminderSchedulerProvider.overrideWithValue(reminders),
      ],
    );
    await tester.pumpAndSettle();
    expect(reminders.last.length, 2);
  });
}
