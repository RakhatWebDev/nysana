/// `precheck`: the checks of core spec §7.2 on a Firestore export, with a
/// stable id per finding and the owner's decisions from
/// `precheck_decisions.yaml`.
///
/// Rulings applied (see the task-5 brief):
/// - qualification is stored as one integer per end, so "shots are 0/1" and
///   "sum of shots = stored total" apply to duels (`arrowsByRound`) only; the
///   qualification format is one `format_param` item per discipline
///   (proposed: import qualification with `input: end_total`);
/// - every resolved protest needs `protest_outcomes: {<id>: upheld|rejected}`;
/// - arrows that disagree with the current round after a reopen, or that
///   have no current round score, are stale: info, not a discrepancy;
/// - every [ExportIssue] (unknown value) is an unresolved item; info-level
///   warnings and warnings inside archives (never imported) do not block.
///
/// The report never prints names: only document paths (ids), numbers and
/// enum values.
library;

import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:yaml/yaml.dart';

import 'cli.dart';
import 'firestore/model.dart';
import 'firestore/reader.dart';

/// The owner's decision on a finding.
enum Resolution {
  /// A data error of the old system, imported with a mark.
  dataError('data_error'),

  /// A format parameter of the tournament (e.g. end-total input).
  formatParam('format_param'),

  /// Fixed before import (in the export or by a correction).
  fix('fix');

  const Resolution(this.wire);
  final String wire;
}

/// The outcome of a resolved protest (the old app stores none).
enum ProtestOutcome {
  upheld,
  rejected;

  String get wire => name;
}

/// What a finding needs.
enum ItemLevel {
  /// An entry under `decisions:`.
  decision,

  /// An entry under `protest_outcomes:`.
  protest,

  /// Nothing: recorded so that nothing is dropped silently.
  info,
}

/// One finding of the precheck.
class PrecheckItem {
  PrecheckItem({
    required this.kind,
    required this.path,
    this.detail,
    required this.level,
    required this.message,
    this.suggested,
    this.protestId,
  });

  /// Check name, e.g. `shots_sum`.
  final String kind;

  /// Document path (or export file / discipline for global items).
  final String path;

  /// Where inside the document, e.g. `round_2/athlete_1`.
  final String? detail;
  final ItemLevel level;

  /// Without names: ids, numbers and enum values only.
  final String message;

  /// The proposed decision, if any.
  final Resolution? suggested;

  /// For [ItemLevel.protest]: the protest document id.
  final String? protestId;

  /// Stable id: `<kind>/<path>[/<detail>]`.
  String get id => detail == null ? '$kind/$path' : '$kind/$path/$detail';
}

class Decision {
  const Decision(this.resolution, {this.note, this.bracketSize});

  final Resolution resolution;

  /// The owner's remark; not printed (it may contain anything).
  final String? note;

  /// For `bracket_config_missing/…`: the bracket size the programme is
  /// imported with.
  final int? bracketSize;
}

/// A malformed `precheck_decisions.yaml`.
class DecisionsFormatException implements Exception {
  const DecisionsFormatException(this.message);

  final String message;

  @override
  String toString() => 'precheck decisions: $message';
}

/// The owner's decisions (`precheck_decisions.yaml`):
///
/// ```yaml
/// decisions:
///   "<item id>": data_error | format_param | fix
///   "<item id>": {decision: fix, note: "..."}
///   "bracket_config_missing/bracket_config/Jamby/Womens": {decision: format_param, bracket_size: 16}
/// protest_outcomes:
///   <protest id>: upheld | rejected
/// ```
class PrecheckDecisions {
  const PrecheckDecisions({
    this.decisions = const {},
    this.protestOutcomes = const {},
  });

  static const empty = PrecheckDecisions();

  final Map<String, Decision> decisions;
  final Map<String, ProtestOutcome> protestOutcomes;

