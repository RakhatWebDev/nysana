// The tournament constructor (T22 part 1): the operator functions of
// migration 20261222000600_tournament_setup.sql. Every method returns an
// [OpResult].

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nysana_core/nysana_core.dart'
    show PresetDraft, altynOrdaPresetDrafts, leaguePresetDrafts;

import 'package:supabase_flutter/supabase_flutter.dart' show SupabaseClient;

import 'operator_repository.dart';
import 'setup_types.dart';
import 'supabase_operator_repository.dart';

/// Every preset the constructor offers: ALTYN ORDA programmes, then leagues.
final List<PresetDraft> setupPresets = [
  ...altynOrdaPresetDrafts,
  ...leaguePresetDrafts,
];

/// Roles the constructor assigns.
const setupRoles = [
  'director',
  'technical_delegate',
  'head_judge',
  'judge',
  'secretary',
];

abstract interface class SetupRepository {
  Future<OpResult<List<SetupOrganization>>> organizations();

  /// A draft, private tournament; its id.
  Future<OpResult<String>> createTournament({
    required String orgId,
    required String slug,
    required Map<String, String> name,
    required DateTime startsOn,
    required DateTime endsOn,
    required String venue,
    String timezone = 'Asia/Almaty',
  });

  Future<OpResult<TournamentSetup>> setup(
    String tournamentId, {
    required String languageCode,
  });

  /// A programme from the preset [presetKey] (`puta`, `qalqan`, `jamby`)
  /// for [category]; the competition id.
  Future<OpResult<String>> addProgram(
    String tournamentId,
    String presetKey,
    SetupCategory category,
  );

  Future<OpResult<void>> removeProgram(String competitionId);

  Future<OpResult<String>> addEntry(String competitionId, String personId);

  Future<OpResult<ListImportResult>> addFromList(
    String competitionId,
    String listId,
  );

  Future<OpResult<void>> removeEntry(String entryId);

  /// Places everyone in order, [perTarget] (1–4) to a target; the number of
  /// targets used.
  Future<OpResult<int>> placeInOrder(String competitionId, {int perTarget = 4});

  /// Moves the entry; whoever sat there takes its old place.
  Future<OpResult<void>> setPlace(String entryId, int target, String position);

  /// [competitionId] and [targets] only for a judge.
  Future<OpResult<String>> assignStaff(
    String tournamentId,
    String personId,
    String role, {
    String? competitionId,
    List<int>? targets,
  });

  Future<OpResult<void>> revokeStaff(String assignmentId);
}

final setupRepositoryProvider = Provider<SetupRepository>(
  (ref) => throw UnimplementedError(
    'setupRepositoryProvider is not set: override it in the ProviderScope.',
  ),
  name: 'setupRepositoryProvider',
);

