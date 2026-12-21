import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nysana/l10n/generated/nysana_app_localizations_ru.dart';
import 'package:nysana/shared/club_calendar.dart';
import 'package:nysana/shared/local_reminders.dart';
import 'package:nysana/shared/weekly_summary.dart';
import 'package:nysana_club/nysana_club.dart';
import 'package:nysana_club/testing.dart';
import 'package:nysana_competitions/nysana_competitions.dart';
import 'package:nysana_competitions/testing.dart';
import 'package:nysana_id/nysana_id.dart';
import 'package:nysana_id/testing.dart';
import 'package:nysana_sync/nysana_sync.dart';

import '../../support/app_harness.dart';

const _profile = Profile(
  personId: 'p1',
  nysanaNo: 10001,
  names: PersonNames(
    base: NameForm(familyName: 'Ахметов', givenName: 'Ерлан'),
  ),
);

FakeIdRepository _withProfile() => FakeIdRepository(
  const SignedInSession(userId: 'u1', profile: ProfileLoaded(_profile)),
);

final class _Offline implements TrainingTransport {
  @override
  Future<Map<String, Object?>> pull(String ownerId, int after, int limit) =>
      throw const TransportUnavailable('offline');

  @override
  Future<Map<String, Object?>> push(
    String ownerId,
    Map<String, List<Map<String, Object?>>> changes,
  ) => throw const TransportUnavailable('offline');
}

/// Thursday 17 December 2026, 15:00: the week started on the 14th.
final _now = DateTime(2026, 12, 17, 15);

BeatenRecord _beaten({
  BeatenRecordScope scope = BeatenRecordScope.club,
  int total = 22,
  int by = 23,
  DateTime? at,
}) => BeatenRecord(
  scope: scope,
  clubId: scope == BeatenRecordScope.club ? 'c1' : null,
  clubName: scope == BeatenRecordScope.club ? 'Алтын жебе' : null,
  categoryKey: 'jamby',
  categoryName: LocalizedText.fromJson(const {'ru': 'Жамбы', 'kk': 'Жамбы'}),
  sex: RecordSex.m,
  total: total,
  beatenBy: by,
  max: 25,
  beatenAt: at ?? DateTime(2026, 12, 16, 18),
);

/// This week: Жамбы 30 m, 6 ends of 5, 18 hits (60 %), on Tuesday.
/// Last week: Жамбы, 6 ends, 15 hits (50 %), on Thursday the 10th.
Future<MemoryTrainingStore> _seed() async {
  final store = MemoryTrainingStore();
  final clock = ManualClock(DateTime(2026, 12, 10, 19));
  final diary = TrainingDiary(
    ownerId: 'u1',
    store: store,
    channel: TrainingChannel(
      ownerId: 'u1',
      store: store,
      transport: _Offline(),
      clock: clock,
    ),
    autoSync: false,
    clock: clock,
  );
  Future<void> training(List<int> hits) async {
    final id = await diary.startSession(first: BlockSetup.forTarget('jamby'));
    final block = (await diary.session(id))!.current!.id;
    for (final h in hits) {
      await diary.addEnd(block, hits: h);
    }
    await diary.finish(id);
  }

  await training([2, 3, 2, 3, 2, 3]);
  clock.time = DateTime(2026, 12, 15, 19);
  await training([3, 3, 3, 3, 3, 3]);
  await diary.close();
  return store;
}

final class _Reminders implements ReminderScheduler {
  final weekly = <List<ReminderNotice>>[];

  @override
  Future<void> replace({
    required int first,
    required int last,
    required List<ReminderNotice> notices,
    required ({String id, String name}) channel,
  }) async {
    if (first == weeklySummaryId) weekly.add(notices);
  }

  @override
  Future<bool> requestPermission() async => true;

  @override
  Stream<String> get taps => const Stream.empty();

  @override
  Future<String?> launchPayload() async => null;
}

