import 'package:nysana_admin/data/console_repository.dart';
import 'package:nysana_admin/data/console_types.dart';
import 'package:nysana_admin/data/operator_repository.dart';

/// The console on an in-memory competition: a decision moves the step on
/// unless [reject] names a reason.
class FakeConsoleRepository implements ConsoleRepository {
  FakeConsoleRepository({
    this.tournamentList = const [],
    Map<String, Object?>? competition,
    this.queueJson,
  }) : json = competition;

  /// `console_queue`; null — nothing waits.
  Map<String, Object?>? queueJson;
  final supersedes = <String?>[];

  final List<ConsoleTournament> tournamentList;
  Map<String, Object?>? json;

  /// The next decision is refused with this reason.
  String? reject;
  final sent = <String>[];
  final eventIds = <String>[];
  final payloads = <Map<String, Object?>>[];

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
  Future<OpResult<ConsoleQueue>> queue(
    String competitionId, {
    required String languageCode,
  }) async => OpOk(
    queueJson == null
        ? ConsoleQueue.empty
        : ConsoleQueue.fromJson(queueJson!.cast<String, dynamic>()),
  );

  @override
  Future<OpResult<ConsoleSendResult>> send({
    required String eventId,
    required String tournamentId,
    required String type,
    required Map<String, Object?> payload,
    String? stageId,
    String? supersedesEventId,
  }) async {
    sent.add(type);
    supersedes.add(supersedesEventId);
    eventIds.add(eventId);
    payloads.add(payload);
    if (type == 'quarantine.resolved' || type == 'score.corrected') {
      queueJson = null;
      return const OpOk(ConsoleAccepted());
    }
    final r = reject;
    if (r != null) {
      reject = null;
      return OpOk(ConsoleRejected(r));
    }
    final bracket = json!['bracket'] as Map<String, Object?>?;
    if (bracket != null && stageId == bracket['stage_id']) {
      switch (type) {
        case 'stage.started':
          bracket['started_at'] = '2027-03-06T11:00:00Z';
          bracket['size'] = (payload['seeds']! as List).length;
        case 'stage.scoring_closed':
          bracket['scoring_closed_at'] = '2027-03-06T15:00:00Z';
        case 'shootoff.judged':
        case 'match.completed':
          for (final m
              in (bracket['matches']! as List).cast<Map<String, Object?>>()) {
            if (m['match_id'] == payload['match_id']) {
              final state = m['state']! as Map<String, Object?>;
              m['status'] = 'decided';
              state['flags'] = <Object?>[];
              if (type == 'shootoff.judged') {
                state['method'] = 'judged';
                m['winner_entry'] =
                    m[payload['winner_side'] == 1 ? 'entry1' : 'entry2'];
              }
            }
          }
      }
      return const OpOk(ConsoleAccepted());
    }
    final league = json!['league'] as Map<String, Object?>?;
    if (league != null && stageId == league['stage_id']) {
      switch (type) {
        case 'stage.started':
          league['started_at'] = '2027-03-06T11:00:00Z';
          league['computed'] = true;
        case 'match.completed':
          for (final m
              in (league['matches']! as List).cast<Map<String, Object?>>()) {
            if (m['match_id'] == payload['match_id']) {
              (m['state']! as Map<String, Object?>)['completed_event_id'] =
                  eventId;
            }
          }
      }
      return const OpOk(ConsoleAccepted());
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
  bool seeded = false,
  Map<String, Object?>? bracket,
  Map<String, Object?>? league,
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
          'seed': seeded ? n : null,
        },
    ],
  },
  'quarantined': 0,
  'bracket': ?bracket,
  'league': ?league,
};

