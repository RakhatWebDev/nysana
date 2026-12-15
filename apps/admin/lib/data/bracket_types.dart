// The bracket of one programme for the head judge console
// (`console_competition.bracket`, migration 20261222000900_bracket.sql) and
// the pure rules: which step comes next, how the bracket is built from the
// qualification's seeds, which match waits for the head judge.

import 'package:flutter/foundation.dart';
import 'package:nysana_core/nysana_core.dart';

DateTime? _time(Object? v) => v is String ? DateTime.parse(v) : null;

List<int?> _ints(Object? v) => [
  for (final x in (v as List<dynamic>?) ?? const []) (x as num?)?.toInt(),
];

/// One match as the worker last computed it.
@immutable
class BracketMatchView {
  const BracketMatchView({
    required this.matchId,
    required this.kind,
    required this.round,
    required this.position,
    required this.entry1,
    required this.entry2,
    required this.name1,
    required this.name2,
    required this.status,
    required this.winnerEntry,
    required this.method,
    required this.rounds1,
    required this.rounds2,
    required this.total1,
    required this.total2,
    required this.flags,
    required this.completed,
  });

  factory BracketMatchView.fromJson(Map<String, dynamic> json) {
    final state = (json['state'] as Map<String, dynamic>?) ?? const {};
    return BracketMatchView(
      matchId: json['match_id'] as String,
      kind: json['kind'] as String,
      round: (json['round'] as num).toInt(),
      position: (json['position'] as num).toInt(),
      entry1: json['entry1'] as String?,
      entry2: json['entry2'] as String?,
      name1: json['name1'] as String?,
      name2: json['name2'] as String?,
      status: json['status'] as String? ?? 'pending',
      winnerEntry: json['winner_entry'] as String?,
      method: state['method'] as String? ?? 'none',
      rounds1: _ints(state['rounds1']),
      rounds2: _ints(state['rounds2']),
      total1: (state['total1'] as num?)?.toInt() ?? 0,
      total2: (state['total2'] as num?)?.toInt() ?? 0,
      flags: [
        for (final f in (state['flags'] as List<dynamic>?) ?? const [])
          (f as Map<String, dynamic>)['code'] as String,
      ],
      completed: state['completed_event_id'] != null,
    );
  }

  final String matchId;

  /// `main` or `third` (the match for third place).
  final String kind;
  final int round;
  final int position;
  final String? entry1;
  final String? entry2;
  final String? name1;
  final String? name2;

  /// `pending`, `in_progress`, `decided` or `void`.
  final String status;
  final String? winnerEntry;

  /// How it was decided: `score`, `shootoff`, `measured`, `judged`, `bye`,
  /// `walkover`, …; `none` while open.
  final String method;
  final List<int?> rounds1;
  final List<int?> rounds2;
  final int total1;
  final int total2;
  final List<String> flags;

  /// `match.completed` is in.
  final bool completed;

  bool get bothKnown => entry1 != null && entry2 != null;

  /// A real match: two archers, not a bye or an empty slot.
  bool get played => bothKnown && method != 'bye';

  /// Every round of both sides is in and the totals are level: only a
  /// shoot-off decides, and its last phase («ближе к центру») is the head
  /// judge's.
  bool get levelAfterRounds =>
      bothKnown &&
      rounds1.isNotEmpty &&
      !rounds1.contains(null) &&
      !rounds2.contains(null) &&
      total1 == total2;

  /// The head judge may settle the shoot-off by closest to centre.
  bool get needsJudgedShootoff =>
      status != 'decided' &&
      status != 'void' &&
      (levelAfterRounds || flags.contains('shootoff_exhausted'));

  /// Decided by points, but `match.completed` is missing.
  bool get needsCompletion => flags.contains('match_completion_missing');
}

/// The steps of one bracket, in order.
enum BracketStep {
  /// Build the bracket from the qualification's seeds and start it.
  start('stage.started', 'stage.start'),
  close('stage.scoring_closed', 'stage.validate'),
  validate('stage.validated', 'stage.validate'),
  certify('stage.certified', 'result.certify'),
  publish('stage.published', 'result.publish'),
  done(null, null);

  const BracketStep(this.event, this.permission);
  final String? event;
  final String? permission;
}

