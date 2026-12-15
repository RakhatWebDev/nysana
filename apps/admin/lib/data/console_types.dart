// What the head judge console reads (`console_tournaments`,
// `console_competition`, migration 20261222000700_console.sql) and the
// pure rule of which step comes next.

import 'package:flutter/foundation.dart';

import 'bracket_types.dart';
import 'league_types.dart';
import 'setup_types.dart';

export 'bracket_types.dart';
export 'league_types.dart';
export 'queue_types.dart';

Map<String, String> _names(Object? value) => switch (value) {
  final Map<String, dynamic> m => {
    for (final e in m.entries)
      if (e.value is String) e.key: e.value as String,
  },
  _ => const {},
};

String _pick(Map<String, String> names, String languageCode, String fallback) =>
    names[languageCode] ??
    names['ru'] ??
    names['kk'] ??
    names['en'] ??
    (names.values.isEmpty ? fallback : names.values.first);

DateTime? _time(Object? v) => v is String ? DateTime.parse(v) : null;

@immutable
class ConsoleProgram {
  const ConsoleProgram({
    required this.competitionId,
    required this.presetNames,
    required this.category,
  });

  factory ConsoleProgram.fromJson(Map<String, dynamic> json) => ConsoleProgram(
    competitionId: json['competition_id'] as String,
    presetNames: _names(json['preset_name']),
    category: SetupCategory.parse(json['category']),
  );

  final String competitionId;
  final Map<String, String> presetNames;
  final SetupCategory category;

  String presetName(String languageCode) =>
      _pick(presetNames, languageCode, '?');
}

@immutable
class ConsoleTournament {
  const ConsoleTournament({
    required this.id,
    required this.slug,
    required this.names,
    required this.startsOn,
    required this.roles,
    required this.programs,
  });

  factory ConsoleTournament.fromJson(Map<String, dynamic> json) =>
      ConsoleTournament(
        id: json['id'] as String,
        slug: json['slug'] as String,
        names: _names(json['name']),
        startsOn: DateTime.parse(json['starts_on'] as String),
        roles: [for (final r in json['roles'] as List<dynamic>) r as String],
        programs: [
          for (final p in json['competitions'] as List<dynamic>)
            ConsoleProgram.fromJson(p as Map<String, dynamic>),
        ],
      );

  final String id;
  final String slug;
  final Map<String, String> names;
  final DateTime startsOn;

  /// The caller's roles here; empty for an operator without a role.
  final List<String> roles;
  final List<ConsoleProgram> programs;

  String name(String languageCode) => _pick(names, languageCode, slug);
}

@immutable
class ConsoleStage {
  const ConsoleStage({
    required this.id,
    required this.kind,
    required this.seq,
    required this.lifecycle,
    required this.startedAt,
    required this.scoringClosedAt,
    required this.flags,
    required this.error,
    required this.computed,
  });

  factory ConsoleStage.fromJson(Map<String, dynamic> json) => ConsoleStage(
    id: json['stage_id'] as String,
    kind: json['kind'] as String,
    seq: (json['seq'] as num).toInt(),
    lifecycle: json['lifecycle'] as String,
    startedAt: _time(json['started_at']),
    scoringClosedAt: _time(json['scoring_closed_at']),
    flags: [for (final f in json['flags'] as List<dynamic>) f as String],
    error: json['error'] as String?,
    computed: json['computed'] == true,
  );

  final String id;

  /// `qualification` or `elimination`.
  final String kind;
  final int seq;

  /// `open`, `validated`, `certified` or `published`.
  final String lifecycle;
  final DateTime? startedAt;
  final DateTime? scoringClosedAt;

  /// What the worker found (`tie_unresolved:…` and the like).
  final List<String> flags;
  final String? error;

  /// The worker has written this stage at least once.
  final bool computed;
}

@immutable
class ConsoleEntry {
  const ConsoleEntry({
    required this.entryId,
    required this.nysanaNo,
    required this.name,
    required this.target,
    required this.position,
    required this.endsEntered,
    required this.endsSubmitted,
    required this.total,
    required this.rank,
    required this.tieGroup,
    this.seed,
  });

  factory ConsoleEntry.fromJson(Map<String, dynamic> json) => ConsoleEntry(
    entryId: json['entry_id'] as String,
    nysanaNo: (json['nysana_no'] as num?)?.toInt(),
    name: json['name'] as String? ?? '',
    target: (json['target_no'] as num?)?.toInt(),
    position: json['position'] as String?,
    endsEntered: (json['ends_entered'] as num).toInt(),
    endsSubmitted: (json['ends_submitted'] as num).toInt(),
    total: (json['total'] as num?)?.toInt(),
    rank: (json['rank'] as num?)?.toInt(),
    tieGroup: json['tie_group'] as String?,
    seed: (json['seed'] as num?)?.toInt(),
  );