/// A league programme's round robin as `console_competition.league` returns
/// it: four archers, before or after the start.
Map<String, Object?> leagueJson({
  bool started = false,
  List<Map<String, Object?>> matches = const [],
  List<Map<String, Object?>> standing = const [],
}) => {
  'stage_id': 'l1',
  'lifecycle': 'open',
  'seq': 1,
  'started_at': started ? '2027-03-06T11:00:00Z' : null,
  'scoring_closed_at': null,
  'phase': started ? 'scoring' : 'waiting',
  'params': <String, Object?>{},
  'flags': <String>[],
  'error': null,
  'computed': started,
  'protest_deadline': null,
  'entries': [
    for (var n = 1; n <= 4; n++)
      {
        'entry_id': 'le$n',
        'nysana_no': 'KZ-1100$n',
        'bib': '$n',
        'name': 'Лучник $n',
        'in_field': started,
      },
  ],
  'matches': matches,
  'standing': standing,
};

/// A league match of tour 1 on target 1: Лучник 1 against Лучник 4.
Map<String, Object?> leagueMatchJson({
  String id = 'lm1',
  int tour = 1,
  String status = 'decided',
  List<int?> ends1 = const [5, 4, 3, 2, 1],
  List<int?> ends2 = const [1, 2, 3, 4, 5],
  bool completed = false,
  String? winner,
}) => {
  'match_id': id,
  'tour': tour,
  'position': 1,
  'entry1': 'le1',
  'entry2': 'le4',
  'name1': 'Лучник 1',
  'name2': 'Лучник 4',
  'target': 1,
  'status': status,
  'winner_entry': winner,
  'state': {
    'tour': tour,
    'target': 1,
    'status': status,
    'ends1': ends1,
    'ends2': ends2,
    'sets1': 2,
    'sets2': 2,
    'total1': 15,
    'total2': 15,
    'completed_event_id': completed ? 'ev' : null,
  },
};

/// The bracket as `console_competition.bracket` returns it: 4 places from
/// two qualification entries, before or after the start.
Map<String, Object?> bracketJson({
  bool started = false,
  List<Map<String, Object?>> matches = const [],
}) => {
  'stage_id': 'b1',
  'lifecycle': 'open',
  'seq': 2,
  'started_at': started ? '2027-03-06T11:00:00Z' : null,
  'scoring_closed_at': null,
  'phase': started ? 'scoring' : 'waiting',
  'size': started ? 4 : null,
  'params': {
    'format': 'bracket.single_elimination@1',
    'params': {
      'bracket_size': {'kind': 'fixed', 'size': 4},
      'third_place': true,
      'byes': 'top_seeds',
      'dsq_effect': 'annul_all',
      'match': {
        'format': 'match.cumulative@1',
        'params': {
          'input': 'end_total',
          'rounds': 3,
          'arrows_per_round': 9,
          'arrow_values': [0, 1],
          'entry_mode': 'single',
          'end_time_s': 180,
          'shootoff': [
            {
              'kind': 'arrows',
              'arrows': 1,
              'arrow_values': [0, 1],
            },
            {'kind': 'closest_to_center', 'measure': 'judged'},
          ],
        },
      },
    },
  },
  'flags': <String>[],
  'error': null,
  'computed': started,
  'protest_deadline': null,
  'matches': matches,
};

/// A bracket match between the two qualification entries.
Map<String, Object?> bracketMatchJson({
  String id = 'm1',
  int round = 1,
  String status = 'in_progress',
  List<int?> rounds1 = const [5, 6, 7],
  List<int?> rounds2 = const [6, 6, 6],
  List<String> flags = const [],
}) => {
  'match_id': id,
  'kind': 'main',
  'round': round,
  'position': 1,
  'entry1': 'e1',
  'entry2': 'e2',
  'name1': 'Лучник 1',
  'name2': 'Лучник 2',
  'status': status,
  'winner_entry': null,
  'state': {
    'status': status,
    'method': 'none',
    'rounds1': rounds1,
    'rounds2': rounds2,
    'total1': rounds1.fold<int>(0, (a, v) => a + (v ?? 0)),
    'total2': rounds2.fold<int>(0, (a, v) => a + (v ?? 0)),
    'flags': [
      for (final f in flags) {'code': f, 'ref': id},
    ],
    'notes': <Object?>[],
  },
};
