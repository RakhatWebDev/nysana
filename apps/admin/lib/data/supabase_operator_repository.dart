import 'package:supabase_flutter/supabase_flutter.dart'
    show PostgrestException, SupabaseClient;

import 'operator_repository.dart';
import 'operator_types.dart';

/// [OperatorRepository] over Supabase RPC.
final class SupabaseOperatorRepository implements OperatorRepository {
  SupabaseOperatorRepository(
    SupabaseClient client, {
    void Function(Object error, StackTrace stackTrace)? onError,
  }) : _client = client,
       _onError = onError;

  final SupabaseClient _client;
  final void Function(Object error, StackTrace stackTrace)? _onError;

  @override
  Future<OpResult<List<ProfileRequest>>> requests(
    RequestStatus status, {
    required String languageCode,
  }) => _guard(() async {
    final rows = await _client.rpc<List<dynamic>>(
      'operator_profile_requests',
      params: {'p_status': status.wire, 'p_locale': languageCode},
    );
    return [
      for (final r in rows) ProfileRequest.fromJson(r as Map<String, dynamic>),
    ];
  });

  @override
  Future<OpResult<int>> pendingCount() => _guard(
    () async => (await _client.rpc<num>('operator_pending_count')).toInt(),
  );

  @override
  Future<OpResult<void>> approve(String requestId, {bool endManagers = true}) =>
      _guard(
        () => _client.rpc<void>(
          'resolve_profile_request',
          params: {
            'p_request': requestId,
            'p_action': 'approve',
            'p_end_managers': endManagers,
          },
        ),
      );

  @override
  Future<OpResult<void>> reject(String requestId, {String? reason}) {
    final trimmed = reason?.trim();
    return _guard(
      () => _client.rpc<void>(
        'resolve_profile_request',
        params: {
          'p_request': requestId,
          'p_action': 'reject',
          'p_note': trimmed == null || trimmed.isEmpty ? null : trimmed,
        },
      ),
    );
  }

  @override
  Future<OpResult<List<PersonBrief>>> findPeople(
    String query, {
    required String languageCode,
  }) => _guard(() async {
    final rows = await _client.rpc<List<dynamic>>(
      'operator_find_people',
      params: {'p_query': query, 'p_locale': languageCode},
    );
    return [
      for (final r in rows) PersonBrief.fromJson(r as Map<String, dynamic>),
    ];
  });

  @override
  Future<OpResult<PersonCard>> person(
    String personId, {
    required String languageCode,
  }) => _guard(() async {
    final body = await _client.rpc<Map<String, dynamic>>(
      'operator_person',
      params: {'p_person': personId, 'p_locale': languageCode},
    );
    return PersonCard.fromJson(body);
  });

  @override
  Future<OpResult<void>> merge({
    required String fromId,
    required String intoId,
  }) => _guard(
    () => _client.rpc<void>(
      'merge_person',
      params: {'p_from': fromId, 'p_into': intoId},
    ),
  );

  @override
  Future<OpResult<void>> unmerge(String personId) => _guard(
    () => _client.rpc<void>('unmerge_person', params: {'p_id': personId}),
  );

  @override
  Future<OpResult<void>> setNameHidden(
    String personId, {
    required bool hidden,
    String? note,
  }) {
    final trimmed = note?.trim();
    return _guard(
      () => _client.rpc<void>(
        'operator_set_name_hidden',
        params: {
          'p_person': personId,
          'p_hidden': hidden,
          'p_note': trimmed == null || trimmed.isEmpty ? null : trimmed,
        },
      ),
    );
  }

  @override
  Future<OpResult<List<OperatorTournament>>> tournaments() => _guard(() async {
    final rows = await _client.rpc<List<dynamic>>('operator_tournaments');
    return [
      for (final r in rows)
        OperatorTournament.fromJson(r as Map<String, dynamic>),
    ];
  });

  @override
  Future<OpResult<void>> setTournamentMajor(
    String tournamentId, {
    required bool major,
  }) => _guard(
    () => _client.rpc<void>(
      'operator_set_tournament_major',
      params: {'p_tournament': tournamentId, 'p_major': major},
    ),
  );

  @override
  Future<OpResult<Map<String, int?>>> voteSettings() => _guard(() async {
    final rows = await _client.rpc<List<dynamic>>('operator_vote_settings');
    return {
      for (final r in rows.cast<Map<String, dynamic>>())
        r['tournament_id'] as String: (r['from_round_from_end'] as num?)
            ?.toInt(),
    };
  });