  static PrecheckDecisions parse(String text) {
    final Object? doc;
    try {
      doc = loadYaml(text);
    } on YamlException catch (e) {
      throw DecisionsFormatException('invalid YAML: ${e.message}');
    }
    if (doc == null) return empty;
    if (doc is! YamlMap) {
      throw const DecisionsFormatException('the file must be a map');
    }
    final root = doc;
    for (final k in root.keys) {
      if (k != 'decisions' && k != 'protest_outcomes') {
        throw DecisionsFormatException(
          'unknown key "$k" (expected decisions, protest_outcomes)',
        );
      }
    }
    Map<String, Object?> section(String key) {
      final v = root[key];
      if (v == null) return const {};
      if (v is! YamlMap) throw DecisionsFormatException('$key must be a map');
      return {for (final e in v.entries) '${e.key}': e.value};
    }

    T wireOf<T>(
      List<T> values,
      String Function(T) wire,
      Object? raw,
      String at,
    ) {
      for (final v in values) {
        if (wire(v) == raw) return v;
      }
      throw DecisionsFormatException(
        '$at: unknown value "$raw" (expected ${values.map(wire).join(' | ')})',
      );
    }

    final decisions = <String, Decision>{};
    section('decisions').forEach((id, raw) {
      if (raw is YamlMap) {
        for (final k in raw.keys) {
          if (k != 'decision' && k != 'note' && k != 'bracket_size') {
            throw DecisionsFormatException(
              'decisions.$id: unknown key "$k" (expected decision, note, '
              'bracket_size)',
            );
          }
        }
        final note = raw['note'];
        if (note != null && note is! String) {
          throw DecisionsFormatException('decisions.$id: note must be text');
        }
        final size = raw['bracket_size'];
        if (size != null && size is! int) {
          throw DecisionsFormatException(
            'decisions.$id: bracket_size must be a number',
          );
        }
        decisions[id] = Decision(
          wireOf(Resolution.values, (r) => r.wire, raw['decision'], id),
          note: note as String?,
          bracketSize: size as int?,
        );
      } else {
        decisions[id] = Decision(
          wireOf(Resolution.values, (r) => r.wire, raw, id),
        );
      }
      // bracket_size means something only for a programme without a
      // bracket_config (a format_param/bracket_size item takes the size of
      // its bracket_config): anywhere else it would be silently ignored.
      final d = decisions[id]!;
      if (id.startsWith('bracket_config_missing/')) {
        if (d.resolution != Resolution.formatParam || d.bracketSize == null) {
          throw DecisionsFormatException(
            'decisions.$id: must be {decision: format_param, bracket_size: N} '
            '(the bracket size of a programme without a bracket_config)',
          );
        }
      } else if (d.bracketSize != null) {
        throw DecisionsFormatException(
          'decisions.$id: bracket_size is only for bracket_config_missing/… '
          'decisions (a format_param/bracket_size item takes the size of its '
          'bracket_config)',
        );
      }
    });
    final outcomes = <String, ProtestOutcome>{
      for (final e in section('protest_outcomes').entries)
        e.key: wireOf(ProtestOutcome.values, (o) => o.wire, e.value, e.key),
    };
    return PrecheckDecisions(decisions: decisions, protestOutcomes: outcomes);
  }
}

// ---------------------------------------------------------------------------
// Checks

String _hash8(String s) =>
    sha256.convert(utf8.encode(s)).toString().substring(0, 8);

/// The item id of an unknown value found by the reader.
String issueItemId(ExportIssue i) =>
    'unknown_value/${i.path}/${i.field}/${_hash8('${i.rawValue}')}';

/// Qualification format of a discipline in the old app.
class _QualFormat {
  const _QualFormat(this.ends, this.maxPerEnd);
  final int ends;
  final int maxPerEnd;
}

const _qualFormats = {
  Discipline.puta: _QualFormat(7, 9),
  Discipline.qalqan: _QualFormat(7, 9),
  Discipline.jamby: _QualFormat(5, 5),
};

/// Imported disciplines (Orta Azia is hidden and not imported).
const _imported = [Discipline.puta, Discipline.jamby, Discipline.qalqan];

Map<int, int> _rounds(AthleteDoc a, Discipline d) => switch (d) {
  Discipline.puta => a.putaRounds,
  Discipline.jamby => a.jambyRounds,
  Discipline.qalqan => a.qalqanRounds,
  Discipline.ortaAzia => a.ortaAziaRounds,
};

int _total(AthleteDoc a, Discipline d) => switch (d) {
  Discipline.puta => a.totalPuta,
  Discipline.jamby => a.totalJamby,
  Discipline.qalqan => a.totalQalqan,
  Discipline.ortaAzia => a.totalOrtaAzia,
};

int? _ownShootOff(AthleteDoc a, Discipline d) => switch (d) {
  Discipline.puta => a.shootOffScorePuta,
  Discipline.jamby => a.shootOffScoreJamby,
  Discipline.qalqan => a.shootOffScoreQalqan,
  Discipline.ortaAzia => null,
};

int _sum(Iterable<int> xs) => xs.fold(0, (a, b) => a + b);

List<String> _sortedKeys(Map<String, Object?> m) => m.keys.toList()..sort();

