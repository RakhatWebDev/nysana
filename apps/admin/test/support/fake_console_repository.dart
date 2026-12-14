import 'package:nysana_admin/data/console_repository.dart';
import 'package:nysana_admin/data/console_types.dart';
import 'package:nysana_admin/data/operator_repository.dart';

/// The console on an in-memory competition: a decision moves the step on
/// unless [reject] names a reason.
class FakeConsoleRepository implements ConsoleRepository {
  FakeConsoleRepository({
    this.tournamentList = const [],
    Map<String, Object?>? competition,
  }) : json = competition;

  final List<ConsoleTournament> tournamentList;
  Map<String, Object?>? json;

  /// The next decision is refused with this reason.
  String? reject;
  final sent = <String>[];
  final eventIds = <String>[];

  @override
  Future<OpResult<List<ConsoleTournament>>> tournaments({
    required String languageCode,
  }) async => OpOk(tournamentList);

  @override
  Future<OpResult<ConsoleCompetition>> competition(
    String competitionId, {
    required String languageCode,
  }) async => json == null
      ? const OpFailed(OpError.notFound)
      : OpOk(ConsoleCompetition.fromJson(json!.cast<String, dynamic>()));

  @override
  Future<OpResult<ConsoleSendResult>> send({
    required String eventId,
    required String tournamentId,
    required String type,
    required Map<String, Object?> payload,
    String? stageId,
  }) async {
    sent.add(type);
    eventIds.add(eventId);
    final r = reject;
    if (r != null) {
      reject = null;
      return OpOk(ConsoleRejected(r));
    }
    final stage = (json!['stages']! as List).first as Map<String, Object?>;
    switch (type) {
      case 'rules.approve':
        (json!['rules']! as Map<String, Object?>)['approved'] = true;
      case 'stage.started':
        stage['started_at'] = '2027-03-06T05:00:00Z';
      case 'stage.scoring_closed':
        stage['scoring_closed_at'] = '2027-03-06T09:00:00Z';
      case 'stage.validated':
        stage['lifecycle'] = 'validated';
      case 'stage.certified':
        stage['lifecycle'] = 'certified';
      case 'stage.published':
        stage['lifecycle'] = 'published';
    }
    return const OpOk(ConsoleAccepted());
  }

  @override
  Future<OpResult<ConsoleSendResult>> drawLots(
    String stageId,
    List<String> groups,
  ) async {
    sent.add('draw_lots($groups)');
    final stage = (json!['stages']! as List).first as Map<String, Object?>;
    stage['flags'] = <String>[];
    return const OpOk(ConsoleAccepted());
  }
}

/// A competition as `console_competition` returns it.
Map<String, Object?> consoleCompetitionJson({
  List<String> permissions = const [],
  bool approved = false,
  String? hash =
      'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
  bool placed = true,
  String lifecycle = 'open',
  String? startedAt,
  bool computed = false,
  List<String> flags = const [],
}) => {
  'competition_id': 'c1',
  'tournament_id': 't1',
  'tournament_name': {'ru': 'Кубок Алматы 2027'},
  'preset_name': {'ru': 'Пута'},
  'category': 'men',
  'permissions': permissions,
  'rules': {
    'tournament_discipline_id': 'td1',
    'validated_hash': hash,
    'approved': approved,
    'errors': null,
  },
  'stages': [
    {
      'stage_id': 's1',
      'kind': 'qualification',
      'seq': 1,
      'lifecycle': lifecycle,
      'started_at': startedAt,
      'scoring_closed_at': null,
      'params': <String, Object?>{},
      'flags': flags,
      'error': null,
      'computed': computed,
    },
  ],
  'qualification': {
    'stage_id': 's1',
    'entries': [
      for (var n = 1; n <= 2; n++)
        {
          'entry_id': 'e$n',
          'nysana_no': 11000 + n,
          'name': 'Лучник $n',
          'target_no': placed || n == 1 ? 1 : null,
          'position': placed || n == 1 ? 'AB'[n - 1] : null,
          'ends_entered': 0,
          'ends_submitted': 0,
          'total': null,
          'rank': null,
          'tie_group': flags.isEmpty ? null : 'tb:1',
        },
    ],
  },
  'quarantined': 0,
};
