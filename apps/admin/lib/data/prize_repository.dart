// Медиа-помощник турнира, шаг 3: розыгрыш призов среди участников, забравших
// профиль (migration 20270109000100_prize_draw.sql). The server picks the
// winner and keeps the record; the admin only asks and shows.

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show SupabaseClient;

import 'operator_repository.dart';
import 'supabase_operator_repository.dart';

/// Who can win now: [eligible] people in the drum, out of [participants]
/// (active athletes), of whom [owned] have claimed their profile.
@immutable
final class PrizePool {
  const PrizePool({
    required this.eligible,
    required this.participants,
    required this.owned,
  });

  factory PrizePool.fromJson(Map<String, dynamic> j) => PrizePool(
    eligible: (j['eligible'] as num?)?.toInt() ?? 0,
    participants: (j['participants'] as num?)?.toInt() ?? 0,
    owned: (j['owned'] as num?)?.toInt() ?? 0,
  );

  final int eligible;
  final int participants;
  final int owned;
}

/// One draw: the prize and who won it.
@immutable
final class PrizeDraw {
  const PrizeDraw({
    required this.id,
    required this.prize,
    required this.name,
    required this.nysanaNo,
    required this.region,
    required this.pool,
    required this.handed,
    required this.drawnAt,
    this.competitionId,
    this.entryCompetitionId,
    this.drawnBy,
  });

  factory PrizeDraw.fromJson(Map<String, dynamic> j) => PrizeDraw(
    id: j['id'] as String,
    prize: j['prize'] as String,
    name: j['name'] as String? ?? '',
    nysanaNo: j['nysana_no'] as String? ?? '',
    region: {
      if (j['region'] case final Map<String, dynamic> r)
        for (final MapEntry(:key, :value) in r.entries)
          if (value is String && value.trim().isNotEmpty) key: value.trim(),
    },
    pool: (j['pool'] as num?)?.toInt() ?? 0,
    handed: j['status'] != 'not_handed',
    drawnAt: DateTime.parse(j['drawn_at'] as String).toLocal(),
    competitionId: j['competition_id'] as String?,
    entryCompetitionId: j['entry_competition_id'] as String?,
    drawnBy: j['drawn_by'] as String?,
  );

  final String id;
  final String prize;
  final String name;
  final String nysanaNo;

  /// The delegation's name by language.
  final Map<String, String> region;

  /// How many were in the drum.
  final int pool;

  /// False once marked «не вручён».
  final bool handed;
  final DateTime drawnAt;

  /// The programme the draw was limited to; null — the whole tournament.
  final String? competitionId;

  /// The winner's programme.
  final String? entryCompetitionId;
  final String? drawnBy;

  String regionIn(String lang) =>
      region[lang] ??
      region['ru'] ??
      region['kk'] ??
      region['en'] ??
      (region.isEmpty ? '' : region.values.first);
}

abstract interface class PrizeRepository {
  Future<OpResult<PrizePool>> pool(
    String tournamentId, {
    String? competitionId,
  });

  Future<OpResult<List<PrizeDraw>>> draws(
    String tournamentId, {
    required String languageCode,
  });

  Future<OpResult<PrizeDraw>> draw(
    String tournamentId,
    String prize, {
    String? competitionId,
    required String languageCode,
  });

  Future<OpResult<void>> notHanded(String drawId);
}

final prizeRepositoryProvider = Provider<PrizeRepository>(
  (ref) => const UnconfiguredPrizeRepository(),
  name: 'prizeRepositoryProvider',
);

/// [PrizeRepository] over Supabase.
final class SupabasePrizeRepository implements PrizeRepository {
  SupabasePrizeRepository(
    this._client, {
    void Function(Object error, StackTrace stackTrace)? onError,
  }) : _onError = onError;

  final SupabaseClient _client;
  final void Function(Object error, StackTrace stackTrace)? _onError;

  Future<OpResult<T>> _call<T>(Future<T> Function() call) async {
    try {
      return OpOk(await call());
    } on Object catch (e, st) {
      _onError?.call(e, st);
      return OpFailed(opErrorOf(e));
    }
  }

  @override
  Future<OpResult<PrizePool>> pool(
    String tournamentId, {
    String? competitionId,
  }) => _call(
    () async => PrizePool.fromJson(
      await _client.rpc<Map<String, dynamic>>(
        'operator_prize_pool',
        params: {'p_tournament': tournamentId, 'p_competition': competitionId},
      ),
    ),
  );

  @override
  Future<OpResult<List<PrizeDraw>>> draws(
    String tournamentId, {
    required String languageCode,
  }) => _call(() async {
    final rows = await _client.rpc<List<dynamic>>(
      'operator_prize_draws',
      params: {'p_tournament': tournamentId, 'p_locale': languageCode},
    );
    return [
      for (final r in rows) PrizeDraw.fromJson(r as Map<String, dynamic>),
    ];
  });

  @override
  Future<OpResult<PrizeDraw>> draw(
    String tournamentId,
    String prize, {
    String? competitionId,
    required String languageCode,
  }) => _call(
    () async => PrizeDraw.fromJson(
      await _client.rpc<Map<String, dynamic>>(
        'operator_prize_draw',
        params: {
          'p_tournament': tournamentId,
          'p_prize': prize,
          'p_competition': competitionId,
          'p_locale': languageCode,
        },
      ),
    ),
  );

  @override
  Future<OpResult<void>> notHanded(String drawId) => _call(
    () => _client.rpc<void>(
      'operator_prize_not_handed',
      params: {'p_draw': drawId},
    ),
  );
}

/// A build without server settings.
final class UnconfiguredPrizeRepository implements PrizeRepository {
  const UnconfiguredPrizeRepository();

  @override
  Future<OpResult<PrizePool>> pool(
    String tournamentId, {
    String? competitionId,
  }) async => const OpFailed(OpError.notAuthorized);

  @override
  Future<OpResult<List<PrizeDraw>>> draws(
    String tournamentId, {
    required String languageCode,
  }) async => const OpFailed(OpError.notAuthorized);

  @override
  Future<OpResult<PrizeDraw>> draw(
    String tournamentId,
    String prize, {
    String? competitionId,
    required String languageCode,
  }) async => const OpFailed(OpError.notAuthorized);

  @override
  Future<OpResult<void>> notHanded(String drawId) async =>
      const OpFailed(OpError.notAuthorized);
}