/// Qualification checks over all athletes (keyed by document id).
List<PrecheckItem> qualificationItems(Map<String, AthleteDoc> athletes) {
  final items = <PrecheckItem>[];
  final ids = _sortedKeys(athletes);
  for (final id in ids) {
    final a = athletes[id]!;
    final path = 'athletes/$id';
    if (a.isTestData == true) {
      items.add(
        PrecheckItem(
          kind: 'test_athlete',
          path: path,
          level: ItemLevel.decision,
          message: 'athlete marked isTestData',
          suggested: Resolution.fix,
        ),
      );
    }
    for (final d in _imported) {
      final f = _qualFormats[d]!;
      final rounds = _rounds(a, d);
      final total = _total(a, d);
      if (rounds.isEmpty) {
        if (total != 0) {
          items.add(
            PrecheckItem(
              kind: 'total_mismatch',
              path: path,
              detail: d.wire,
              level: ItemLevel.decision,
              message: '${d.wire}: stored total $total, no ends entered',
            ),
          );
        }
        continue;
      }
      if (!a.disciplines.contains(d)) {
        items.add(
          PrecheckItem(
            kind: 'unregistered_results',
            path: path,
            detail: d.wire,
            level: ItemLevel.decision,
            message: '${d.wire}: ends entered, athlete not registered in it',
          ),
        );
      }
      final outside = [
        for (final n in rounds.keys)
          if (n < 1 || n > f.ends) n,
      ];
      final inside = rounds.length - outside.length;
      if (outside.isNotEmpty || inside != f.ends) {
        items.add(
          PrecheckItem(
            kind: 'end_count',
            path: path,
            detail: d.wire,
            level: ItemLevel.decision,
            message:
                '${d.wire}: $inside of ${f.ends} ends entered'
                '${outside.isEmpty ? '' : '; ends outside 1..${f.ends}: '
                          '${outside.join(', ')}'}',
          ),
        );
      }
      for (final e in rounds.entries) {
        if (e.value < 0 || e.value > f.maxPerEnd) {
          items.add(
            PrecheckItem(
              kind: 'end_range',
              path: path,
              detail: '${d.wire}/end_${e.key}',
              level: ItemLevel.decision,
              message:
                  '${d.wire} end ${e.key}: ${e.value} is outside '
                  '0..${f.maxPerEnd}',
            ),
          );
        }
      }
      final sum = _sum(rounds.values);
      if (sum != total) {
        items.add(
          PrecheckItem(
            kind: 'total_mismatch',
            path: path,
            detail: d.wire,
            level: ItemLevel.decision,
            message: '${d.wire}: ends sum to $sum, stored total is $total',
          ),
        );
      }
    }
    if (a.ortaAziaRounds.isNotEmpty || a.totalOrtaAzia != 0) {
      items.add(
        PrecheckItem(
          kind: 'orta_azia',
          path: path,
          level: ItemLevel.info,
          message: 'Orta Azia results (hidden discipline, not imported)',
        ),
      );
    }
    if (a.shootOffScore != null) {
      items.add(
        PrecheckItem(
          kind: 'legacy_shootoff',
          path: path,
          level: ItemLevel.info,
          message:
              'legacy shared shootOffScore ${a.shootOffScore} (the '
              'per-discipline fields win over it)',
        ),
      );
    }
  }

  // Qualification shoot-offs: a value must separate athletes with the same
  // total in the same discipline and category, and be unique among them.
  for (final d in _imported) {
    for (final id in ids) {
      final a = athletes[id]!;
      final so = _ownShootOff(a, d);
      if (so == null) continue;
      final peers = [
        for (final o in ids)
          if (o != id &&
              athletes[o]!.category == a.category &&
              _rounds(athletes[o]!, d).isNotEmpty &&
              _total(athletes[o]!, d) == _total(a, d))
            o,
      ];
      final String? problem;
      if (peers.isEmpty) {
        problem = 'no other athlete of the category has the same total';
      } else if (peers.any((o) => _ownShootOff(athletes[o]!, d) == so)) {
        problem = 'another athlete with the same total has the same value';
      } else {
        problem = null;
      }
      if (problem != null) {
        items.add(
          PrecheckItem(
            kind: 'qual_shootoff',
            path: 'athletes/$id',
            detail: d.wire,
            level: ItemLevel.decision,
            message:
                '${d.wire}: shoot-off value $so at total ${_total(a, d)}: '
                '$problem',
          ),
        );
      }
    }
  }
  return items;
}

