import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nysana_club/nysana_club.dart';
import 'package:nysana_id/nysana_id.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../shared/preferences.dart';

/// Clubs on the server. A build without server settings and widget tests
/// override it; unset, every call fails as offline.
final clubRepositoryProvider = Provider<ClubRepository>(
  (ref) => const UnconfiguredClubRepository(),
  name: 'clubRepositoryProvider',
);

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

/// The signed-in user's id, or null for a guest / while restoring.
final _userIdProvider = Provider<String?>(
  (ref) => ref.watch(
    sessionProvider.select(
      (s) => switch (s.value) {
        SignedInSession(:final userId) => userId,
        _ => null,
      },
    ),
  ),
);

/// The clubs of the signed-in person (active and pending).
final myClubsProvider = FutureProvider.autoDispose<List<ClubSummary>>((ref) {
  if (ref.watch(_userIdProvider) == null) return const [];
  return ref.watch(clubRepositoryProvider).myClubs();
}, name: 'myClubsProvider');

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
