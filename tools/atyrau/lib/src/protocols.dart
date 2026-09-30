/// Protocols transcribed by hand (keys only, no names) and the
/// reconciliation of two independent copies.
///
/// Two people transfer the organisers' PDF protocols into the CSV templates
/// (`templates/protocol_qualification.csv`, `templates/protocol_bracket.csv`).
/// [reconcile] keeps only the rows both copies agree on (they go to
/// `acceptance/atyrau/expected/`) and lists every disagreement with the line
/// of each copy, for a second look at the PDF.
///
/// Parsing is strict: an unknown, missing or duplicate column, an empty
/// cell (write [noValue], `-`, when the protocol shows nothing), a value that
/// is not a number, a key seen twice, Jamby ends 6–7 filled, a total that is
/// not the sum of its ends or rounds, a shoot-off cell that does not end with
/// the row's total, a played match without exactly one winner, a place
/// outside the final and third-place rows — each is a
/// [ProtocolFormatException] naming the file and line. The transcription
/// guide is `templates/README.md`.
///
/// **The shoot-off rule** (one rule for both files, column `shootoff`): the
/// cell is the shoot-off followed by the total, joined by `+`, exactly as the
/// combined printed cell reads — `1+33` is a shoot-off of 1 and a total of
/// 33; `total` then holds `33`. When the protocol prints the shoot-off apart
/// from the total, it is written the same way. The last part must equal
/// `total`; [printedShootoffScore] is the sum of the other parts.
library;

import 'dart:io';

import 'cli.dart';
import 'firestore/model.dart' show Category, Discipline;

/// The two protocol files.
enum ProtocolKind {
  qualification(
    'protocol_qualification.csv',
    ['discipline', 'category', 'target', 'position'],
    [
      'end_1',
      'end_2',
      'end_3',
      'end_4',
      'end_5',
      'end_6',
      'end_7',
      'total',
      'shootoff',
      'place',
    ],
  ),
  bracket(
    'protocol_bracket.csv',
    ['discipline', 'category', 'stage', 'match', 'slot'],
    [
      'target',
      'position',
      'round_1',
      'round_2',
      'round_3',
      'shootoff',
      'total',
      'winner',
      'place',
    ],
  );

  const ProtocolKind(this.fileName, this.keyColumns, this.valueColumns);

  final String fileName;

  /// Columns that identify a row (never empty).
  final List<String> keyColumns;

  /// The other columns. In the bracket, `target` and `position` name the
  /// athlete of the slot and are never [noValue] (a bye is `BYE` and `-`).
  final List<String> valueColumns;

  List<String> get columns => [...keyColumns, ...valueColumns];
}

/// A malformed protocol file.
class ProtocolFormatException implements Exception {
  const ProtocolFormatException(this.source, this.line, this.message);

  final String source;
  final int line;
  final String message;

  @override
  String toString() => '$source:$line: $message';
}

/// One data row. [values] are normalised (trimmed, numbers without leading
/// zeros) and cover every column of the kind.
class ProtocolRow {
  const ProtocolRow(this.line, this.values, this.key);

  /// 1-based line in the source file.
  final int line;
  final Map<String, String> values;

  /// The key columns joined with `|`.
  final String key;
}

class ProtocolFile {
  const ProtocolFile(this.kind, this.source, this.rows);

  final ProtocolKind kind;
  final String source;
  final List<ProtocolRow> rows;
}

/// Both protocol files of one copy.
typedef ProtocolSet = Map<ProtocolKind, ProtocolFile>;

/// The explicit "the protocol has no value here" token (an empty cell is an
/// error, so a forgotten cell is never read as "no value").
const noValue = '-';

/// The target cell of a bye slot (its position is [noValue]).
const byeTarget = 'BYE';

/// Longest number accepted in a cell.
const _maxDigits = 4;

// ---------------------------------------------------------------------------
// CSV