/// A tie across the qualification cut (bracket size from `bracket_config`,
/// else 32) where nobody has a shoot-off value: the old app then ordered by
/// countback and name, a rule of the old app (a known_corrections category,
/// core spec §7.6). Info: compare reports what it changes.
List<PrecheckItem> cutItems(
  Map<String, AthleteDoc> athletes, {
  required Map<(Discipline, Category), int> sizes,
}) {
  final items = <PrecheckItem>[];
  for (final d in _imported) {
    for (final c in Category.values) {
      final size = sizes[(d, c)] ?? 32;
      final entrants = [
        for (final a in athletes.values)
          if (a.category == c && _rounds(a, d).isNotEmpty) a,
      ];
      if (entrants.length <= size) continue;
      final totals = [for (final a in entrants) _total(a, d)]
        ..sort((x, y) => y - x);
      final t = totals[size - 1];
      if (totals[size] != t) continue;
      final group = [
        for (final a in entrants)
          if (_total(a, d) == t) a,
      ];
      if (group.any((a) => (_ownShootOff(a, d) ?? a.shootOffScore) != null)) {
        continue; // shoot-off values present: qual_shootoff checks them
      }
      final above = totals.where((x) => x > t).length;
      items.add(
        PrecheckItem(
          kind: 'cut_tie',
          path: 'qualification_cut',
          detail: '${d.wire}/${c.wire}',
          level: ItemLevel.info,
          message:
              '${d.wire} ${c.wire}: ${group.length} athletes with total $t '
              'for ${size - above} place(s) at the cut of $size, no '
              'shoot-off values; the old app ordered them by countback, then '
              'name (a rule of the old app: known_corrections)',
        ),
      );
    }
  }
  return items;
}

/// Discipline and stage from a match id (`puta_mens_1_16_3`,
/// `orta_azia_womens_final_1`).
(Discipline?, String?) _fromMatchId(String id) {
  for (final d in Discipline.values) {
    final prefix = '${d.wire.toLowerCase().replaceAll(' ', '_')}_';
    if (!id.startsWith(prefix)) continue;
    final parts = id.substring(prefix.length).split('_');
    if (parts.length < 3) return (d, null);
    final rest = parts.sublist(1);
    final stage = (rest.first == 'final' || rest.first == 'third')
        ? rest.first
        : '${rest[0]}_${rest[1]}';
    return (d, stage);
  }
  return (null, null);
}

