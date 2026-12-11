/// Typed documents of the old app's Firestore export.
///
/// The shapes come from the old app's code (lib/**/*.dart, tools/*.mjs), not
/// from data. Parsing is strict about JSON types (an error naming the
/// document and field), records an unknown enum value as an [ExportIssue]
/// (the field parses as null, the rest of the document is kept) and is loud
/// about unknown fields (a warning naming the document), so nothing in an
/// export is dropped silently. See the field table in the task 3 report for
/// where each field is read and written in the old code.
library;

import 'dart:convert';

import 'package:crypto/crypto.dart';

/// How much an [ExportWarning] matters.
enum WarningLevel {
  /// Expected in genuine exports; recorded so nothing is dropped silently.
  info,

  /// Something the code of the old app does not explain.
  warning,
}

/// How a raw value appears in messages, reports and files: never the value
/// itself (an unknown value may be free text, even a name), only a stable
/// hash and its length. `atyrau precheck --reveal-values` prints the raw
/// values to stderr.
String maskValue(Object? raw) {
  final text = '$raw';
  return 'value #${sha256.convert(utf8.encode(text)).toString().substring(0, 8)}'
      ' (${text.length} chars)';
}

/// A non-fatal finding while reading an export.
class ExportWarning {
  const ExportWarning(
    this.path,
    this.message, {
    this.level = WarningLevel.warning,
    this.rawValue,
  });

  /// The raw value the warning is about, when it names one ([message] shows
  /// it masked). Never print it.
  final Object? rawValue;

  /// Document path, e.g. `matches/puta_mens_1_16_3` or
  /// `archives/T_1/results/abc`.
  final String path;
  final String message;
  final WarningLevel level;

  @override
  String toString() =>
      level == WarningLevel.info ? '$path: (info) $message' : '$path: $message';
}

/// A value the tool does not know (an enum value outside what the old code
/// writes). The document still parses, with the field null (or, for a list,
/// without the element). Precheck lists every issue as unresolved; import
/// refuses only when an affected document is in scope.
class ExportIssue {
  const ExportIssue(this.path, this.field, this.rawValue, this.message);

  /// Document path (judges use their pseudonym, see [judgeLabel]).
  final String path;

  /// Field name, e.g. `category` or `disciplines`.
  final String field;

  /// The value as stored in the export.
  final Object? rawValue;
  final String message;

  @override
  String toString() => '$path: field $field: $message';
}

/// Collects warnings and issues during a read.
class WarningSink {
  final List<ExportWarning> items = [];
  final List<ExportIssue> issues = [];

  void add(
    String path,
    String message, {
    WarningLevel level = WarningLevel.warning,
    Object? rawValue,
  }) =>
      items.add(ExportWarning(path, message, level: level, rawValue: rawValue));

  void info(String path, String message) =>
      add(path, message, level: WarningLevel.info);

  void issue(String path, String field, Object? raw, String message) =>
      issues.add(ExportIssue(path, field, raw, message));
}

/// A document that does not have the shape the old app writes.
class FirestoreFormatException implements Exception {
  const FirestoreFormatException(this.path, this.message);

  /// Document path (with the field name in [message]).
  final String path;
  final String message;

  @override
  String toString() => '$path: $message';
}

/// An enum stored as a string in Firestore.
abstract interface class WireEnum {
  String get wire;
}

enum Discipline implements WireEnum {
  puta('Puta'),
  jamby('Jamby'),
  qalqan('Qalqan'),
  ortaAzia('Orta Azia');

  const Discipline(this.wire);
  @override
  final String wire;
}

enum Category implements WireEnum {
  mens('Mens'),
  womens('Womens');

  const Category(this.wire);
  @override
  final String wire;
}

/// Bracket stage as stored in `matches.stage` and `bracket_config.startStage`.
enum MatchStage implements WireEnum {
  r32('1_32'),
  r16('1_16'),
  r8('1_8'),
  r4('1_4'),
  semi('1_2'),
  third('third'),
  finalStage('final');

  const MatchStage(this.wire);
  @override
  final String wire;
}

enum MatchStatus implements WireEnum {
  pending('pending'),
  inProgress('in_progress'),
  finished('finished');

  const MatchStatus(this.wire);
  @override
  final String wire;
}

enum ProtestStatus implements WireEnum {
  pending('pending'),
  resolved('resolved');

  const ProtestStatus(this.wire);
  @override
  final String wire;
}

enum ProtestRecordType implements WireEnum {
  match('match'),
  qualification('qualification');

  const ProtestRecordType(this.wire);
  @override
  final String wire;
}

enum JudgeRole implements WireEnum {
  admin('admin'),
  judge('judge');

  const JudgeRole(this.wire);
  @override
  final String wire;
}

/// A Firestore timestamp as `JSON.stringify` writes it in the export
/// (`{seconds, nanoseconds}` plus `type` in current SDKs).
class FsTimestamp {
  const FsTimestamp(this.seconds, this.nanoseconds);

