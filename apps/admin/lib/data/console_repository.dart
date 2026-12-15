// The head judge console (T22 part 2): reads of migration
// 20261222000700_console.sql and decisions sent as ordinary journal events
// through `submit_events`, signed by whoever is signed in.

import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show SupabaseClient;

import 'console_types.dart';
import 'operator_repository.dart';
import 'supabase_operator_repository.dart';

abstract interface class ConsoleRepository {
  Future<OpResult<List<ConsoleTournament>>> tournaments({
    required String languageCode,
  });

  Future<OpResult<ConsoleCompetition>> competition(
    String competitionId, {
    required String languageCode,
  });

  /// What waits for the head judge in the programme (`console_queue`).
  Future<OpResult<ConsoleQueue>> queue(
    String competitionId, {
    required String languageCode,
  });

  /// Sends one decision. [eventId] is made once per press, so a repeat
  /// after a lost answer is the same event (the server says `duplicate`).
  Future<OpResult<ConsoleSendResult>> send({
    required String eventId,
    required String tournamentId,
    required String type,
    required Map<String, Object?> payload,
    String? stageId,
    String? supersedesEventId,
  });

  /// `draw_lots` over [groups] of [stageId] (head judge, `tie.resolve`).
  Future<OpResult<ConsoleSendResult>> drawLots(
    String stageId,
    List<String> groups,
  );
}

final consoleRepositoryProvider = Provider<ConsoleRepository>(
  (ref) => throw UnimplementedError(
    'consoleRepositoryProvider is not set: override it in the ProviderScope.',
  ),
  name: 'consoleRepositoryProvider',
);

final _random = Random.secure();

/// A random (version 4) UUID.
String newEventId() {
  final b = [for (var i = 0; i < 16; i++) _random.nextInt(256)];
  b[6] = (b[6] & 0x0f) | 0x40;
  b[8] = (b[8] & 0x3f) | 0x80;
  final h = [for (final x in b) x.toRadixString(16).padLeft(2, '0')].join();
  return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-'
      '${h.substring(16, 20)}-${h.substring(20)}';
}

/// One answer of `submit_events`. `retry` is a failure the caller repeats
/// with the same event id.
OpResult<ConsoleSendResult> consoleResultOf(Map<String, dynamic> answer) =>
    switch (answer['status']) {
      'accepted' || 'duplicate' => const OpOk(ConsoleAccepted()),
      'quarantined' => OpOk(ConsoleQuarantined(answer['reason'] as String?)),
      'rejected' => OpOk(
        ConsoleRejected(answer['reason'] as String? ?? 'unknown'),
      ),
      _ => const OpFailed(OpError.network),
    };

final class SupabaseConsoleRepository implements ConsoleRepository {
  SupabaseConsoleRepository(
    SupabaseClient client, {
    void Function(Object error, StackTrace stackTrace)? onError,
  }) : _client = client,
       _onError = onError;

  final SupabaseClient _client;
  final void Function(Object error, StackTrace stackTrace)? _onError;

  @override
  Future<OpResult<List<ConsoleTournament>>> tournaments({
    required String languageCode,
  }) => _guard(() async {
    final rows = await _client.rpc<List<dynamic>>(
      'console_tournaments',
      params: {'p_locale': languageCode},
    );
    return [
      for (final r in rows)
        ConsoleTournament.fromJson(r as Map<String, dynamic>),
    ];
  });

  @override
  Future<OpResult<ConsoleCompetition>> competition(
    String competitionId, {
    required String languageCode,
  }) => _guard(() async {
    final json = await _client.rpc<Map<String, dynamic>>(
      'console_competition',
      params: {'p_competition': competitionId, 'p_locale': languageCode},
    );
    return ConsoleCompetition.fromJson(json);
  });

  @override
  Future<OpResult<ConsoleQueue>> queue(
    String competitionId, {
    required String languageCode,
  }) => _guard(() async {
    final json = await _client.rpc<Map<String, dynamic>>(
      'console_queue',
      params: {'p_competition': competitionId, 'p_locale': languageCode},
    );
    return ConsoleQueue.fromJson(json);
  });

  @override
  Future<OpResult<ConsoleSendResult>> send({
    required String eventId,
    required String tournamentId,
    required String type,
    required Map<String, Object?> payload,
    String? stageId,
    String? supersedesEventId,
  }) async {
    try {
      final answer = await _client.rpc<List<dynamic>>(
        'submit_events',
        params: {
          'p_batch': [
            {
              'event_id': eventId,
              'tournament_id': tournamentId,
              'stage_id': ?stageId,
              'supersedes_event_id': ?supersedesEventId,
              'type': type,
              'source': 'device',
              'payload': payload,
              'client_recorded_at': DateTime.now().toUtc().toIso8601String(),
            },
          ],
        },
      );
      return consoleResultOf(answer.single as Map<String, dynamic>);
    } on Object catch (e, st) {
      _onError?.call(e, st);
      return OpFailed(opErrorOf(e));
    }
  }

  @override
  Future<OpResult<ConsoleSendResult>> drawLots(
    String stageId,
    List<String> groups,
  ) async {
    try {
      final answer = await _client.rpc<Map<String, dynamic>>(
        'draw_lots',
        params: {'p_stage': stageId, 'p_group_keys': groups},
      );
      return consoleResultOf(answer);
    } on Object catch (e, st) {
      _onError?.call(e, st);
      return OpFailed(opErrorOf(e));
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

/// A build without server settings: nobody signs in, every call fails.
final class UnconfiguredConsoleRepository implements ConsoleRepository {
  const UnconfiguredConsoleRepository();

  static const _no = OpFailed<Never>(OpError.notAuthorized);

  @override
  Future<OpResult<List<ConsoleTournament>>> tournaments({
    required String languageCode,
  }) async => _no;

  @override
  Future<OpResult<ConsoleCompetition>> competition(
    String competitionId, {
    required String languageCode,
  }) async => _no;

  @override
  Future<OpResult<ConsoleQueue>> queue(
    String competitionId, {
    required String languageCode,
  }) async => _no;

  @override
  Future<OpResult<ConsoleSendResult>> send({
    required String eventId,
    required String tournamentId,
    required String type,
    required Map<String, Object?> payload,
    String? stageId,
    String? supersedesEventId,
  }) async => _no;

  @override
  Future<OpResult<ConsoleSendResult>> drawLots(
    String stageId,
    List<String> groups,
  ) async => _no;
}
