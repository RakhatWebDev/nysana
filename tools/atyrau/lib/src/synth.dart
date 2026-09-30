/// A deterministic synthetic export in the exact shape of
/// `backup_firestore.mjs --full`, plus two transcribed protocol copies.
///
/// Everything is invented: athletes are pseudonyms (`Synth M07 Karabek`),
/// judges use `@example.test` addresses, countries are fictional. The same
/// seed gives byte-identical files. Every planted case is listed in
/// `synth_manifest.json` so tests know what to expect.
///
/// Output layout of [SynthBundle.writeTo]:
///
/// ```
/// <out>/export/                 the Firestore export (+ manifest.json)
/// <out>/protocols/copy_a/       protocol_qualification.csv, protocol_bracket.csv
/// <out>/protocols/copy_b/       the second, independent copy
/// <out>/protocols/copy_b_checked/  copy B after the second look at the PDF
///                               (the planted copy discrepancy corrected)
/// <out>/precheck_decisions.yaml the synthetic owner's precheck decisions
/// <out>/known_corrections.yaml  the planted discrepancies of compare,
///                               described (synthetic approval)
/// <out>/synth_manifest.json     the planted cases
/// ```
///
/// The synthetic decisions and corrections exist only for the synthetic
/// run (CI, tests): the real ones are the owner's.
library;

import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

import 'cli.dart';
import 'corrections.dart';
import 'firestore/model.dart' show Category, Discipline;
import 'firestore/reader.dart';
import 'precheck.dart';
import 'protocols.dart' show ProtocolKind, byeTarget, noValue;

// ---------------------------------------------------------------------------
// Randomness

/// mulberry32: a small, platform-independent 32-bit generator.
class SynthRandom {
  SynthRandom(int seed) : _state = seed & 0xFFFFFFFF;

  int _state;

  static int _imul(int a, int b) => (a * b) & 0xFFFFFFFF;

  int nextUint32() {
    _state = (_state + 0x6D2B79F5) & 0xFFFFFFFF;
    var t = _state;
    t = _imul(t ^ (t >> 15), t | 1);
    t = (t ^ ((t + _imul(t ^ (t >> 7), t | 61)) & 0xFFFFFFFF)) & 0xFFFFFFFF;
    return (t ^ (t >> 14)) & 0xFFFFFFFF;
  }

  /// 0 <= x < n.
  int nextInt(int n) => nextUint32() % n;

  /// lo <= x <= hi.
  int range(int lo, int hi) => lo + nextInt(hi - lo + 1);

  T pick<T>(List<T> xs) => xs[nextInt(xs.length)];

  void shuffle<T>(List<T> xs) {
    for (var i = xs.length - 1; i > 0; i--) {
      final j = nextInt(i + 1);
      final t = xs[i];
      xs[i] = xs[j];
      xs[j] = t;
    }
  }
}

// ---------------------------------------------------------------------------
// JSON exactly as the export script writes it

/// A Firestore timestamp; serialised as the JS SDK's `Timestamp.toJSON()`.
class SynthTimestamp {
  const SynthTimestamp(this.seconds, this.nanoseconds);

  final int seconds;
  final int nanoseconds;

  SynthTimestamp plus(int s) => SynthTimestamp(seconds + s, nanoseconds);

  Map<String, Object?> toJson() => {
    'seconds': seconds,
    'nanoseconds': nanoseconds,
    'type': 'firestore/timestamp/1.0',
  };
}

final _arrayIndex = RegExp(r'^(0|[1-9][0-9]*)$');

bool _isArrayIndex(String k) =>
    _arrayIndex.hasMatch(k) && k.length <= 10 && int.parse(k) < 4294967295;

Object? _jsOrder(Object? v) {
  if (v is SynthTimestamp) return _jsOrder(v.toJson());
  if (v is List) return [for (final e in v) _jsOrder(e)];
  if (v is Map) {
    final keys = v.keys.cast<String>().toList();
    final indices = keys.where(_isArrayIndex).toList()
      ..sort((a, b) => int.parse(a) - int.parse(b));
    return {
      for (final k in indices) k: _jsOrder(v[k]),
      for (final k in keys)
        if (!_isArrayIndex(k)) k: _jsOrder(v[k]),
    };
  }
  return v;
}

/// `JSON.stringify(value, null, 2)`: two-space indent, and object keys that
/// are array indices first in ascending order, the rest in insertion order.
String jsStringify(Object? value) =>
    const JsonEncoder.withIndent('  ').convert(_jsOrder(value));

/// Document fields in code-unit order (as Firestore returns map fields);
/// timestamps stay leaves.
Object? _fsOrder(Object? v) {
  if (v is SynthTimestamp) return v;
  if (v is List) return [for (final e in v) _fsOrder(e)];
  if (v is Map) {
    final keys = v.keys.cast<String>().toList()..sort();
    return {for (final k in keys) k: _fsOrder(v[k])};
  }
  return v;
}

// ---------------------------------------------------------------------------
// Protocol CSV (keys only)

String _csv(List<String> header, List<List<String>> rows) {
  final b = StringBuffer()..writeln(header.join(','));
  for (final r in rows) {
    b.writeln(r.join(','));
  }
  return b.toString();
}

// ---------------------------------------------------------------------------
// Disciplines as the old app stores them

class _Disc {
  const _Disc({
    required this.discipline,
    required this.ends,
    required this.maxPerEnd,
    required this.roundsField,
    required this.roundKeyPrefix,
    required this.totalField,
    required this.lastRoundField,
    required this.finishedField,
    required this.shootOffField,
    required this.targetField,
  });

  final Discipline discipline;
  final int ends;
  final int maxPerEnd;
  final String roundsField;
  final String roundKeyPrefix;
  final String totalField;
  final String lastRoundField;

  /// Puta's scoring screen never writes its finished flag.
  final String? finishedField;
  final String shootOffField;
  final String targetField;

  String get wire => discipline.wire;
  String get key => discipline.wire.toLowerCase();

  /// Arrows per duel round (3 rounds).
  int get duelArrows => discipline == Discipline.jamby ? 5 : 9;
}

const _puta = _Disc(
  discipline: Discipline.puta,
  ends: 7,
  maxPerEnd: 9,
  roundsField: 'puta_rounds',
  roundKeyPrefix: 'r',
  totalField: 'total_puta',
  lastRoundField: 'last_completed_round',
  finishedField: null,
  shootOffField: 'shootOffScore_puta',
  targetField: 'target_puta',
);
const _jamby = _Disc(
  discipline: Discipline.jamby,
  ends: 5,
  maxPerEnd: 5,
  roundsField: 'jamby_rounds',
  roundKeyPrefix: 'round_',
  totalField: 'total_jamby',
  lastRoundField: 'last_completed_round_jamby',
  finishedField: 'isFinishedJamby',
  shootOffField: 'shootOffScore_jamby',
  targetField: 'target_jamby',
);
const _qalqan = _Disc(
  discipline: Discipline.qalqan,
  ends: 7,
  maxPerEnd: 9,
  roundsField: 'qalqan_rounds',
  roundKeyPrefix: 'round_',
  totalField: 'total_qalqan',
  lastRoundField: 'last_completed_round_qalqan',
  finishedField: 'isFinishedQalqan',
  shootOffField: 'shootOffScore_qalqan',
  targetField: 'target_qalqan',
);
const _discs = [_puta, _jamby, _qalqan];
const _cats = [Category.mens, Category.womens];