/// Duel checks of one match document.
List<PrecheckItem> duelItems(String id, MatchDoc m) {
  final items = <PrecheckItem>[];
  final path = 'matches/$id';
  final (idDiscipline, stage) = _fromMatchId(id);
  final discipline = m.discipline ?? idDiscipline;
  final n = discipline == Discipline.jamby ? 5 : 9;
  final reopened = m.reopenedAt != null;
  void add(
    String kind,
    String message, {
    String? detail,
    ItemLevel level = ItemLevel.decision,
  }) => items.add(
    PrecheckItem(
      kind: kind,
      path: path,
      detail: detail,
      level: level,
      message: message,
    ),
  );

  final roundNumbers = m.roundScores.keys.toList()..sort();
  for (final r in roundNumbers) {
    if (r < 1 || r > 3) {
      add('round_count', 'round $r outside 1..3', detail: 'round_$r');
    }
    final s = m.roundScores[r]!;
    for (final (k, v) in [(1, s.athlete1), (2, s.athlete2)]) {
      if (v != null && (v < 0 || v > n)) {
        add(
          'round_range',
          'round $r, athlete $k: $v is outside 0..$n',
          detail: 'round_$r/athlete_$k',
        );
      }
    }
  }
  if (m.status == MatchStatus.finished && m.roundScores.isNotEmpty) {
    final missing = [
      for (final r in [1, 2, 3])
        if (m.roundScores[r]?.athlete1 == null ||
            m.roundScores[r]?.athlete2 == null)
          r,
    ];
    if (missing.isNotEmpty) {
      add(
        'rounds_missing',
        'finished with round(s) ${missing.join(', ')} not entered',
      );
    }
  }

  final arrowRounds = m.arrowsByRound.keys.toList()..sort();
  for (final r in arrowRounds) {
    final a = m.arrowsByRound[r]!;
    for (final (k, shots) in [(1, a.athlete1), (2, a.athlete2)]) {
      final detail = 'round_$r/athlete_$k';
      if (shots.any((s) => s != 0 && s != 1)) {
        add(
          'shots_value',
          'round $r, athlete $k: shots must be 0 or 1, found '
              '${shots.where((s) => s != 0 && s != 1).toSet().join(', ')}',
          detail: detail,
        );
      }
      final current = k == 1
          ? m.roundScores[r]?.athlete1
          : m.roundScores[r]?.athlete2;
      if (current == null) {
        add(
          'stale_arrows',
          'round $r, athlete $k: ${shots.length} arrows but no current round '
              'score (left over from before a reopen)',
          detail: detail,
          level: ItemLevel.info,
        );
        continue;
      }
      final sum = _sum(shots);
      if (reopened && (shots.length != n || sum != current)) {
        add(
          'stale_arrows',
          'round $r, athlete $k: arrows (sum $sum) disagree with the round '
              'total $current re-entered after the reopen',
          detail: detail,
          level: ItemLevel.info,
        );
        continue;
      }
      if (shots.length != n) {
        add(
          'shots_length',
          'round $r, athlete $k: ${shots.length} arrows, the round has $n',
          detail: detail,
        );
      }
      if (sum != current) {
        add(
          'shots_sum',
          'round $r, athlete $k: shots sum to $sum, stored round total is '
              '$current',
          detail: detail,
        );
      }
    }
  }

  if (m.roundScores.isNotEmpty) {
    for (final (k, stored) in [(1, m.score1), (2, m.score2)]) {
      final sum = _sum([
        for (final s in m.roundScores.values)
          ?(k == 1 ? s.athlete1 : s.athlete2),
      ]);
      if (sum != stored) {
        add(
          'score_sum',
          'athlete $k: rounds sum to $sum, stored score is $stored',
          detail: 'athlete_$k',
        );
      }
    }
  }

  final isEnd = stage == 'final' || stage == 'third';
  switch (m.status) {
    case MatchStatus.finished:
      final w = m.winnerId;
      if (w == null) {
        add('winner', 'finished without a winner');
      } else if (w != m.athlete1Id && w != m.athlete2Id) {
        add('winner', 'the winner is neither athlete of the match');
      } else if (m.athlete1Id == null || m.athlete2Id == null) {
        if (m.roundScores.isNotEmpty || m.score1 != 0 || m.score2 != 0) {
          add('winner', 'a bye (one slot empty) with scores');
        } else {
          add(
            'bye',
            'slot ${m.athlete1Id == null ? 1 : 2} is empty (a bye): the '
                'other athlete goes on; the core decides it as a bye, nothing '
                'is imported for it',
            level: ItemLevel.info,
          );
        }
      } else if (m.roundScores.isEmpty && m.score1 == 0 && m.score2 == 0) {
        add(
          'winner_without_score',
          'winner without a score (imported as legacy_no_score)',
          level: ItemLevel.info,
        );
      } else if (m.score1 != m.score2) {
        final expected = m.score1 > m.score2 ? m.athlete1Id : m.athlete2Id;
        if (w != expected) {
          add(
            'winner',
            'score ${m.score1}:${m.score2}, the winner is the lower one',
          );
        } else if (m.shootOff1 != null || m.shootOff2 != null) {
          add(
            'winner',
            'score ${m.score1}:${m.score2} decided the match, but a '
                'shoot-off is stored',
          );
        }
      } else {
        final s1 = m.shootOff1;
        final s2 = m.shootOff2;
        if (s1 == null || s2 == null || s1 == s2) {
          add(
            'winner',
            'score ${m.score1}:${m.score2} and the shoot-off '
                '(${s1 ?? '-'}:${s2 ?? '-'}) does not decide the winner',
          );
        } else if (w != (s1 > s2 ? m.athlete1Id : m.athlete2Id)) {
          add('winner', 'shoot-off $s1:$s2, the winner is the lower one');
        }
      }
    case MatchStatus.pending || MatchStatus.inProgress:
      if (isEnd && m.roundScores.isEmpty) {
        add(
          'match_not_played',
          '$stage did not take place (status ${m.status!.wire})',
          level: ItemLevel.info,
        );
      } else {
        add('match_unfinished', 'match not finished (${m.status!.wire})');
      }
    case null:
      break; // an unknown status is already an issue
  }
  if (m.liveRound != null) {
    add(
      'live_round',
      'a live round in progress was left in the document',
      level: ItemLevel.info,
    );
  }
  return items;
}

/// The preset bracket size of the imported disciplines (fixed 32).
const presetBracketSizeForPrecheck = 32;

bool _powerOfTwo(int n) => n >= 2 && (n & (n - 1)) == 0;

/// A `format_param` item `bracket_size/<Discipline>/<Category>` for every
/// programme whose `bracket_config` size is not the preset's 32 (the old app
/// offers 4, 8, 16 and 32). Decided `format_param`, the import gives that
/// programme a bracket of that size (fixed, in the tournament's params).
List<PrecheckItem> bracketSizeItems(FirestoreExport ex) => [
  for (final id in _sortedKeys(ex.bracketConfigs))
    if (ex.bracketConfigs[id]! case final b
        when b.discipline != null &&
            _imported.contains(b.discipline) &&
            b.category != null &&
            b.size != presetBracketSizeForPrecheck)
      PrecheckItem(
        kind: 'format_param',
        path: 'bracket_size',
        detail: '${b.discipline!.wire}/${b.category!.wire}',
        level: ItemLevel.decision,
        message:
            '${b.discipline!.wire} ${b.category!.wire}: bracket_config/$id has '
            'size ${b.size} (start stage ${b.startStage?.wire ?? '?'}), the '
            'preset has a fixed $presetBracketSizeForPrecheck. '
            '${_powerOfTwo(b.size) ? 'Proposed: import this programme with bracket_size fixed ${b.size}' : 'The core needs a power of two: no proposal'}',
        suggested: _powerOfTwo(b.size) ? Resolution.formatParam : null,
      ),
];