  final int seconds;
  final int nanoseconds;

  DateTime get utc => DateTime.fromMicrosecondsSinceEpoch(
    seconds * 1000000 + nanoseconds ~/ 1000,
    isUtc: true,
  );

  @override
  bool operator ==(Object other) =>
      other is FsTimestamp &&
      other.seconds == seconds &&
      other.nanoseconds == nanoseconds;

  @override
  int get hashCode => Object.hash(seconds, nanoseconds);

  @override
  String toString() => utc.toIso8601String();
}

String _typeName(Object? v) => switch (v) {
  null => 'null',
  String() => 'string',
  bool() => 'boolean',
  int() => 'integer',
  num() => 'non-integer number',
  List() => 'list',
  Map() => 'object',
  _ => v.runtimeType.toString(),
};

/// Reads the fields of one document, tracking which keys were consumed so
/// [finish] can warn about the rest.
class FieldReader {
  FieldReader(this.path, Object? raw, this.warnings)
    : _map = raw is Map<String, dynamic>
          ? raw
          : throw FirestoreFormatException(
              path,
              'expected an object, got ${_typeName(raw)}',
            );

  final String path;
  final WarningSink warnings;
  final Map<String, dynamic> _map;
  final Set<String> _seen = {};

  FirestoreFormatException _bad(String key, String expected, Object? got) =>
      FirestoreFormatException(
        path,
        'field $key: expected $expected, got ${_typeName(got)}',
      );

  Object? _take(String key) {
    _seen.add(key);
    return _map[key];
  }

  /// True when the key is present (even with a null value).
  bool has(String key) => _map.containsKey(key);

  String string(String key) {
    final v = _take(key);
    if (v == null) {
      throw FirestoreFormatException(path, 'missing required field $key');
    }
    if (v is! String) throw _bad(key, 'string', v);
    return v;
  }

  String stringOr(String key, String fallback) => stringOrNull(key) ?? fallback;

  String? stringOrNull(String key) {
    final v = _take(key);
    if (v == null) return null;
    if (v is! String) throw _bad(key, 'string', v);
    return v;
  }

  int? intOrNull(String key) => _int(key, _take(key));

  int _intRequired(String key, Object? v) =>
      _int(key, v) ?? (throw _bad(key, 'integer', v));

  int intOr(String key, int fallback) => intOrNull(key) ?? fallback;

  int integer(String key) {
    final v = _take(key);
    if (v == null) {
      throw FirestoreFormatException(path, 'missing required field $key');
    }
    return _intRequired(key, v);
  }

  int? _int(String key, Object? v) {
    if (v == null) return null;
    if (v is int) return v;
    if (v is double && v == v.truncateToDouble()) return v.toInt();
    throw _bad(key, 'integer', v);
  }

  bool? boolOrNull(String key) {
    final v = _take(key);
    if (v == null) return null;
    if (v is! bool) throw _bad(key, 'boolean', v);
    return v;
  }

  FsTimestamp? timeOrNull(String key) {
    final v = _take(key);
    if (v == null) return null;
    if (v is Map<String, dynamic>) {
      final s = v['seconds'] ?? v['_seconds'];
      final n = v['nanoseconds'] ?? v['_nanoseconds'];
      if (s is int && n is int) return FsTimestamp(s, n);
    }
    throw _bad(key, 'timestamp {seconds, nanoseconds}', v);
  }

  /// A required enum field. Missing or not a string is an error; an unknown
  /// value is recorded as an [ExportIssue] and returns null.
  T? enumValue<T extends WireEnum>(String key, List<T> values) {
    final raw = string(key);
    return _enumFrom(key, raw, values);
  }

  /// An optional enum field; an unknown value is an [ExportIssue] (null).
  T? enumOrNull<T extends WireEnum>(String key, List<T> values) {
    final raw = stringOrNull(key);
    if (raw == null) return null;
    return _enumFrom(key, raw, values);
  }

  T? _enumFrom<T extends WireEnum>(String key, String raw, List<T> values) {
    final v = wireValue(raw, values);
    if (v == null) unknownValue(key, raw, values);
    return v;
  }

  /// An optional enum field with the old app's default when absent; an
  /// unknown value is an [ExportIssue] (null).
  T? enumOr<T extends WireEnum>(String key, List<T> values, T fallback) {
    final raw = stringOrNull(key);
    if (raw == null) return fallback;
    return _enumFrom(key, raw, values);
  }

  /// A list of enum values; unknown elements are left out, each recorded as
  /// an [ExportIssue].
  List<T> enumList<T extends WireEnum>(String key, List<T> values) => [
    for (final raw in stringListOrNull(key) ?? const <String>[])
      ?_enumFrom(key, raw, values),
  ];