/// Splits CSV text into records with the line each starts on. Quoted cells
/// (`"a,b"`, `""` for a quote) are allowed; a line break inside a quote is
/// not (keys and numbers never need one).
List<(int, List<String>)> _records(String text, String source) {
  var t = text;
  if (t.startsWith('﻿')) t = t.substring(1);
  final lines = t.split('\n');
  final out = <(int, List<String>)>[];
  for (var i = 0; i < lines.length; i++) {
    var line = lines[i];
    if (line.endsWith('\r')) line = line.substring(0, line.length - 1);
    if (line.trim().isEmpty) continue;
    final cells = <String>[];
    final cell = StringBuffer();
    var quoted = false;
    var closed = false; // a quoted cell ended; only "," may follow
    var j = 0;
    Never quoteError() => throw ProtocolFormatException(
      source,
      i + 1,
      'a quote inside cell ${cells.length + 1} (quotes may only enclose a '
      'whole cell)',
    );
    while (j < line.length) {
      final ch = line[j];
      if (quoted) {
        if (ch == '"') {
          if (j + 1 < line.length && line[j + 1] == '"') {
            cell.write('"');
            j++;
          } else {
            quoted = false;
            closed = true;
          }
        } else {
          cell.write(ch);
        }
      } else if (ch == ',') {
        cells.add(cell.toString());
        cell.clear();
        closed = false;
      } else if (ch == '"') {
        if (closed || cell.toString().trim().isNotEmpty) quoteError();
        quoted = true;
      } else if (closed) {
        if (ch.trim().isNotEmpty) quoteError();
      } else {
        cell.write(ch);
      }
      j++;
    }
    if (quoted) {
      throw ProtocolFormatException(source, i + 1, 'unterminated quote');
    }
    cells.add(cell.toString());
    out.add((i + 1, cells));
  }
  return out;
}

String _csvCell(String v) =>
    v.contains(',') || v.contains('"') ? '"${v.replaceAll('"', '""')}"' : v;

/// CSV text of [rows] in canonical order, with the template header.
String protocolCsv(ProtocolKind kind, List<ProtocolRow> rows) {
  final b = StringBuffer()..writeln(kind.columns.join(','));
  for (final r in sortRows(kind, rows)) {
    b.writeln([for (final c in kind.columns) _csvCell(r.values[c]!)].join(','));
  }
  return b.toString();
}

// ---------------------------------------------------------------------------
// Parsing

final _number = RegExp(r'^[0-9]+$');
final _position = RegExp(r'^[A-Z]$');
final _shootoff = RegExp(r'^[0-9]{1,4}(\+[0-9]{1,4})+$');
const _stages = ['1_32', '1_16', '1_8', '1_4', '1_2', 'final', 'third'];

final _disciplines = [for (final d in Discipline.values) d.wire];
final _categories = [for (final c in Category.values) c.wire];

/// Parses one protocol file.
ProtocolFile parseProtocol(
  ProtocolKind kind,
  String text, {
  required String source,
}) {
  final records = _records(text, source);
  if (records.isEmpty) {
    throw ProtocolFormatException(source, 1, 'no header line');
  }
  final (headerLine, header) = records.first;
  final columns = [for (final h in header) h.trim()];
  final seen = <String>{};
  for (final c in columns) {
    if (!kind.columns.contains(c)) {
      throw ProtocolFormatException(
        source,
        headerLine,
        'unknown column "$c" (expected ${kind.columns.join(', ')})',
      );
    }
    if (!seen.add(c)) {
      throw ProtocolFormatException(
        source,
        headerLine,
        'duplicate column "$c"',
      );
    }
  }
  final missing = [
    for (final c in kind.columns)
      if (!seen.contains(c)) c,
  ];
  if (missing.isNotEmpty) {
    throw ProtocolFormatException(
      source,
      headerLine,
      'missing column(s) ${missing.join(', ')}',
    );
  }

  final rows = <ProtocolRow>[];
  final byKey = <String, int>{};
  for (final (line, cells) in records.skip(1)) {
    if (cells.length != columns.length) {
      throw ProtocolFormatException(
        source,
        line,
        '${cells.length} cells, the header has ${columns.length}',
      );
    }
    final raw = {
      for (var i = 0; i < columns.length; i++) columns[i]: cells[i].trim(),
    };
    final values = <String, String>{};
    for (final c in kind.columns) {
      values[c] = _value(kind, c, raw[c]!, source, line);
    }
    _checkRow(kind, values, source, line);
    final key = [for (final c in kind.keyColumns) values[c]].join('|');
    final before = byKey[key];
    if (before != null) {
      throw ProtocolFormatException(
        source,
        line,
        'key ${key.replaceAll('|', ' / ')} already on line $before',
      );
    }
    byKey[key] = line;
    rows.add(ProtocolRow(line, Map.unmodifiable(values), key));
  }
  if (kind == ProtocolKind.bracket) _checkMatches(rows, source);
  return ProtocolFile(kind, source, List.unmodifiable(rows));
}

bool _isNumber(String v) => v != noValue && v != byeTarget;

