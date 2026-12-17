import 'dart:async';

import 'package:flutter/foundation.dart' show immutable;
import 'package:supabase_flutter/supabase_flutter.dart'
    show PostgrestException, SupabaseClient;

import 'club_repository.dart' show ClubError, ClubRpc;

/// A line of a club record: a holder or a history line
/// (`club_records`, `20270101000100_records.sql`).
@immutable
final class ClubRecordLine {
  const ClubRecordLine({
    required this.userId,
    required this.displayName,
    required this.total,
    required this.at,
    this.equalled = false,
    this.until,
  });

  factory ClubRecordLine.fromJson(Map<String, Object?> j) => ClubRecordLine(
    userId: j['user_id']! as String,
    displayName: (j['display_name'] as String?) ?? '',
    total: (j['total']! as num).toInt(),
    at: DateTime.parse(j['at']! as String).toLocal(),
    equalled: j['kind'] == 'equal',
    until: switch (j['until']) {
      final String s => DateTime.parse(s).toLocal(),
      _ => null,
    },
  );

  final String userId;
  final String displayName;
  final int total;

  /// When the board or competition was finished.
  final DateTime at;

  /// Equalled the record (a second holder) rather than set a new one.
  final bool equalled;

  /// When a better result came; null — still standing.
  final DateTime? until;
}

/// A club record of one target for men ([women] false) or women.
@immutable
final class ClubRecord {
  const ClubRecord({
    required this.targetKey,
    required this.women,
    required this.total,
    required this.max,
    required this.holders,
    required this.history,
  });

  factory ClubRecord.fromJson(Map<String, Object?> j) => ClubRecord(
    targetKey: j['category']! as String,
    women: j['sex'] == 'f',
    total: (j['total']! as num).toInt(),
    max: (j['max']! as num).toInt(),
    holders: _lines(j['holders']),
    history: _lines(j['history']),
  );

  /// The training target key (`jamby`, `qalqan`, …).
  final String targetKey;
  final bool women;
  final int total;
  final int max;

  /// The first holder first.
  final List<ClubRecordLine> holders;

  /// Newest first.
  final List<ClubRecordLine> history;
}

List<ClubRecordLine> _lines(Object? raw) => [
  if (raw is List)
    for (final r in raw)
      ClubRecordLine.fromJson((r! as Map).cast<String, Object?>()),
];

/// User ids that hold any of [records] now.
Set<String> clubRecordHolders(Iterable<ClubRecord> records) => {
  for (final r in records)
    for (final h in r.holders) h.userId,
};

/// Club records: members only.
abstract interface class ClubRecordsRepository {
  Future<List<ClubRecord>> records(String clubId);
}

/// [ClubRecordsRepository] over `club_records`.
final class ClubRecordsRpcRepository implements ClubRecordsRepository {
  ClubRecordsRpcRepository(this._rpc);

  factory ClubRecordsRpcRepository.supabase(SupabaseClient client) =>
      ClubRecordsRpcRepository(
        (fn, params) => client.rpc<Object?>(fn, params: params),
      );

  final ClubRpc _rpc;

  @override
  Future<List<ClubRecord>> records(String clubId) async {
    final Object? raw;
    try {
      raw = await _rpc('club_records', {'p_club': clubId});
    } on PostgrestException catch (e) {
      throw ClubError.ofCode(e.message);
    } on TimeoutException {
      throw ClubError.network;
    } catch (_) {
      throw ClubError.network;
    }
    return [
      for (final x in (raw as List<Object?>? ?? const []))
        ClubRecord.fromJson((x! as Map).cast<String, Object?>()),
    ];
  }
}

/// A build without a server: no records.
final class UnconfiguredClubRecordsRepository implements ClubRecordsRepository {
  const UnconfiguredClubRecordsRepository();

  @override
  Future<List<ClubRecord>> records(String clubId) async => const [];
}

/// In-memory records by club id, for tests.
final class FakeClubRecordsRepository implements ClubRecordsRepository {
  FakeClubRecordsRepository([Map<String, List<ClubRecord>>? byClub])
    : byClub = byClub ?? {};

  final Map<String, List<ClubRecord>> byClub;

  @override
  Future<List<ClubRecord>> records(String clubId) async =>
      byClub[clubId] ?? const [];
}