  /// Records [raw] as an unknown value of [key].
  void unknownValue<T extends WireEnum>(
    String key,
    String raw,
    List<T> values,
  ) => warnings.issue(
    path,
    key,
    raw,
    'unknown ${maskValue(raw)} '
    '(expected one of ${values.map((e) => e.wire).join(', ')})',
  );

  List<Object?>? _listOrNull(String key) {
    final v = _take(key);
    if (v == null) return null;
    if (v is! List<dynamic>) throw _bad(key, 'list', v);
    return v;
  }

  List<int> intList(String key) {
    final raw = _listOrNull(key);
    if (raw == null) return const [];
    return [for (final e in raw) _intRequired(key, e)];
  }

  List<String>? stringListOrNull(String key) {
    final raw = _listOrNull(key);
    if (raw == null) return null;
    return [
      for (final e in raw)
        e is String ? e : throw _bad(key, 'list of strings', e),
    ];
  }

  /// A nested object as its own reader; its path is `$path/$key`.
  FieldReader? childOrNull(String key) {
    final v = _take(key);
    if (v == null) return null;
    return FieldReader('$path/$key', v, warnings);
  }

  /// The raw entries of a nested object (for maps keyed by dynamic ids).
  Map<String, Object?>? mapOrNull(String key) {
    final v = _take(key);
    if (v == null) return null;
    if (v is! Map<String, dynamic>) throw _bad(key, 'object', v);
    return v;
  }

  /// Warns about every key that was never read.
  void finish() {
    for (final k in _map.keys) {
      if (!_seen.contains(k)) warnings.add(path, 'unknown field "$k"');
    }
  }
}

/// The enum value whose wire form is [raw], or null.
T? wireValue<T extends WireEnum>(
  String raw,
  List<T> values, {
  bool ignoreCase = false,
}) {
  final key = ignoreCase ? raw.toLowerCase() : raw;
  for (final e in values) {
    if ((ignoreCase ? e.wire.toLowerCase() : e.wire) == key) return e;
  }
  return null;
}

/// The category segment of a match id (`{discipline}_{category}_{stage}_{n}`,
/// discipline lowercase with spaces as `_`, e.g. `orta_azia_mens_1_8_2`),
/// read case-insensitively; null when the id does not look like that.
Category? categoryFromMatchId(String matchId) {
  for (final d in Discipline.values) {
    final prefix = '${d.wire.toLowerCase().replaceAll(' ', '_')}_';
    if (matchId.startsWith(prefix)) {
      final segment = matchId.substring(prefix.length).split('_').first;
      return wireValue(segment, Category.values, ignoreCase: true);
    }
  }
  return null;
}

/// Parses a `{"<int>": <int>}` map of round scores.
Map<int, int> _roundMap(
  FieldReader r,
  String key,
  RegExp keyPattern,
  String keyShape,
) {
  final raw = r.mapOrNull(key);
  if (raw == null) return const {};
  final out = <int, int>{};
  for (final e in raw.entries) {
    final m = keyPattern.firstMatch(e.key);
    if (m == null) {
      throw FirestoreFormatException(
        r.path,
        'field $key: round key "${e.key}" does not look like $keyShape',
      );
    }
    final v = e.value;
    if (v == null) {
      // An unset round: same as absent in the old code.
      r.warnings.info(r.path, 'field $key.${e.key} is null, read as not set');
      continue;
    }
    if (v is! int) {
      throw FirestoreFormatException(
        r.path,
        'field $key.${e.key}: expected integer, got ${_typeName(v)}',
      );
    }
    out[int.parse(m.group(1)!)] = v;
  }
  return Map.unmodifiable(
    Map.fromEntries(out.entries.toList()..sort((a, b) => a.key - b.key)),
  );
}

final _putaKey = RegExp(r'^r(\d+)$');
final _roundKey = RegExp(r'^round_(\d+)$');

/// `athletes/{id}`, `archives/{id}/results/{id}` and the `athlete1Data` /
/// `athlete2Data` snapshots inside matches (which add `rank`).
///
/// Qualification results are stored as one integer per round, not per arrow:
/// there are no `shots` in athlete documents.
class AthleteDoc {
  const AthleteDoc({
    required this.fullName,
    required this.country,
    required this.category,
    required this.disciplines,
    required this.targetAssignment,
    this.targetPuta,
    this.targetJamby,
    this.targetQalqan,
    this.createdAt,
    this.totalPuta = 0,
    this.totalJamby = 0,
    this.totalQalqan = 0,
    this.totalOrtaAzia = 0,
    this.lastCompletedRound,
    this.lastCompletedRoundJamby,
    this.lastCompletedRoundOrta,
    this.lastCompletedRoundQalqan,
    this.isFinished,
    this.isFinishedJamby,
    this.isFinishedOrta,
    this.isFinishedQalqan,
    this.putaRounds = const {},
    this.jambyRounds = const {},
    this.qalqanRounds = const {},
    this.ortaAziaRounds = const {},
    this.shootOffScore,
    this.shootOffScorePuta,
    this.shootOffScoreJamby,
    this.shootOffScoreQalqan,
    this.photoUrl,
    this.lastEnteredBy,
    this.lastEnteredAt,
    this.isTestData,
    this.rank,
    this.nysanaId,
  });