/// Checks within one row: Jamby's ends 6–7, sums, place, byes.
void _checkRow(
  ProtocolKind kind,
  Map<String, String> v,
  String source,
  int line,
) {
  Never bad(String why) => throw ProtocolFormatException(source, line, why);
  final (parts, label) = switch (kind) {
    ProtocolKind.qualification => (
      [
        for (var i = 1; i <= (v['discipline'] == 'Jamby' ? 5 : 7); i++)
          'end_$i',
      ],
      'ends',
    ),
    ProtocolKind.bracket => (['round_1', 'round_2', 'round_3'], 'rounds'),
  };
  if (kind == ProtocolKind.qualification && v['discipline'] == 'Jamby') {
    for (final c in ['end_6', 'end_7']) {
      if (v[c] != noValue) {
        bad('column "$c": Jamby has 5 ends, write "$noValue"');
      }
    }
  }
  final total = v['total']!;
  final shootoff = v['shootoff']!;
  if (shootoff != noValue) {
    final last = shootoff.substring(shootoff.lastIndexOf('+') + 1);
    if (!_isNumber(total) || '${int.parse(last)}' != total) {
      bad(
        'column "shootoff": "$shootoff" must end with the total '
        '(${_isNumber(total) ? '"+$total"' : 'and "total" is "$noValue"'}): '
        'write the shoot-off and the total as printed, e.g. 1+33 with total '
        '33',
      );
    }
  }
  if (_isNumber(total) && parts.every((c) => _isNumber(v[c]!))) {
    final sum = parts.fold(0, (a, c) => a + int.parse(v[c]!));
    if (sum != int.parse(total)) {
      bad('column "total": $total, but the $label sum to $sum');
    }
  }
  if (kind == ProtocolKind.bracket) {
    final end = v['stage'] == 'final' || v['stage'] == 'third';
    if (!end && v['place'] != noValue) {
      bad(
        'column "place": only final and third-place rows have a place '
        '(write "$noValue")',
      );
    }
    final bye = v['target'] == byeTarget;
    if (bye != (v['position'] == noValue)) {
      bad(
        bye
            ? 'column "position": a $byeTarget slot has position "$noValue"'
            : 'column "position": "$noValue" is only for a $byeTarget slot',
      );
    }
  }
}

/// Checks across the two rows of each match: both slots present, and a
/// played match (any total or winner shown) has exactly one winner.
void _checkMatches(List<ProtocolRow> rows, String source) {
  final matches = <String, List<ProtocolRow>>{};
  for (final r in rows) {
    final v = r.values;
    matches
        .putIfAbsent(
          [v['discipline'], v['category'], v['stage'], v['match']].join('|'),
          () => [],
        )
        .add(r);
  }
  for (final pair in matches.values) {
    final last = pair.map((r) => r.line).reduce((a, b) => a > b ? a : b);
    if (pair.length != 2) {
      final has = pair.single.values['slot'];
      throw ProtocolFormatException(
        source,
        last,
        'match has no slot ${has == '1' ? 2 : 1} row',
      );
    }
    final played = pair.any(
      (r) => r.values['winner'] != noValue || r.values['total'] != noValue,
    );
    if (!played) continue;
    final winners = [for (final r in pair) r.values['winner']]..sort();
    if (winners[0] != '0' || winners[1] != '1') {
      throw ProtocolFormatException(
        source,
        last,
        'a played match needs exactly one winner (1) and one loser (0); '
        'lines ${pair.map((r) => r.line).join(' and ')} have '
        '${pair.map((r) => r.values['winner']).join(' and ')}',
      );
    }
  }
}

