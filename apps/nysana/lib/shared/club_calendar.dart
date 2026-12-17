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

/// What a club calendar item is. Only recurring trainings today; one-off
/// club events join later as another kind.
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

  final ClubItemKind kind;
  final String clubId;
  final String clubName;
  final DateTime start;
  final String place;
  final String note;
  final bool cancelled;
}

/// The person's club items in the next two weeks, in start order,
/// cancelled ones included. Empty while loading or on an error.
final upcomingClubItemsProvider = Provider.autoDispose<List<UpcomingClubItem>>((
  ref,
) {
  final schedules = ref.watch(myClubSchedulesProvider).value;
  if (schedules == null) return const [];
  final now = ref.watch(clockProvider)();
  return [
    for (final s in upcomingSessions(schedules.trainings, now))
      UpcomingClubItem.ofSession(s),
  ];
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