  /// Contains personal data — never print.
  final String fullName;
  final String country;

  /// Null when the stored value is unknown (see [ExportIssue]).
  final Category? category;

  /// Unknown values are left out (each one is an [ExportIssue]).
  final List<Discipline> disciplines;

  /// Legacy shared target position ("12A"); '' when not assigned.
  final String targetAssignment;
  final String? targetPuta;
  final String? targetJamby;
  final String? targetQalqan;
  final FsTimestamp? createdAt;
  final int totalPuta;
  final int totalJamby;
  final int totalQalqan;
  final int totalOrtaAzia;

  /// Puta progress (the historical name without a suffix).
  final int? lastCompletedRound;
  final int? lastCompletedRoundJamby;
  final int? lastCompletedRoundOrta;
  final int? lastCompletedRoundQalqan;
  final bool? isFinished;
  final bool? isFinishedJamby;
  final bool? isFinishedOrta;
  final bool? isFinishedQalqan;

  /// Round number to hits. Puta keys are `r1..r7`, the others `round_1..`.
  final Map<int, int> putaRounds;
  final Map<int, int> jambyRounds;
  final Map<int, int> qalqanRounds;
  final Map<int, int> ortaAziaRounds;

  /// Legacy shared shoot-off value; the per-discipline fields win over it.
  final int? shootOffScore;
  final int? shootOffScorePuta;
  final int? shootOffScoreJamby;
  final int? shootOffScoreQalqan;
  final String? photoUrl;

  /// Judge email. Contains personal data — never print.
  final String? lastEnteredBy;
  final FsTimestamp? lastEnteredAt;
  final bool? isTestData;

  /// The person's Nysana ID (`KZ-10004`), when ALTYN ORDA stores it (task T02
  /// of the system map); absent in Atyrau.
  final String? nysanaId;

  /// Seed rank; only present in the athlete snapshots inside matches.
  final int? rank;

  static AthleteDoc parse(
    String path,
    Object? raw,
    WarningSink warnings, {
    bool embedded = false,
  }) {
    final r = FieldReader(path, raw, warnings);
    final doc = AthleteDoc(
      fullName: r.string('fullName'),
      country: r.stringOr('country', ''),
      category: r.enumValue('category', Category.values),
      disciplines: r.enumList('disciplines', Discipline.values),
      targetAssignment: r.stringOr('targetAssignment', ''),
      targetPuta: r.stringOrNull('target_puta'),
      targetJamby: r.stringOrNull('target_jamby'),
      targetQalqan: r.stringOrNull('target_qalqan'),
      createdAt: r.timeOrNull('createdAt'),
      totalPuta: r.intOr('total_puta', 0),
      totalJamby: r.intOr('total_jamby', 0),
      totalQalqan: r.intOr('total_qalqan', 0),
      totalOrtaAzia: r.intOr('total_orta_azia', 0),
      lastCompletedRound: r.intOrNull('last_completed_round'),
      lastCompletedRoundJamby: r.intOrNull('last_completed_round_jamby'),
      lastCompletedRoundOrta: r.intOrNull('last_completed_round_orta'),
      lastCompletedRoundQalqan: r.intOrNull('last_completed_round_qalqan'),
      isFinished: r.boolOrNull('isFinished'),
      isFinishedJamby: r.boolOrNull('isFinishedJamby'),
      isFinishedOrta: r.boolOrNull('isFinishedOrta'),
      isFinishedQalqan: r.boolOrNull('isFinishedQalqan'),
      putaRounds: _roundMap(r, 'puta_rounds', _putaKey, '"r<N>"'),
      jambyRounds: _roundMap(r, 'jamby_rounds', _roundKey, '"round_<N>"'),
      qalqanRounds: _roundMap(r, 'qalqan_rounds', _roundKey, '"round_<N>"'),
      ortaAziaRounds: _roundMap(
        r,
        'orta_azia_rounds',
        _roundKey,
        '"round_<N>"',
      ),
      shootOffScore: r.intOrNull('shootOffScore'),
      shootOffScorePuta: r.intOrNull('shootOffScore_puta'),
      shootOffScoreJamby: r.intOrNull('shootOffScore_jamby'),
      shootOffScoreQalqan: r.intOrNull('shootOffScore_qalqan'),
      photoUrl: r.stringOrNull('photoUrl'),
      lastEnteredBy: r.stringOrNull('lastEnteredBy'),
      lastEnteredAt: r.timeOrNull('lastEnteredAt'),
      isTestData: r.boolOrNull('isTestData'),
      rank: embedded ? r.intOrNull('rank') : null,
      nysanaId: r.stringOrNull('nysanaId'),
    );
    r.finish();
    return doc;
  }
}

