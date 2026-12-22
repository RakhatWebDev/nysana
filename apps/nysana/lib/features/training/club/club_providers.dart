import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nysana_club/nysana_club.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../shared/club_calendar.dart';
import '../../../shared/preferences.dart';

export '../../../shared/club_calendar.dart'
    show clubRepositoryProvider, myClubsProvider;

final class _Prefs implements KeyValue {
  _Prefs(this._prefs);
  final SharedPreferences _prefs;
  @override
  String? get(String key) => _prefs.getString(key);
  @override
  Future<void> set(String key, String value) => _prefs.setString(key, value);
}

/// The last roster seen per club, for club competitions offline.
final rosterCacheProvider = Provider<RosterCache>(
  (ref) => RosterCache(_Prefs(ref.watch(sharedPreferencesProvider))),
  name: 'rosterCacheProvider',
);

/// A club's roster: from the server (and then saved), or the saved one
/// with [offline] set when the server cannot be reached.
typedef Roster = ({List<ClubMember> members, bool offline});

final clubRosterProvider = FutureProvider.autoDispose.family<Roster, String>((
  ref,
  clubId,
) async {
  final cache = ref.watch(rosterCacheProvider);
  try {
    final members = await ref.watch(clubRepositoryProvider).roster(clubId);
    await cache.save(clubId, members);
    return (members: members, offline: false);
  } on ClubError catch (e) {
    final saved = e == ClubError.network ? cache.load(clubId) : null;
    if (saved == null) rethrow;
    return (members: saved, offline: true);
  }
}, name: 'clubRosterProvider');

/// People the head declined or removed: the head can bring them back.
final clubRemovedProvider = FutureProvider.autoDispose
    .family<List<ClubMember>, String>(
      (ref, clubId) => ref.watch(clubRepositoryProvider).removed(clubId),
      name: 'clubRemovedProvider',
    );

/// Finished competitions of a club, newest first (every member sees them).
final clubCompetitionsProvider = FutureProvider.autoDispose
    .family<List<ClubCompetitionSummary>, String>(
      (ref, clubId) => ref.watch(clubRepositoryProvider).competitions(clubId),
      name: 'clubCompetitionsProvider',
    );

/// One finished competition: table, bracket, places.
final clubCompetitionProvider = FutureProvider.autoDispose
    .family<ClubCompetition, String>(
      (ref, compId) => ref.watch(clubRepositoryProvider).competition(compId),
      name: 'clubCompetitionProvider',
    );

/// A club's recurring trainings: from the server, or (offline) the saved
/// rows of this club from the person's schedules.
final clubScheduleProvider = FutureProvider.autoDispose
    .family<List<ClubTraining>, String>((ref, clubId) async {
      try {
        return await ref.watch(clubRepositoryProvider).schedule(clubId);
      } on ClubError catch (e) {
        final saved = e == ClubError.network
            ? ref.read(scheduleCacheProvider).load()
            : null;
        if (saved == null) rethrow;
        return [
          for (final t in saved)
            if (t.clubId == clubId) t,
        ];
      }
    }, name: 'clubScheduleProvider');

/// A club's events from 30 days ago: from the server, or (offline) the
/// saved upcoming events of this club.
final clubEventsProvider = FutureProvider.autoDispose
    .family<List<ClubEvent>, String>((ref, clubId) async {
      try {
        return await ref.watch(clubRepositoryProvider).events(clubId);
      } on ClubError catch (e) {
        final saved = e == ClubError.network
            ? ref.read(eventCacheProvider).load()
            : null;
        if (saved == null) rethrow;
        return [
          for (final x in saved)
            if (x.clubId == clubId) x,
        ];
      }
    }, name: 'clubEventsProvider');

/// A club's announcements, the pinned one first.
final clubPostsProvider = FutureProvider.autoDispose
    .family<List<ClubPost>, String>(
      (ref, clubId) => ref.watch(clubRepositoryProvider).posts(clubId),
      name: 'clubPostsProvider',
    );

/// Who answered «Иду / Не иду» to an event.
final eventPeopleProvider = FutureProvider.autoDispose
    .family<List<EventPerson>, String>(
      (ref, eventId) => ref.watch(clubRepositoryProvider).eventPeople(eventId),
      name: 'eventPeopleProvider',
    );