/// Seeding of a bracket of 32 (tools/generate_bracket.mjs pairSeeds32).
const pairSeeds32 = [
  [1, 32], [17, 16], [9, 24], [25, 8], [5, 28], [21, 12], [13, 20], //
  [29, 4], [3, 30], [19, 14], [11, 22], [27, 6], [7, 26], [23, 10],
  [15, 18], [31, 2],
];

/// Seeding of a bracket of 16 (admin_panel_screen.dart pairSeeds16).
const pairSeeds16 = [
  [1, 16], [9, 8], [5, 12], [13, 4], [3, 14], [11, 6], [7, 10], [15, 2], //
];

const _stages = ['1_16', '1_8', '1_4', '1_2', 'final', 'third'];
const _stageMatches = {
  '1_16': 16,
  '1_8': 8,
  '1_4': 4,
  '1_2': 2,
  'final': 1,
  'third': 1,
};

const _countries = [
  'Aurelia',
  'Borduria',
  'Carpania',
  'Dravia',
  'Elbonia',
  'Freedonia',
];
const _syllables = [
  'ka',
  'ra',
  'bek',
  'tol',
  'nur',
  'sa',
  'mi',
  'den',
  'ar',
  'zhan',
  'ly',
  'tai',
];
const _idAlphabet =
    'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789';

/// Registered athletes per category; index sets that skip a discipline.
const _perCategory = 38;
const _skip = {
  Discipline.puta: {3, 17},
  Discipline.jamby: {8, 25},
  Discipline.qalqan: {12},
};

/// Women who also skip Jamby: Jamby Womens has 30 entrants, too few for
/// the old app's bracket of 32 (it refuses fewer athletes than the size), so
/// the admin chose the bracket of 16 (`1_8`, planted `bracket_size`).
const _underfilledJambyWomens = {1, 5, 11, 19, 27, 33};

/// The bracket size the old app used for a programme (`bracket_config`).
int _bracketSizeOf(Discipline d, Category c) =>
    d == Discipline.jamby && c == Category.womens ? 16 : 32;

/// Fixed times (UTC): registration, qualification day, bracket day.
final _registration =
    DateTime.utc(2026, 9, 3, 5).millisecondsSinceEpoch ~/ 1000;
final _qualificationDay =
    DateTime.utc(2026, 9, 5, 4).millisecondsSinceEpoch ~/ 1000;
final _bracketDay = DateTime.utc(2026, 9, 6, 4).millisecondsSinceEpoch ~/ 1000;

// ---------------------------------------------------------------------------
// Model

class _Athlete {
  _Athlete({
    required this.id,
    required this.name,
    required this.country,
    required this.category,
    required this.disciplines,
    required this.createdAt,
  });

  final String id;
  final String name;
  final String country;
  final Category category;
  final List<Discipline> disciplines;

  /// Extra raw values in `disciplines` (planted unknown value).
  final List<String> extraDisciplines = [];
  final SynthTimestamp createdAt;
  final Map<Discipline, String> target = {};
  String targetAssignment = '';

  /// Store no discipline target field for these (legacy targetAssignment).
  final Set<Discipline> legacyTarget = {};
  final Map<Discipline, List<int>> ends = {};
  final Map<Discipline, int> storedTotal = {};
  final Map<Discipline, int> shootOff = {};
  SynthTimestamp? lastEnteredAt;
  String? lastEnteredBy;
  bool isTestData = false;

  int endsSum(Discipline d) => ends[d]!.fold(0, (a, b) => a + b);

  Map<String, Object?> toFirestore() {
    final m = <String, Object?>{
      'fullName': name,
      'country': country,
      'category': category.wire,
      'disciplines': [for (final d in disciplines) d.wire, ...extraDisciplines],
      'targetAssignment': targetAssignment,
      'createdAt': createdAt,
      'total_puta': storedTotal[Discipline.puta] ?? 0,
      'total_jamby': storedTotal[Discipline.jamby] ?? 0,
      'total_qalqan': storedTotal[Discipline.qalqan] ?? 0,
      'total_orta_azia': 0,
      'last_completed_round': 0,
      if (isTestData) 'isTestData': true,
    };
    for (final ds in _discs) {
      final d = ds.discipline;
      if (target.containsKey(d) && !legacyTarget.contains(d)) {
        m[ds.targetField] = target[d];
      }
      final e = ends[d];
      if (e == null) continue;
      m[ds.roundsField] = {
        for (var i = 0; i < e.length; i++) '${ds.roundKeyPrefix}${i + 1}': e[i],
      };
      m[ds.lastRoundField] = ds.ends;
      if (ds.finishedField != null) m[ds.finishedField!] = true;
      if (shootOff.containsKey(d)) m[ds.shootOffField] = shootOff[d];
    }
    if (lastEnteredBy != null) {
      m['lastEnteredBy'] = lastEnteredBy;
      m['lastEnteredAt'] = lastEnteredAt;
    }
    return m;
  }
}

class _Match {
  _Match(this.ds, this.category, this.stage, this.number);

  final _Disc ds;
  final Category category;
  final String stage;
  final int number;
  _Athlete? a1;
  _Athlete? a2;
  int? rank1;
  int? rank2;
  final Map<int, (int, int)> rounds = {};
  final Map<int, (List<int>, List<int>)> arrows = {};
  int? shootOff1;
  int? shootOff2;
  _Athlete? winner;
  bool played = true;
  bool audited = true;

  /// Created by the bracket generator (the first stage of the bracket).
  bool generated = false;
  SynthTimestamp? reopenedAt;
  String? reopenedBy;
  SynthTimestamp at = const SynthTimestamp(0, 0);
  String judge = '';

  String get id => '${ds.key}_${category.wire.toLowerCase()}_${stage}_$number';
  int get score1 => rounds.values.fold(0, (a, r) => a + r.$1);
  int get score2 => rounds.values.fold(0, (a, r) => a + r.$2);
  _Athlete? get loser => winner == null ? null : (winner == a1 ? a2 : a1);
}

// ---------------------------------------------------------------------------
// Output

/// A synthetic export with its protocols and planted-case manifest.
class SynthBundle {
  SynthBundle({
    required this.exportFiles,
    required this.protocolsA,
    required this.protocolsB,
    required this.protocolsBChecked,
    required this.corrections,
    required this.manifest,
  });

  /// File name to text, as backup_firestore.mjs --full writes them
  /// (including `manifest.json`).
  final Map<String, String> exportFiles;

  /// Protocol file name to CSV text: first and second transcription.
  final Map<String, String> protocolsA;
  final Map<String, String> protocolsB;