/// One round of a duel: hits of athlete 1 and athlete 2 (null = not entered).
class DuelRound {
  const DuelRound(this.athlete1, this.athlete2);

  final int? athlete1;
  final int? athlete2;
}

/// `matches.liveRound`: arrow-by-arrow progress of the round in play.
class LiveRound {
  const LiveRound({
    required this.round,
    required this.shots1,
    required this.shots2,
    this.maxArrows,
  });

  final int round;
  final List<int> shots1;
  final List<int> shots2;
  final int? maxArrows;

  static LiveRound parse(FieldReader r) {
    final v = LiveRound(
      round: r.integer('round'),
      shots1: r.intList('shots1'),
      shots2: r.intList('shots2'),
      maxArrows: r.intOrNull('maxArrows'),
    );
    r.finish();
    return v;
  }
}

/// `matches.timer`: the shot timer state (broadcast only, no scoring value).
class MatchTimer {
  const MatchTimer({
    this.running,
    this.startedAt,
    this.durationSeconds,
    this.phase,
    this.athleteTurn,
    this.shots1,
    this.shots2,
    this.maxShots,
    this.roundComplete,
    this.roundNum,
    this.isShootOff,
  });

  final bool? running;
  final FsTimestamp? startedAt;
  final int? durationSeconds;
  final String? phase;
  final int? athleteTurn;

  /// Shots taken so far in the window: the old app's shot timer writes a
  /// counter (`int shots1 = 0`), not a list as `liveRound` does.
  final int? shots1;
  final int? shots2;
  final int? maxShots;
  final bool? roundComplete;
  final int? roundNum;
  final bool? isShootOff;

  static MatchTimer parse(FieldReader r) {
    final v = MatchTimer(
      running: r.boolOrNull('running'),
      startedAt: r.timeOrNull('startedAt'),
      durationSeconds: r.intOrNull('durationSeconds'),
      phase: r.stringOrNull('phase'),
      athleteTurn: r.intOrNull('athleteTurn'),
      shots1: r.intOrNull('shots1'),
      shots2: r.intOrNull('shots2'),
      maxShots: r.intOrNull('maxShots'),
      roundComplete: r.boolOrNull('roundComplete'),
      roundNum: r.intOrNull('roundNum'),
      isShootOff: r.boolOrNull('isShootOff'),
    );
    r.finish();
    return v;
  }
}

/// `matches/{id}`. Ids look like `puta_mens_1_16_3` (lowercase discipline,
/// category, stage, number); `third` and `final` end in `_1`.
class MatchDoc {
  const MatchDoc({
    this.matchId,
    this.discipline,
    this.category,
    this.stage,
    required this.status,
    this.athlete1Id,
    this.athlete2Id,
    this.athlete1Name,
    this.athlete2Name,
    this.athlete1Data,
    this.athlete2Data,
    this.score1 = 0,
    this.score2 = 0,
    this.winnerId,
    this.createdAt,
    this.roundScores = const {},
    this.shootOff1,
    this.shootOff2,
    this.openedBy,
    this.openedAt,
    this.liveRound,
    this.arrowsByRound = const {},
    this.timer,
    this.lastEnteredBy,
    this.lastEnteredAt,
    this.reopenedBy,
    this.reopenedAt,
  });

  /// Field `matchId`, written only by the bracket generator.
  final String? matchId;

  /// Absent in documents written before the duel screens stamped it.
  /// Unknown values parse as null (see [ExportIssue]).
  final Discipline? discipline;
  final Category? category;
  final MatchStage? stage;

  /// Null only when the stored value is unknown (an [ExportIssue]).
  final MatchStatus? status;

  /// Absent until the winner of the feeding match is promoted here.
  final String? athlete1Id;
  final String? athlete2Id;

  /// Athlete full names. Contain personal data — never print.
  final String? athlete1Name;
  final String? athlete2Name;

  /// Snapshot of the athlete document at seeding time, with `rank`.
  final AthleteDoc? athlete1Data;
  final AthleteDoc? athlete2Data;
  final int score1;
  final int score2;

  /// Athlete document id of the winner; null when '' or null in the source.
  final String? winnerId;
  final FsTimestamp? createdAt;

  /// Round number (1..3) to hits of both athletes.
  final Map<int, DuelRound> roundScores;
  final int? shootOff1;
  final int? shootOff2;

  /// Judge email (edit lock). Contains personal data — never print.
  final String? openedBy;
  final FsTimestamp? openedAt;
  final LiveRound? liveRound;

  /// Round number to arrows (finals judged shot by shot): athlete 1, 2.
  final Map<int, ({List<int> athlete1, List<int> athlete2})> arrowsByRound;
  final MatchTimer? timer;

  /// Judge email. Contains personal data — never print.
  final String? lastEnteredBy;
  final FsTimestamp? lastEnteredAt;