/// A decision item `bracket_config_missing/bracket_config/<D>/<C>` for every
/// imported programme (athletes with results in a discipline and category)
/// without a `bracket_config` document. The import refuses it until it is
/// decided `{decision: format_param, bracket_size: N}` (N a power of two).
List<PrecheckItem> bracketConfigMissingItems(FirestoreExport ex) {
  final programmes = <(Discipline, Category)>{
    for (final a in ex.athletes.values)
      if (a.isTestData != true && a.category != null)
        for (final d in _imported)
          if (a.disciplines.contains(d) && _rounds(a, d).isNotEmpty)
            (d, a.category!),
  };
  final configured = {
    for (final b in ex.bracketConfigs.values)
      if (b.discipline != null && b.category != null)
        (b.discipline!, b.category!),
  };
  return [
    for (final d in _imported)
      for (final c in Category.values)
        if (programmes.contains((d, c)) && !configured.contains((d, c)))
          PrecheckItem(
            kind: 'bracket_config_missing',
            path: 'bracket_config',
            detail: '${d.wire}/${c.wire}',
            level: ItemLevel.decision,
            message:
                '${d.wire} ${c.wire}: no bracket_config document; decide the '
                'bracket size: {decision: format_param, bracket_size: N} '
                '(N a power of two; the preset has $presetBracketSizeForPrecheck)',
          ),
  ];
}

/// All findings for an export, in a stable order.
List<PrecheckItem> precheckItems(FirestoreExport ex) {
  final items = <PrecheckItem>[];

  // Format: qualification is stored as end totals.
  for (final d in _imported) {
    if (ex.athletes.values.any((a) => _rounds(a, d).isNotEmpty)) {
      final f = _qualFormats[d]!;
      items.add(
        PrecheckItem(
          kind: 'format_param',
          path: 'qualification_input',
          detail: d.wire,
          level: ItemLevel.decision,
          message:
              '${d.wire} qualification is stored as one end total per end '
              '(${f.ends} ends, 0..${f.maxPerEnd}), no arrows. Proposed: '
              'import qualification with input end_total',
          suggested: Resolution.formatParam,
        ),
      );
    }
  }

  items.addAll(bracketSizeItems(ex));
  items.addAll(bracketConfigMissingItems(ex));
  items.addAll(qualificationItems(ex.athletes));
  items.addAll(
    cutItems(
      ex.athletes,
      sizes: {
        for (final b in ex.bracketConfigs.values)
          if (b.discipline != null && b.category != null)
            (b.discipline!, b.category!): b.size,
      },
    ),
  );
  for (final id in _sortedKeys(ex.matches)) {
    items.addAll(duelItems(id, ex.matches[id]!));
  }

  for (final id in _sortedKeys(ex.protests)) {
    final p = ex.protests[id]!;
    final what =
        '${p.recordType?.wire ?? '?'} protest '
        '(${p.discipline?.wire ?? '?'} ${p.category?.wire ?? '?'}, '
        'record ${p.recordType == ProtestRecordType.match ? 'matches' : 'athletes'}'
        '/${p.recordId})';
    switch (p.status) {
      case ProtestStatus.resolved:
        items.add(
          PrecheckItem(
            kind: 'protest_outcome',
            path: 'protests/$id',
            level: ItemLevel.protest,
            message:
                'resolved $what; the old app stores no outcome: set '
                'protest_outcomes.$id',
            protestId: id,
          ),
        );
      case ProtestStatus.pending:
        items.add(
          PrecheckItem(
            kind: 'protest_pending',
            path: 'protests/$id',
            level: ItemLevel.decision,
            message: 'pending $what, never resolved',
          ),
        );
      case null:
        break; // an issue
    }
  }

  for (final i in ex.issues) {
    items.add(
      PrecheckItem(
        kind: 'unknown_value',
        path: i.path,
        detail: '${i.field}/${_hash8('${i.rawValue}')}',
        level: ItemLevel.decision,
        message: 'field ${i.field}: ${i.message}',
      ),
    );
  }

  for (final w in ex.warnings) {
    final expected =
        w.level == WarningLevel.info || w.path.startsWith('archives/');
    items.add(
      PrecheckItem(
        kind: 'warning',
        path: w.path,
        detail: _hash8(w.message),
        level: expected ? ItemLevel.info : ItemLevel.decision,
        message: w.message,
      ),
    );
  }

  for (final id in _sortedKeys(ex.archives)) {
    items.add(
      PrecheckItem(
        kind: 'archive',
        path: 'archives/$id',
        level: ItemLevel.info,
        message:
            'archive with ${ex.archiveResults[id]?.length ?? 0} result(s); '
            'not imported',
      ),
    );
  }
  return items;
}

