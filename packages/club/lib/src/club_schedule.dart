import 'dart:convert';

import 'roster_cache.dart' show KeyValue;

/// One recurring club training (`club_schedule`): weekdays, a wall-clock
/// time the phone reads in its own zone, a place and a short note.
final class ClubTraining {
  const ClubTraining({
    required this.id,
    required this.clubId,
    required this.weekdays,
    required this.hour,
    required this.minute,
    this.clubName,
    this.place = '',
    this.note = '',
    this.skips = const {},
  });

  factory ClubTraining.fromJson(Map<String, Object?> j) {
    final time = (j['start_time']! as String).split(':');
    return ClubTraining(
      id: j['id']! as String,
      clubId: j['club_id']! as String,
      clubName: j['club_name'] as String?,
      weekdays: {
        for (final d in (j['weekdays'] as List<Object?>? ?? const []))
          (d! as num).toInt(),
      },
      hour: int.parse(time[0]),
      minute: int.parse(time[1]),
      place: j['place'] as String? ?? '',
      note: j['note'] as String? ?? '',
      skips: {
        for (final s in (j['skips'] as List<Object?>? ?? const []))
          dayOf(DateTime.parse(s! as String)),
      },
    );
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'club_id': clubId,
    'club_name': clubName,
    'weekdays': [...weekdays.toList()..sort()],
    'start_time': time,
    'place': place,
    'note': note,
    'skips': [
      for (final d in skips.toList()..sort())
        '${d.year.toString().padLeft(4, '0')}-'
            '${d.month.toString().padLeft(2, '0')}-'
            '${d.day.toString().padLeft(2, '0')}',
    ],
  };

  final String id;
  final String clubId;

  /// Only in [ClubRepository.mySchedules] rows.
  final String? clubName;

  /// ISO weekdays, as [DateTime.weekday]: 1 = Monday … 7 = Sunday.
  final Set<int> weekdays;
  final int hour;
  final int minute;
  final String place;
  final String note;

  /// Cancelled days (local dates at midnight).
  final Set<DateTime> skips;

  /// `HH:MM`.
  String get time =>
      '${hour.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')}';
}

/// The local date of [t] at midnight.
DateTime dayOf(DateTime t) => DateTime(t.year, t.month, t.day);

/// One occurrence of a [ClubTraining] on a day.
final class ClubSession {
  const ClubSession(this.training, this.start, {required this.cancelled});

  final ClubTraining training;

  /// Local start time.
  final DateTime start;

  /// The leader cancelled this day.
  final bool cancelled;

  DateTime get day => dayOf(start);
}

/// Sessions of [trainings] that have not started by [now], for [days] days
/// from today (today counted), in start order. Cancelled days stay in the
/// list with [ClubSession.cancelled] so the club page can show them.
List<ClubSession> upcomingSessions(
  Iterable<ClubTraining> trainings,
  DateTime now, {
  int days = 14,
}) {
  final today = dayOf(now);
  final out = <ClubSession>[];
  for (var i = 0; i < days; i++) {
    // Calendar arithmetic, not Duration: a day is not always 24 h.
    final day = DateTime(today.year, today.month, today.day + i);
    for (final t in trainings) {
      if (!t.weekdays.contains(day.weekday)) continue;
      final start = DateTime(day.year, day.month, day.day, t.hour, t.minute);
      if (!start.isAfter(now)) continue;
      out.add(ClubSession(t, start, cancelled: t.skips.contains(day)));
    }
  }
  out.sort((a, b) {
    final c = a.start.compareTo(b.start);
    return c != 0 ? c : a.training.id.compareTo(b.training.id);
  });
  return out;
}

/// The next session that is not cancelled, or `null`.
ClubSession? nextSession(
  Iterable<ClubTraining> trainings,
  DateTime now, {
  int days = 14,
}) {
  for (final s in upcomingSessions(trainings, now, days: days)) {
    if (!s.cancelled) return s;
  }
  return null;
}

/// A reminder the phone shows [lead] before a session.
final class PlannedReminder {
  const PlannedReminder({
    required this.id,
    required this.fireAt,
    required this.session,
  });

  /// The notification id: [reminderIdBase] + its place in the plan.
  final int id;
  final DateTime fireAt;
  final ClubSession session;
}

/// Notification ids of club reminders: [reminderIdBase] up to
/// [reminderIdBase] + [maxReminders]. Other features keep out of this range.
const reminderIdBase = 41000;

/// At most this many reminders are set at once (Android keeps a limited
/// number of alarms per app; iOS keeps 64 for the whole app).
const maxReminders = 60;

/// Reminders for the sessions of [trainings] in the next [days] days:
/// [lead] before each one that is not cancelled and whose reminder time is
/// still ahead of [now]. Two rows of one club at the same time give one
/// reminder.
List<PlannedReminder> planReminders(
  Iterable<ClubTraining> trainings,
  DateTime now, {
  Duration lead = const Duration(hours: 1),
  int days = 14,
}) {
  final seen = <String>{};
  final out = <PlannedReminder>[];
  for (final s in upcomingSessions(trainings, now, days: days)) {
    if (s.cancelled) continue;
    final fireAt = s.start.subtract(lead);
    if (!fireAt.isAfter(now)) continue;
    if (!seen.add('${s.training.clubId} ${s.start.toIso8601String()}')) {
      continue;
    }
    if (out.length == maxReminders) break;
    out.add(
      PlannedReminder(
        id: reminderIdBase + out.length,
        fireAt: fireAt,
        session: s,
      ),
    );
  }
  return out;
}

/// The last `my_club_schedules` answer, so the next training shows and
/// reminders can be re-planned without the internet.
final class ScheduleCache {
  ScheduleCache(this._store);

  final KeyValue _store;

  static const _key = 'nysana.club.schedules';

  Future<void> save(List<ClubTraining> trainings) =>
      _store.set(_key, jsonEncode([for (final t in trainings) t.toJson()]));

  /// `null` if nothing was saved or it cannot be read.
  List<ClubTraining>? load() {
    final raw = _store.get(_key);
    if (raw == null) return null;
    try {
      return [
        for (final x in jsonDecode(raw) as List<Object?>)
          ClubTraining.fromJson((x! as Map).cast<String, Object?>()),
      ];
    } on Object {
      return null;
    }
  }
}