  /// Judge email. Contains personal data — never print.
  final String? reopenedBy;
  final FsTimestamp? reopenedAt;

  static MatchDoc parse(String path, Object? raw, WarningSink warnings) {
    final r = FieldReader(path, raw, warnings);

    final rounds = <int, DuelRound>{};
    final rawRounds = r.mapOrNull('roundScores');
    for (final e in (rawRounds ?? const <String, Object?>{}).entries) {
      final n = int.tryParse(e.key);
      if (n == null) {
        throw FirestoreFormatException(
          path,
          'field roundScores: round key "${e.key}" is not a number',
        );
      }
      final rr = FieldReader('$path/roundScores/${e.key}', e.value, warnings);
      rounds[n] = DuelRound(rr.intOrNull('1'), rr.intOrNull('2'));
      rr.finish();
    }

    final arrows = <int, ({List<int> athlete1, List<int> athlete2})>{};
    final rawArrows = r.mapOrNull('arrowsByRound');
    for (final e in (rawArrows ?? const <String, Object?>{}).entries) {
      final n = int.tryParse(e.key);
      if (n == null) {
        throw FirestoreFormatException(
          path,
          'field arrowsByRound: round key "${e.key}" is not a number',
        );
      }
      final ar = FieldReader('$path/arrowsByRound/${e.key}', e.value, warnings);
      arrows[n] = (athlete1: ar.intList('1'), athlete2: ar.intList('2'));
      ar.finish();
    }

    final a1 = r.mapOrNull('athlete1Data');
    final a2 = r.mapOrNull('athlete2Data');
    final live = r.childOrNull('liveRound');
    final timer = r.childOrNull('timer');
    final winner = r.stringOrNull('winnerId');

    final doc = MatchDoc(
      matchId: r.stringOrNull('matchId'),
      discipline: r.enumOrNull('discipline', Discipline.values),
      category: r.enumOrNull('category', Category.values),
      stage: r.enumOrNull('stage', MatchStage.values),
      status: r.enumValue('status', MatchStatus.values),
      athlete1Id: r.stringOrNull('athlete1Id'),
      athlete2Id: r.stringOrNull('athlete2Id'),
      athlete1Name: r.stringOrNull('athlete1Name'),
      athlete2Name: r.stringOrNull('athlete2Name'),
      athlete1Data: a1 == null
          ? null
          : AthleteDoc.parse(
              '$path/athlete1Data',
              a1,
              warnings,
              embedded: true,
            ),
      athlete2Data: a2 == null
          ? null
          : AthleteDoc.parse(
              '$path/athlete2Data',
              a2,
              warnings,
              embedded: true,
            ),
      score1: r.intOr('score1', 0),
      score2: r.intOr('score2', 0),
      winnerId: (winner == null || winner.isEmpty) ? null : winner,
      createdAt: r.timeOrNull('createdAt'),
      roundScores: Map.unmodifiable(rounds),
      shootOff1: r.intOrNull('shootOff1'),
      shootOff2: r.intOrNull('shootOff2'),
      openedBy: r.stringOrNull('openedBy'),
      openedAt: r.timeOrNull('openedAt'),
      liveRound: live == null ? null : LiveRound.parse(live),
      arrowsByRound: Map.unmodifiable(arrows),
      timer: timer == null ? null : MatchTimer.parse(timer),
      lastEnteredBy: r.stringOrNull('lastEnteredBy'),
      lastEnteredAt: r.timeOrNull('lastEnteredAt'),
      reopenedBy: r.stringOrNull('reopenedBy'),
      reopenedAt: r.timeOrNull('reopenedAt'),
    );
    r.finish();
    return doc;
  }
}

/// `judges/{email}`. The document id is the judge's email: it is personal
/// data, so warnings and errors use [label] instead of the id.
class JudgeDoc {
  const JudgeDoc({
    required this.id,
    required this.role,
    this.targetStart,
    this.targetEnd,
    this.assignedDisciplines,
    this.lastUpdated,
  });

  /// The raw document id (an email). Never print it.
  final String id;

  /// 'judge' when absent (as the old app reads it); null when unknown.
  final JudgeRole? role;
  final int? targetStart;
  final int? targetEnd;
  final List<String>? assignedDisciplines;
  final FsTimestamp? lastUpdated;

  /// Stable pseudonym derived from the id: `judge-1a2b3c4d`.
  String get label => judgeLabel(id);

  static JudgeDoc parse(String id, Object? raw, WarningSink warnings) {
    final r = FieldReader('judges/${judgeLabel(id)}', raw, warnings);
    final doc = JudgeDoc(
      id: id,
      role: r.enumOr('role', JudgeRole.values, JudgeRole.judge),
      targetStart: r.intOrNull('targetStart'),
      targetEnd: r.intOrNull('targetEnd'),
      assignedDisciplines: r.stringListOrNull('assignedDisciplines'),
      lastUpdated: r.timeOrNull('lastUpdated'),
    );
    r.finish();
    return doc;
  }
}

