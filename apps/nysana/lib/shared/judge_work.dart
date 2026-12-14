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