  @override
  Future<OpResult<void>> setVoteFromRound(String tournamentId, int? fromEnd) =>
      _guard(
        () => _client.rpc<void>(
          'operator_set_vote_from_round',
          params: {'p_tournament': tournamentId, 'p_from': fromEnd},
        ),
      );

  @override
  Future<OpResult<void>> anonymize(
    String personId, {
    required String reason,
    required String confirmNo,
  }) => _guard(() async {
    await _client.rpc<void>(
      'operator_anonymize_person',
      params: {
        'p_person': personId,
        'p_reason': reason.trim(),
        'p_confirm_no': confirmNo.trim(),
      },
    );
    await _purgeTrainingPhotos();
  });

  /// Target photos (T20) of people who can no longer sign in: anonymized
  /// or deleted. Only the storage API deletes files, so the server queues
  /// them and the operator's console removes them. Best effort: what is
  /// left goes with the next anonymization.
  Future<void> _purgeTrainingPhotos() async {
    try {
      final r = await _client.rpc<Object?>('operator_photo_purge_list');
      final paths = [for (final x in (r as List?) ?? const []) x as String];
      if (paths.isEmpty) return;
      await _client.storage.from('training-photos').remove(paths);
      await _client.rpc<void>(
        'operator_photo_purged',
        params: {'p_paths': paths},
      );
    } on Object catch (e, st) {
      _onError?.call(e, st);
    }
  }

  Future<OpResult<T>> _guard<T>(Future<T> Function() call) async {
    try {
      return OpOk(await call());
    } on Object catch (e, st) {
      _onError?.call(e, st);
      return OpFailed(opErrorOf(e));
    }
  }
}

/// The [OpError] of a failed call: the server's raised code, else a network
/// failure, else [OpError.unknown].
OpError opErrorOf(Object error) => switch (error) {
  PostgrestException(:final message, :final code) =>
    _raised[message] ??
        (code == '42501' ? OpError.notAuthorized : OpError.unknown),
  FormatException() || TypeError() => OpError.unknown,
  // The HTTP client's own failures (no connection, DNS, timeout): the
  // request never got a PostgREST answer.
  _ => OpError.network,
};

const _raised = <String, OpError>{
  'not_authorized': OpError.notAuthorized,
  'unknown_person': OpError.unknownPerson,
  'unknown_request': OpError.unknownRequest,
  'request_not_pending': OpError.requestNotPending,
  'profile_conflict': OpError.profileConflict,
  'merge_invalid': OpError.mergeInvalid,
  'merge_source_merged': OpError.mergeSourceMerged,
  'merge_target_merged': OpError.mergeTargetMerged,
  'merge_anonymized': OpError.mergeAnonymized,
  'not_merged': OpError.notMerged,
  'list_exists': OpError.listExists,
  'list_invalid': OpError.listInvalid,
  'rows_invalid': OpError.rowsInvalid,
  'row_invalid': OpError.rowInvalid,
  'row_names_invalid': OpError.rowNamesInvalid,
  'row_person_invalid': OpError.rowPersonInvalid,
  'row_duplicate': OpError.rowDuplicate,
  'unknown_list': OpError.unknownList,
  'profile_owned': OpError.profileOwned,
  'hide_invalid': OpError.hideInvalid,
  'anonymize_invalid': OpError.anonymizeInvalid,
  'anonymize_confirm': OpError.anonymizeConfirm,
  'anonymize_staff': OpError.anonymizeStaff,
  'unknown_tournament': OpError.unknownTournament,
  'slug_taken': OpError.slugTaken,
  'bad_slug': OpError.badSlug,
  'bad_dates': OpError.badDates,
  'bad_program': OpError.badProgram,
  'program_exists': OpError.programExists,
  'has_entries': OpError.hasEntries,
  'entry_exists': OpError.entryExists,
  'already_started': OpError.alreadyStarted,
  'bad_targets': OpError.badTargets,
  'bad_role': OpError.badRole,
  'judge_scope_required': OpError.judgeScopeRequired,
  'not_found': OpError.notFound,
  'unknown_competition': OpError.notFound,
  'unknown_draw': OpError.notFound,
  'prize_pool_empty': OpError.prizePoolEmpty,
  'invalid_prize': OpError.invalidPrize,
};

/// The file row a list import failed on: the server puts it in `detail`.
int? opErrorRow(Object error) => switch (error) {
  PostgrestException(:final details) => int.tryParse('${details ?? ''}'),
  _ => null,
};