/// Stable pseudonym for a judge document id.
String judgeLabel(String id) =>
    'judge-${sha256.convert(utf8.encode(id)).toString().substring(0, 8)}';

/// `bracket_config/{discipline_category}` (lowercase), e.g. `puta_mens`.
class BracketConfigDoc {
  const BracketConfigDoc({
    required this.discipline,
    required this.category,
    required this.startStage,
    required this.size,
    this.updatedAt,
  });

  /// Unknown values parse as null (see [ExportIssue]).
  final Discipline? discipline;
  final Category? category;
  final MatchStage? startStage;

  /// Number of seeded athletes (64, 32, 16, 8 or 4).
  final int size;
  final FsTimestamp? updatedAt;

  static BracketConfigDoc parse(String path, Object? raw, WarningSink w) {
    final r = FieldReader(path, raw, w);
    final doc = BracketConfigDoc(
      discipline: r.enumValue('discipline', Discipline.values),
      category: r.enumValue('category', Category.values),
      startStage: r.enumValue('startStage', MatchStage.values),
      size: r.integer('size'),
      updatedAt: r.timeOrNull('updatedAt'),
    );
    r.finish();
    return doc;
  }
}

/// `protests/{autoId}`.
class ProtestDoc {
  const ProtestDoc({
    required this.discipline,
    required this.category,
    required this.recordId,
    required this.recordType,
    this.disputedByAthleteId,
    this.disputedByAthleteName,
    this.scoresAtDispute = const {},
    this.reportedByJudge,
    required this.status,
    this.createdAt,
    this.resolvedBy,
    this.resolvedAt,
    this.resolutionNote,
  });

  /// Unknown values parse as null (see [ExportIssue]).
  final Discipline? discipline;

  /// Read case-insensitively: qualification screens store `Mens`/`Womens`,
  /// the duel screens the lowercase segment of the match id (`mens`). For a
  /// match protest the category comes from [recordId] when it can be read
  /// there (a disagreeing field is a warning). Null when unknown.
  final Category? category;

  /// Athlete document id (qualification) or match id (match).
  final String recordId;
  final ProtestRecordType? recordType;
  final String? disputedByAthleteId;

  /// Contains personal data — never print.
  final String? disputedByAthleteName;

  /// Athlete document id to the score label shown at the dispute.
  final Map<String, String> scoresAtDispute;

  /// Judge email (or 'unknown'). Contains personal data — never print.
  final String? reportedByJudge;

  /// 'pending' when absent; null when unknown.
  final ProtestStatus? status;
  final FsTimestamp? createdAt;

  /// Admin email. Contains personal data — never print.
  final String? resolvedBy;
  final FsTimestamp? resolvedAt;

  /// The only decision content: the old app records "resolved" plus a note.
  /// Free text that may contain personal data — never print.
  final String? resolutionNote;

  static ProtestDoc parse(String path, Object? raw, WarningSink w) {
    final r = FieldReader(path, raw, w);
    final scoresRaw = r.mapOrNull('scoresAtDispute');
    final scores = <String, String>{};
    for (final e in (scoresRaw ?? const <String, Object?>{}).entries) {
      final v = e.value;
      if (v is! String) {
        throw FirestoreFormatException(
          path,
          'field scoresAtDispute.${e.key}: expected string, got ${_typeName(v)}',
        );
      }
      scores[e.key] = v;
    }
    final recordId = r.string('recordId');
    final recordType = r.enumValue('recordType', ProtestRecordType.values);
    final rawCategory = r.string('category');
    final fromField = wireValue(rawCategory, Category.values, ignoreCase: true);
    final fromId = recordType == ProtestRecordType.match
        ? categoryFromMatchId(recordId)
        : null;
    if (fromId != null && fromField != fromId) {
      w.add(
        path,
        'field category ${maskValue(rawCategory)} does not match the '
        'category "${fromId.wire}" of the recordId match id; using the match '
        'id',
        rawValue: rawCategory,
      );
    }
    final category = fromId ?? fromField;
    if (category == null) {
      r.unknownValue('category', rawCategory, Category.values);
    }
    final doc = ProtestDoc(
      discipline: r.enumValue('discipline', Discipline.values),
      category: category,
      recordId: recordId,
      recordType: recordType,
      disputedByAthleteId: r.stringOrNull('disputedByAthleteId'),
      disputedByAthleteName: r.stringOrNull('disputedByAthleteName'),
      scoresAtDispute: Map.unmodifiable(scores),
      reportedByJudge: r.stringOrNull('reportedByJudge'),
      status: r.enumOr('status', ProtestStatus.values, ProtestStatus.pending),
      createdAt: r.timeOrNull('createdAt'),
      resolvedBy: r.stringOrNull('resolvedBy'),
      resolvedAt: r.timeOrNull('resolvedAt'),
      resolutionNote: r.stringOrNull('resolutionNote'),
    );
    r.finish();
    return doc;
  }
}

