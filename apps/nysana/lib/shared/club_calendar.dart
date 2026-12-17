// The club calendar shared by sections: the club repository, the
// recurring trainings of the person's clubs (kept on the phone for
// offline use), the next club item for the home screen, and the reminder
// switch. Lives in lib/shared because Training (club page), Home (next
// training) and Profile (the switch) all read it.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nysana_club/nysana_club.dart';
import 'package:nysana_id/nysana_id.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'preferences.dart';

/// Clubs on the server. A build without server settings and widget tests
/// override it; unset, every call fails as offline.
final clubRepositoryProvider = Provider<ClubRepository>(
  (ref) => const UnconfiguredClubRepository(),
  name: 'clubRepositoryProvider',
);

/// What time it is: tests fix it.
final clockProvider = Provider<DateTime Function()>(
  (ref) => DateTime.now,
  name: 'clockProvider',
);

final class _Prefs implements KeyValue {
  _Prefs(this._prefs);
  final SharedPreferences _prefs;
  @override
  String? get(String key) => _prefs.getString(key);
  @override
  Future<void> set(String key, String value) => _prefs.setString(key, value);
}

/// The last `my_club_schedules` answer on this phone.
final scheduleCacheProvider = Provider<ScheduleCache>(
  (ref) => ScheduleCache(_Prefs(ref.watch(sharedPreferencesProvider))),
  name: 'scheduleCacheProvider',
);

final _signedInUserProvider = Provider<String?>(
  (ref) => ref.watch(
    sessionProvider.select(
      (s) => switch (s.value) {
        SignedInSession(:final userId) => userId,
        _ => null,
      },
    ),
  ),
  name: '_signedInUserProvider',
);

/// The clubs of the signed-in person (active and pending).
final myClubsProvider = FutureProvider.autoDispose<List<ClubSummary>>((ref) {
  if (ref.watch(_signedInUserProvider) == null) return const [];
  return ref.watch(clubRepositoryProvider).myClubs();
}, name: 'myClubsProvider');

/// The recurring trainings of every club the person is an active member
/// of: from the server (and then saved), or the saved ones with [offline]
/// set when the server cannot be reached. Empty for a guest.
typedef ClubSchedules = ({List<ClubTraining> trainings, bool offline});

final myClubSchedulesProvider = FutureProvider.autoDispose<ClubSchedules>((
  ref,
) async {
  if (ref.watch(_signedInUserProvider) == null) {
    return (trainings: const <ClubTraining>[], offline: false);
  }
  final cache = ref.watch(scheduleCacheProvider);
  try {
    final trainings = await ref.watch(clubRepositoryProvider).mySchedules();
    await cache.save(trainings);
    return (trainings: trainings, offline: false);
  } on ClubError catch (e) {
    final saved = e == ClubError.network ? cache.load() : null;
    if (saved == null) rethrow;
    return (trainings: saved, offline: true);
  }
}, name: 'myClubSchedulesProvider');

/// The last `my_club_events` answer on this phone.
final eventCacheProvider = Provider<EventCache>(
  (ref) => EventCache(_Prefs(ref.watch(sharedPreferencesProvider))),
  name: 'eventCacheProvider',
);

/// Ticks of event packing lists, on this phone only.
final packingTicksProvider = Provider<PackingTicks>(
  (ref) => PackingTicks(_Prefs(ref.watch(sharedPreferencesProvider))),
  name: 'packingTicksProvider',
);

/// When the person last opened each club page.
final clubSeenProvider = Provider<ClubSeen>(
  (ref) => ClubSeen(_Prefs(ref.watch(sharedPreferencesProvider))),
  name: 'clubSeenProvider',
);

/// One-off events of every club the person is an active member of that
/// are not over: from the server (and then saved), or the saved ones with
/// [offline] set. Empty for a guest.
typedef ClubEvents = ({List<ClubEvent> events, bool offline});

final myClubEventsProvider = FutureProvider.autoDispose<ClubEvents>((
  ref,
) async {
  if (ref.watch(_signedInUserProvider) == null) {
    return (events: const <ClubEvent>[], offline: false);
  }
  final cache = ref.watch(eventCacheProvider);
  try {
    final events = await ref.watch(clubRepositoryProvider).myEvents();
    await cache.save(events);
    return (events: events, offline: false);
  } on ClubError catch (e) {
    final saved = e == ClubError.network ? cache.load() : null;
    if (saved == null) rethrow;
    return (events: saved, offline: true);
  }
}, name: 'myClubEventsProvider');