// ---------------------------------------------------------------------------
// Decisions and report

class PrecheckResult {
  PrecheckResult({
    required this.items,
    required this.decisions,
    required this.unresolved,
    required this.staleDecisions,
    required this.staleProtestOutcomes,
  });

  final List<PrecheckItem> items;
  final PrecheckDecisions decisions;

  /// Items that still need a decision or a protest outcome.
  final List<PrecheckItem> unresolved;

  /// Decision ids that match no item needing a decision.
  final List<String> staleDecisions;

  /// Protest ids with an outcome that match no resolved protest.
  final List<String> staleProtestOutcomes;

  int get exitCode => unresolved.isEmpty ? ExitCodes.ok : ExitCodes.unresolved;
}

/// Matches decisions to items. A `format_param` decision on an item that is
/// not a format question is a [DecisionsFormatException].
PrecheckResult evaluate(List<PrecheckItem> items, PrecheckDecisions d) {
  for (final i in items) {
    if (i.kind != 'format_param' &&
        i.kind != 'bracket_config_missing' &&
        d.decisions[i.id]?.resolution == Resolution.formatParam) {
      throw DecisionsFormatException(
        '${i.id}: format_param is only for format_param items (use '
        'data_error or fix)',
      );
    }
  }
  final decisionIds = {
    for (final i in items)
      if (i.level == ItemLevel.decision) i.id,
  };
  final protestIds = {
    for (final i in items)
      if (i.level == ItemLevel.protest) i.protestId!,
  };
  return PrecheckResult(
    items: items,
    decisions: d,
    unresolved: [
      for (final i in items)
        if ((i.level == ItemLevel.decision && !d.decisions.containsKey(i.id)) ||
            (i.level == ItemLevel.protest &&
                !d.protestOutcomes.containsKey(i.protestId)))
          i,
    ],
    staleDecisions: [
      for (final k in d.decisions.keys.toList()..sort())
        if (!decisionIds.contains(k)) k,
    ],
    staleProtestOutcomes: [
      for (final k in d.protestOutcomes.keys.toList()..sort())
        if (!protestIds.contains(k)) k,
    ],
  );
}

String _cell(String s) => s.replaceAll('|', r'\|').replaceAll('\n', ' ');