/// One entry of `settings/targets`: the target field layout of a discipline.
class DisciplineTargets {
  const DisciplineTargets({
    this.count,
    this.perTargetMens,
    this.perTargetWomens,
    this.perTarget,
  });

  /// Targets on the field (old default 30).
  final int? count;
  final int? perTargetMens;
  final int? perTargetWomens;

  /// Legacy single value used when the per-category ones are absent.
  final int? perTarget;

  static DisciplineTargets parse(FieldReader r) {
    final v = DisciplineTargets(
      count: r.intOrNull('count'),
      perTargetMens: r.intOrNull('perTargetMens'),
      perTargetWomens: r.intOrNull('perTargetWomens'),
      perTarget: r.intOrNull('perTarget'),
    );
    r.finish();
    return v;
  }
}

/// `settings/targets`.
class TargetsSettings {
  const TargetsSettings({this.puta, this.jamby, this.qalqan, this.updatedAt});

  final DisciplineTargets? puta;
  final DisciplineTargets? jamby;
  final DisciplineTargets? qalqan;
  final FsTimestamp? updatedAt;

  static TargetsSettings parse(String path, Object? raw, WarningSink w) {
    final r = FieldReader(path, raw, w);
    DisciplineTargets? sub(String key) {
      final c = r.childOrNull(key);
      return c == null ? null : DisciplineTargets.parse(c);
    }

    final doc = TargetsSettings(
      puta: sub('puta'),
      jamby: sub('jamby'),
      qalqan: sub('qalqan'),
      updatedAt: r.timeOrNull('updatedAt'),
    );
    r.finish();
    return doc;
  }
}

/// `archives/{id}`: a tournament (or wipe) snapshot header.
class ArchiveDoc {
  const ArchiveDoc({this.createdAt, this.tournamentName, this.archiveDate});

  final FsTimestamp? createdAt;
  final String? tournamentName;

  /// Free-form local time text: the app writes Dart `DateTime.toString()`
  /// (`2026-09-12 14:03:11.000`), tools/reset_discipline.mjs writes JS
  /// `Date.toString()` (`Sat Sep 12 2026 14:03:11 GMT+0500 (...)`). Not
  /// parsed; [createdAt] is the reliable time.
  final String? archiveDate;

  static ArchiveDoc parse(String path, Object? raw, WarningSink w) {
    final r = FieldReader(path, raw, w);
    final doc = ArchiveDoc(
      createdAt: r.timeOrNull('createdAt'),
      tournamentName: r.stringOrNull('tournamentName'),
      archiveDate: r.stringOrNull('archiveDate'),
    );
    r.finish();
    return doc;
  }
}

/// `archives/{id}/results/{athleteId}`: a copy of an athlete document at
/// archive time. Archives are only listed, never imported, so they parse
/// leniently: [raw] is always kept and every problem is a warning.
class ArchivedAthlete {
  const ArchivedAthlete(this.raw, this.parsed);

  /// The document as exported. Contains personal data — never print.
  final Object? raw;

  /// The typed view; null when the document has a wrong JSON type.
  final AthleteDoc? parsed;

  static ArchivedAthlete parse(String path, Object? raw, WarningSink w) {
    final local = WarningSink();
    AthleteDoc? parsed;
    try {
      parsed = AthleteDoc.parse(path, raw, local);
    } on FirestoreFormatException catch (e) {
      w.add(path, 'archived athlete kept untyped: $e');
    }
    w.items.addAll(local.items);
    for (final i in local.issues) {
      w.add(
        i.path,
        'archived athlete: field ${i.field}: ${i.message}',
        rawValue: i.rawValue,
      );
    }
    return ArchivedAthlete(raw, parsed);
  }
}

/// `athletes/{id}/results/{autoId}`: a series saved by the old generic
/// scoring screen (per-arrow values, kept for completeness).
class LegacySeriesDoc {
  const LegacySeriesDoc({
    required this.discipline,
    required this.seriesNum,
    required this.scores,
    required this.total,
    this.category,
    this.target,
    this.timestamp,
  });

  /// Kept as text: this screen also knew disciplines the app no longer offers.
  final String discipline;
  final int seriesNum;
  final List<int> scores;
  final int total;
  final String? category;
  final String? target;
  final FsTimestamp? timestamp;

  static LegacySeriesDoc parse(String path, Object? raw, WarningSink w) {
    final r = FieldReader(path, raw, w);
    final doc = LegacySeriesDoc(
      discipline: r.string('discipline'),
      seriesNum: r.integer('seriesNum'),
      scores: r.intList('scores'),
      total: r.integer('total'),
      category: r.stringOrNull('category'),
      target: r.stringOrNull('target'),
      timestamp: r.timeOrNull('timestamp'),
    );
    r.finish();
    return doc;
  }
}