/// Ids of the clubs with an announcement or event newer than the last
/// visit of their page: the dot on «Мой клуб». Empty offline.
final clubsWithNewsProvider = FutureProvider.autoDispose<Set<String>>((
  ref,
) async {
  if (ref.watch(_signedInUserProvider) == null) return const {};
  final seen = ref.watch(clubSeenProvider);
  try {
    final news = await ref.watch(clubRepositoryProvider).news();
    return {
      for (final n in news)
        if (hasNews(n, seen.load(n.clubId))) n.clubId,
    };
  } on ClubError {
    return const {};
  }
}, name: 'clubsWithNewsProvider');

/// What a club calendar item is: a recurring training or a one-off event.
enum ClubItemKind { training, event }

/// One upcoming item of a club calendar.
final class UpcomingClubItem {
  const UpcomingClubItem({
    required this.kind,
    required this.clubId,
    required this.clubName,
    required this.start,
    this.place = '',
    this.note = '',
    this.cancelled = false,
    this.title = '',
    this.eventId,
  });

  factory UpcomingClubItem.ofSession(ClubSession s) => UpcomingClubItem(
    kind: ClubItemKind.training,
    clubId: s.training.clubId,
    clubName: s.training.clubName ?? '',
    start: s.start,
    place: s.training.place,
    note: s.training.note,
    cancelled: s.cancelled,
  );

  factory UpcomingClubItem.ofEvent(ClubEvent e) => UpcomingClubItem(
    kind: ClubItemKind.event,
    clubId: e.clubId,
    clubName: e.clubName ?? '',
    start: e.startsAt,
    place: e.place,
    cancelled: e.cancelled,
    title: e.title,
    eventId: e.id,
  );

  final ClubItemKind kind;
  final String clubId;
  final String clubName;
  final DateTime start;
  final String place;
  final String note;
  final bool cancelled;

  /// An event's title; empty for a training.
  final String title;
  final String? eventId;

  /// Where a tap goes: the event page or the club page.
  String get path => eventId == null
      ? '/training/club/$clubId'
      : '/training/club/$clubId/event/$eventId';
}

/// The person's club items (trainings and events) in the next two weeks,
/// in start order, cancelled ones included. Empty while loading or on an error.
final upcomingClubItemsProvider = Provider.autoDispose<List<UpcomingClubItem>>((
  ref,
) {
  final schedules = ref.watch(myClubSchedulesProvider).value;
  final events = ref.watch(myClubEventsProvider).value;
  if (schedules == null && events == null) return const [];
  final now = ref.watch(clockProvider)();
  final today = DateTime(now.year, now.month, now.day);
  final until = DateTime(today.year, today.month, today.day + 14);
  return [
    for (final s in upcomingSessions(schedules?.trainings ?? const [], now))
      UpcomingClubItem.ofSession(s),
    for (final e in events?.events ?? const <ClubEvent>[])
      if (e.startsAt.isAfter(now) && e.startsAt.isBefore(until))
        UpcomingClubItem.ofEvent(e),
  ]..sort((a, b) => a.start.compareTo(b.start));
}, name: 'upcomingClubItemsProvider');

/// The next club item that is not cancelled (home screen), or `null`.
final nextClubSessionProvider = Provider.autoDispose<UpcomingClubItem?>((ref) {
  for (final i in ref.watch(upcomingClubItemsProvider)) {
    if (!i.cancelled) return i;
  }
  return null;
}, name: 'nextClubSessionProvider');

/// Whether the phone reminds about club trainings (on by default), under
/// `nysana.reminders.club`.
final clubRemindersEnabledProvider =
    NotifierProvider<ClubRemindersEnabled, bool>(
      ClubRemindersEnabled.new,
      name: 'clubRemindersEnabledProvider',
    );

class ClubRemindersEnabled extends Notifier<bool> {
  static const storageKey = 'nysana.reminders.club';

  @override
  bool build() =>
      ref.watch(sharedPreferencesProvider).getBool(storageKey) ?? true;

  Future<void> select(bool on) async {
    state = on;
    try {
      await ref.read(sharedPreferencesProvider).setBool(storageKey, on);
    } catch (_) {
      // Kept for this session only.
    }
  }
}