String _date(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-'
    '${d.month.toString().padLeft(2, '0')}-'
    '${d.day.toString().padLeft(2, '0')}';

/// [SetupRepository] over Supabase RPC.
final class SupabaseSetupRepository implements SetupRepository {
  SupabaseSetupRepository(
    SupabaseClient client, {
    void Function(Object error, StackTrace stackTrace)? onError,
  }) : _client = client,
       _onError = onError;

  final SupabaseClient _client;
  final void Function(Object error, StackTrace stackTrace)? _onError;

  @override
  Future<OpResult<List<SetupOrganization>>> organizations() => _guard(() async {
    final rows = await _client.rpc<List<dynamic>>('operator_organizations');
    return [
      for (final r in rows)
        SetupOrganization.fromJson(r as Map<String, dynamic>),
    ];
  });

  @override
  Future<OpResult<String>> createTournament({
    required String orgId,
    required String slug,
    required Map<String, String> name,
    required DateTime startsOn,
    required DateTime endsOn,
    required String venue,
    String timezone = 'Asia/Almaty',
  }) => _guard(
    () => _client.rpc<String>(
      'operator_tournament_create',
      params: {
        'p_org': orgId,
        'p_slug': slug,
        'p_name': name,
        'p_starts': _date(startsOn),
        'p_ends': _date(endsOn),
        'p_venue': venue,
        'p_tz': timezone,
      },
    ),
  );

  @override
  Future<OpResult<TournamentSetup>> setup(
    String tournamentId, {
    required String languageCode,
  }) => _guard(() async {
    final json = await _client.rpc<Map<String, dynamic>>(
      'operator_tournament_setup',
      params: {'p_tournament': tournamentId, 'p_locale': languageCode},
    );
    return TournamentSetup.fromJson(json);
  });

  @override
  Future<OpResult<String>> addProgram(
    String tournamentId,
    String presetKey,
    SetupCategory category,
  ) => _guard(() {
    final preset = setupPresets.firstWhere((p) => p.key == presetKey);
    return _client.rpc<String>(
      'operator_program_add',
      params: {
        'p_tournament': tournamentId,
        'p_preset_key': preset.key,
        'p_preset_name': preset.name,
        'p_params': preset.params,
        'p_category': category.name,
      },
    );
  });

  @override
  Future<OpResult<void>> removeProgram(String competitionId) => _guard(
    () => _client.rpc<void>(
      'operator_program_remove',
      params: {'p_competition': competitionId},
    ),
  );

  @override
  Future<OpResult<String>> addEntry(String competitionId, String personId) =>
      _guard(
        () => _client.rpc<String>(
          'operator_entry_add',
          params: {'p_competition': competitionId, 'p_person': personId},
        ),
      );

  @override
  Future<OpResult<ListImportResult>> addFromList(
    String competitionId,
    String listId,
  ) => _guard(() async {
    final json = await _client.rpc<Map<String, dynamic>>(
      'operator_entries_from_list',
      params: {'p_competition': competitionId, 'p_list': listId},
    );
    return ListImportResult.fromJson(json);
  });

  @override
  Future<OpResult<void>> removeEntry(String entryId) => _guard(
    () => _client.rpc<void>(
      'operator_entry_remove',
      params: {'p_entry': entryId},
    ),
  );

  @override
  Future<OpResult<int>> placeInOrder(
    String competitionId, {
    int perTarget = 4,
  }) => _guard(
    () async => (await _client.rpc<num>(
      'operator_targets_auto',
      params: {'p_competition': competitionId, 'p_per_target': perTarget},
    )).toInt(),
  );

  @override
  Future<OpResult<void>> setPlace(
    String entryId,
    int target,
    String position,
  ) => _guard(
    () => _client.rpc<void>(
      'operator_target_set',
      params: {'p_entry': entryId, 'p_target': target, 'p_position': position},
    ),
  );

  @override
  Future<OpResult<String>> assignStaff(
    String tournamentId,
    String personId,
    String role, {
    String? competitionId,
    List<int>? targets,
  }) => _guard(
    () => _client.rpc<String>(
      'operator_staff_assign',
      params: {
        'p_tournament': tournamentId,
        'p_person': personId,
        'p_role': role,
        'p_competition': competitionId,
        'p_targets': targets,
      },
    ),
  );

  @override
  Future<OpResult<void>> revokeStaff(String assignmentId) => _guard(
    () => _client.rpc<void>(
      'operator_staff_revoke',
      params: {'p_assignment': assignmentId},
    ),
  );

  Future<OpResult<T>> _guard<T>(Future<T> Function() call) async {
    try {
      return OpOk(await call());
    } on Object catch (e, st) {
      _onError?.call(e, st);
      return OpFailed(opErrorOf(e));
    }
  }
}

/// A build without server settings: every call fails as
/// [OpError.notAuthorized] (nobody can sign in anyway).
final class UnconfiguredSetupRepository implements SetupRepository {
  const UnconfiguredSetupRepository();

  static const _no = OpFailed<Never>(OpError.notAuthorized);

  @override
  Future<OpResult<List<SetupOrganization>>> organizations() async => _no;

  @override
  Future<OpResult<String>> createTournament({
    required String orgId,
    required String slug,
    required Map<String, String> name,
    required DateTime startsOn,
    required DateTime endsOn,
    required String venue,
    String timezone = 'Asia/Almaty',
  }) async => _no;

  @override
  Future<OpResult<TournamentSetup>> setup(
    String tournamentId, {
    required String languageCode,
  }) async => _no;

  @override
  Future<OpResult<String>> addProgram(
    String tournamentId,
    String presetKey,
    SetupCategory category,
  ) async => _no;

  @override
  Future<OpResult<void>> removeProgram(String competitionId) async => _no;

  @override
  Future<OpResult<String>> addEntry(
    String competitionId,
    String personId,
  ) async => _no;

  @override
  Future<OpResult<ListImportResult>> addFromList(
    String competitionId,
    String listId,
  ) async => _no;

  @override
  Future<OpResult<void>> removeEntry(String entryId) async => _no;

  @override
  Future<OpResult<int>> placeInOrder(
    String competitionId, {
    int perTarget = 4,
  }) async => _no;

  @override
  Future<OpResult<void>> setPlace(
    String entryId,
    int target,
    String position,
  ) async => _no;

  @override
  Future<OpResult<String>> assignStaff(
    String tournamentId,
    String personId,
    String role, {
    String? competitionId,
    List<int>? targets,
  }) async => _no;

  @override
  Future<OpResult<void>> revokeStaff(String assignmentId) async => _no;
}
