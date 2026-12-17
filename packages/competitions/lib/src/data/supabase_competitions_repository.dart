import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart'
    show
        PostgrestException,
        PostgrestList,
        PostgrestTransformBuilder,
        SupabaseClient;

import 'competitions_repository.dart';
import 'models.dart';
import 'records.dart';
import 'votes.dart';

/// [CompetitionsRepository] over a [SupabaseClient]: the public views of
/// `20260924002100_public_realtime.sql` and the functions of
/// `20261210000100_competitions_public.sql`.
///
/// Takes a ready client and leaves it to its owner. [onError] sees every
/// raw error (for logs).
final class SupabaseCompetitionsRepository implements CompetitionsRepository {
  SupabaseCompetitionsRepository(
    SupabaseClient client, {
    void Function(Object error, StackTrace stackTrace)? onError,
    DateTime Function()? clock,
    this.pageSize = 1000,
  }) : _client = client,
       _onError = onError,
       _clock = clock ?? DateTime.now;

  final SupabaseClient _client;
  final void Function(Object error, StackTrace stackTrace)? _onError;
  final DateTime Function() _clock;

  /// Rows per request; PostgREST caps a response at 1000 by default.
  final int pageSize;

  @override
  Future<List<TournamentSummary>> tournaments() => _guard(() async {
    final rows = await _client
        .from('public_tournament')
        .select('id, slug, name, starts_on, ends_on, venue, status')
        .order('starts_on', ascending: false)
        .order('id');
    return [for (final r in rows) TournamentSummary.fromJson(r)];
  });

  @override
  Future<TournamentData?> tournament(String slug) => _guard(() async {
    final row = await _client
        .from('public_tournament')
        .select('id, slug, name, starts_on, ends_on, venue, status')
        .eq('slug', slug)
        .maybeSingle();
    if (row == null) return null;
    final t = TournamentSummary.fromJson(row);
    final results = await Future.wait<List<Map<String, Object?>>>([
      _rpcRows('tournament_programs', {'p_tournament': t.id}),
      _all(
        'public_stage',
        'id, competition_id, kind, seq, lifecycle, started_at',
        t.id,
        order: 'id',
      ),
      _all(
        'public_entry',
        'entry_id, competition_id, bib, status, delegation_name, country, '
            'display',
        t.id,
        order: 'entry_id',
      ),
      _all(
        'public_standing',
        'stage_id, entry_id, rank, total, tie_group, qualified, seed, '
            'tiebreak',
        t.id,
        order: 'stage_id,entry_id',
      ),
      _all(
        'public_bracket_match',
        'match_id, stage_id, kind, round, position, entry1, entry2, state, '
            'status, winner_entry, live',
        t.id,
        order: 'match_id',
      ),
      _all(
        'public_final_ranking',
        'competition_id, entry_id, place',
        t.id,
        order: 'competition_id,entry_id',
      ),
      _optionalRows('program_formats', {'p_tournament': t.id}),
      _optionalRows('qualification_progress', {'p_tournament': t.id}),
    ]);
    return TournamentData(
      tournament: t,
      programs: [for (final r in results[0]) Program.fromJson(r)],
      stages: [for (final r in results[1]) StageInfo.fromJson(r)],
      entries: [for (final r in results[2]) EntryInfo.fromJson(r)],
      standings: [for (final r in results[3]) StandingRow.fromJson(r)],
      matches: [for (final r in results[4]) BracketMatch.fromJson(r)],
      finalPlaces: [for (final r in results[5]) FinalPlace.fromJson(r)],
      formats: [for (final r in results[6]) ProgramFormat.fromJson(r)],
      endsShot: {
        for (final r in results[7])
          r['entry_id']! as String: (r['ends_shot']! as num).toInt(),
      },
      loadedAt: _clock(),
    );
  });

  @override
  Future<List<OwnEntry>> ownEntries({String? personId}) => _guard(() async {
    if (_client.auth.currentSession == null) return const <OwnEntry>[];
    final rows = await _rpcRows('person_competition_entries', {
      'p_person': personId,
    });
    return [for (final r in rows) OwnEntry.fromJson(r)];
  });

  @override
  Future<List<OwnPrize>> prizes({String? personId}) => _guard(() async {
    if (_client.auth.currentSession == null) return const <OwnPrize>[];
    final rows = await _rpcRows('person_prizes', {'p_person': personId});
    return [for (final r in rows) OwnPrize.fromJson(r)];
  });

  @override
  Future<List<Trophy>> trophies({String? personId}) => _guard(() async {
    if (_client.auth.currentSession == null) return const <Trophy>[];
    final rows = await _rpcRows('person_trophies', {'p_person': personId});
    return [for (final r in rows) Trophy.fromJson(r)];
  });

  @override
  Future<List<Trophy>> publicTrophies(int nysanaNo) => _guard(() async {
    final rows = await _rpcRows('public_person_trophies', {
      'p_nysana_no': nysanaNo,
    });
    return [for (final r in rows) Trophy.fromJson(r)];
  });

  @override
  Future<MatchPreview> matchPreview(String matchId) => _guard(() async {
    final raw = await _client.rpc<Object?>(
      'match_preview',
      params: {'p_match': matchId},
    );
    return MatchPreview.fromJson(raw);
  });

  @override
  Future<Map<String, MatchVotes>> matchVotes(String tournamentId) => _guard(
    () async {
      final rows = await _rpcRows('match_vote_tally', {
        'p_tournament': tournamentId,
      });
      return {
        for (final r in rows) r['match_id']! as String: MatchVotes.fromJson(r),
      };
    },
  );