  /// Copy B after the second look at the PDF: the planted copy discrepancy
  /// corrected (reconciling A with it leaves nothing unreconciled).
  final Map<String, String> protocolsBChecked;

  /// The planted discrepancies `compare` finds, described (synthetic
  /// `known_corrections.yaml`).
  final List<KnownCorrection> corrections;

  /// Contents of `synth_manifest.json`.
  final Map<String, Object?> manifest;

  String get manifestText =>
      const JsonEncoder.withIndent('  ').convert(manifest);

  /// Writes the layout described in the library comment under [dir].
  void writeTo(String dir) {
    void put(String path, String text) {
      final f = File('$dir/$path');
      f.parent.createSync(recursive: true);
      f.writeAsStringSync(text);
    }

    exportFiles.forEach((n, t) => put('export/$n', t));
    protocolsA.forEach((n, t) => put('protocols/copy_a/$n', t));
    protocolsB.forEach((n, t) => put('protocols/copy_b/$n', t));
    protocolsBChecked.forEach((n, t) => put('protocols/copy_b_checked/$n', t));
    put('known_corrections.yaml', correctionsYaml(corrections));
    put(
      'precheck_decisions.yaml',
      syntheticDecisionsYaml(readExport('$dir/export')),
    );
    put('synth_manifest.json', '$manifestText\n');
  }
}

/// `atyrau synth --seed N --out DIR`.
Future<int> synthCommand(
  CommandArgs args,
  StringSink out,
  StringSink err,
) async {
  final a = args as SynthArgs;
  synth(a.seed).writeTo(a.outDir);
  out.writeln(
    'Synthetic export (seed ${a.seed}) written to ${a.outDir}: export/, '
    'protocols/copy_a, protocols/copy_b, protocols/copy_b_checked, '
    'precheck_decisions.yaml, known_corrections.yaml (synthetic), '
    'synth_manifest.json.',
  );
  return ExitCodes.ok;
}

/// Builds the synthetic export for [seed].
SynthBundle synth(int seed) => _Builder(seed).build();

class _Builder {
  _Builder(this.seed) : rng = SynthRandom(seed ^ 0x5EED1234);

  final int seed;
  final SynthRandom rng;
  final List<Map<String, Object?>> cases = [];
  final Set<String> usedIds = {};
  final List<_Athlete> athletes = [];
  final List<String> judges = [
    for (var i = 1; i <= 6; i++)
      'judge${i.toString().padLeft(2, '0')}@example.test',
  ];
  final String admin = 'admin01@example.test';

  /// (discipline, category) -> athletes in the old app's ranking order.
  final Map<(Discipline, Category), List<_Athlete>> order = {};
  final Map<(Discipline, Category), List<_Match>> brackets = {};

  String autoId() {
    while (true) {
      final id = String.fromCharCodes([
        for (var i = 0; i < 20; i++)
          _idAlphabet.codeUnitAt(rng.nextInt(_idAlphabet.length)),
      ]);
      if (usedIds.add(id)) return id;
    }
  }

  SynthTimestamp ts(int seconds) =>
      SynthTimestamp(seconds, rng.nextInt(1000) * 1000000);

  String surname() {
    final n = rng.range(2, 3);
    final s = [for (var i = 0; i < n; i++) rng.pick(_syllables)].join();
    return s[0].toUpperCase() + s.substring(1);
  }

  _Athlete newAthlete(Category c, String tag, List<Discipline> ds) {
    final a = _Athlete(
      id: autoId(),
      name: 'Synth $tag ${surname()}',
      country: _countries[athletes.length % _countries.length],
      category: c,
      disciplines: ds,
      createdAt: ts(_registration + athletes.length * 97),
    );
    athletes.add(a);
    return a;
  }

  SynthBundle build() {
    // Registration.
    final regular = <Category, List<_Athlete>>{};
    for (final c in _cats) {
      final letter = c == Category.mens ? 'M' : 'W';
      regular[c] = [
        for (var i = 0; i < _perCategory; i++)
          newAthlete(c, '$letter${(i + 1).toString().padLeft(2, '0')}', [
            for (final ds in _discs)
              if (!_skip[ds.discipline]!.contains(i) &&
                  !(c == Category.womens &&
                      ds.discipline == Discipline.jamby &&
                      _underfilledJambyWomens.contains(i)))
                ds.discipline,
          ]),
      ];
    }
    // Late registrants (below the cut by construction).
    final unknownDiscipline = newAthlete(Category.mens, 'M39', [
      Discipline.puta,
    ])..extraDisciplines.add('Kishi Fetih');
    final totalMismatch = newAthlete(Category.mens, 'M40', [Discipline.jamby]);
    final forcedLast = {
      (Discipline.puta, Category.mens): unknownDiscipline,
      (Discipline.jamby, Category.mens): totalMismatch,
    };

    // Targets: 4 positions per target; women from target 13.
    for (final ds in _discs) {
      for (final c in _cats) {
        final entrants = athletes.where(
          (a) => a.category == c && a.disciplines.contains(ds.discipline),
        );
        var i = 0;
        for (final a in entrants) {
          final t = (c == Category.mens ? 1 : 13) + i ~/ 4;
          a.target[ds.discipline] = '$t${'ABCD'[i % 4]}';
          i++;
        }
      }
    }
    final legacy = regular[Category.womens]![30];
    legacy.legacyTarget.add(Discipline.qalqan);
    legacy.targetAssignment = legacy.target[Discipline.qalqan]!;
    cases.add({
      'case': 'legacy_target_assignment',
      'path': 'athletes/${legacy.id}',
      'discipline': 'Qalqan',
      'target': legacy.targetAssignment,
    });

    // Qualification.
    for (final ds in _discs) {
      for (final c in _cats) {
        qualify(ds, c, forcedLast[(ds.discipline, c)]);
      }
    }
    cases.add({
      'case': 'end_total_input',
      'disciplines': [for (final ds in _discs) ds.wire],
      'note':
          'qualification stores one integer per end (no arrows); duels have '
          'arrows only in finals judged shot by shot',
    });
    cases.add({
      'case': 'unknown_value_current_athlete',
      'path': 'athletes/${unknownDiscipline.id}',
      'field': 'disciplines',
      'value': 'Kishi Fetih',
    });
    final stored = totalMismatch.endsSum(Discipline.jamby) - 1;
    totalMismatch.storedTotal[Discipline.jamby] = stored;
    cases.add({
      'case': 'qualification_total_mismatch',
      'path': 'athletes/${totalMismatch.id}',
      'discipline': 'Jamby',
      'stored': stored,
      'ends_sum': totalMismatch.endsSum(Discipline.jamby),
    });

    // Brackets.
    for (final ds in _discs) {
      for (final c in _cats) {
        bracket(ds, c);
      }
    }

    final protests = buildProtests();
    final archive = buildArchive();

    final files = exportFiles(protests, archive);
    final (protocolsA, protocolsB, protocolsBChecked) = buildProtocols();

    cases.add({
      'case': 'denied_subcollection',
      'path': 'athletes/*/results',
      'errors': athletes.length,
      'error_kinds': ['permission-denied'],
    });

    return SynthBundle(
      exportFiles: files,
      protocolsA: protocolsA,
      protocolsB: protocolsB,
      protocolsBChecked: protocolsBChecked,
      corrections: buildCorrections(totalMismatch),
      manifest: {
        'seed': seed,
        'layout': {
          'export': 'export',
          'protocols': [
            'protocols/copy_a',
            'protocols/copy_b',
            'protocols/copy_b_checked',
          ],
        },
        'counts': {
          'athletes': athletes.length,
          'matches': brackets.values.fold<int>(0, (n, l) => n + l.length),
          'protests': protests.length,
        },
        'cases': cases,
      },
    );
  }

