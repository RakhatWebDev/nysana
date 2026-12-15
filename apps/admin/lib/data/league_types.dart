// The league of one programme for the head judge console
// (`console_competition.league`, migration 20261222001300_league_console.sql)
// and the pure rules: which step comes next, how the round robin is started.

import 'package:flutter/foundation.dart';
import 'package:nysana_core/nysana_core.dart';

DateTime? _time(Object? v) => v is String ? DateTime.parse(v) : null;

List<int?> _ints(Object? v) => [
  for (final x in (v as List<dynamic>?) ?? const []) (x as num?)?.toInt(),
];

/// An archer of the league programme.
@immutable
class LeagueEntryView {
  const LeagueEntryView({
    required this.entryId,
    required this.name,
    required this.nysanaNo,
    required this.inField,
  });

  factory LeagueEntryView.fromJson(Map<String, dynamic> json) =>
      LeagueEntryView(
        entryId: json['entry_id'] as String,
        name: json['name'] as String? ?? '?',
        nysanaNo: (json['nysana_no'] as num?)?.toInt(),
        inField: json['in_field'] == true,
      );

  final String entryId;
  final String name;
  final int? nysanaNo;
  final bool inField;
}

/// One league match as the worker last computed it.
@immutable
class LeagueMatchView {
  const LeagueMatchView({
    required this.matchId,
    required this.tour,
    required this.position,
    required this.target,
    required this.entry1,
    required this.entry2,
    required this.name1,
    required this.name2,
    required this.status,
    required this.winnerEntry,
    required this.ends1,
    required this.ends2,
    required this.sets1,
    required this.sets2,
    required this.total1,
    required this.total2,
    required this.completed,
  });

  factory LeagueMatchView.fromJson(Map<String, dynamic> json) {
    final state = (json['state'] as Map<String, dynamic>?) ?? const {};
    return LeagueMatchView(
      matchId: json['match_id'] as String,
      tour: (json['tour'] as num).toInt(),
      position: (json['position'] as num).toInt(),
      target: (json['target'] as num?)?.toInt(),
      entry1: json['entry1'] as String?,
      entry2: json['entry2'] as String?,
      name1: json['name1'] as String?,
      name2: json['name2'] as String?,
      status: json['status'] as String? ?? 'pending',
      winnerEntry: json['winner_entry'] as String?,
      ends1: _ints(state['ends1']),
      ends2: _ints(state['ends2']),
      sets1: (state['sets1'] as num?)?.toInt() ?? 0,
      sets2: (state['sets2'] as num?)?.toInt() ?? 0,
      total1: (state['total1'] as num?)?.toInt() ?? 0,
      total2: (state['total2'] as num?)?.toInt() ?? 0,
      completed: state['completed_event_id'] != null,
    );
  }

  final String matchId;
  final int tour;
  final int position;

  /// The target the pair shoots on in its tour; null until computed.
  final int? target;
  final String? entry1;
  final String? entry2;
  final String? name1;
  final String? name2;

  /// `pending`, `in_progress`, `decided` or `void`.
  final String status;
  final String? winnerEntry;
  final List<int?> ends1;
  final List<int?> ends2;
  final int sets1;
  final int sets2;
  final int total1;
  final int total2;

  /// `match.completed` is in: the match counts in the table.
  final bool completed;

  /// Every end is in but nobody confirmed the result yet.
  bool get needsCompletion => status == 'decided' && !completed;

  bool get open =>
      status == 'pending' || status == 'in_progress' || needsCompletion;
}

/// A row of the league table.
@immutable
class LeagueRowView {
  const LeagueRowView({
    required this.entryId,
    required this.name,
    required this.rank,
    required this.points,
    required this.sets,
    required this.hits,
    required this.wins,
    required this.draws,
    required this.losses,
    required this.played,
  });

  factory LeagueRowView.fromJson(Map<String, dynamic> json) {
    final t = (json['tiebreak'] as Map<String, dynamic>?) ?? const {};
    int n(String k) => (t[k] as num?)?.toInt() ?? 0;
    return LeagueRowView(
      entryId: json['entry_id'] as String,
      name: json['name'] as String? ?? '?',
      rank: (json['rank'] as num?)?.toInt(),
      points: (json['points'] as num?)?.toInt() ?? 0,
      sets: n('sets'),
      hits: n('hits'),
      wins: n('wins'),
      draws: n('draws'),
      losses: n('losses'),
      played: n('played'),
    );
  }