  final String entryId;
  final int? nysanaNo;
  final String name;
  final int? target;
  final String? position;
  final int endsEntered;
  final int endsSubmitted;
  final int? total;
  final int? rank;
  final String? tieGroup;

  /// The place in the bracket the qualification gives.
  final int? seed;

  String get nysanaId => nysanaNo == null ? '' : 'KZ-$nysanaNo';
}

/// The steps of one qualification, in order.
enum ConsoleStep {
  /// The technical delegate approves the rules the worker checked.
  rules('rules.approve', 'rules.approve'),

  /// The head judge starts the stage with the places as they are now.
  start('stage.started', 'stage.start'),

  /// Judges enter ends; the head judge closes entry when everyone is done.
  close('stage.scoring_closed', 'stage.validate'),
  validate('stage.validated', 'stage.validate'),
  certify('stage.certified', 'result.certify'),
  publish('stage.published', 'result.publish'),
  done(null, null);

  const ConsoleStep(this.event, this.permission);

  /// The event that completes the step.
  final String? event;

  /// What the caller needs to press it.
  final String? permission;
}

@immutable
class ConsoleCompetition {
  const ConsoleCompetition({
    required this.competitionId,
    required this.tournamentId,
    required this.tournamentNames,
    required this.presetNames,
    required this.category,
    required this.permissions,
    required this.tournamentDisciplineId,
    required this.rulesHash,
    required this.rulesApproved,
    required this.rulesErrors,
    required this.stages,
    required this.qualificationStageId,
    required this.entries,
    required this.quarantined,
    this.protestDeadline,
    this.bracket,
    this.league,
  });

  factory ConsoleCompetition.fromJson(Map<String, dynamic> json) {
    final rules = json['rules'] as Map<String, dynamic>;
    final q = json['qualification'] as Map<String, dynamic>;
    return ConsoleCompetition(
      competitionId: json['competition_id'] as String,
      tournamentId: json['tournament_id'] as String,
      tournamentNames: _names(json['tournament_name']),
      presetNames: _names(json['preset_name']),
      category: SetupCategory.parse(json['category']),
      permissions: {
        for (final p in json['permissions'] as List<dynamic>) p as String,
      },
      tournamentDisciplineId: rules['tournament_discipline_id'] as String,
      rulesHash: rules['validated_hash'] as String?,
      rulesApproved: rules['approved'] == true,
      rulesErrors: rules['errors'],
      stages: [
        for (final s in json['stages'] as List<dynamic>)
          ConsoleStage.fromJson(s as Map<String, dynamic>),
      ],
      qualificationStageId: q['stage_id'] as String?,
      entries: [
        for (final e in q['entries'] as List<dynamic>)
          ConsoleEntry.fromJson(e as Map<String, dynamic>),
      ],
      quarantined: (json['quarantined'] as num).toInt(),
      protestDeadline: _time(json['protest_deadline']),
      bracket: json['bracket'] is Map<String, dynamic>
          ? ConsoleBracket.fromJson(json['bracket'] as Map<String, dynamic>)
          : null,
      league: json['league'] is Map<String, dynamic>
          ? ConsoleLeague.fromJson(json['league'] as Map<String, dynamic>)
          : null,
    );
  }

  final String competitionId;
  final String tournamentId;
  final Map<String, String> tournamentNames;
  final Map<String, String> presetNames;
  final SetupCategory category;
  final Set<String> permissions;
  final String tournamentDisciplineId;

  /// The hash of the rules the worker checked; null until it has.
  final String? rulesHash;
  final bool rulesApproved;

  /// The worker's objections to the rules, if any.
  final Object? rulesErrors;
  final List<ConsoleStage> stages;
  final String? qualificationStageId;
  final List<ConsoleEntry> entries;

  /// Events waiting in quarantine.
  final int quarantined;

  /// The last protest window of the qualification closes then; the server
  /// takes the check only after it.
  final DateTime? protestDeadline;

  /// The elimination stage, when the programme has one.
  final ConsoleBracket? bracket;

  /// The round robin stage of a league programme (no qualification then).
  final ConsoleLeague? league;

  String tournamentName(String languageCode) =>
      _pick(tournamentNames, languageCode, '?');

  String presetName(String languageCode) =>
      _pick(presetNames, languageCode, '?');

  ConsoleStage? get qualification =>
      stages.where((s) => s.id == qualificationStageId).firstOrNull;