  // --- qualification -------------------------------------------------------

  void qualify(_Disc ds, Category c, _Athlete? last) {
    final d = ds.discipline;
    final entrants = [
      for (final a in athletes)
        if (a.category == c && a.disciplines.contains(d) && a != last) a,
    ];
    rng.shuffle(entrants);
    if (last != null) entrants.add(last);
    final n = entrants.length;
    final max = ds.ends * ds.maxPerEnd;
    final lo = max * 45 ~/ 100;
    final lo2 = max * 20 ~/ 100;
    final boundary = d == Discipline.qalqan && c == Category.womens;
    final cut = _bracketSizeOf(d, c);
    final plantedTie = d == Discipline.puta && c == Category.mens;

    /// [count] totals in [from..max], descending; distinct when the range
    /// allows (Puta, Qalqan), with natural ties otherwise (Jamby: max 25).
    List<int> draw(int count, int from) {
      final pool = [for (var v = from; v <= max; v++) v];
      if (pool.length < count) {
        return [for (var i = 0; i < count; i++) rng.pick(pool)]
          ..sort((a, b) => b - a);
      }
      rng.shuffle(pool);
      return pool.take(count).toList()..sort((a, b) => b - a);
    }

    final List<int> totals;
    if (boundary) {
      // Exactly two athletes share the total of ranks 32 and 33.
      final top = draw(31, lo + 2);
      final rest = [for (var i = 33; i < n; i++) rng.range(lo2, lo)]
        ..sort((a, b) => b - a);
      totals = [...top, lo + 1, lo + 1, ...rest];
    } else {
      final top = draw(cut, lo);
      final rest = [
        for (var i = cut; i < n; i++) rng.range(lo2, top[cut - 1] - 1),
      ]..sort((a, b) => b - a);
      totals = [...top, ...rest];
    }
    if (plantedTie) totals[5] = totals[4];
    if (last != null) {
      // Strictly lowest, and the stored total may be one less still.
      totals[n - 1] = lo2 - 2;
    }

    for (var i = 0; i < n; i++) {
      final a = entrants[i];
      a.ends[d] = spread(totals[i], ds.ends, ds.maxPerEnd);
      a.storedTotal[d] = totals[i];
      a.lastEnteredBy = rng.pick(judges);
      a.lastEnteredAt = ts(
        _qualificationDay + _discs.indexOf(ds) * 7200 + i * 61,
      );
    }

    if (boundary) {
      final group = [
        for (final a in entrants)
          if (a.storedTotal[d] == totals[31]) a,
      ];
      rng.shuffle(group);
      for (var i = 0; i < group.length; i++) {
        group[i].shootOff[d] = group.length - i;
      }
    }

    final ranked = [...entrants]..sort((a, b) => compareOld(a, b, ds));
    order[(d, c)] = ranked;

    // Tie groups entirely within the top of the bracket size.
    for (var i = 0; i < cut;) {
      var j = i;
      while (j + 1 < n &&
          ranked[j + 1].storedTotal[d] == ranked[i].storedTotal[d]) {
        j++;
      }
      if (j > i && j < cut) {
        cases.add({
          'case': 'tie_within_top_n',
          'planted': plantedTie && i <= 4 && j >= 5,
          'discipline': ds.wire,
          'category': c.wire,
          'total': ranked[i].storedTotal[d],
          'ranks': [for (var k = i; k <= j; k++) k + 1],
          'athletes': [for (var k = i; k <= j; k++) ranked[k].id],
        });
      }
      i = j + 1;
    }
    if (boundary) {
      final t = totals[31];
      final group = [
        for (final a in ranked)
          if (a.storedTotal[d] == t) a,
      ];
      cases.add({
        'case': 'boundary_shootoff',
        'discipline': ds.wire,
        'category': c.wire,
        'total': t,
        'ranks': [for (final a in group) ranked.indexOf(a) + 1],
        'athletes': [for (final a in group) a.id],
        'field': ds.shootOffField,
      });
    }
  }

  /// Splits [total] into [ends] values of at most [max].
  List<int> spread(int total, int ends, int max) {
    final e = List.filled(ends, 0);
    for (var left = total; left > 0; left--) {
      final open = [
        for (var i = 0; i < ends; i++)
          if (e[i] < max) i,
      ];
      e[rng.pick(open)]++;
    }
    return e;
  }

  /// utils/qualification_ranking.dart compareByQualification.
  int compareOld(_Athlete a, _Athlete b, _Disc ds) {
    final d = ds.discipline;
    final sa = a.storedTotal[d]!;
    final sb = b.storedTotal[d]!;
    if (sa != sb) return sb - sa;
    final soa = a.shootOff[d] ?? 0;
    final sob = b.shootOff[d] ?? 0;
    if (soa != sob) return sob - soa;
    int maxRounds(_Athlete x) =>
        x.ends[d]!.where((v) => v == ds.maxPerEnd).length;
    final ca = maxRounds(a);
    final cb = maxRounds(b);
    if (ca != cb) return cb - ca;
    return a.name.toUpperCase().compareTo(b.name.toUpperCase());
  }

  // --- bracket -------------------------------------------------------------

