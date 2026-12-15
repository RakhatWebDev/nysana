import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nysana_id/nysana_id.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'preferences.dart';

/// One archer on a judge's target (`judge_work` → `entries`).
final class JudgeArcher {
  const JudgeArcher({
    required this.entryId,
    required this.nysanaNo,
    required this.name,
    required this.targetNo,
    required this.position,
  });

  factory JudgeArcher.fromJson(Map<String, Object?> j) => JudgeArcher(
    entryId: j['entry_id']! as String,
    nysanaNo: switch (j['nysana_no']) {
      final num n => 'KZ-$n',
      final String t => t,
      _ => null,
    },
    name: (j['name'] as String?) ?? '',
    targetNo: (j['target_no']! as num).toInt(),
    position: (j['position'] as String?) ?? '',
  );

  final String entryId;
  final String? nysanaNo;
  final String name;
  final int targetNo;
  final String position;
}

/// How ends are entered (`qualification.ends@1` params).
enum JudgeInput {
  /// One number per end (Qalqan).
  endTotal,

  /// Hit or miss per arrow (Puta, Jamby).
  perArrow,
}

/// Where the qualification stage is for the judge (`judge_work.phase`).
enum JudgePhase {
  /// The head judge has not started it.
  waiting,

  /// Between `stage.started` and `stage.scoring_closed`.
  scoring,

  /// Scoring closed, validated or later.
  closed,
}

/// One programme the judge scores in (`judge_work` → `competitions`).
final class JudgeProgram {
  const JudgeProgram({
    required this.competitionId,
    required this.presetName,
    required this.category,
    this.categoryName = const {},
    required this.stageId,
    required this.phase,
    required this.ends,
    required this.arrowsPerEnd,
    required this.arrowValues,
    required this.input,
    required this.archers,
    this.bracket,
  });

  factory JudgeProgram.fromJson(Map<String, Object?> j) {
    final params = ((j['params'] as Map?) ?? const {}).cast<String, Object?>();
    final values = ((params['arrow_values'] as List?) ?? const [0, 1])
        .map((v) => (v! as num).toInt())
        .toList();
    return JudgeProgram(
      competitionId: j['competition_id']! as String,
      presetName: ((j['preset_name'] as Map?) ?? const {})
          .cast<String, Object?>()
          .map((k, v) => MapEntry(k, '$v')),
      category: (j['category'] as String?) ?? '',
      categoryName: ((j['category_name'] as Map?) ?? const {})
          .cast<String, Object?>()
          .map((k, v) => MapEntry(k, '$v')),
      stageId: j['stage_id'] as String?,
      phase: switch (j['phase']) {
        'scoring' => JudgePhase.scoring,
        'closed' => JudgePhase.closed,
        _ => JudgePhase.waiting,
      },
      ends: (params['ends'] as num?)?.toInt() ?? 0,
      arrowsPerEnd: (params['arrows_per_end'] as num?)?.toInt() ?? 0,
      arrowValues: values,
      input: params['input'] == 'per_arrow'
          ? JudgeInput.perArrow
          : JudgeInput.endTotal,
      archers: [
        for (final e in (j['entries'] as List?) ?? const [])
          JudgeArcher.fromJson((e as Map).cast<String, Object?>()),
      ],
      bracket: j['bracket'] is Map
          ? JudgeBracket.fromJson(
              (j['bracket']! as Map).cast<String, Object?>(),
            )
          : j['league'] is Map
          ? JudgeBracket.fromLeague(
              (j['league']! as Map).cast<String, Object?>(),
            )
          : null,
    );
  }

  final String competitionId;
  final Map<String, String> presetName;
  final String category;
  final Map<String, String> categoryName;

  /// The qualification stage; null before the constructor made one.
  final String? stageId;

  /// Ends are taken only while the stage is [JudgePhase.scoring].
  final JudgePhase phase;
  final int ends;
  final int arrowsPerEnd;
  final List<int> arrowValues;
  final JudgeInput input;
  final List<JudgeArcher> archers;

  /// The elimination stage, when the programme has one; for a league
  /// programme its round robin ([JudgeBracket.isLeague]).
  final JudgeBracket? bracket;