String _value(
  ProtocolKind kind,
  String column,
  String v,
  String source,
  int line,
) {
  Never bad(String why) =>
      throw ProtocolFormatException(source, line, 'column "$column": $why');
  if (v.isEmpty) {
    throw ProtocolFormatException(
      source,
      line,
      'empty cell in column "$column" (write "$noValue" when the protocol '
      'shows no value)',
    );
  }
  final isKey = kind.keyColumns.contains(column);
  if (v == noValue) {
    if (isKey || (column == 'target')) {
      throw ProtocolFormatException(
        source,
        line,
        'key column "$column" cannot be "$noValue"',
      );
    }
    return noValue;
  }
  String number() {
    if (!_number.hasMatch(v)) bad('"$v" is not a number');
    if (v.length > _maxDigits) {
      bad('"$v" is too long for a number (at most $_maxDigits digits)');
    }
    return '${int.parse(v)}';
  }

  switch (column) {
    case 'discipline':
      if (!_disciplines.contains(v)) {
        bad('"$v" is not one of ${_disciplines.join(', ')}');
      }
      return v;
    case 'category':
      if (!_categories.contains(v)) {
        bad('"$v" is not one of ${_categories.join(', ')}');
      }
      return v;
    case 'stage':
      if (!_stages.contains(v)) bad('"$v" is not one of ${_stages.join(', ')}');
      return v;
    case 'position':
      if (!_position.hasMatch(v)) bad('"$v" is not one letter A-Z');
      return v;
    case 'target' when kind == ProtocolKind.bracket && v == byeTarget:
      return v;
    case 'target' || 'match':
      final n = number();
      if (n == '0') bad('must be 1 or more');
      return n;
    case 'slot':
      final n = number();
      if (n != '1' && n != '2') bad('"$v" is not 1 or 2');
      return n;
    case 'winner':
      final n = number();
      if (n != '0' && n != '1') bad('"$v" is not 0 or 1');
      return n;
    case 'shootoff':
      if (!_shootoff.hasMatch(v)) {
        bad(
          '"$v" is not a shoot-off with its total like 1+33 (digits joined '
          'by +, the total last)',
        );
      }
      return v;
    default:
      return number();
  }
}

/// The shoot-off score of [row] under the shoot-off rule (see the library
/// comment): the parts of its `shootoff` cell before the total, summed
/// (`1+33` → 1, `9+1+33` → 10); null for `-`. The cell was checked by
/// [parseProtocol].
int? printedShootoffScore(ProtocolRow row) {
  final cell = row.values['shootoff']!;
  if (cell == noValue) return null;
  final parts = cell.split('+');
  return parts
      .sublist(0, parts.length - 1)
      .fold<int>(0, (a, p) => a + int.parse(p));
}

/// Reads both protocol files of a copy from [dir].
ProtocolSet readProtocolDir(String dir) => {
  for (final k in ProtocolKind.values)
    k: () {
      final f = File('$dir/${k.fileName}');
      if (!f.existsSync()) {
        throw ProtocolFormatException(f.path, 0, 'file is missing');
      }
      return parseProtocol(k, f.readAsStringSync(), source: f.path);
    }(),
};

// ---------------------------------------------------------------------------
// Reconciliation

/// Rows sorted by key: discipline, category and stage in their fixed order,
/// numbers numerically.
List<ProtocolRow> sortRows(ProtocolKind kind, List<ProtocolRow> rows) {
  int part(String column, String v) => switch (column) {
    'discipline' => _disciplines.indexOf(v),
    'category' => _categories.indexOf(v),
    'stage' => _stages.indexOf(v),
    'position' => v.codeUnitAt(0),
    _ => int.parse(v),
  };
  int compare(ProtocolRow a, ProtocolRow b) {
    for (final c in kind.keyColumns) {
      final d = part(c, a.values[c]!) - part(c, b.values[c]!);
      if (d != 0) return d;
    }
    return 0;
  }

  return [...rows]..sort(compare);
}

/// A row the two copies do not agree on.
class ProtocolDiscrepancy {
  const ProtocolDiscrepancy({
    required this.kind,
    required this.key,
    required this.lineA,
    required this.lineB,
    required this.columns,
  });

  final ProtocolKind kind;

  /// Key columns joined with `|`.
  final String key;

  /// Line in copy A / copy B; null when the row is missing in that copy.
  final int? lineA;
  final int? lineB;

  /// Columns that differ (empty when a copy lacks the row).
  final List<({String column, String a, String b})> columns;
}

class ReconcileResult {
  const ReconcileResult(this.matched, this.discrepancies, this.sources);

  /// Rows both copies agree on, in canonical order.
  final Map<ProtocolKind, List<ProtocolRow>> matched;
  final List<ProtocolDiscrepancy> discrepancies;

  /// File of copy A and copy B per kind.
  final Map<ProtocolKind, (String, String)> sources;
}