  void bracket(_Disc ds, Category c) {
    final d = ds.discipline;
    final size = _bracketSizeOf(d, c);
    final seeds = order[(d, c)]!.take(size).toList();
    final stages = size == 32 ? _stages : _stages.sublist(1);
    final pairs = size == 32 ? pairSeeds32 : pairSeeds16;
    final matches = <String, List<_Match>>{
      for (final s in stages)
        s: [for (var i = 1; i <= _stageMatches[s]!; i++) _Match(ds, c, s, i)],
    };
    for (var i = 0; i < pairs.length; i++) {
      final m = matches[stages.first]![i]..generated = true;
      // A seed beyond the entrants is an empty slot: a bye.
      final (r1, r2) = (pairs[i][0], pairs[i][1]);
      if (r1 <= seeds.length) {
        m.rank1 = r1;
        m.a1 = seeds[r1 - 1];
      }
      if (r2 <= seeds.length) {
        m.rank2 = r2;
        m.a2 = seeds[r2 - 1];
      }
    }
    final key = '${ds.key}_${c.wire.toLowerCase()}';
    var clock =
        _bracketDay + _discs.indexOf(ds) * 3600 + _cats.indexOf(c) * 900;
    for (final s in stages) {
      for (final m in matches[s]!) {
        clock += 600;
        m.at = ts(clock);
        m.judge = rng.pick(judges);
        final id = m.id;
        final isFinal = s == 'final';
        if (m.a1 == null || m.a2 == null) {
          // The other athlete goes on without a match: no scores, no audit.
          m.audited = false;
          m.winner = m.a1 ?? m.a2;
          cases.add({
            'case': 'bracket_bye',
            'path': 'matches/$id',
            'empty_slot': m.a1 == null ? 1 : 2,
            'seed': m.rank1 ?? m.rank2,
          });
        } else if (id == '${key}_1_16_5' && key == 'jamby_mens') {
          m.audited = false;
          m.winner = rng.nextInt(2) == 0 ? m.a1 : m.a2;
          cases.add({'case': 'winner_without_score', 'path': 'matches/$id'});
          cases.add({
            'case': 'time_inferred',
            'path': 'matches/$id',
            'note': 'no lastEnteredAt / openedAt',
          });
        } else if (isFinal && key == 'jamby_womens') {
          m.played = false;
          cases.add({
            'case': 'final_not_played',
            'path': 'matches/$id',
            'third': 'matches/${key}_third_1',
          });
        } else {
          play(m, shotByShot: isFinal);
        }
        if (isFinal && key == 'puta_mens') plantInvalidShot(m);
        if (isFinal && key == 'qalqan_mens') plantSumMismatch(m);
        if (isFinal && key == 'puta_womens') plantReopened(m);
        promote(m, matches);
      }
    }
    brackets[(d, c)] = [for (final s in stages) ...matches[s]!];
    if (size != 32) {
      cases.add({
        'case': 'bracket_size',
        'path': 'bracket_config/$key',
        'size': size,
        'start_stage': stages.first,
      });
    }
  }

  List<int> arrowsFor(int n) => [
    for (var i = 0; i < n; i++) rng.nextInt(10) < 6 ? 1 : 0,
  ];

  void play(_Match m, {required bool shotByShot}) {
    final n = m.ds.duelArrows;
    m.rounds.clear();
    m.arrows.clear();
    for (var r = 1; r <= 3; r++) {
      if (shotByShot) {
        final x1 = arrowsFor(n);
        final x2 = arrowsFor(n);
        m.arrows[r] = (x1, x2);
        m.rounds[r] = (
          x1.fold(0, (a, b) => a + b),
          x2.fold(0, (a, b) => a + b),
        );
      } else {
        m.rounds[r] = (rng.range(n * 3 ~/ 10, n), rng.range(n * 3 ~/ 10, n));
      }
    }
    decide(m);
  }

  void decide(_Match m) {
    if (m.score1 != m.score2) {
      m.shootOff1 = null;
      m.shootOff2 = null;
      m.winner = m.score1 > m.score2 ? m.a1 : m.a2;
    } else {
      final first = rng.nextInt(2);
      m.shootOff1 = first;
      m.shootOff2 = 1 - first;
      m.winner = first == 1 ? m.a1 : m.a2;
    }
  }

  void plantInvalidShot(_Match m) {
    // Round 1, athlete 1: two hits become a 2 and a 0 (the sum is kept).
    var (x1, x2) = m.arrows[1]!;
    while (x1.where((v) => v == 1).length < 2) {
      x1 = arrowsFor(m.ds.duelArrows);
      m.arrows[1] = (x1, x2);
      m.rounds[1] = (x1.fold(0, (a, b) => a + b), m.rounds[1]!.$2);
      decide(m);
    }
    final i = x1.indexOf(1);
    final j = x1.indexOf(1, i + 1);
    x1[i] = 2;
    x1[j] = 0;
    cases.add({
      'case': 'shot_invalid_value',
      'path': 'matches/${m.id}',
      'round': 1,
      'athlete': 1,
      'value': 2,
    });
  }

  void plantSumMismatch(_Match m) {
    // Round 2, athlete 2: one arrow flipped after the round total was saved.
    final x2 = m.arrows[2]!.$2;
    x2[0] = 1 - x2[0];
    cases.add({
      'case': 'shots_sum_mismatch',
      'path': 'matches/${m.id}',
      'round': 2,
      'athlete': 2,
      'stored': m.rounds[2]!.$2,
      'shots_sum': x2.fold<int>(0, (a, b) => a + b),
    });
  }

  void plantReopened(_Match m) {
    // Reopened, then re-entered by round totals: round 2 of athlete 1 was
    // corrected, the arrows of the first entry stayed behind.
    final (s1, s2) = m.rounds[2]!;
    final n = m.ds.duelArrows;
    m.rounds[2] = (s1 == n ? s1 - 1 : s1 + 1, s2);
    decide(m);
    m.reopenedAt = m.at.plus(-300);
    m.reopenedBy = admin;
    cases.add({
      'case': 'reopened_stale_arrows',
      'path': 'matches/${m.id}',
      'round': 2,
      'athlete': 1,
      'shots_sum': m.arrows[2]!.$1.fold<int>(0, (a, b) => a + b),
      'stored': m.rounds[2]!.$1,
    });
  }

  /// bracket_progression.dart computePromotion.
  void promote(_Match m, Map<String, List<_Match>> matches) {
    if (!m.played || m.winner == null) return;
    final next = switch (m.stage) {
      '1_16' => '1_8',
      '1_8' => '1_4',
      '1_4' => '1_2',
      '1_2' => 'final',
      _ => null,
    };
    if (next == null) return;
    final target = matches[next]![(m.number - 1) ~/ 2];
    final rank = m.winner == m.a1 ? m.rank1 : m.rank2;
    if (m.number.isOdd) {
      target.a1 = m.winner;
      target.rank1 = rank;
    } else {
      target.a2 = m.winner;
      target.rank2 = rank;
    }
    if (m.stage == '1_2') {
      final third = matches['third']!.single;
      final lrank = m.loser == m.a1 ? m.rank1 : m.rank2;
      if (m.number.isOdd) {
        third.a1 = m.loser;
        third.rank1 = lrank;
      } else {
        third.a2 = m.loser;
        third.rank2 = lrank;
      }
    }
  }

  // --- protests and archive ------------------------------------------------