  /// The step the qualification is at.
  ConsoleStep get step {
    final q = qualification;
    if (!rulesApproved) return ConsoleStep.rules;
    if (q == null || q.startedAt == null) return ConsoleStep.start;
    return switch (q.lifecycle) {
      'open' when q.scoringClosedAt == null => ConsoleStep.close,
      'open' => ConsoleStep.validate,
      'validated' => ConsoleStep.certify,
      'certified' => ConsoleStep.publish,
      _ => ConsoleStep.done,
    };
  }

  /// Why the current step can't be pressed yet at [now], or null.
  ConsoleBlock? blockAt(DateTime now) {
    switch (step) {
      case ConsoleStep.validate
          when protestDeadline != null && protestDeadline!.isAfter(now):
        return ConsoleBlock.protestWindow;
      case ConsoleStep.rules when rulesHash == null:
        return rulesErrors == null
            ? ConsoleBlock.rulesNotChecked
            : ConsoleBlock.rulesInvalid;
      case ConsoleStep.start when entries.isEmpty:
        return ConsoleBlock.noEntries;
      case ConsoleStep.start when entries.any((e) => e.target == null):
        return ConsoleBlock.unplaced;
      default:
        return null;
    }
  }

  /// The worker found a tie that only lots can settle.
  bool get tieUnresolved =>
      qualification?.flags.any((f) => f.startsWith('tie_unresolved')) ?? false;

  /// The tie groups the worker wrote, for `draw_lots`.
  List<String> get tieGroups => [
    ...{
      for (final e in entries)
        if (e.tieGroup != null) e.tieGroup!,
    },
  ]..sort();

  /// Lots can be drawn now by the caller.
  bool get mayDrawLots =>
      tieUnresolved &&
      qualification?.lifecycle == 'open' &&
      permissions.contains('tie.resolve');

  bool may(ConsoleStep s) =>
      s.permission != null && permissions.contains(s.permission);

  /// The payload of the event that completes [step].
  Map<String, Object?> payloadOf(ConsoleStep step) => switch (step) {
    ConsoleStep.rules => {
      'tournament_discipline_id': tournamentDisciplineId,
      'rules_hash': rulesHash,
    },
    ConsoleStep.start => {
      'entries': [
        for (final e in entries)
          {
            'entry_id': e.entryId,
            if (e.target != null) 'target_no': e.target,
            if (e.position != null) 'position': e.position,
          },
      ],
    },
    _ => const {},
  };
}

extension ConsoleCompetitionBracket on ConsoleCompetition {
  /// Why the bracket's current step can't be pressed yet at [now], or null.
  BracketBlock? bracketBlockAt(DateTime now) {
    final b = bracket;
    if (b == null) return null;
    switch (b.step) {
      case BracketStep.start:
        final l = qualification?.lifecycle;
        if (l != 'certified' && l != 'published') {
          return BracketBlock.qualificationNotCertified;
        }
        if (!entries.any((e) => e.seed != null)) return BracketBlock.noSeeds;
        return null;
      case BracketStep.close when b.open > 0:
        return BracketBlock.matchesOpen;
      case BracketStep.validate
          when b.protestDeadline != null && b.protestDeadline!.isAfter(now):
        return BracketBlock.protestWindow;
      default:
        return null;
    }
  }

  bool mayBracket(BracketStep s) =>
      s.permission != null && permissions.contains(s.permission);

  /// The payload of the event that completes the bracket's [step]; null
  /// when the bracket can't be built (no parameters or no seeds).
  Map<String, Object?>? bracketPayloadOf(
    BracketStep step,
    String Function() newId,
  ) {
    if (step != BracketStep.start) return const {};
    final params = bracket?.bracketParams;
    if (params == null) return null;
    final seeds = {for (final e in entries) e.entryId: e.seed};
    return bracketStartPayload(
      params: params,
      entryIds: [for (final e in entries) e.entryId],
      seedOf: (id) => seeds[id],
      newId: newId,
    );
  }
}

/// Why a step waits.
enum ConsoleBlock {
  rulesNotChecked,
  rulesInvalid,
  noEntries,
  unplaced,
  protestWindow,
}

/// What `submit_events` said about one decision.
sealed class ConsoleSendResult {
  const ConsoleSendResult();
}

/// Accepted now or earlier (a repeated press with the same event id).
final class ConsoleAccepted extends ConsoleSendResult {
  const ConsoleAccepted();
}

final class ConsoleQuarantined extends ConsoleSendResult {
  const ConsoleQuarantined(this.reason);

  final String? reason;
}

final class ConsoleRejected extends ConsoleSendResult {
  const ConsoleRejected(this.reason);

  final String reason;
}
