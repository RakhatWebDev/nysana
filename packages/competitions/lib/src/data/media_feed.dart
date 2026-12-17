import 'package:flutter/foundation.dart';

/// When a bracket match was shot, from the score journal
/// (`operator_media_feed`). Times are the tournament's local time.
@immutable
final class MatchTimes {
  const MatchTimes({
    this.rounds = const {},
    this.shootoff,
    this.start,
    this.end,
  });

  /// The last entry of each round, by round number (from 1).
  final Map<int, DateTime> rounds;

  /// The last entry of the shoot-off.
  final DateTime? shootoff;

  /// The first and the last score entry of the match.
  final DateTime? start;
  final DateTime? end;
}

/// A country record set (or equalled) at this tournament.
@immutable
final class MediaRecord {
  const MediaRecord({
    required this.entryId,
    required this.categoryKey,
    required this.total,
    this.sex,
    this.equalled = false,
  });

  final String entryId;
  final String categoryKey;
  final String? sex;
  final int total;

  /// Equalled, not beaten.
  final bool equalled;
}

/// What the media helper needs beyond the public snapshot
/// (`operator_media_feed`, operator only).
@immutable
final class MediaFeed {
  const MediaFeed({
    required this.slug,
    this.timezone = '',
    this.isPublic = true,
    this.matches = const {},
    this.qualificationDone = const {},
    this.records = const [],
  });

  factory MediaFeed.fromJson(Map<String, Object?> j) {
    final rounds = <String, Map<int, DateTime>>{};
    final shootoffs = <String, DateTime>{};
    final starts = <String, DateTime>{};
    final ends = <String, DateTime>{};
    for (final raw in _list(j['units'])) {
      final matchId = raw['match_id'] as String?;
      final seq = (raw['seq'] as num?)?.toInt();
      final first = parseLocalTime(raw['first_at']);
      final last = parseLocalTime(raw['last_at']);
      if (matchId == null || seq == null || first == null || last == null) {
        continue;
      }
      if (raw['kind'] == 'shootoff') {
        final s = shootoffs[matchId];
        if (s == null || last.isAfter(s)) shootoffs[matchId] = last;
      } else {
        (rounds[matchId] ??= {})[seq] = last;
      }
      final st = starts[matchId];
      if (st == null || first.isBefore(st)) starts[matchId] = first;
      final en = ends[matchId];
      if (en == null || last.isAfter(en)) ends[matchId] = last;
    }
    return MediaFeed(
      slug: j['slug'] as String? ?? '',
      timezone: j['timezone'] as String? ?? '',
      isPublic: j['visibility'] == null || j['visibility'] == 'public',
      matches: {
        for (final id in starts.keys)
          id: MatchTimes(
            rounds: Map.unmodifiable(rounds[id] ?? const <int, DateTime>{}),
            shootoff: shootoffs[id],
            start: starts[id],
            end: ends[id],
          ),
      },
      qualificationDone: {
        for (final raw in _list(j['qualification']))
          if (raw['entry_id'] is String &&
              parseLocalTime(raw['last_at']) != null)
            raw['entry_id']! as String: parseLocalTime(raw['last_at'])!,
      },
      records: [
        for (final raw in _list(j['records']))
          if (raw['entry_id'] is String &&
              raw['category_key'] is String &&
              raw['total'] is num)
            MediaRecord(
              entryId: raw['entry_id']! as String,
              categoryKey: raw['category_key']! as String,
              sex: raw['sex'] as String?,
              total: (raw['total']! as num).toInt(),
              equalled: raw['kind'] == 'equal',
            ),
      ],
    );
  }

  final String slug;
  final String timezone;
  final bool isPublic;

  /// By match id; a match without score entries is absent.
  final Map<String, MatchTimes> matches;

  /// When each archer's last qualification end was entered, by entry id.
  final Map<String, DateTime> qualificationDone;
  final List<MediaRecord> records;
}

/// «2027-01-28T14:32:05» (local time, no offset) as a plain [DateTime];
/// null when absent or malformed.
DateTime? parseLocalTime(Object? raw) {
  if (raw is! String || raw.length < 19) return null;
  // Drop any offset: the value is the tournament's wall clock.
  final t = DateTime.tryParse(raw.substring(0, 19));
  if (t == null) return null;
  return DateTime(t.year, t.month, t.day, t.hour, t.minute, t.second);
}

List<Map<String, Object?>> _list(Object? raw) => raw is List
    ? [
        for (final v in raw)
          if (v is Map) v.cast<String, Object?>(),
      ]
    : const [];
