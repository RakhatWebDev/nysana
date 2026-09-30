import 'dart:convert';
import 'dart:io';

import 'package:atyrau/src/cli.dart';
import 'package:atyrau/src/commands.dart';
import 'package:atyrau/src/protocols.dart';
import 'package:atyrau/src/synth.dart';
import 'package:test/test.dart';

Directory tempDir() {
  final d = Directory.systemTemp.createTempSync('atyrau_protocols_');
  addTearDown(() => d.deleteSync(recursive: true));
  return d;
}

Map<String, Object?> caseOf(SynthBundle b, String name) => [
  for (final c
      in (b.manifest['cases']! as List<Object?>).cast<Map<String, Object?>>())
    if (c['case'] == name) c,
].single;

ProtocolSet parseSet(Map<String, String> files, String label) => {
  for (final k in ProtocolKind.values)
    k: parseProtocol(k, files[k.fileName]!, source: '$label/${k.fileName}'),
};

/// The same file with its data rows in reverse order.
String reversed(String csv) {
  final lines = const LineSplitter().convert(csv);
  return '${[lines.first, ...lines.skip(1).toList().reversed].join('\n')}\n';
}

const qHeader =
    'discipline,category,target,position,end_1,end_2,end_3,end_4,end_5,'
    'end_6,end_7,total,shootoff,place';
const qRow = 'Puta,Mens,1,A,9,9,9,9,9,9,7,61,-,1';
const bHeader =
    'discipline,category,stage,match,slot,target,position,round_1,'
    'round_2,round_3,shootoff,total,winner,place';

Matcher formatError(int line, String text) => throwsA(
  isA<ProtocolFormatException>()
      .having((e) => e.line, 'line', line)
      .having((e) => e.toString(), 'message', contains(text)),
);