/// Why a bracket step waits.
enum BracketBlock {
  qualificationNotCertified,
  noSeeds,
  matchesOpen,
  protestWindow,
}

@immutable
class ConsoleBracket {
  const ConsoleBracket({
    required this.stageId,
    required this.lifecycle,
    required this.startedAt,
    required this.scoringClosedAt,
    required this.size,
    required this.params,
    required this.flags,
    required this.error,
    required this.computed,
    required this.protestDeadline,
    required this.matches,
  });

  factory ConsoleBracket.fromJson(Map<String, dynamic> json) => ConsoleBracket(
    stageId: json['stage_id'] as String,
    lifecycle: json['lifecycle'] as String,
    startedAt: _time(json['started_at']),
    scoringClosedAt: _time(json['scoring_closed_at']),
    size: (json['size'] as num?)?.toInt(),
    params: (json['params'] as Map<String, dynamic>?) ?? const {},
    flags: [for (final f in json['flags'] as List<dynamic>) f as String],
    error: json['error'] as String?,
    computed: json['computed'] == true,
    protestDeadline: _time(json['protest_deadline']),
    matches: [
      for (final m in json['matches'] as List<dynamic>)
        BracketMatchView.fromJson(m as Map<String, dynamic>),
    ],
  );

  final String stageId;
  final String lifecycle;
  final DateTime? startedAt;
  final DateTime? scoringClosedAt;

  /// Places in the bracket once it is started.
  final int? size;

  /// `stage.params`: `{format, params}` of `bracket.single_elimination@1`.
  final Map<String, dynamic> params;
  final List<String> flags;
  final String? error;
  final bool computed;
  final DateTime? protestDeadline;
  final List<BracketMatchView> matches;

  BracketStep get step {
    if (startedAt == null) return BracketStep.start;
    return switch (lifecycle) {
      'open' when scoringClosedAt == null => BracketStep.close,
      'open' => BracketStep.validate,
      'validated' => BracketStep.certify,
      'certified' => BracketStep.publish,
      _ => BracketStep.done,
    };
  }

  /// The real matches in bracket order (round 1 first, third place last).
  List<BracketMatchView> get played => [
    for (final m in matches)
      if (m.played) m,
  ];

  /// Matches still to be shot or completed.
  int get open => [
    for (final m in matches)
      if (m.bothKnown && m.status != 'decided' && m.status != 'void' ||
          m.needsCompletion)
        m,
  ].length;

  int get rounds => size == null || size! < 2
      ? 0
      : BracketStructure(size!, thirdPlace: false).rounds;

  BracketParams? get bracketParams {
    final p = params['params'];
    if (p is! Map<String, dynamic>) return null;
    final errors = <ParamError>[];
    final parsed = BracketParams.parse(p, 'params', errors);
    return errors.isEmpty ? parsed : null;
  }
}

/// The `stage.started` payload of a bracket: the qualification's seeds
/// (`proj_standing.seed`, as [seedOf] gives them for [entryIds], the whole
/// qualification field) in a bracket of the size the parameters give for
/// the field,
/// and one match per slot with ids from [newId]. Null when nobody has a
/// seed yet.
Map<String, Object?>? bracketStartPayload({
  required BracketParams params,
  required List<String> entryIds,
  required int? Function(String entryId) seedOf,
  required String Function() newId,
}) {
  final size = params.size.resolve(entryIds.length);
  final seeds = List<String?>.filled(size, null);
  var any = false;
  for (final id in entryIds) {
    final s = seedOf(id);
    if (s != null && s >= 1 && s <= size) {
      seeds[s - 1] = id;
      any = true;
    }
  }
  if (!any) return null;
  final structure = BracketStructure(size, thirdPlace: params.thirdPlace);
  return {
    'entries': [
      for (final s in seeds)
        if (s != null) {'entry_id': s},
    ],
    'seeds': seeds,
    'matches': [
      for (final slot in structure.slots)
        {
          'match_id': newId(),
          'kind': slot.third ? 'third' : 'main',
          'round': slot.third ? structure.rounds : slot.round,
          'position': slot.third ? 1 : slot.position,
        },
    ],
  };
}
