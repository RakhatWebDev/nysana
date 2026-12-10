// Participant lists: the operator functions of migration
// 20261210000200_participant_lists.sql. Every method returns an
// [OpResult]; an import failure names the file row in [OpFailed.row].

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show SupabaseClient;

import 'operator_repository.dart';
import 'participant_list_types.dart';
import 'supabase_operator_repository.dart';

abstract interface class ParticipantListsRepository {
  /// Stored lists, newest first.
  Future<OpResult<List<ParticipantListSummary>>> lists();

  Future<OpResult<ParticipantList>> list(
    String listId, {
    required String languageCode,
  });

  /// Registry records like the [rows] (`toMatchJson`): row number → them.
  Future<OpResult<Map<int, List<MatchCandidate>>>> match(
    List<Map<String, Object?>> rows, {
    required String languageCode,
  });

  /// Stores the list [listId] with [rows] (`toImportJson`) in one go.
  /// The same [listId] twice fails as [OpError.listExists].
  Future<OpResult<ParticipantList>> import({
    required String listId,
    required String title,
    required List<Map<String, Object?>> rows,
    required String languageCode,
  });

  /// A new claim code for [personId] (the old one stops working).
  Future<OpResult<String>> reissueCode(String personId);

  /// Paper consent collected at accreditation.
  Future<OpResult<void>> recordConsent(
    String personId, {
    required bool granted,
  });
}

final participantListsRepositoryProvider = Provider<ParticipantListsRepository>(
  (ref) => throw UnimplementedError(
    'participantListsRepositoryProvider is not set: override it in the '
    'ProviderScope.',
  ),
  name: 'participantListsRepositoryProvider',
);

/// [ParticipantListsRepository] over Supabase RPC.
final class SupabaseParticipantListsRepository
    implements ParticipantListsRepository {
  SupabaseParticipantListsRepository(
    SupabaseClient client, {
    void Function(Object error, StackTrace stackTrace)? onError,
  }) : _client = client,
       _onError = onError;

  final SupabaseClient _client;
  final void Function(Object error, StackTrace stackTrace)? _onError;

  @override
  Future<OpResult<List<ParticipantListSummary>>> lists() => _guard(() async {
    final rows = await _client.rpc<List<dynamic>>('operator_participant_lists');
    return [
      for (final r in rows)
        ParticipantListSummary.fromJson(r as Map<String, dynamic>),
    ];
  });

  @override
  Future<OpResult<ParticipantList>> list(
    String listId, {
    required String languageCode,
  }) => _guard(
    () async => ParticipantList.fromJson(
      await _client.rpc<Map<String, dynamic>>(
        'operator_participant_list',
        params: {'p_list': listId, 'p_locale': languageCode},
      ),
    ),
  );

  @override
  Future<OpResult<Map<int, List<MatchCandidate>>>> match(
    List<Map<String, Object?>> rows, {
    required String languageCode,
  }) => _guard(
    () async => parseMatches(
      await _client.rpc<List<dynamic>>(
        'operator_match_participants',
        params: {'p_rows': rows, 'p_locale': languageCode},
      ),
    ),
  );

  @override
  Future<OpResult<ParticipantList>> import({
    required String listId,
    required String title,
    required List<Map<String, Object?>> rows,
    required String languageCode,
  }) => _guard(
    () async => ParticipantList.fromJson(
      await _client.rpc<Map<String, dynamic>>(
        'operator_import_participants',
        params: {
          'p_list': listId,
          'p_title': title,
          'p_rows': rows,
          'p_locale': languageCode,
        },
      ),
    ),
  );

  @override
  Future<OpResult<String>> reissueCode(String personId) => _guard(
    () => _client.rpc<String>(
      'operator_reissue_claim_code',
      params: {'p_person': personId},
    ),
  );

  @override
  Future<OpResult<void>> recordConsent(
    String personId, {
    required bool granted,
  }) => _guard(
    () => _client.rpc<void>(
      'operator_record_consent',
      params: {'p_person': personId, 'p_granted': granted},
    ),
  );

  Future<OpResult<T>> _guard<T>(Future<T> Function() call) async {
    try {
      return OpOk(await call());
    } on Object catch (e, st) {
      _onError?.call(e, st);
      return OpFailed(opErrorOf(e), row: opErrorRow(e));
    }
  }
}

/// A build without server settings: every call fails as not authorized.
final class UnconfiguredParticipantListsRepository
    implements ParticipantListsRepository {
  const UnconfiguredParticipantListsRepository();

  static const _no = OpError.notAuthorized;

  @override
  Future<OpResult<List<ParticipantListSummary>>> lists() async =>
      const OpFailed(_no);

  @override
  Future<OpResult<ParticipantList>> list(
    String listId, {
    required String languageCode,
  }) async => const OpFailed(_no);

  @override
  Future<OpResult<Map<int, List<MatchCandidate>>>> match(
    List<Map<String, Object?>> rows, {
    required String languageCode,
  }) async => const OpFailed(_no);

  @override
  Future<OpResult<ParticipantList>> import({
    required String listId,
    required String title,
    required List<Map<String, Object?>> rows,
    required String languageCode,
  }) async => const OpFailed(_no);

  @override
  Future<OpResult<String>> reissueCode(String personId) async =>
      const OpFailed(_no);

  @override
  Future<OpResult<void>> recordConsent(
    String personId, {
    required bool granted,
  }) async => const OpFailed(_no);
}
