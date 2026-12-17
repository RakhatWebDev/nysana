import 'package:flutter_test/flutter_test.dart';
import 'package:nysana_club/nysana_club.dart';

ClubTraining training({
  String id = 's1',
  String club = 'c1',
  Set<int> weekdays = const {DateTime.tuesday, DateTime.thursday},
  int hour = 19,
  int minute = 0,
  Set<DateTime> skips = const {},
}) => ClubTraining(
  id: id,
  clubId: club,
  clubName: 'Жебе',
  weekdays: weekdays,
  hour: hour,
  minute: minute,
  skips: skips,
);

final class _Mem implements KeyValue {
  final Map<String, String> m = {};
  @override
  String? get(String key) => m[key];
  @override
  Future<void> set(String key, String value) async => m[key] = value;
}

void main() {
  // Monday 2026-12-14, 10:00.
  final monday = DateTime(2026, 12, 14, 10);

  test('reads a row of my_club_schedules', () {
    final t = ClubTraining.fromJson({
      'id': 's1',
      'club_id': 'c1',
      'club_name': 'Жебе',
      'weekdays': [2, 4],
      'start_time': '19:30',
      'place': 'Манеж',
      'note': 'Жамбы 30 м',
      'skips': ['2026-12-15'],
    });
    expect(t.weekdays, {2, 4});
    expect((t.hour, t.minute, t.time), (19, 30, '19:30'));
    expect(t.skips, {DateTime(2026, 12, 15)});
    expect(ClubTraining.fromJson(t.toJson()).toJson(), t.toJson());
  });

  test('sessions for two weeks, Tue and Thu, in order', () {
    final s = upcomingSessions([training()], monday);
    expect(s.length, 4);
    expect(s.first.start, DateTime(2026, 12, 15, 19));
    expect(s.last.start, DateTime(2026, 12, 24, 19));
  });

  test('a session already started today is not upcoming', () {
    final tuesdayEvening = DateTime(2026, 12, 15, 19, 5);
    expect(
      upcomingSessions([training()], tuesdayEvening).first.start,
      DateTime(2026, 12, 17, 19),
    );
  });

  test('a cancelled day stays in the list but is not the next one', () {
    final t = training(skips: {DateTime(2026, 12, 15)});
    final s = upcomingSessions([t], monday);
    expect(s.first.cancelled, isTrue);
    expect(nextSession([t], monday)!.start, DateTime(2026, 12, 17, 19));
  });

  test('reminders an hour before, none for cancelled or past ones', () {
    final t = training(skips: {DateTime(2026, 12, 17)});
    // Tuesday 18:30: today's reminder time (18:00) has passed.
    final r = planReminders([t], DateTime(2026, 12, 15, 18, 30));
    expect(
      [for (final x in r) x.fireAt],
      [DateTime(2026, 12, 22, 18), DateTime(2026, 12, 24, 18)],
    );
    expect([for (final x in r) x.id], [reminderIdBase, reminderIdBase + 1]);
  });

  test('two rows of one club at the same time give one reminder', () {
    final r = planReminders([
      training(id: 'a', weekdays: {DateTime.tuesday}),
      training(id: 'b', weekdays: {DateTime.tuesday}),
    ], monday);
    expect(r.length, 2);
  });

  test('never more than maxReminders', () {
    final many = [
      for (var h = 6; h < 22; h++)
        training(id: 'h$h', hour: h, weekdays: {1, 2, 3, 4, 5, 6, 7}),
    ];
    expect(planReminders(many, monday).length, maxReminders);
  });

  test('the cache keeps the last answer', () async {
    final cache = ScheduleCache(_Mem());
    expect(cache.load(), isNull);
    await cache.save([training()]);
    expect(cache.load()!.single.clubName, 'Жебе');
  });

  test('the server codes map to errors', () {
    expect(ClubError.ofCode('club_not_lead'), ClubError.notLead);
  });

  test('saveSchedule sends sorted weekdays and HH:MM', () async {
    Map<String, Object?>? sent;
    final repo = ClubRpcRepository((fn, p) async {
      sent = {'fn': fn, ...p};
      return 'id1';
    });
    expect(
      await repo.saveSchedule('c1', weekdays: {4, 2}, time: '19:00'),
      'id1',
    );
    expect(sent!['fn'], 'club_schedule_save');
    expect(sent!['p_weekdays'], [2, 4]);
    await repo.skipDay('c1', 's1', DateTime(2026, 1, 6), skip: true);
    expect(sent!['p_day'], '2026-01-06');
  });
}