  Map<String, Map<String, Object?>> buildProtests() {
    final out = <String, Map<String, Object?>>{};
    // A qualification protest (Qalqan, Mens), resolved.
    final qa = order[(Discipline.qalqan, Category.mens)]![9];
    final qid = autoId();
    final qat = qa.lastEnteredAt!.plus(120);
    out[qid] = {
      'discipline': 'Qalqan',
      'category': 'Mens',
      'recordId': qa.id,
      'recordType': 'qualification',
      'disputedByAthleteId': qa.id,
      'disputedByAthleteName': qa.name,
      'scoresAtDispute': {qa.id: '${qa.storedTotal[Discipline.qalqan]}'},
      'reportedByJudge': qa.lastEnteredBy,
      'status': 'resolved',
      'createdAt': qat,
      'resolvedBy': admin,
      'resolvedAt': qat.plus(900),
      'resolutionNote': 'Checked against the target sheet.',
    };
    cases.add({
      'case': 'protest_resolved',
      'path': 'protests/$qid',
      'record_type': 'qualification',
      'record': 'athletes/${qa.id}',
      'stored_category': 'Mens',
    });
    // A match protest (Puta, Womens, 1/8 match 2), resolved.
    final m = brackets[(Discipline.puta, Category.womens)]!.firstWhere(
      (x) => x.stage == '1_8' && x.number == 2,
    );
    final mid = autoId();
    final label = '${m.score1} — ${m.score2}';
    out[mid] = {
      'discipline': 'Puta',
      'category': 'womens',
      'recordId': m.id,
      'recordType': 'match',
      'disputedByAthleteId': m.loser!.id,
      'disputedByAthleteName': m.loser!.name,
      'scoresAtDispute': {m.a1!.id: label, m.a2!.id: label},
      'reportedByJudge': m.judge,
      'status': 'resolved',
      'createdAt': m.at.plus(-60),
      'resolvedBy': admin,
      'resolvedAt': m.at.plus(-30),
      'resolutionNote': 'Round scores confirmed.',
    };
    cases.add({
      'case': 'protest_resolved',
      'path': 'protests/$mid',
      'record_type': 'match',
      'record': 'matches/${m.id}',
      'stored_category': 'womens',
    });
    return out;
  }

  /// A test run archived before the tournament (`Tournament_<d>_<m>_<hm>`).
  (String, Map<String, Object?>, Map<String, Map<String, Object?>>)
  buildArchive() {
    const id = 'Tournament_28_8_1530';
    final at = ts(
      DateTime.utc(2026, 8, 28, 10, 30).millisecondsSinceEpoch ~/ 1000,
    );
    final results = <String, Map<String, Object?>>{};
    for (var i = 0; i < 4; i++) {
      final c = i.isEven ? Category.mens : Category.womens;
      final a = _Athlete(
        id: autoId(),
        name: 'Synth T${i + 1} ${surname()}',
        country: _countries[i],
        category: c,
        disciplines: [Discipline.puta],
        createdAt: at.plus(-3600 + i),
      )..isTestData = true;
      a.ends[Discipline.puta] = spread(rng.range(20, 50), 7, 9);
      a.storedTotal[Discipline.puta] = a.endsSum(Discipline.puta);
      a.target[Discipline.puta] = '${i + 1}A';
      final doc = a.toFirestore();
      if (i == 3) {
        doc['category'] = 'Juniors';
        cases.add({
          'case': 'unknown_value_archive',
          'path': 'archives/$id/results/${a.id}',
          'field': 'category',
          'value': 'Juniors',
        });
      }
      results[a.id] = doc;
    }
    cases.add({
      'case': 'test_archive',
      'path': 'archives/$id',
      'results': results.length,
    });
    return (
      id,
      {
        'createdAt': at,
        'tournamentName': 'Test run',
        'archiveDate': '2026-08-28 15:30:12.000',
      },
      results,
    );
  }

  // --- Firestore documents -------------------------------------------------

  Map<String, Object?> matchDoc(_Match m) {
    Map<String, Object?> data(_Athlete a, int? rank) => {
      ...a.toFirestore(),
      'rank': rank,
    };
    final doc = <String, Object?>{
      if (m.generated) ...{
        'matchId': m.id,
        'discipline': m.ds.wire,
        'category': m.category.wire,
        'stage': m.stage,
        'createdAt': m.at.plus(-86400),
      },
      // An empty slot (a bye) has no athlete fields at all.
      if (m.a1 != null) ...{
        'athlete1Id': m.a1!.id,
        'athlete1Name': m.a1!.name,
        'athlete1Data': data(m.a1!, m.rank1),
      },
      if (m.a2 != null) ...{
        'athlete2Id': m.a2!.id,
        'athlete2Name': m.a2!.name,
        'athlete2Data': data(m.a2!, m.rank2),
      },
      'status': 'pending',
      'score1': 0,
      'score2': 0,
      'winnerId': '',
    };
    if (!m.played) return doc;
    doc['status'] = 'finished';
    doc['winnerId'] = m.winner!.id;
    if (m.rounds.isEmpty) return doc; // winner without a score
    doc.addAll({
      'discipline': m.ds.wire,
      'roundScores': {
        for (final e in m.rounds.entries)
          '${e.key}': {'1': e.value.$1, '2': e.value.$2},
      },
      'score1': m.score1,
      'score2': m.score2,
      'shootOff1': m.shootOff1,
      'shootOff2': m.shootOff2,
    });
    if (m.arrows.isNotEmpty) {
      doc['arrowsByRound'] = {
        for (final e in m.arrows.entries)
          '${e.key}': {'1': e.value.$1, '2': e.value.$2},
      };
    }
    if (m.audited) {
      doc['openedBy'] = m.judge;
      doc['openedAt'] = m.at.plus(-900);
      doc['lastEnteredBy'] = m.judge;
      doc['lastEnteredAt'] = m.at;
    }
    if (m.reopenedAt != null) {
      doc['reopenedBy'] = m.reopenedBy;
      doc['reopenedAt'] = m.reopenedAt;
    }
    return doc;
  }

