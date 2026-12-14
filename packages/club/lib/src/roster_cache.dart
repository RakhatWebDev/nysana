import 'dart:convert';

import 'club_models.dart';

/// A string key-value store (SharedPreferences in the app).
abstract interface class KeyValue {
  String? get(String key);
  Future<void> set(String key, String value);
}

/// The last roster seen per club, so a leader can tick participants of a
/// club competition without the internet.
final class RosterCache {
  RosterCache(this._store);

  final KeyValue _store;

  static String _key(String clubId) => 'nysana.club.roster.$clubId';

  Future<void> save(String clubId, List<ClubMember> roster) => _store.set(
    _key(clubId),
    jsonEncode([for (final m in roster) m.toJson()]),
  );

  /// `null` if this club's roster was never saved or cannot be read.
  List<ClubMember>? load(String clubId) {
    final raw = _store.get(_key(clubId));
    if (raw == null) return null;
    try {
      return [
        for (final x in jsonDecode(raw) as List<Object?>)
          ClubMember.fromJson((x! as Map).cast<String, Object?>()),
      ];
    } on Object {
      return null;
    }
  }
}