  bool get started => phase == JudgePhase.scoring;

  /// The largest value of one end.
  int get maxEndTotal =>
      arrowsPerEnd * (arrowValues.isEmpty ? 1 : arrowValues.last);

  String nameIn(String language) =>
      presetName[language] ?? presetName['ru'] ?? presetName['en'] ?? '';

  /// «Калкан · Мужчины».
  String titleIn(String language) =>
      '${nameIn(language)} · '
      '${categoryName[language] ?? categoryName['ru'] ?? category}';
}

/// One shoot-off phase of a match (`match.cumulative@1` → `shootoff`):
/// arrows, or closest to centre (measured in mm or judged by the head
/// judge).
final class JudgeShootoffPhase {
  const JudgeShootoffPhase.arrows(int this.arrows, this.arrowValues)
    : measure = null;
  const JudgeShootoffPhase.closest(String this.measure)
    : arrows = null,
      arrowValues = const [];

  factory JudgeShootoffPhase.fromJson(Map<String, Object?> j) =>
      j['kind'] == 'arrows'
      ? JudgeShootoffPhase.arrows((j['arrows']! as num).toInt(), [
          for (final v in (j['arrow_values'] as List?) ?? const [0, 1])
            (v! as num).toInt(),
        ])
      : JudgeShootoffPhase.closest((j['measure'] as String?) ?? 'judged');

  final int? arrows;
  final List<int> arrowValues;

  /// `mm` or `judged` for the closest-to-centre phase.
  final String? measure;

  int get maxTotal =>
      (arrows ?? 0) * (arrowValues.isEmpty ? 1 : arrowValues.last);
}

/// One match of the bracket as the server last computed it.
final class JudgeBracketMatch {
  const JudgeBracketMatch({
    required this.matchId,
    required this.kind,
    required this.round,
    required this.position,
    required this.entry1,
    required this.entry2,
    required this.name1,
    required this.name2,
    required this.status,
    required this.method,
    required this.winnerEntry,
    this.target,
  });

  factory JudgeBracketMatch.fromJson(Map<String, Object?> j) {
    final state = ((j['state'] as Map?) ?? const {}).cast<String, Object?>();
    return JudgeBracketMatch(
      matchId: j['match_id']! as String,
      kind: (j['kind'] as String?) ?? 'main',
      round: (j['round']! as num).toInt(),
      position: (j['position']! as num).toInt(),
      entry1: j['entry1'] as String?,
      entry2: j['entry2'] as String?,
      name1: (j['name1'] as String?) ?? '',
      name2: (j['name2'] as String?) ?? '',
      status: (j['status'] as String?) ?? 'pending',
      method: (state['method'] as String?) ?? 'none',
      winnerEntry: j['winner_entry'] as String?,
    );
  }

  /// A league match (`league_view`): the tour is the round.
  factory JudgeBracketMatch.fromLeague(Map<String, Object?> j) =>
      JudgeBracketMatch(
        matchId: j['match_id']! as String,
        kind: 'main',
        round: (j['tour']! as num).toInt(),
        position: (j['position']! as num).toInt(),
        entry1: j['entry1'] as String?,
        entry2: j['entry2'] as String?,
        name1: (j['name1'] as String?) ?? '',
        name2: (j['name2'] as String?) ?? '',
        status: (j['status'] as String?) ?? 'pending',
        method: 'none',
        winnerEntry: j['winner_entry'] as String?,
        target: (j['target'] as num?)?.toInt(),
      );

  final String matchId;

  /// `main` or `third`.
  final String kind;
  final int round;
  final int position;
  final String? entry1;
  final String? entry2;
  final String name1;
  final String name2;

  /// `pending`, `in_progress`, `decided`, `void`.
  final String status;
  final String method;
  final String? winnerEntry;

  /// The target of a league match; null in a bracket.
  final int? target;

  /// Two archers and not a bye: a match the judge scores.
  bool get playable =>
      entry1 != null && entry2 != null && method != 'bye' && status != 'void';
}