  Map<String, String> exportFiles(
    Map<String, Map<String, Object?>> protests,
    (String, Map<String, Object?>, Map<String, Map<String, Object?>>) archive,
  ) {
    Map<String, Object?> sorted(Map<String, Object?> docs) {
      final keys = docs.keys.toList()..sort();
      return {for (final k in keys) k: _fsOrder(docs[k])};
    }

    final allMatches = [for (final l in brackets.values) ...l];
    final collections = <String, Map<String, Object?>>{
      'athletes': sorted({for (final a in athletes) a.id: a.toFirestore()}),
      'matches': sorted({for (final m in allMatches) m.id: matchDoc(m)}),
      'judges': sorted({
        for (var i = 0; i < judges.length; i++)
          judges[i]: {
            'role': 'judge',
            'targetStart': i * 5 + 1,
            'targetEnd': i * 5 + 5,
            'assignedDisciplines': [_discs[i % 3].wire],
            'lastUpdated': ts(_registration - 86400 + i),
          },
        admin: {'role': 'admin', 'lastUpdated': ts(_registration - 90000)},
      }),
      'bracket_config': sorted({
        for (final ds in _discs)
          for (final c in _cats)
            '${ds.key}_${c.wire.toLowerCase()}': {
              'discipline': ds.wire,
              'category': c.wire,
              'startStage': _bracketSizeOf(ds.discipline, c) == 32
                  ? '1_16'
                  : '1_8',
              'size': _bracketSizeOf(ds.discipline, c),
              'updatedAt': ts(_bracketDay - 3600),
            },
      }),
      'protests': sorted(protests),
      'settings': sorted({
        'targets': {
          for (final ds in _discs)
            ds.key: {'count': 30, 'perTargetMens': 4, 'perTargetWomens': 4},
          'updatedAt': ts(_registration + 3600),
        },
      }),
      'broadcast': sorted({
        'control': {
          'view': 'bracket',
          'discipline': 'Puta',
          'category': 'Mens',
          'stage': 'final',
          'slot': 1,
        },
      }),
      'judge_feedback': sorted({
        autoId(): {
          'text': 'The timer beeps early on target 5.',
          'category': 'timer',
          'reportedBy': judges[2],
          'status': 'open',
          'createdAt': ts(_qualificationDay + 5000),
        },
      }),
      'archives': sorted({archive.$1: archive.$2}),
    };
    final subs = <String, Map<String, Object?>>{
      'archives__results.json': {archive.$1: sorted(archive.$3)},
      // Every parent is denied under the old firestore.rules: nothing read.
      'athletes__results.json': {},
    };

    final files = <String, String>{};
    final hashes = <String, String>{};
    void write(String name, Object value) {
      final text = jsStringify(value);
      files[name] = text;
      hashes[name] = sha256.convert(utf8.encode(text)).toString();
    }

    final manifestCollections = <String, Object?>{};
    collections.forEach((c, docs) {
      write('$c.json', docs);
      manifestCollections[c] = {'documents': docs.length, 'error': null};
    });
    write('archives__results.json', subs['archives__results.json']!);
    write('athletes__results.json', subs['athletes__results.json']!);
    final archiveResults = subs['archives__results.json']!;
    final manifest = {
      'project': 'synthetic-export',
      'created_at': '2026-09-28T12:00:00.000Z',
      'mode': 'read-only full export',
      'collections': manifestCollections,
      'subcollections': {
        'archives/*/results': {
          'documents': archiveResults.values.fold<int>(
            0,
            (n, m) => n + (m! as Map).length,
          ),
          'parents_scanned': collections['archives']!.length,
          'parents_with_documents': archiveResults.length,
          'errors': 0,
          'error_kinds': <String>[],
        },
        'athletes/*/results': {
          'documents': 0,
          'parents_scanned': athletes.length,
          'parents_with_documents': 0,
          'errors': athletes.length,
          'error_kinds': ['permission-denied'],
        },
      },
      'files': hashes,
    };
    files['manifest.json'] = jsStringify(manifest);
    return files;
  }

  // --- protocols -----------------------------------------------------------

  (String, String) splitTarget(String t) =>
      (t.substring(0, t.length - 1), t.substring(t.length - 1));

  String targetOf(_Athlete a, Discipline d) =>
      a.legacyTarget.contains(d) ? a.targetAssignment : a.target[d]!;

  (Map<String, String>, Map<String, String>, Map<String, String>)
  buildProtocols() {
    // Qualification: every entrant, in the printed order, the place copied
    // as printed (this synthetic protocol prints 1..n; no shared-place rule
    // is invented). Ends a discipline does not have and absent shoot-offs
    // are "-" (templates/README.md).
    final qual = <List<String>>[];
    for (final ds in _discs) {
      final d = ds.discipline;
      for (final c in _cats) {
        final ranked = order[(d, c)]!;
        for (var i = 0; i < ranked.length; i++) {
          final a = ranked[i];
          final truth = a.endsSum(d);
          final place = i + 1;
          final (t, p) = splitTarget(targetOf(a, d));
          final e = a.ends[d]!;
          qual.add([
            ds.wire,
            c.wire,
            t,
            p,
            for (var k = 0; k < 7; k++) k < e.length ? '${e[k]}' : noValue,
            '$truth',
            // The printed shoot-off; here the boundary priority.
            // The printed shoot-off with the total (the shoot-off rule of
            // protocols.dart, `1+33`); here the boundary priority.
            a.shootOff[d] == null ? noValue : '${a.shootOff[d]}+$truth',
            '$place',
          ]);
        }
      }
    }

    final bracketRows = <List<String>>[];
    for (final ds in _discs) {
      for (final c in _cats) {
        final ms = brackets[(ds.discipline, c)]!;
        final finalPlayed = ms.firstWhere((m) => m.stage == 'final').played;
        for (final m in ms) {
          for (final slot in [1, 2]) {
            final a = slot == 1 ? m.a1 : m.a2;
            // A bye: BYE and "-" (templates/README.md).
            final (t, p) = a == null
                ? (byeTarget, noValue)
                : splitTarget(targetOf(a, ds.discipline));
            String? place;
            if (m.stage == 'final') {
              place = !m.played ? '2' : (m.winner == a ? '1' : '2');
            } else if (m.stage == 'third') {
              final base = finalPlayed ? 3 : 4;
              place = '${m.winner == a ? base : base + 1}';
            }
            final r = m.rounds;
            final score = slot == 1 ? m.score1 : m.score2;
            String so(int? v) => v == null ? noValue : '$v+$score';
            bracketRows.add([
              ds.wire,
              c.wire,
              m.stage,
              '${m.number}',
              '$slot',
              t,
              p,
              for (var k = 1; k <= 3; k++)
                r[k] == null ? noValue : '${slot == 1 ? r[k]!.$1 : r[k]!.$2}',
              so(slot == 1 ? m.shootOff1 : m.shootOff2),
              r.isEmpty ? noValue : '$score',
              m.winner == null ? noValue : (m.winner == a ? '1' : '0'),
              place ?? noValue,
            ]);
          }
        }
      }
    }

    // Both copies carry the same transcription error (the organisers'
    // protocol or the transfer differs from Firestore): Puta Womens 1/8
    // match 3, the winner's round 2 is one higher.
    final te = bracketRows.indexWhere(
      (r) =>
          r[0] == 'Puta' &&
          r[1] == 'Womens' &&
          r[2] == '1_8' &&
          r[3] == '3' &&
          r[12] == '1',
    );
    final teRow = bracketRows[te];
    final teRound = [
      7,
      8,
      9,
    ].firstWhere((k) => int.parse(teRow[k]) < _puta.duelArrows);
    final teBefore = teRow[teRound];
    teRow[teRound] = '${int.parse(teBefore) + 1}';
    teRow[11] = '${int.parse(teRow[11]) + 1}';
    if (teRow[10] != noValue) {
      // The printed shoot-off ends with the (changed) total.
      teRow[10] = '${teRow[10].split('+').first}+${teRow[11]}';
    }
    cases.add({
      'case': 'protocol_transcription_error',
      'file': 'protocol_bracket.csv',
      'key': {
        'discipline': 'Puta',
        'category': 'Womens',
        'stage': '1_8',
        'match': '3',
        'slot': teRow[4],
      },
      'column': ProtocolKind.bracket.columns[teRound],
      'firestore': teBefore,
      'protocol': teRow[teRound],
      'total_firestore': '${int.parse(teRow[11]) - 1}',
      'total_protocol': teRow[11],
    });

    final qualA = _csv(ProtocolKind.qualification.columns, qual);
    final bracketA = _csv(ProtocolKind.bracket.columns, bracketRows);

    // Copy B: the rows in another order, and one cell mistyped.
    final qualB = [
      for (final r in qual) [...r],
    ];
    final bracketB = [
      for (final r in bracketRows) [...r],
    ];
    rng
      ..shuffle(qualB)
      ..shuffle(bracketB);
    // Two end values transposed (the sum, and so the total, still agree).
    // Rank 10 of Puta Womens, or the next athlete with two different ends.
    final ranked = order[(Discipline.puta, Category.womens)]!;
    late List<String> row;
    late int col1;
    late int col2;
    late String tt;
    late String tp;
    for (var i = 9; ; i++) {
      (tt, tp) = splitTarget(targetOf(ranked[i], Discipline.puta));
      row = qualB.firstWhere(
        (r) => r[0] == 'Puta' && r[1] == 'Womens' && r[2] == tt && r[3] == tp,
      );
      col1 = 5; // end_2
      final other = [
        for (var k = 6; k <= 10; k++)
          if (row[k] != row[col1]) k,
      ];
      if (other.isNotEmpty) {
        col2 = other.first;
        break;
      }
    }
    final before = [row[col1], row[col2]];
    final checkedB = _csv(ProtocolKind.qualification.columns, qualB);
    row[col1] = before[1];
    row[col2] = before[0];
    cases.add({
      'case': 'protocol_copy_discrepancy',
      'file': 'protocol_qualification.csv',
      'key': {
        'discipline': 'Puta',
        'category': 'Womens',
        'target': tt,
        'position': tp,
      },
      'columns': [
        ProtocolKind.qualification.columns[col1],
        ProtocolKind.qualification.columns[col2],
      ],
      'values_a': before,
      'values_b': [row[col1], row[col2]],
    });

    final bracketBText = _csv(ProtocolKind.bracket.columns, bracketB);
    return (
      {'protocol_qualification.csv': qualA, 'protocol_bracket.csv': bracketA},
      {
        'protocol_qualification.csv': _csv(
          ProtocolKind.qualification.columns,
          qualB,
        ),
        'protocol_bracket.csv': bracketBText,
      },
      {
        'protocol_qualification.csv': checkedB,
        'protocol_bracket.csv': bracketBText,
      },
    );
  }