  final String entryId;
  final String name;
  final int? rank;
  final int points;

  /// ЖПС: ends won.
  final int sets;

  /// ТОС: hits.
  final int hits;
  final int wins;
  final int draws;
  final int losses;
  final int played;
}

/// The steps of one league, in order.
enum LeagueStep {
  /// Draw up the round robin from the archers and start it.
  start('stage.started', 'stage.start'),
  close('stage.scoring_closed', 'stage.validate'),
  validate('stage.validated', 'stage.validate'),
  certify('stage.certified', 'result.certify'),
  publish('stage.published', 'result.publish'),
  done(null, null);

  const LeagueStep(this.event, this.permission);
  final String? event;
  final String? permission;
}

/// Why a league step waits.
enum LeagueBlock { rulesNotApproved, tooFew, matchesOpen, protestWindow }

@immutable
class ConsoleLeague {
  const ConsoleLeague({
    required this.stageId,
    required this.lifecycle,
    required this.startedAt,
    required this.scoringClosedAt,
    required this.flags,
    required this.error,
    required this.computed,
    required this.protestDeadline,
    required this.entries,
    required this.matches,
    required this.standing,
  });

  factory ConsoleLeague.fromJson(Map<String, dynamic> json) => ConsoleLeague(
    stageId: json['stage_id'] as String,
    lifecycle: json['lifecycle'] as String,
    startedAt: _time(json['started_at']),
    scoringClosedAt: _time(json['scoring_closed_at']),
    flags: [for (final f in json['flags'] as List<dynamic>) f as String],
    error: json['error'] as String?,
    computed: json['computed'] == true,
    protestDeadline: _time(json['protest_deadline']),
    entries: [
      for (final e in json['entries'] as List<dynamic>)
        LeagueEntryView.fromJson(e as Map<String, dynamic>),
    ],
    matches: [
      for (final m in json['matches'] as List<dynamic>)
        LeagueMatchView.fromJson(m as Map<String, dynamic>),
    ],
    standing: [
      for (final r in json['standing'] as List<dynamic>)
        LeagueRowView.fromJson(r as Map<String, dynamic>),
    ],
  );

  final String stageId;
  final String lifecycle;
  final DateTime? startedAt;
  final DateTime? scoringClosedAt;
  final List<String> flags;
  final String? error;
  final bool computed;
  final DateTime? protestDeadline;
  final List<LeagueEntryView> entries;
  final List<LeagueMatchView> matches;
  final List<LeagueRowView> standing;

  LeagueStep get step {
    if (startedAt == null) return LeagueStep.start;
    return switch (lifecycle) {
      'open' when scoringClosedAt == null => LeagueStep.close,
      'open' => LeagueStep.validate,
      'validated' => LeagueStep.certify,
      'certified' => LeagueStep.publish,
      _ => LeagueStep.done,
    };
  }

  /// Matches still to be shot or confirmed.
  int get open => matches.where((m) => m.open).length;

  /// The tours, in order.
  List<int> get tours => {for (final m in matches) m.tour}.toList()..sort();

  /// Why the current step can't be pressed yet at [now], or null.
  LeagueBlock? blockAt(DateTime now, {required bool rulesApproved}) =>
      switch (step) {
        LeagueStep.start when !rulesApproved => LeagueBlock.rulesNotApproved,
        LeagueStep.start when entries.length < 2 => LeagueBlock.tooFew,
        LeagueStep.close when open > 0 => LeagueBlock.matchesOpen,
        LeagueStep.validate
            when protestDeadline != null && protestDeadline!.isAfter(now) =>
          LeagueBlock.protestWindow,
        _ => null,
      };

  /// The payload of the event that completes [step].
  Map<String, Object?> payloadOf(LeagueStep step, String Function() newId) =>
      step == LeagueStep.start
      ? leagueStartPayload(
          entryIds: [for (final e in entries) e.entryId],
          newId: newId,
        )
      : const {};
}

/// The `stage.started` payload of a league: the archers in list order (the
/// order the Berger schedule is drawn from) and one match per pair of the
/// round robin, tour = round, pair = position.
Map<String, Object?> leagueStartPayload({
  required List<String> entryIds,
  required String Function() newId,
}) => {
  'entries': [
    for (final id in entryIds) {'entry_id': id},
  ],
  'matches': [
    for (final f in roundRobinSchedule(entryIds))
      {
        'match_id': newId(),
        'kind': 'main',
        'round': f.tour,
        'position': f.pairIndex + 1,
      },
  ],
};
