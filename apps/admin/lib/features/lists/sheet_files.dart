// Files in and out of the participant list screens: reading an .xlsx or
// .csv into plain cells for [parseParticipantSheet], the blank template,
// and the list with Nysana IDs as CSV (for ALTYN ORDA and the organizer).

import 'dart:convert';
import 'dart:typed_data';

import 'package:excel/excel.dart';

import '../../data/participant_list_types.dart';
import 'sheet_parser.dart';

/// Why a file could not be read.
enum SheetFileError { unsupported, unreadable, noHeader }

/// The sheets of a file as rows of plain cells, or an error.
sealed class SheetFile {
  const SheetFile();
}

final class SheetFileOk extends SheetFile {
  const SheetFileOk(this.sheet);

  final ParsedSheet sheet;
}

final class SheetFileFailed extends SheetFile {
  const SheetFileFailed(this.error);

  final SheetFileError error;
}

/// Reads [bytes] named [fileName]: the first sheet with a recognised header.
SheetFile readParticipantFile(
  String fileName,
  Uint8List bytes, {
  DateTime? today,
}) {
  final lower = fileName.toLowerCase();
  final List<List<List<Object?>>> sheets;
  try {
    if (lower.endsWith('.xlsx')) {
      sheets = _xlsxCells(bytes);
    } else if (lower.endsWith('.csv') || lower.endsWith('.txt')) {
      sheets = [csvCells(_decodeText(bytes))];
    } else {
      return const SheetFileFailed(SheetFileError.unsupported);
    }
  } on Object {
    return const SheetFileFailed(SheetFileError.unreadable);
  }
  for (final cells in sheets) {
    final parsed = parseParticipantSheet(cells, today: today);
    if (parsed.hasHeader) return SheetFileOk(parsed);
  }
  return const SheetFileFailed(SheetFileError.noHeader);
}

List<List<List<Object?>>> _xlsxCells(Uint8List bytes) {
  final book = Excel.decodeBytes(bytes);
  return [
    for (final sheet in book.tables.values)
      [
        for (final row in sheet.rows)
          [for (final cell in row) plainCell(cell?.value)],
      ],
  ];
}

/// A cell of the excel package as a plain Dart value.
Object? plainCell(CellValue? value) => switch (value) {
  null => null,
  TextCellValue() => value.value.toString(),
  IntCellValue(:final value) => value,
  DoubleCellValue(:final value) => value,
  BoolCellValue(:final value) => value,
  DateCellValue(:final year, :final month, :final day) => DateTime(
    year,
    month,
    day,
  ),
  DateTimeCellValue(:final year, :final month, :final day) => DateTime(
    year,
    month,
    day,
  ),
  TimeCellValue() => null,
  FormulaCellValue(:final formula) => formula,
};

String _decodeText(Uint8List bytes) {
  try {
    final text = utf8.decode(bytes);
    return text.startsWith('﻿') ? text.substring(1) : text;
  } on FormatException {
    // Excel on Windows saves CSV in the ANSI code page: Cyrillic is cp1251.
    return _cp1251(bytes);
  }
}

String _cp1251(Uint8List bytes) {
  const high =
      'ЂЃ‚ѓ„…†‡€‰Љ‹ЊЌЋЏђ‘’“”•–—�™љ›њќћџ ЎўЈ¤Ґ¦§Ё©Є«¬­®Ї°±Ііґµ¶·ё№є»јЅѕї'
      'АБВГДЕЖЗИЙКЛМНОПРСТУФХЦЧШЩЪЫЬЭЮЯабвгдежзийклмнопрстуфхцчшщъыьэюя';
  return String.fromCharCodes([
    for (final b in bytes) b < 0x80 ? b : high.codeUnitAt(b - 0x80),
  ]);
}

/// A CSV text as rows of cells; the separator is `;`, `,` or a tab,
/// whichever the first line has most of. Quotes as Excel writes them.
List<List<Object?>> csvCells(String text) {
  final firstLine = text.split('\n').first;
  final sep = [';', ',', '\t'].reduce(
    (a, b) =>
        b.allMatches(firstLine).length > a.allMatches(firstLine).length ? b : a,
  );
  final rows = <List<Object?>>[];
  var row = <Object?>[];
  final cell = StringBuffer();
  var quoted = false;
  for (var i = 0; i < text.length; i++) {
    final ch = text[i];
    if (quoted) {
      if (ch == '"') {
        if (i + 1 < text.length && text[i + 1] == '"') {
          cell.write('"');
          i++;
        } else {
          quoted = false;
        }
      } else {
        cell.write(ch);
      }
    } else if (ch == '"') {
      quoted = true;
    } else if (ch == sep) {
      row.add(cell.toString());
      cell.clear();
    } else if (ch == '\n') {
      row.add(cell.toString());
      cell.clear();
      rows.add(row);
      row = <Object?>[];
    } else if (ch != '\r') {
      cell.write(ch);
    }
  }
  if (cell.isNotEmpty || row.isNotEmpty) {
    row.add(cell.toString());
    rows.add(row);
  }
  return rows;
}

/// The blank template with headers in [languageCode] and one example row.
Uint8List participantTemplate(String languageCode) {
  final book = Excel.createExcel();
  final name = book.getDefaultSheet() ?? 'Sheet1';
  final headers = templateHeaders[languageCode] ?? templateHeaders['ru']!;
  book.appendRow(name, [for (final h in headers) TextCellValue(h)]);
  return Uint8List.fromList(book.encode()!);
}

/// The list with Nysana IDs, for the organizer's system and ALTYN ORDA:
/// one row per person, `;`-separated, UTF-8 with BOM (Excel opens it).
String participantListCsv(ParticipantList list, List<String> headers) {
  String esc(Object? v) {
    final s = v?.toString() ?? '';
    return s.contains(RegExp('[;"\n]')) ? '"${s.replaceAll('"', '""')}"' : s;
  }

  final lines = [
    headers.map(esc).join(';'),
    for (final r in list.rows)
      [
        r.rowNo,
        r.person.nysanaNo,
        r.person.displayName,
        r.person.latinName,
        r.birthYear,
        r.region,
        r.team,
        switch (r.consent) {
          ListConsent.granted => '+',
          ListConsent.refused => '-',
          ListConsent.unknown => '',
        },
      ].map(esc).join(';'),
  ];
  return '﻿${lines.join('\r\n')}\r\n';
}