/// Compares two copies row by row by key; the order of rows does not matter.
ReconcileResult reconcile(ProtocolSet copyA, ProtocolSet copyB) {
  final matched = <ProtocolKind, List<ProtocolRow>>{};
  final discrepancies = <ProtocolDiscrepancy>[];
  final sources = <ProtocolKind, (String, String)>{};
  for (final kind in ProtocolKind.values) {
    final a = copyA[kind]!;
    final b = copyB[kind]!;
    sources[kind] = (a.source, b.source);
    final rowsA = {for (final r in a.rows) r.key: r};
    final rowsB = {for (final r in b.rows) r.key: r};
    final keys = {...rowsA.keys, ...rowsB.keys};
    final agree = <ProtocolRow>[];
    final differ = <ProtocolRow>[];
    for (final k in keys) {
      final ra = rowsA[k];
      final rb = rowsB[k];
      final same =
          ra != null &&
          rb != null &&
          kind.columns.every((c) => ra.values[c] == rb.values[c]);
      if (same) {
        agree.add(ra);
      } else {
        differ.add((ra ?? rb)!);
      }
    }
    matched[kind] = sortRows(kind, agree);
    for (final r in sortRows(kind, differ)) {
      final ra = rowsA[r.key];
      final rb = rowsB[r.key];
      discrepancies.add(
        ProtocolDiscrepancy(
          kind: kind,
          key: r.key,
          lineA: ra?.line,
          lineB: rb?.line,
          columns: ra == null || rb == null
              ? const []
              : [
                  for (final c in kind.columns)
                    if (ra.values[c] != rb.values[c])
                      (column: c, a: ra.values[c]!, b: rb.values[c]!),
                ],
        ),
      );
    }
  }
  return ReconcileResult(matched, discrepancies, sources);
}

/// Markdown report of a reconciliation (keys and numbers only).
String renderReconcileReport(ReconcileResult r) {
  final n = r.discrepancies.length;
  final b = StringBuffer()
    ..writeln('# Protocol reconciliation')
    ..writeln();
  for (final k in ProtocolKind.values) {
    final (a, c) = r.sources[k]!;
    b.writeln(
      '- ${k.fileName}: ${r.matched[k]!.length} matching row(s) → expected '
      '(copy A: `$a`, copy B: `$c`)',
    );
  }
  b
    ..writeln()
    ..writeln(
      n == 0
          ? '**No discrepancies: the copies agree.**'
          : '**$n discrepanc${n == 1 ? 'y' : 'ies'}: check these rows against '
                'the PDF and correct the copy that is wrong.**',
    )
    ..writeln();
  for (final d in r.discrepancies) {
    final where = [
      d.lineA == null ? 'missing in copy A' : 'copy A line ${d.lineA}',
      d.lineB == null ? 'missing in copy B' : 'copy B line ${d.lineB}',
    ].join(', ');
    final what = d.columns
        .map((c) => '${c.column}: A "${c.a}", B "${c.b}"')
        .join('; ');
    b.writeln(
      '- ${d.kind.fileName} — ${d.key.replaceAll('|', ' / ')} — $where'
      '${what.isEmpty ? '' : ' — $what'}',
    );
  }
  return b.toString();
}

/// `unreconciled.csv`: the rows still to be checked against the PDF, keys,
/// lines and column names only (no values).
String unreconciledCsv(ReconcileResult r) {
  final b = StringBuffer()..writeln('file,key,line_a,line_b,columns');
  for (final d in r.discrepancies) {
    b.writeln(
      [
        d.kind.fileName,
        _csvCell(d.key.replaceAll('|', '/')),
        d.lineA ?? noValue,
        d.lineB ?? noValue,
        d.columns.isEmpty ? noValue : d.columns.map((c) => c.column).join(';'),
      ].join(','),
    );
  }
  return b.toString();
}

/// `atyrau reconcile <copyA> <copyB> [--out] [--report]`. Writes the
/// matching rows and `unreconciled.csv` to `--out`.
Future<int> reconcileCommand(
  CommandArgs args,
  StringSink out,
  StringSink err,
) async {
  final a = args as ReconcileArgs;
  final result = reconcile(readProtocolDir(a.copyA), readProtocolDir(a.copyB));
  Directory(a.outDir).createSync(recursive: true);
  for (final k in ProtocolKind.values) {
    File(
      '${a.outDir}/${k.fileName}',
    ).writeAsStringSync(protocolCsv(k, result.matched[k]!));
  }
  File(
    '${a.outDir}/unreconciled.csv',
  ).writeAsStringSync(unreconciledCsv(result));
  File(a.report).writeAsStringSync(renderReconcileReport(result));
  final n = result.discrepancies.length;
  out.writeln(
    'reconcile: ${ProtocolKind.values.map((k) => '${result.matched[k]!.length} ${k.name}').join(', ')} '
    'row(s) to ${a.outDir}; $n discrepanc${n == 1 ? 'y' : 'ies'}; report '
    '${a.report}',
  );
  return n == 0 ? ExitCodes.ok : ExitCodes.unresolved;
}