Future<void> _tapKey(WidgetTester tester, String key) async {
  final f = find.byKey(ValueKey(key));
  await tester.ensureVisible(f.last);
  await tester.tap(f.last);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('a guest opens the public Live Arena from home', (tester) async {
    final app = await pumpApp(tester, id: FakeIdRepository());
    await tester.pumpAndSettle();
    await _tapKey(tester, 'home-live-arena');
    expect(app.location, '/arena');
    expect(find.text('Live Arena'), findsOneWidget);
    app.router.pop();
    await tester.pumpAndSettle();
    expect(app.location, '/');
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('a new archer: first training and joining a club', (
    tester,
  ) async {
    final app = await pumpApp(
      tester,
      id: _withProfile(),
      overrides: [clockProvider.overrideWithValue(() => _now)],
    );
    await tester.pumpAndSettle();
    expect(find.text('Сәлем, Ерлан!'), findsOneWidget);
    expect(find.byKey(const ValueKey('home-first-training')), findsOneWidget);
    expect(find.byKey(const ValueKey('home-join-club')), findsOneWidget);
    expect(find.byKey(const ValueKey('home-week')), findsNothing);
    expect(find.byKey(const ValueKey('home-board')), findsNothing);

    // «Записать первую тренировку» opens the start sheet in Training.
    await _tapKey(tester, 'home-first-training');
    expect(app.location, '/training');
    expect(find.byType(BottomSheet), findsOneWidget);
  });

  testWidgets('signed in without a profile: «Найди себя» first', (
    tester,
  ) async {
    final app = await pumpApp(
      tester,
      id: FakeIdRepository(
        const SignedInSession(userId: 'u1', profile: ProfileNone()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('home-find-self')), findsOneWidget);
    await _tapKey(tester, 'home-find-self');
    expect(app.location, '/me/find');
  });

  testWidgets('an archer with history: the week, start, repeat, board', (
    tester,
  ) async {
    final store = (await tester.runAsync(_seed))!;
    final club = FakeClubRepository();
    final clubId = club.seed(
      name: 'Алтын жебе',
      members: {'u1': ('Я', <ClubRole>{}, MemberStatus.active)},
    );
    // Thursdays at 19:00.
    club.seedSchedule(
      ClubTraining(
        id: 'sch1',
        clubId: clubId,
        weekdays: const {4},
        hour: 19,
        minute: 0,
        place: 'Манеж',
      ),
    );
    final reminders = _Reminders();
    final app = await pumpApp(
      tester,
      id: _withProfile(),
      training: store,
      club: club,
      overrides: [
        clockProvider.overrideWithValue(() => _now),
        reminderSchedulerProvider.overrideWithValue(reminders),
      ],
    );
    await tester.pumpAndSettle();

    expect(
      find.text('Сегодня 19:00 · тренировка клуба «Алтын жебе»'),
      findsOneWidget,
    );
    expect(find.text('Эта неделя'), findsOneWidget);
    expect(find.text('30 стрел'), findsOneWidget);
    expect(find.text('на прошлой 30 стрел'), findsOneWidget);
    expect(find.text('Жамбы · 30 м'), findsOneWidget);
    expect(find.text('60%'), findsOneWidget);
    final meter = find.descendant(
      of: find.byKey(const ValueKey('home-week-hit-rate')),
      matching: find.byType(LinearProgressIndicator),
    );
    expect(
      tester.widget<LinearProgressIndicator>(meter).value,
      closeTo(.6, .001),
    );
    expect(
      tester.getTopLeft(find.byKey(const ValueKey('home-week'))).dy,
      lessThan(
        tester.getTopLeft(find.byKey(const ValueKey('home-next-club'))).dy,
      ),
    );
    expect(find.text('+10 п.п.'), findsOneWidget);
    expect(find.text('к прошлой неделе'), findsOneWidget);
    expect(find.byKey(const ValueKey('home-start')), findsOneWidget);
    expect(find.byKey(const ValueKey('home-repeat')), findsOneWidget);
    expect(find.byKey(const ValueKey('home-join-club')), findsNothing);

    // Monday 21st, 9:00: the summary of this week.
    final notice = reminders.weekly.last.single;
    expect(notice.fireAt, DateTime(2026, 12, 21, 9));
    expect(notice.body, 'За прошлую неделю 30 стрел, Жамбы · 30 м 60% (+10)');
    expect(notice.payload, '/training/progress');

    // One club: «Общая доска» opens a new board there.
    await _tapKey(tester, 'home-board');
    expect(app.location, '/training/club/$clubId/board');

    // The week opens «Мой прогресс».
    await tester.tap(tab('Главная'));
    await tester.pumpAndSettle();
    await _tapKey(tester, 'home-week');
    expect(app.location, '/training/progress');

    // «Повторить прошлую» starts the last training right away.
    await tester.tap(tab('Главная'));
    await tester.pumpAndSettle();
    await _tapKey(tester, 'home-repeat');
    expect(app.location, startsWith('/training/s/'));

    // A training going on: «Продолжить» instead of the start buttons.
    await tester.tap(tab('Главная'));
    await tester.pumpAndSettle();
    expect(find.text('Продолжить'), findsOneWidget);
    expect(find.byKey(const ValueKey('home-start')), findsNothing);
  });

  testWidgets('the weekly summary is off with the switch', (tester) async {
    final store = (await tester.runAsync(_seed))!;
    final reminders = _Reminders();
    await pumpApp(
      tester,
      id: _withProfile(),
      training: store,
      saved: {WeeklySummaryEnabled.storageKey: false},
      overrides: [
        clockProvider.overrideWithValue(() => _now),
        reminderSchedulerProvider.overrideWithValue(reminders),
      ],
    );
    await tester.pumpAndSettle();
    expect(reminders.weekly.last, isEmpty);
  });

  testWidgets('a beaten record: on the week card and in the notice', (
    tester,
  ) async {
    final store = (await tester.runAsync(_seed))!;
    final reminders = _Reminders();
    await pumpApp(
      tester,
      id: _withProfile(),
      training: store,
      competitions: FakeCompetitionsRepository(
        beaten: [
          _beaten(),
          // Last week: not this week's news.
          _beaten(total: 20, by: 21, at: DateTime(2026, 12, 10)),
        ],
      ),
      overrides: [
        clockProvider.overrideWithValue(() => _now),
        reminderSchedulerProvider.overrideWithValue(reminders),
      ],
    );
    await tester.pumpAndSettle();

    expect(
      find.text('Твой рекорд клуба «Алтын жебе» побит: Жамбы 22 → 23'),
      findsOneWidget,
    );
    expect(
      reminders.weekly.last.single.body,
      'За прошлую неделю 30 стрел, Жамбы · 30 м 60% (+10). '
      'Твой рекорд клуба «Алтын жебе» побит: Жамбы 22 → 23',
    );
  });

  test('a beaten record alone still makes a notice', () {
    final l10n = NysanaAppLocalizationsRu();
    final notice = weeklySummaryNotice(
      l10n,
      const [],
      DateTime(2026, 12, 21, 9),
      beaten: [
        _beaten(scope: BeatenRecordScope.country, total: 59, by: 60),
        _beaten(),
      ],
    );
    expect(notice?.body, 'Твой рекорд Казахстана побит: Жамбы 59 → 60 (+1)');
  });

  test('the week window is Monday to Monday', () {
    final w = weekWindow(DateTime(2026, 12, 20, 23, 59));
    expect(w.from, DateTime(2026, 12, 14));
    expect(w.to, DateTime(2026, 12, 21));
  });

  test('no notice for a week without arrows', () {
    final l10n = NysanaAppLocalizationsRu();
    expect(
      weeklySummaryNotice(l10n, const [], DateTime(2026, 12, 21, 9)),
      isNull,
    );
  });
}
