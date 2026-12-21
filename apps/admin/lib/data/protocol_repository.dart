import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nysana_competitions/nysana_competitions.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show SupabaseClient;

import 'operator_repository.dart';
import 'supabase_operator_repository.dart';

final class PublishedResultRow {
  PublishedResultRow.fromJson(Map<String, dynamic> json)
    : place = (json['place'] ?? json['rank']) as int?,
      total = json['total'] as int?,
      stageSeq = json['seq'] as int?,
      stageKind = json['kind'] as String?,
      bib = json['bib'] as String?,
      display = EntryDisplay.fromJson(json['display']),
      delegation = LocalizedText.fromJson(json['delegation_name']),
      country = json['country'] as String?,
      status = json['status'] as String? ?? '';

  final int? place;
  final int? total;
  final int? stageSeq;
  final String? stageKind;
  final String? bib;
  final EntryDisplay display;
  final LocalizedText delegation;
  final String? country;
  final String status;
}

/// Export-only public snapshot; reject a malformed or unpublished response.
final class PublishedProgramProtocol {
  PublishedProgramProtocol.fromJson(Map<String, dynamic> json)
    : tournament = TournamentSummary.fromJson(
        json['tournament'] as Map<String, dynamic>,
      ),
      program = Program.fromJson(json['program'] as Map<String, dynamic>),
      readAt = DateTime.parse(json['read_at'] as String),
      finalRows = List.unmodifiable([
        for (final r in json['final_rows'] as List<dynamic>)
          PublishedResultRow.fromJson(r as Map<String, dynamic>),
      ]),
      standings = List.unmodifiable([
        for (final r in json['standings'] as List<dynamic>)
          PublishedResultRow.fromJson(r as Map<String, dynamic>),
      ]) {
    final stages = json['stages'] as List<dynamic>;
    if (json['schema_version'] != 1 ||
        stages.isEmpty ||
        stages.any((s) => (s as Map)['lifecycle'] != 'published') ||
        finalRows.isEmpty ||
        finalRows.any((r) => r.place == null || r.place! < 1)) {
      throw const FormatException('not a published programme protocol');
    }
  }

  final TournamentSummary tournament;
  final Program program;
  final DateTime readAt;
  final List<PublishedResultRow> finalRows;
  final List<PublishedResultRow> standings;
}

abstract interface class ProtocolRepository {
  Future<OpResult<PublishedProgramProtocol?>> published(
    String tournamentId,
    String competitionId,
  );
}

final protocolRepositoryProvider = Provider<ProtocolRepository>(
  (ref) => const UnconfiguredProtocolRepository(),
);

final class UnconfiguredProtocolRepository implements ProtocolRepository {
  const UnconfiguredProtocolRepository();

  @override
  Future<OpResult<PublishedProgramProtocol?>> published(
    String tournamentId,
    String competitionId,
  ) async => const OpFailed(OpError.notAuthorized);
}

final class SupabaseProtocolRepository implements ProtocolRepository {
  SupabaseProtocolRepository(this.client, {this.onError});
  final SupabaseClient client;
  final void Function(Object, StackTrace)? onError;

  @override
  Future<OpResult<PublishedProgramProtocol?>> published(
    String tournamentId,
    String competitionId,
  ) async {
    try {
      final raw = await client.rpc<Object?>(
        'published_program_protocol',
        params: {
          'p_tournament': tournamentId,
          'p_competition': competitionId,
        },
      );
      if (raw == null) return const OpOk<PublishedProgramProtocol?>(null);
      final data = PublishedProgramProtocol.fromJson(raw as Map<String, dynamic>);
      if (data.tournament.id != tournamentId ||
          data.program.competitionId != competitionId) {
        throw const FormatException('protocol scope does not match request');
      }
      return OpOk(data);
    } on Object catch (error, stack) {
      onError?.call(error, stack);
      return OpFailed(opErrorOf(error));
    }
  }
}