/// The elimination stage of a programme (`judge_work` → `bracket`).
final class JudgeBracket {
  const JudgeBracket({
    required this.stageId,
    required this.phase,
    required this.size,
    required this.input,
    required this.rounds,
    required this.arrowsPerRound,
    required this.arrowValues,
    required this.shootoff,
    required this.matches,
    this.isLeague = false,
  });

  /// The round robin of a league programme (`judge_work` → `league`), read
  /// as a «bracket» of tours: round = tour, rounds of a match = its ends,
  /// no shoot-off (a level match is a draw).
  factory JudgeBracket.fromLeague(Map<String, Object?> j) {
    final outer = ((j['params'] as Map?) ?? const {}).cast<String, Object?>();
    final params = ((outer['params'] as Map?) ?? const {})
        .cast<String, Object?>();
    final match = ((params['match'] as Map?) ?? const {})
        .cast<String, Object?>();
    final mp = ((match['params'] as Map?) ?? const {}).cast<String, Object?>();
    return JudgeBracket(
      stageId: j['stage_id']! as String,
      phase: switch (j['phase']) {
        'scoring' => JudgePhase.scoring,
        'closed' => JudgePhase.closed,
        _ => JudgePhase.waiting,
      },
      size: 0,
      input: mp['input'] == 'per_arrow'
          ? JudgeInput.perArrow
          : JudgeInput.endTotal,
      rounds: (mp['ends'] as num?)?.toInt() ?? 5,
      arrowsPerRound: (mp['arrows_per_end'] as num?)?.toInt() ?? 0,
      arrowValues: [
        for (final v in (mp['arrow_values'] as List?) ?? const [0, 1])
          (v! as num).toInt(),
      ],
      shootoff: const [],
      matches: [
        for (final m in (j['matches'] as List?) ?? const [])
          JudgeBracketMatch.fromLeague((m as Map).cast<String, Object?>()),
      ],
      isLeague: true,
    );
  }

  factory JudgeBracket.fromJson(Map<String, Object?> j) {
    final outer = ((j['params'] as Map?) ?? const {}).cast<String, Object?>();
    final params = ((outer['params'] as Map?) ?? const {})
        .cast<String, Object?>();
    final match = ((params['match'] as Map?) ?? const {})
        .cast<String, Object?>();
    final mp = ((match['params'] as Map?) ?? const {}).cast<String, Object?>();
    return JudgeBracket(
      stageId: j['stage_id']! as String,
      phase: switch (j['phase']) {
        'scoring' => JudgePhase.scoring,
        'closed' => JudgePhase.closed,
        _ => JudgePhase.waiting,
      },
      size: (j['size'] as num?)?.toInt() ?? 0,
      input: mp['input'] == 'per_arrow'
          ? JudgeInput.perArrow
          : JudgeInput.endTotal,
      rounds: (mp['rounds'] as num?)?.toInt() ?? 3,
      arrowsPerRound: (mp['arrows_per_round'] as num?)?.toInt() ?? 0,
      arrowValues: [
        for (final v in (mp['arrow_values'] as List?) ?? const [0, 1])
          (v! as num).toInt(),
      ],
      shootoff: [
        for (final p in (mp['shootoff'] as List?) ?? const [])
          JudgeShootoffPhase.fromJson((p as Map).cast<String, Object?>()),
      ],
      matches: [
        for (final m in (j['matches'] as List?) ?? const [])
          JudgeBracketMatch.fromJson((m as Map).cast<String, Object?>()),
      ],
    );
  }

  final String stageId;
  final JudgePhase phase;

  /// Places in the bracket; 0 before it is built.
  final int size;
  final JudgeInput input;
  final int rounds;
  final int arrowsPerRound;
  final List<int> arrowValues;
  final List<JudgeShootoffPhase> shootoff;
  final List<JudgeBracketMatch> matches;

  /// A league's round robin, not an elimination bracket.
  final bool isLeague;

  /// Rounds of the bracket (log2 of [size]): 5 for 32 places.
  int get bracketRounds {
    var r = 0;
    for (var n = size; n > 1; n >>= 1) {
      r++;
    }
    return r;
  }

  int get maxRoundTotal =>
      arrowsPerRound * (arrowValues.isEmpty ? 1 : arrowValues.last);