  // --- known corrections (synthetic) ---------------------------------------

  /// The compare discrepancies the synthetic data plants, described. Items
  /// follow `compare.dart` (athletes by target and position).
  List<KnownCorrection> buildCorrections(_Athlete totalMismatch) {
    const approved = 'synthetic data (CI), not an owner approval';
    String tp(_Athlete a, Discipline d) {
      final (t, p) = splitTarget(targetOf(a, d));
      return '$t$p';
    }

    // Equal totals below the cut: the core shares the place (the
    // regulation), the old app and its protocol order them by countback,
    // then name — every member after the first differs.
    final countback = <PinnedItem>[];
    for (final ds in _discs) {
      for (final c in _cats) {
        final d = ds.discipline;
        final ranked = order[(d, c)]!;
        for (var i = _bracketSizeOf(d, c); i < ranked.length;) {
          var j = i + 1;
          while (j < ranked.length &&
              ranked[j].endsSum(d) == ranked[i].endsSum(d)) {
            j++;
          }
          // The core shares place i + 1; the old app counts on.
          for (var k = i + 1; k < j; k++) {
            countback.add(
              PinnedItem(
                'qualification/${ds.wire}/${c.wire}/${tp(ranked[k], d)}/place',
                core: '${i + 1}',
                firestore: '${k + 1}',
                protocol: '${k + 1}',
              ),
            );
          }
          i = j;
        }
      }
    }
    final te = cases.singleWhere(
      (c) => c['case'] == 'protocol_transcription_error',
    );
    final teKey = te['key']! as Map<String, Object?>;
    final teBase =
        'bracket/Puta/Womens/1_8/${teKey['match']}/slot${teKey['slot']}';
    return [
      if (countback.isNotEmpty)
        KnownCorrection(
          id: 'countback-below-the-cut',
          category: CorrectionCategory.legacyRule,
          what:
              'Equal qualification totals below the cut have distinct places '
              'in the old app and in its protocol; the core shares the place.',
          why:
              'The old app orders equal totals by countback (full ends), then '
              'by name; the regulation has no such rule.',
          approvedBy: approved,
          items: countback,
        ),
      KnownCorrection(
        id: 'jamby-mens-stored-total',
        category: CorrectionCategory.dataError,
        what:
            'A stored Jamby total is one less than the sum of its ends '
            '(planted qualification_total_mismatch).',
        why:
            'An error of the old data, decided data_error in precheck; the '
            'core and the protocol use the sum of the ends.',
        approvedBy: approved,
        items: [
          PinnedItem(
            'qualification/Jamby/Mens/${tp(totalMismatch, Discipline.jamby)}/total',
            core: '${totalMismatch.endsSum(Discipline.jamby)}',
            firestore: '${totalMismatch.storedTotal[Discipline.jamby]}',
            protocol: '${totalMismatch.endsSum(Discipline.jamby)}',
          ),
        ],
      ),
      KnownCorrection(
        id: 'puta-womens-1-8-transcription',
        category: CorrectionCategory.protocolEdit,
        what:
            'The protocol shows one hit more in a round of Puta Womens 1/8 '
            'match ${teKey['match']} than Firestore and the core.',
        why:
            'Both copies carry it (planted protocol_transcription_error): '
            'the printed protocol differs from what was recorded.',
        approvedBy: approved,
        items: [
          PinnedItem(
            '$teBase/${te['column']}',
            core: '${te['firestore']}',
            firestore: '${te['firestore']}',
            protocol: '${te['protocol']}',
          ),
          PinnedItem(
            '$teBase/total',
            core: '${te['total_firestore']}',
            firestore: '${te['total_firestore']}',
            protocol: '${te['total_protocol']}',
          ),
        ],
      ),
    ];
  }
}

/// The synthetic owner's precheck decisions for [ex]: every decision item as
/// proposed (else `data_error`), protest outcomes alternating upheld /
/// rejected in id order. For the synthetic run only.
String syntheticDecisionsYaml(FirestoreExport ex) {
  final items = precheckItems(ex);
  final b = StringBuffer(
    '# Synthetic decisions (atyrau synth): not an owner decision.\n'
    'decisions:\n',
  );
  for (final i in items.where((i) => i.level == ItemLevel.decision)) {
    b.writeln('  "${i.id}": ${(i.suggested ?? Resolution.dataError).wire}');
  }
  b.writeln('protest_outcomes:');
  final protests = [
    for (final i in items)
      if (i.level == ItemLevel.protest) i.protestId!,
  ]..sort();
  for (var k = 0; k < protests.length; k++) {
    b.writeln('  "${protests[k]}": ${k.isEven ? 'upheld' : 'rejected'}');
  }
  return b.toString();
}