/// `precheck_report.md`. Names never appear: only ids, numbers and enums.
String renderReport(
  PrecheckResult r,
  FirestoreExport ex, {
  required String decisionsSource,
}) {
  final b = StringBuffer()
    ..writeln('# Precheck report')
    ..writeln()
    ..writeln(
      'Export: manifest verified — ${ex.manifest.files.length} files, '
      'SHA-256 of every file matches; documents: '
      '${ex.manifest.collections.entries.map((e) => '${e.key} ${e.value.documents}').join(', ')}.',
    )
    ..writeln()
    ..writeln('Decisions: $decisionsSource.')
    ..writeln();
  final pendingDecisions = r.unresolved
      .where((i) => i.level == ItemLevel.decision)
      .toList();
  final pendingProtests = r.unresolved
      .where((i) => i.level == ItemLevel.protest)
      .toList();
  if (r.unresolved.isEmpty) {
    b.writeln('**Status: all items decided (exit 0).**');
  } else {
    b.writeln(
      '**Status: UNRESOLVED — ${pendingDecisions.length} item(s) need a '
      'decision, ${pendingProtests.length} protest(s) need an outcome '
      '(exit 2).**',
    );
  }
  b.writeln();

  b
    ..writeln('## Needs a decision (${pendingDecisions.length})')
    ..writeln();
  if (pendingDecisions.isNotEmpty) {
    b
      ..writeln('| id | finding | proposed |')
      ..writeln('|---|---|---|');
    for (final i in pendingDecisions) {
      b.writeln(
        '| `${i.id}` | ${_cell(i.message)} | ${i.suggested?.wire ?? ''} |',
      );
    }
    b.writeln();
  }

  b
    ..writeln('## Protest outcomes needed (${pendingProtests.length})')
    ..writeln();
  for (final i in pendingProtests) {
    b.writeln('- `${i.id}`: ${_cell(i.message)}');
  }
  if (pendingProtests.isNotEmpty) b.writeln();

  final decided = [
    for (final i in r.items)
      if (!r.unresolved.contains(i) && i.level != ItemLevel.info) i,
  ];
  b
    ..writeln('## Decided (${decided.length})')
    ..writeln();
  for (final i in decided) {
    final String what;
    if (i.level == ItemLevel.protest) {
      what = 'outcome ${r.decisions.protestOutcomes[i.protestId]!.wire}';
    } else {
      final d = r.decisions.decisions[i.id]!;
      what = '${d.resolution.wire}${d.note == null ? '' : ' (with a note)'}';
    }
    b.writeln('- `${i.id}`: $what — ${_cell(i.message)}');
  }
  if (decided.isNotEmpty) b.writeln();

  final info = r.items.where((i) => i.level == ItemLevel.info).toList();
  b
    ..writeln('## Info, no action (${info.length})')
    ..writeln();
  for (final i in info) {
    b.writeln('- `${i.id}`: ${_cell(i.message)}');
  }
  if (info.isNotEmpty) b.writeln();

  if (r.staleDecisions.isNotEmpty || r.staleProtestOutcomes.isNotEmpty) {
    b
      ..writeln('## Decisions matching no item')
      ..writeln();
    for (final k in r.staleDecisions) {
      b.writeln('- decisions: `$k`');
    }
    for (final k in r.staleProtestOutcomes) {
      b.writeln('- protest_outcomes: `$k`');
    }
    b.writeln();
  }

  if (r.unresolved.isNotEmpty) {
    b
      ..writeln('## Template for precheck_decisions.yaml')
      ..writeln()
      ..writeln(
        'Uncomment each line, choose the decision, add it to the decisions '
        'file and run precheck again. Nothing is pre-decided. `format_param` '
        'is accepted only on `format_param/...` items.',
      )
      ..writeln()
      ..writeln(
        'Note: warning ids (`warning/<path>/<hash>`) hash the warning text; '
        'a tool version that rewords a warning gives it a new id, and the '
        'old decision then shows under "Decisions matching no item".',
      )
      ..writeln()
      ..writeln('```yaml');
    if (pendingDecisions.isNotEmpty) {
      b.writeln('decisions:');
      for (final i in pendingDecisions) {
        final proposed = i.suggested == null
            ? ''
            : '  (proposed: ${i.suggested!.wire})';
        b.writeln('  # "${i.id}": data_error | format_param | fix$proposed');
      }
    }
    if (pendingProtests.isNotEmpty) {
      b.writeln('protest_outcomes:');
      for (final i in pendingProtests) {
        b.writeln('  # "${i.protestId}": upheld | rejected');
      }
    }
    b.writeln('```');
  }
  return b.toString();
}

/// Prints every masked value in clear, to [err] only (`--reveal-values`).
void revealValues(FirestoreExport ex, StringSink err) {
  final lines = <String>[
    for (final i in ex.issues)
      '${maskValue(i.rawValue)} = ${jsonEncode('${i.rawValue}')}  '
          '(${i.path}, field ${i.field})',
    for (final w in ex.warnings)
      if (w.rawValue != null)
        '${maskValue(w.rawValue)} = ${jsonEncode('${w.rawValue}')}  '
            '(${w.path})',
  ];
  err.writeln(
    lines.isEmpty
        ? 'precheck: no masked values'
        : 'precheck: masked values (stderr only, not in the report):',
  );
  for (final l in lines) {
    err.writeln('  $l');
  }
}

/// `atyrau precheck <export> [--report] [--decisions] [--reveal-values]`.
Future<int> precheckCommand(
  CommandArgs args,
  StringSink out,
  StringSink err,
) async {
  final a = args as PrecheckArgs;
  final ex = readExport(a.exportDir);
  final file = File(a.decisions);
  final PrecheckDecisions decisions;
  final String source;
  if (file.existsSync()) {
    decisions = PrecheckDecisions.parse(file.readAsStringSync());
    source =
        '${a.decisions} (${decisions.decisions.length} decision(s), '
        '${decisions.protestOutcomes.length} protest outcome(s))';
  } else {
    decisions = PrecheckDecisions.empty;
    source = '${a.decisions} (not found: no decisions yet)';
  }
  if (a.revealValues) revealValues(ex, err);
  final result = evaluate(precheckItems(ex), decisions);
  File(
    a.report,
  ).writeAsStringSync(renderReport(result, ex, decisionsSource: source));
  final info = result.items.where((i) => i.level == ItemLevel.info).length;
  final stale =
      result.staleDecisions.length + result.staleProtestOutcomes.length;
  if (stale > 0) {
    out.writeln(
      'precheck: $stale decision(s) match no item (listed in the report)',
    );
  }
  out.writeln(
    result.unresolved.isEmpty
        ? 'precheck: all ${result.items.length - info} item(s) decided, '
              '$info info; report ${a.report}'
        : 'precheck: ${result.unresolved.length} unresolved item(s) of '
              '${result.items.length - info}, $info info; report ${a.report}',
  );
  return result.exitCode;
}