void main() {
  group('templates', () {
    test('headers are the protocol columns, keys only', () {
      for (final k in ProtocolKind.values) {
        final text = File('templates/${k.fileName}').readAsStringSync();
        expect(text, '${k.columns.join(',')}\n');
        final empty = parseProtocol(k, text, source: k.fileName);
        expect(empty.rows, isEmpty);
      }
      expect(ProtocolKind.qualification.columns, isNot(contains('name')));
      expect(ProtocolKind.bracket.columns, isNot(contains('name')));
    });
  });

  group('strict parsing', () {
    ProtocolFile q(String body) => parseProtocol(
      ProtocolKind.qualification,
      '$qHeader\n$body',
      source: 'q.csv',
    );
    ProtocolFile br(String body) =>
        parseProtocol(ProtocolKind.bracket, '$bHeader\n$body', source: 'b.csv');

    test('a good row; "-" is the explicit "no value"', () {
      final f = q('$qRow\nJamby,Womens,13,B,5,4,5,3,5,-,-,22,1+22,2\n');
      expect(f.rows, hasLength(2));
      expect(f.rows[1].line, 3);
      expect(f.rows[1].values['end_6'], '-');
      expect(f.rows[1].values['total'], '22');
      expect(f.rows[1].values['shootoff'], '1+22');
      expect(printedShootoffScore(f.rows[1]), 1);
      expect(printedShootoffScore(f.rows[0]), isNull);
    });

    test('an empty cell is an error: write "-"', () {
      expect(
        () => q('Jamby,Womens,13,B,5,4,5,3,5,,,22,-,2\n'),
        formatError(2, 'empty cell in column "end_6"'),
      );
      expect(
        () => q('Puta,Mens,1,A,9,9,9,9,9,9,7,61,-,\n'),
        formatError(2, 'empty cell in column "place"'),
      );
    });

    test('numbers are normalised, cells trimmed', () {
      final f = q('Puta, Mens ,01,A,09,9,9,9,9,9,7,61,-,1\n');
      expect(f.rows.single.values['target'], '1');
      expect(f.rows.single.values['category'], 'Mens');
      expect(f.rows.single.values['end_1'], '9');
    });

    test('BOM, CRLF and quoted cells are accepted', () {
      final f = parseProtocol(
        ProtocolKind.qualification,
        '﻿$qHeader\r\n"Puta","Mens",1,A,9,9,9,9,9,9,7,61,-,1\r\n\r\n',
        source: 'q.csv',
      );
      expect(f.rows.single.values['discipline'], 'Puta');
    });

    test('a quote inside a cell and over-long numbers', () {
      expect(
        () => q('Pu"ta,Mens,1,A,9,9,9,9,9,9,7,61,-,1\n'),
        formatError(2, 'quote'),
      );
      expect(
        () => q('"Puta"x,Mens,1,A,9,9,9,9,9,9,7,61,-,1\n'),
        formatError(2, 'quote'),
      );
      expect(
        () => q('Puta,Mens,1,A,9,9,9,9,9,9,7,61,-,12345\n'),
        formatError(2, 'too long'),
      );
    });

    test('unknown column', () {
      expect(
        () => parseProtocol(
          ProtocolKind.qualification,
          '$qHeader,name\n$qRow,x\n',
          source: 'q.csv',
        ),
        formatError(1, 'unknown column "name"'),
      );
    });

    test('missing and duplicate columns', () {
      expect(
        () => parseProtocol(
          ProtocolKind.qualification,
          'discipline,category,target,position\n',
          source: 'q.csv',
        ),
        formatError(1, 'missing column'),
      );
      expect(
        () => parseProtocol(
          ProtocolKind.qualification,
          '$qHeader,total\n',
          source: 'q.csv',
        ),
        formatError(1, 'duplicate column "total"'),
      );
    });

    test('columns in another order are fine', () {
      final f = parseProtocol(
        ProtocolKind.qualification,
        'place,shootoff,total,end_7,end_6,end_5,end_4,end_3,end_2,end_1,'
        'position,target,category,discipline\n'
        '1,-,61,7,9,9,9,9,9,9,A,1,Mens,Puta\n',
        source: 'q.csv',
      );
      expect(f.rows.single.values['end_7'], '7');
    });

    test('a key cannot be "-"', () {
      expect(
        () => q('$qRow\nPuta,Mens,-,B,1,1,1,1,1,1,1,7,-,2\n'),
        formatError(3, 'key column "target"'),
      );
    });

    test('non-numeric sum', () {
      expect(
        () => q('Puta,Mens,1,A,9,9,x,9,9,9,7,61,-,1\n'),
        formatError(2, 'end_3'),
      );
      expect(
        () => q('Puta,Mens,1,A,9,9,9,9,9,9,7,6 1,-,1\n'),
        formatError(2, 'not a number'),
      );
    });

    test('bad key values', () {
      expect(
        () => q('Kishi Fetih,Mens,1,A,9,9,9,9,9,9,7,61,-,1\n'),
        formatError(2, 'discipline'),
      );
      expect(
        () => q('Puta,Juniors,1,A,9,9,9,9,9,9,7,61,-,1\n'),
        formatError(2, 'category'),
      );
      expect(
        () => q('Puta,Mens,A1,A,9,9,9,9,9,9,7,61,-,1\n'),
        formatError(2, 'target'),
      );
      expect(
        () => q('Puta,Mens,1,AA,9,9,9,9,9,9,7,61,-,1\n'),
        formatError(2, 'position'),
      );
      expect(
        () => q('Puta,Mens,1,A,9,9,9,9,9,9,7,61,one,1\n'),
        formatError(2, 'shootoff'),
      );
    });

    test('Jamby has 5 ends: end_6 and end_7 must be "-"', () {
      expect(
        () => q('Jamby,Mens,1,A,5,5,5,5,5,0,-,25,-,1\n'),
        formatError(2, 'Jamby has 5 ends'),
      );
    });

    test('a filled total equals the sum of the filled ends', () {
      expect(
        () => q('Puta,Mens,1,A,9,9,9,9,9,9,7,60,-,1\n'),
        formatError(2, 'ends sum to 61'),
      );
      // Skipped when an end is not shown.
      expect(q('Puta,Mens,1,A,-,-,-,-,-,-,-,60,-,1\n').rows, hasLength(1));
      expect(q('Puta,Mens,1,A,9,9,9,9,9,9,-,60,-,1\n').rows, hasLength(1));
    });

    test('wrong number of cells', () {
      expect(() => q('Puta,Mens,1,A,9\n'), formatError(2, '5 cells'));
    });

    test('the same key twice', () {
      expect(() => q('$qRow\n$qRow\n'), formatError(3, 'line 2'));
    });

    test('bracket rows: a pair per match, one winner, sums', () {
      final f = br(
        'Puta,Mens,1_16,1,1,7,A,3,7,9,-,19,0,-\n'
        'Puta,Mens,1_16,1,2,4,D,5,8,8,-,21,1,-\n',
      );
      expect(f.rows.first.key, 'Puta|Mens|1_16|1|1');
      expect(
        () => br('Puta,Mens,1_64,1,1,7,A,3,7,9,-,19,0,-\n'),
        formatError(2, 'stage'),
      );
      expect(
        () => br('Puta,Mens,1_16,1,3,7,A,3,7,9,-,19,0,-\n'),
        formatError(2, 'slot'),
      );
      expect(
        () => br('Puta,Mens,1_16,1,1,7,A,3,7,9,-,19,2,-\n'),
        formatError(2, 'winner'),
      );
      expect(
        () => br('Puta,Mens,1_16,1,1,7,A,3,7,9,-,18,0,-\n'),
        formatError(2, 'rounds sum to 19'),
      );
    });

    test('a played match has exactly one winner', () {
      expect(
        () => br(
          'Puta,Mens,1_16,1,1,7,A,3,7,9,-,19,1,-\n'
          'Puta,Mens,1_16,1,2,4,D,5,8,8,-,21,1,-\n',
        ),
        formatError(3, 'exactly one winner'),
      );
      expect(
        () => br(
          'Puta,Mens,1_16,1,1,7,A,3,7,9,-,19,-,-\n'
          'Puta,Mens,1_16,1,2,4,D,5,8,8,-,21,-,-\n',
        ),
        formatError(3, 'exactly one winner'),
      );
      expect(
        () => br('Puta,Mens,1_16,1,1,7,A,3,7,9,-,19,0,-\n'),
        formatError(2, 'no slot 2'),
      );
      // Not played: every value "-".
      expect(
        br(
          'Puta,Mens,final,1,1,7,A,-,-,-,-,-,-,2\n'
          'Puta,Mens,final,1,2,4,D,-,-,-,-,-,-,2\n',
        ).rows,
        hasLength(2),
      );
    });

    test('place only on final and third-place rows', () {
      expect(
        () => br(
          'Puta,Mens,1_16,1,1,7,A,3,7,9,-,19,0,5\n'
          'Puta,Mens,1_16,1,2,4,D,5,8,8,-,21,1,-\n',
        ),
        formatError(2, 'place'),
      );
    });

    test('a bye: BYE in the target cell, position "-"', () {
      final f = br(
        'Puta,Mens,1_16,1,1,7,A,-,-,-,-,-,1,-\n'
        'Puta,Mens,1_16,1,2,BYE,-,-,-,-,-,-,0,-\n',
      );
      expect(f.rows[1].values['target'], 'BYE');
      expect(
        () => br(
          'Puta,Mens,1_16,1,1,7,A,-,-,-,-,-,1,-\n'
          'Puta,Mens,1_16,1,2,BYE,A,-,-,-,-,-,0,-\n',
        ),
        formatError(3, 'BYE'),
      );
      expect(
        () => br(
          'Puta,Mens,1_16,1,1,7,-,-,-,-,-,-,1,-\n'
          'Puta,Mens,1_16,1,2,BYE,-,-,-,-,-,-,0,-\n',
        ),
        formatError(2, 'position'),
      );
    });

    test('the shoot-off rule: the shoot-off, then the total (1+33, total '
        '33), in both files', () {
      expect(
        printedShootoffScore(
          q('Qalqan,Womens,3,A,5,5,5,5,5,5,3,33,9+1+33,32\n').rows.single,
        ),
        10,
      );
      expect(
        () => q('Qalqan,Womens,3,A,5,5,5,5,5,5,3,33,1+34,32\n'),
        formatError(2, 'must end with the total ("+33")'),
      );
      expect(
        () => q('Qalqan,Womens,3,A,5,5,5,5,5,5,3,33,1,32\n'),
        formatError(2, 'a shoot-off with its total like 1+33'),
      );
      expect(
        () => q('Qalqan,Womens,3,A,-,-,-,-,-,-,-,-,1+33,32\n'),
        formatError(2, 'and "total" is "-"'),
      );
      final b = br(
        'Puta,Mens,1_16,1,1,7,A,5,6,7,1+18,18,1,-\n'
        'Puta,Mens,1_16,1,2,4,D,6,6,6,0+18,18,0,-\n',
      );
      expect([for (final r in b.rows) printedShootoffScore(r)], [1, 0]);
      expect(
        () => br(
          'Puta,Mens,1_16,1,1,7,A,5,6,7,1+17,18,1,-\n'
          'Puta,Mens,1_16,1,2,4,D,6,6,6,0+18,18,0,-\n',
        ),
        formatError(2, 'must end with the total ("+18")'),
      );
    });

    test('an unterminated quote', () {
      expect(
        () => q('"Puta,Mens,1,A,9,9,9,9,9,9,7,61,-,1\n'),
        formatError(2, 'quote'),
      );
    });
  });

  group('reconcile', () {
    late SynthBundle b;
    setUpAll(() => b = synth(5));

    test('matching copies give the full expected set', () {
      final a = parseSet(b.protocolsA, 'a');
      final again = parseSet({
        for (final e in b.protocolsA.entries) e.key: reversed(e.value),
      }, 'b');
      final r = reconcile(a, again);
      expect(r.discrepancies, isEmpty);
      for (final k in ProtocolKind.values) {
        expect(r.matched[k], hasLength(a[k]!.rows.length));
      }
    });

    test('the planted difference is reported, not expected', () {
      final a = parseSet(b.protocolsA, 'copy_a');
      final c = parseSet(b.protocolsB, 'copy_b');
      final r = reconcile(a, c);
      final planted = caseOf(b, 'protocol_copy_discrepancy');
      final key = planted['key']! as Map<String, Object?>;
      final keyText = [
        key['discipline'],
        key['category'],
        key['target'],
        key['position'],
      ].join('|');
      final d = r.discrepancies.single;
      expect(d.kind, ProtocolKind.qualification);
      expect(d.key, keyText);
      final columns = (planted['columns']! as List).cast<String>();
      expect(d.columns.map((c) => c.column).toList(), columns);
      expect(d.columns.map((c) => c.a).toList(), planted['values_a']);
      expect(d.columns.map((c) => c.b).toList(), planted['values_b']);
      // The lines point at the row in each copy.
      final linesA = const LineSplitter().convert(
        b.protocolsA['protocol_qualification.csv']!,
      );
      final linesB = const LineSplitter().convert(
        b.protocolsB['protocol_qualification.csv']!,
      );
      final prefix =
          '${key['discipline']},${key['category']},'
          '${key['target']},${key['position']},';
      expect(linesA[d.lineA! - 1], startsWith(prefix));
      expect(linesB[d.lineB! - 1], startsWith(prefix));
      expect(d.lineA, isNot(d.lineB));
      expect(
        r.matched[ProtocolKind.qualification]!.map((row) => row.key),
        isNot(contains(keyText)),
      );
      expect(
        r.matched[ProtocolKind.qualification],
        hasLength(a[ProtocolKind.qualification]!.rows.length - 1),
      );
      expect(
        r.matched[ProtocolKind.bracket],
        hasLength(a[ProtocolKind.bracket]!.rows.length),
      );
      final report = renderReconcileReport(r);
      expect(report, contains(keyText.replaceAll('|', ' / ')));
      expect(report, contains('copy A line ${d.lineA}'));
      expect(report, contains('copy B line ${d.lineB}'));
    });

    test('row order in the copies does not matter', () {
      final a = parseSet(b.protocolsA, 'a');
      final c = parseSet(b.protocolsB, 'b');
      final one = reconcile(a, c);
      final two = reconcile(c, a);
      for (final k in ProtocolKind.values) {
        expect(
          protocolCsv(k, one.matched[k]!),
          protocolCsv(k, two.matched[k]!),
        );
      }
    });

    test('a row in only one copy', () {
      final a = parseProtocol(
        ProtocolKind.qualification,
        '$qHeader\n$qRow\nPuta,Mens,1,B,1,1,1,1,1,1,1,7,-,2\n',
        source: 'a',
      );
      final c = parseProtocol(
        ProtocolKind.qualification,
        '$qHeader\n$qRow\n',
        source: 'b',
      );
      final empty = {
        ProtocolKind.bracket: parseProtocol(
          ProtocolKind.bracket,
          '${ProtocolKind.bracket.columns.join(',')}\n',
          source: 'x',
        ),
      };
      final r = reconcile(
        {ProtocolKind.qualification: a, ...empty},
        {ProtocolKind.qualification: c, ...empty},
      );
      final d = r.discrepancies.single;
      expect(d.lineA, 3);
      expect(d.lineB, isNull);
      expect(renderReconcileReport(r), contains('missing in copy B'));
      expect(r.matched[ProtocolKind.qualification], hasLength(1));
    });
  });

  group('the command', () {
    test('writes expected and the report; exit 2 on a discrepancy', () async {
      final dir = tempDir();
      synth(5).writeTo(dir.path);
      final out = '${dir.path}/expected';
      final report = '${dir.path}/reconcile_report.md';
      final err = StringBuffer();
      final code = await runCli(
        [
          'reconcile',
          '${dir.path}/protocols/copy_a',
          '${dir.path}/protocols/copy_b',
          '--out',
          out,
          '--report',
          report,
        ],
        out: StringBuffer(),
        err: err,
        handlers: commandHandlers,
      );
      expect(code, ExitCodes.unresolved, reason: '$err');
      final expected = readProtocolDir(out);
      // 5 brackets of 32 (64 rows) and one of 16 (32 rows).
      expect(expected[ProtocolKind.bracket]!.rows, hasLength(5 * 64 + 32));
      expect(File(report).readAsStringSync(), contains('1 discrepancy'));
      final planted = caseOf(synth(5), 'protocol_copy_discrepancy');
      final key = planted['key']! as Map<String, Object?>;
      final unreconciled = File('$out/unreconciled.csv').readAsLinesSync();
      expect(unreconciled, [
        'file,key,line_a,line_b,columns',
        startsWith(
          'protocol_qualification.csv,'
          '${key['discipline']}/${key['category']}/${key['target']}/'
          '${key['position']},',
        ),
      ]);
      // Keys, line numbers and column names only, no values.
      expect(
        unreconciled.last,
        endsWith(',${(planted['columns']! as List).join(';')}'),
      );
      // Written in canonical order: parsing and writing gives the same text.
      for (final k in ProtocolKind.values) {
        final text = File('$out/${k.fileName}').readAsStringSync();
        expect(protocolCsv(k, expected[k]!.rows), text);
      }
    });

    test('identical copies: exit 0', () async {
      final dir = tempDir();
      synth(5).writeTo(dir.path);
      final code = await runCli(
        [
          'reconcile',
          '${dir.path}/protocols/copy_a',
          '${dir.path}/protocols/copy_a',
          '--out',
          '${dir.path}/expected',
          '--report',
          '${dir.path}/r.md',
        ],
        out: StringBuffer(),
        err: StringBuffer(),
        handlers: commandHandlers,
      );
      expect(code, ExitCodes.ok);
    });

    test('a malformed copy is an error naming file and line', () async {
      final dir = tempDir();
      synth(5).writeTo(dir.path);
      final f = File('${dir.path}/protocols/copy_b/protocol_bracket.csv');
      final lines = f.readAsLinesSync();
      final cells = lines[4].split(',');
      cells[11] = 'x'; // total
      lines[4] = cells.join(',');
      f.writeAsStringSync('${lines.join('\n')}\n');
      final err = StringBuffer();
      final code = await runCli(
        [
          'reconcile',
          '${dir.path}/protocols/copy_a',
          '${dir.path}/protocols/copy_b',
          '--out',
          '${dir.path}/expected',
        ],
        out: StringBuffer(),
        err: err,
        handlers: commandHandlers,
      );
      expect(code, ExitCodes.error);
      expect('$err', contains('protocol_bracket.csv:5'));
    });
  });
}
