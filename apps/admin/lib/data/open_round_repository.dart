// «Открытый тур» for the operator: the operator functions of migration
// 20261231000100_open_round.sql — seasons (dates by the federation
// calendar, how many best weeks count) and the week's attempts with
// «Снять» / «Вернуть».

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart'
    show PostgrestException, SupabaseClient;

DateTime _date(Object? s) =>
    DateTime.parse('${(s! as String).substring(0, 10)}T00:00:00Z');

String openRoundYmd(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-'
    '${d.month.toString().padLeft(2, '0')}-'
    '${d.day.toString().padLeft(2, '0')}';

/// A season of the open round.
@immutable
class OpenRoundSeasonRow {
  const OpenRoundSeasonRow({
    required this.id,
    required this.name,
    required this.startsOn,
    required this.endsOn,
    required this.bestWeeks,
  });

  factory OpenRoundSeasonRow.fromJson(Map<String, dynamic> j) =>
      OpenRoundSeasonRow(
        id: j['id'] as String,
        name: j['name'] as String,
        startsOn: _date(j['starts_on']),
        endsOn: _date(j['ends_on']),
        bestWeeks: (j['best_weeks'] as num).toInt(),
      );

  final String id;
  final String name;
  final DateTime startsOn;
  final DateTime endsOn;
  final int bestWeeks;
}

/// One attempt of the week: who, the board, hits, counted or why not.
@immutable
class OpenRoundAttempt {
  const OpenRoundAttempt({
    required this.compId,
    required this.userId,
    required this.hits,
    required this.attempt,
    required this.counted,
    this.name,
    this.nysanaNo,
    this.club,
    this.sex,
    this.reason,
    this.exclusionReason,
  });

  factory OpenRoundAttempt.fromJson(Map<String, dynamic> j) => OpenRoundAttempt(
    compId: j['comp_id'] as String,
    userId: j['user_id'] as String,
    hits: (j['hits'] as num).toInt(),
    attempt: (j['attempt'] as num).toInt(),
    counted: j['counted'] as bool? ?? false,
    name: j['name'] as String?,
    nysanaNo: j['nysana_no'] as String?,
    club: j['club'] as String?,
    sex: j['sex'] as String?,
    reason: j['reason'] as String?,
    exclusionReason: j['exclusion_reason'] as String?,
  );

  final String compId;
  final String userId;
  final int hits;
  final int attempt;
  final bool counted;
  final String? name;
  final String? nysanaNo;
  final String? club;

  /// `m`, `f` or null (not set in the profile).
  final String? sex;

  /// `not_finished`, `not_full`, `few_witnesses`, `excluded`, `no_sex`,
  /// `later_attempt`, `disowned`; null when counted.
  final String? reason;
  final String? exclusionReason;

  bool get excluded => reason == 'excluded';
}

/// A failed call: [code] is the server's (`season_overlap`,
/// `season_invalid`, `not_authorized` …) or `network`.
final class OpenRoundAdminError implements Exception {
  const OpenRoundAdminError(this.code);

  final String code;

  @override
  String toString() => 'OpenRoundAdminError($code)';
}

abstract interface class OpenRoundAdminRepository {
  Future<List<OpenRoundSeasonRow>> seasons();

  /// Adds ([id] null) or changes a season; returns its id.
  Future<String> saveSeason({
    required String name,
    required DateTime startsOn,
    required DateTime endsOn,
    required int bestWeeks,
    String? id,
  });

  Future<void> deleteSeason(String id);

  /// The week holding [week] (`null` — this week): its Monday and attempts.
  Future<(DateTime, List<OpenRoundAttempt>)> week([DateTime? week]);

  /// Removes ([excluded] true, with [reason]) or brings back a result.
  Future<void> exclude(
    String compId,
    String userId, {
    required bool excluded,
    String? reason,
  });
}

final openRoundAdminRepositoryProvider = Provider<OpenRoundAdminRepository>(
  (ref) => const UnconfiguredOpenRoundAdminRepository(),
  name: 'openRoundAdminRepositoryProvider',
);

/// [OpenRoundAdminRepository] over Supabase RPC.
final class SupabaseOpenRoundAdminRepository
    implements OpenRoundAdminRepository {
  SupabaseOpenRoundAdminRepository(
    SupabaseClient client, {
    void Function(Object error, StackTrace stackTrace)? onError,
  }) : _client = client,
       _onError = onError;

  final SupabaseClient _client;
  final void Function(Object error, StackTrace stackTrace)? _onError;

  Future<T> _guard<T>(Future<T> Function() call) async {
    try {
      return await call();
    } on PostgrestException catch (e, st) {
      _onError?.call(e, st);
      throw OpenRoundAdminError(e.message);
    } on Object catch (e, st) {
      _onError?.call(e, st);
      throw const OpenRoundAdminError('network');
    }
  }

  @override
  Future<List<OpenRoundSeasonRow>> seasons() => _guard(() async {
    final rows = await _client.rpc<List<dynamic>>(
      'operator_open_round_seasons',
    );
    return [
      for (final r in rows)
        OpenRoundSeasonRow.fromJson(r as Map<String, dynamic>),
    ];
  });

  @override
  Future<String> saveSeason({
    required String name,
    required DateTime startsOn,
    required DateTime endsOn,
    required int bestWeeks,
    String? id,
  }) => _guard(
    () => _client.rpc<String>(
      'operator_open_round_season_save',
      params: {
        'p_id': id,
        'p_name': name,
        'p_starts_on': openRoundYmd(startsOn),
        'p_ends_on': openRoundYmd(endsOn),
        'p_best_weeks': bestWeeks,
      },
    ),
  );

  @override
  Future<void> deleteSeason(String id) => _guard(
    () => _client.rpc<void>(
      'operator_open_round_season_delete',
      params: {'p_id': id},
    ),
  );

  @override
  Future<(DateTime, List<OpenRoundAttempt>)> week([DateTime? week]) =>
      _guard(() async {
        final r = await _client.rpc<Map<String, dynamic>>(
          'operator_open_round_week',
          params: {'p_week': week == null ? null : openRoundYmd(week)},
        );
        return (
          _date(r['week']),
          [
            for (final x in r['rows'] as List<dynamic>)
              OpenRoundAttempt.fromJson(x as Map<String, dynamic>),
          ],
        );
      });

  @override
  Future<void> exclude(
    String compId,
    String userId, {
    required bool excluded,
    String? reason,
  }) => _guard(
    () => _client.rpc<void>(
      'operator_open_round_exclude',
      params: {
        'p_comp': compId,
        'p_user': userId,
        'p_excluded': excluded,
        'p_reason': reason,
      },
    ),
  );
}

/// A build without server settings: every call fails as not authorized.
final class UnconfiguredOpenRoundAdminRepository
    implements OpenRoundAdminRepository {
  const UnconfiguredOpenRoundAdminRepository();

  static const _no = OpenRoundAdminError('not_authorized');

  @override
  Future<List<OpenRoundSeasonRow>> seasons() async => throw _no;

  @override
  Future<String> saveSeason({
    required String name,
    required DateTime startsOn,
    required DateTime endsOn,
    required int bestWeeks,
    String? id,
  }) async => throw _no;

  @override
  Future<void> deleteSeason(String id) async => throw _no;

  @override
  Future<(DateTime, List<OpenRoundAttempt>)> week([DateTime? week]) async =>
      throw _no;

  @override
  Future<void> exclude(
    String compId,
    String userId, {
    required bool excluded,
    String? reason,
  }) async => throw _no;
}

final openRoundSeasonsProvider =
    FutureProvider.autoDispose<List<OpenRoundSeasonRow>>(
      (ref) => ref.watch(openRoundAdminRepositoryProvider).seasons(),
      name: 'openRoundSeasonsProvider',
    );

final openRoundAttemptsProvider = FutureProvider.autoDispose
    .family<(DateTime, List<OpenRoundAttempt>), DateTime?>(
      (ref, week) => ref.watch(openRoundAdminRepositoryProvider).week(week),
      name: 'openRoundAttemptsProvider',
    );