  @override
  Future<void> vote(String matchId, String? entryId) => _write(
    () => _client.rpc<Object?>(
      'vote_match',
      params: {'p_match': matchId, 'p_entry': entryId},
    ),
  );

  @override
  Future<String?> myPredictorAlias() => _guard(() async {
    if (_client.auth.currentSession == null) return null;
    return await _client.rpc<Object?>('my_predictor_alias') as String?;
  });

  @override
  Future<String> setPredictorAlias(String alias) => _write(
    () async =>
        await _client.rpc<Object?>(
              'set_predictor_alias',
              params: {'p_alias': alias},
            )
            as String? ??
        alias.trim(),
  );

  @override
  Future<List<PredictorRow>> predictorTable(String tournamentId) =>
      _guard(() async {
        final rows = await _rpcRows('predictor_table', {
          'p_tournament': tournamentId,
        });
        return [for (final r in rows) PredictorRow.fromJson(r)];
      });

  /// A write of the vote: a refusal of the server becomes [VoteException]
  /// with its reason, anything else [VoteError.failed].
  Future<T> _write<T>(Future<T> Function() body) async {
    if (_client.auth.currentSession == null) {
      throw const VoteException(VoteError.signedOut);
    }
    try {
      return await body();
    } on PostgrestException catch (e) {
      final error = VoteError.parse(e.message);
      if (error == VoteError.failed) _onError?.call(e, StackTrace.current);
      throw VoteException(error, e);
    } catch (e, st) {
      _onError?.call(e, st);
      throw VoteException(VoteError.failed, e);
    }
  }

  /// Like [_rpcRows], but a failure (e.g. a server without the function
  /// yet) gives no rows: the page still shows everything else.
  Future<List<Map<String, Object?>>> _optionalRows(
    String fn,
    Map<String, Object?> params,
  ) async {
    try {
      return await _rpcRows(fn, params);
    } catch (e, st) {
      _onError?.call(e, st);
      return const [];
    }
  }

  @override
  Future<CountryRecords> countryRecords() => _guard(() async {
    final raw = await _client.rpc<Object?>('public_country_records');
    return CountryRecords.fromJson(raw);
  });

  @override
  Future<List<RecordHolderEntry>> tournamentRecordHolders(
    String tournamentId,
  ) => _guard(() async {
    final rows = await _rpcRows('public_tournament_record_holders', {
      'p_tournament': tournamentId,
    });
    return [for (final r in rows) RecordHolderEntry.fromJson(r)];
  });

  @override
  Future<List<RecordTitle>> recordTitles({String? personId}) =>
      _guard(() async {
        if (_client.auth.currentSession == null) return const <RecordTitle>[];
        final rows = await _rpcRows('person_record_titles', {
          'p_person': personId,
        });
        return [for (final r in rows) RecordTitle.fromJson(r)];
      });

  @override
  Future<List<RecordTitle>> publicRecordTitles(int nysanaNo) =>
      _guard(() async {
        final rows = await _rpcRows('public_person_record_titles', {
          'p_nysana_no': nysanaNo,
        });
        return [for (final r in rows) RecordTitle.fromJson(r)];
      });

  @override
  Future<List<OfficialBest>> officialBests({String? personId}) =>
      _guard(() async {
        if (_client.auth.currentSession == null) return const <OfficialBest>[];
        final rows = await _rpcRows('person_official_bests', {
          'p_person': personId,
        });
        return [for (final r in rows) OfficialBest.fromJson(r)];
      });

  @override
  Future<List<BeatenRecord>> recordsBeaten(DateTime from, DateTime to) =>
      _guard(() async {
        if (_client.auth.currentSession == null) return const <BeatenRecord>[];
        final rows = await _rpcRows('my_records_beaten', {
          'p_from': from.toUtc().toIso8601String(),
          'p_to': to.toUtc().toIso8601String(),
        });
        return [for (final r in rows) BeatenRecord.fromJson(r)];
      });

  Future<List<Map<String, Object?>>> _rpcRows(
    String fn,
    Map<String, Object?> params,
  ) async {
    final raw = await _client.rpc<List<dynamic>>(fn, params: params);
    return [for (final r in raw) (r as Map).cast<String, Object?>()];
  }

  /// Every row of [view] for [tournamentId], page by page in a stable
  /// [order] (comma-separated columns).
  Future<List<Map<String, Object?>>> _all(
    String view,
    String columns,
    String tournamentId, {
    required String order,
  }) async {
    final out = <Map<String, Object?>>[];
    for (var from = 0; ; from += pageSize) {
      PostgrestTransformBuilder<PostgrestList> query = _client
          .from(view)
          .select(columns)
          .eq('tournament_id', tournamentId);
      for (final column in order.split(',')) {
        query = query.order(column, ascending: true);
      }
      final page = await query.range(from, from + pageSize - 1);
      out.addAll(page);
      if (page.length < pageSize) return out;
    }
  }

  Future<T> _guard<T>(Future<T> Function() body) async {
    try {
      return await body();
    } on CompetitionsException {
      rethrow;
    } catch (e, st) {
      _onError?.call(e, st);
      throw CompetitionsException(
        e is PostgrestException
            ? CompetitionsError.unknown
            : CompetitionsError.network,
        e,
      );
    }
  }
}