  /// The matches with two archers, in bracket order.
  List<JudgeBracketMatch> get playable => [
    for (final m in matches)
      if (m.playable) m,
  ];

  JudgeBracketMatch? match(String matchId) =>
      matches.where((m) => m.matchId == matchId).firstOrNull;
}

/// One `judge` staff assignment of the signed-in person.
final class JudgeAssignment {
  const JudgeAssignment({
    required this.assignmentId,
    required this.tournamentId,
    required this.tournamentSlug,
    required this.tournamentName,
    required this.startsOn,
    required this.scope,
    required this.targets,
    required this.programs,
  });

  factory JudgeAssignment.fromJson(Map<String, Object?> j) => JudgeAssignment(
    assignmentId: j['assignment_id']! as String,
    tournamentId: j['tournament_id']! as String,
    tournamentSlug: (j['tournament_slug'] as String?) ?? '',
    tournamentName: ((j['tournament_name'] as Map?) ?? const {})
        .cast<String, Object?>()
        .map((k, v) => MapEntry(k, '$v')),
    startsOn: j['starts_on'] as String?,
    scope: ((j['scope'] as Map?) ?? const {}).cast<String, Object?>(),
    targets: [
      for (final t in (j['targets'] as List?) ?? const []) (t! as num).toInt(),
    ],
    programs: [
      for (final c in (j['competitions'] as List?) ?? const [])
        JudgeProgram.fromJson((c as Map).cast<String, Object?>()),
    ],
  );

  final String assignmentId;
  final String tournamentId;
  final String tournamentSlug;
  final Map<String, String> tournamentName;
  final String? startsOn;

  /// The assignment's scope, sent as is to `start_work`.
  final Map<String, Object?> scope;
  final List<int> targets;
  final List<JudgeProgram> programs;

  String nameIn(String language) =>
      tournamentName[language] ??
      tournamentName['ru'] ??
      tournamentName['en'] ??
      tournamentSlug;
}

List<JudgeAssignment> judgeWorkFromJson(Object? json) => [
  for (final a in (json as List?) ?? const [])
    JudgeAssignment.fromJson((a as Map).cast<String, Object?>()),
];

/// Reads `judge_work`: the judge's assignments, programmes and archers on
/// their targets.
abstract interface class JudgeWorkRepository {
  /// Raw `judge_work` answer; throws when the server cannot be reached.
  Future<Object?> load(String locale);
}

final class SupabaseJudgeWorkRepository implements JudgeWorkRepository {
  const SupabaseJudgeWorkRepository(this._client);
  final SupabaseClient _client;

  @override
  Future<Object?> load(String locale) =>
      _client.rpc<Object?>('judge_work', params: {'p_locale': locale});
}

/// A build without server settings: nobody judges.
final class UnconfiguredJudgeWorkRepository implements JudgeWorkRepository {
  const UnconfiguredJudgeWorkRepository();

  @override
  Future<Object?> load(String locale) async => const <Object?>[];
}

final judgeWorkRepositoryProvider = Provider<JudgeWorkRepository>(
  (ref) => const UnconfiguredJudgeWorkRepository(),
  name: 'judgeWorkRepositoryProvider',
);

String _cacheKey(String userId) => 'nysana.judge.work.$userId';

/// The signed-in person's judge assignments; empty for a guest. The last
/// answer is kept on the phone, so a judge without network still sees
/// their targets.
final judgeWorkProvider = FutureProvider<List<JudgeAssignment>>((ref) async {
  final userId = ref.watch(
    sessionProvider.select(
      (s) => switch (s.value) {
        SignedInSession(:final userId) => userId,
        _ => null,
      },
    ),
  );
  if (userId == null) return const [];
  final prefs = ref.watch(sharedPreferencesProvider);
  final locale = ref.watch(appLocaleProvider).languageCode;
  try {
    final json = await ref.watch(judgeWorkRepositoryProvider).load(locale);
    await prefs.setString(_cacheKey(userId), jsonEncode(json));
    return judgeWorkFromJson(json);
  } on Object {
    final cached = prefs.getString(_cacheKey(userId));
    if (cached == null) rethrow;
    return judgeWorkFromJson(jsonDecode(cached));
  }
}, name: 'judgeWorkProvider');
