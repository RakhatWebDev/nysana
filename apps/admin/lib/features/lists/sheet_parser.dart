// Reading an organizer's participant list (Excel) into rows the server
// takes (operator_import_participants). Pure: the cells come in as plain
// Dart values (String, int, double, DateTime, bool, null), so the rules are
// unit-tested without a spreadsheet.
//
// Columns are found by their header, in Kazakh, Russian or English, in any
// order and with a title above the table. The template the console offers
// (`ParticipantTemplate`) uses the first name of each column.

import 'package:flutter/foundation.dart';

/// A column the parser knows.
enum SheetColumn {
  number,
  fullName,
  family,
  given,
  patronymic,
  latin,
  birth,
  sex,
  region,
  team,
  consent,
  country,
}

/// Why a row cannot be imported (blocking) or what to look at (warning).
enum RowIssue {
  missingName,
  missingBirth,
  badBirth,
  badSex,
  badConsent,
  duplicateInFile,
}

/// One person from the sheet.
@immutable
class SheetRow {
  const SheetRow({
    required this.rowNo,
    required this.names,
    required this.displayName,
    this.birthDate,
    this.birthYear,
    this.sex,
    this.region,
    this.team,
    this.consent,
    this.country,
    this.issues = const [],
  });

  /// The row number in the spreadsheet (1-based, as Excel shows it).
  final int rowNo;

  /// `{kk|ru|latin: {family_name, given_name, patronymic?}}`, as the server
  /// takes names.
  final Map<String, Map<String, String>> names;

  /// «Фамилия Имя Отчество» as read, for the screens.
  final String displayName;

  final DateTime? birthDate;

  /// From [birthDate] when there is one.
  final int? birthYear;

  /// `m` | `f`.
  final String? sex;
  final String? region;
  final String? team;

  /// Paper consent to publish the name: null when the column is empty or
  /// missing (not collected yet).
  final bool? consent;
  final String? country;
  final List<RowIssue> issues;

  bool get isValid => issues.isEmpty;

  SheetRow withIssue(RowIssue issue) => SheetRow(
    rowNo: rowNo,
    names: names,
    displayName: displayName,
    birthDate: birthDate,
    birthYear: birthYear,
    sex: sex,
    region: region,
    team: team,
    consent: consent,
    country: country,
    issues: [...issues, issue],
  );

  /// The row for `operator_match_participants`.
  Map<String, Object?> toMatchJson() => {
    'row_no': rowNo,
    'names': names,
    'birth_year': birthYear,
  };

  /// The row for `operator_import_participants`: [personId] links to an
  /// existing person, null creates a new one.
  Map<String, Object?> toImportJson({String? personId}) => {
    'row_no': rowNo,
    'action': personId == null ? 'create' : 'link',
    'person_id': ?personId,
    if (personId == null) 'names': names,
    if (birthDate case final d?)
      'birth_date':
          '${d.year.toString().padLeft(4, '0')}-'
          '${d.month.toString().padLeft(2, '0')}-'
          '${d.day.toString().padLeft(2, '0')}',
    'birth_year': birthYear,
    'sex': sex,
    'country': country,
    'region': region,
    'team': team,
    'consent': consent,
  };
}

/// The whole sheet.
@immutable
class ParsedSheet {
  const ParsedSheet({required this.columns, required this.rows});

  /// Which column is where (0-based); empty when no header was found.
  final Map<SheetColumn, int> columns;
  final List<SheetRow> rows;

  bool get hasHeader => columns.isNotEmpty;
  bool get hasNameColumn =>
      columns.containsKey(SheetColumn.fullName) ||
      (columns.containsKey(SheetColumn.family) &&
          columns.containsKey(SheetColumn.given)) ||
      columns.containsKey(SheetColumn.latin);
  bool get hasBirthColumn => columns.containsKey(SheetColumn.birth);

  List<SheetRow> get valid => [
    for (final r in rows)
      if (r.isValid) r,
  ];
  List<SheetRow> get invalid => [
    for (final r in rows)
      if (!r.isValid) r,
  ];
}

/// Reads [cells] (rows of cell values). [today] fixes "now" for tests.
ParsedSheet parseParticipantSheet(
  List<List<Object?>> cells, {
  DateTime? today,
}) {
  final now = today ?? DateTime.now();
  // The header: the first of the top 15 rows that names a name column and
  // at least one more known column.
  for (var i = 0; i < cells.length && i < 15; i++) {
    final columns = _columnsOf(cells[i]);
    final sheet = ParsedSheet(columns: columns, rows: const []);
    if (sheet.hasNameColumn && columns.length >= 2) {
      final rows = <SheetRow>[];
      for (var j = i + 1; j < cells.length; j++) {
        final row = _readRow(cells[j], j + 1, columns, now);
        if (row != null) rows.add(row);
      }
      return ParsedSheet(columns: columns, rows: _markDuplicates(rows));
    }
  }
  return const ParsedSheet(columns: {}, rows: []);
}

/// The header names of the template, in its column order.
const templateHeaders = {
  'ru': [
    '№',
    'Фамилия',
    'Имя',
    'Отчество',
    'Дата рождения',
    'Пол',
    'Регион',
    'Команда',
    'Согласие на публикацию имени',
  ],
  'kk': [
    '№',
    'Тегі',
    'Аты',
    'Әкесінің аты',
    'Туған күні',
    'Жынысы',
    'Аймақ',
    'Команда',
    'Атын жариялауға келісім',
  ],
  'en': [
    'No.',
    'Family name',
    'Given name',
    'Patronymic',
    'Date of birth',
    'Sex',
    'Region',
    'Team',
    'Consent to publish the name',
  ],
};

String _norm(String s) => s
    .toLowerCase()
    .replaceAll('ё', 'е')
    .replaceAll(RegExp(r'[*:()\[\]"«»]'), ' ')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

SheetColumn? _columnOf(String header) {
  final h = _norm(header);
  if (h.isEmpty) return null;
  bool has(List<String> words) => words.any(h.contains);
  bool starts(List<String> words) => words.any(h.startsWith);
  if (h == '№' ||
      h == 'no' ||
      h == 'no.' ||
      h == '#' ||
      h == 'n' ||
      h == '№ п/п') {
    return SheetColumn.number;
  }
  // Consent and Latin first: their headers can mention «имя».
  if (starts(['согласие', 'келісім', 'consent']) ||
      has(['келісім', 'согласие на'])) {
    return SheetColumn.consent;
  }
  if (has(['латин', 'латын', 'latin'])) return SheetColumn.latin;
  if (has(['рожд', 'туған', 'birth']) ||
      h == 'г.р.' ||
      h == 'г.р' ||
      h == 'гр') {
    return SheetColumn.birth;
  }
  if (has(['фио', 'ф.и.о', 'аты-жөні', 'аты жөні', 'full name']) ||
      h == 'name' ||
      h == 'спортсмен' ||
      h == 'участник') {
    return SheetColumn.fullName;
  }
  if (has(['фамилия', 'тегі', 'family', 'surname', 'last name'])) {
    return SheetColumn.family;
  }
  if (has(['отчество', 'әкесінің', 'patronymic'])) {
    return SheetColumn.patronymic;
  }
  if (h == 'имя' || h == 'аты' || has(['given', 'first name'])) {
    return SheetColumn.given;
  }
  if (h == 'пол' || h.startsWith('пол ') || has(['жынысы', 'sex', 'gender'])) {
    return SheetColumn.sex;
  }
  if (has(['регион', 'област', 'аймақ', 'облыс', 'region', 'город', 'қала'])) {
    return SheetColumn.region;
  }
  if (has(['команда', 'клуб', 'team', 'club', 'ведомство'])) {
    return SheetColumn.team;
  }
  if (h == 'страна' || h == 'ел' || h == 'country') return SheetColumn.country;
  return null;
}

Map<SheetColumn, int> _columnsOf(List<Object?> row) {
  final out = <SheetColumn, int>{};
  for (var i = 0; i < row.length; i++) {
    final v = row[i];
    if (v is! String) continue;
    final c = _columnOf(v);
    if (c != null) out.putIfAbsent(c, () => i);
  }
  return out;
}

String? _text(Object? v) {
  if (v == null) return null;
  final s = switch (v) {
    final double d when d == d.roundToDouble() => d.toInt().toString(),
    _ => v.toString(),
  };
  final t = s.replaceAll(RegExp(r'\s+'), ' ').trim();
  return t.isEmpty ? null : t;
}

SheetRow? _readRow(
  List<Object?> cells,
  int rowNo,
  Map<SheetColumn, int> columns,
  DateTime now,
) {
  Object? cell(SheetColumn c) {
    final i = columns[c];
    return i == null || i >= cells.length ? null : cells[i];
  }

  String? text(SheetColumn c) => _text(cell(c));

  // An empty row (or one with only its number) is not a person.
  final meaningful = [
    for (final e in columns.entries)
      if (e.key != SheetColumn.number && _text(cell(e.key)) != null) e.key,
  ];
  if (meaningful.isEmpty) return null;

  final issues = <RowIssue>[];

  // Names.
  String? family = text(SheetColumn.family);
  String? given = text(SheetColumn.given);
  String? patronymic = text(SheetColumn.patronymic);
  if (family == null && given == null) {
    final full = text(SheetColumn.fullName);
    if (full != null) {
      final parts = full.split(' ');
      family = parts.first;
      given = parts.length > 1 ? parts[1] : null;
      patronymic = parts.length > 2 ? parts.sublist(2).join(' ') : null;
    }
  }
  final names = <String, Map<String, String>>{};
  if (family != null && given != null) {
    final f = titleCaseName(family);
    final g = titleCaseName(given);
    final p = patronymic == null ? null : titleCaseName(patronymic);
    final script = scriptOf('$f $g ${p ?? ''}');
    names[script] = {
      'family_name': f,
      'given_name': g,
      if (p != null && script != 'latin') 'patronymic': p,
    };
  }
  final latin = text(SheetColumn.latin);
  if (latin != null && scriptOf(latin) == 'latin') {
    final parts = latin.split(' ');
    if (parts.length >= 2) {
      names['latin'] = {
        'family_name': titleCaseName(parts.first),
        'given_name': titleCaseName(parts.sublist(1).join(' ')),
      };
    }
  }
  if (names.isEmpty) issues.add(RowIssue.missingName);
  final shown = names['ru'] ?? names['kk'] ?? names['latin'];
  final displayName = shown == null
      ? (text(SheetColumn.fullName) ??
            [family, given].whereType<String>().join(' '))
      : [
          shown['family_name'],
          shown['given_name'],
          shown['patronymic'],
        ].whereType<String>().join(' ');

  // Birth.
  final birthCell = cell(SheetColumn.birth);
  DateTime? birthDate;
  int? birthYear;
  if (_text(birthCell) == null) {
    issues.add(RowIssue.missingBirth);
  } else {
    final b = parseBirth(birthCell, now);
    if (b == null) {
      issues.add(RowIssue.badBirth);
    } else {
      birthDate = b.date;
      birthYear = b.year;
    }
  }

  // Sex, consent.
  final sexText = text(SheetColumn.sex);
  final sex = sexText == null ? null : parseSex(sexText);
  if (sexText != null && sex == null) issues.add(RowIssue.badSex);
  final consentText = text(SheetColumn.consent);
  final consent = consentText == null ? null : parseConsent(consentText);
  if (consentText != null && consent == null) issues.add(RowIssue.badConsent);

  String? clip(String? s) =>
      s == null ? null : (s.length > 200 ? s.substring(0, 200) : s);
  final country = text(SheetColumn.country);
  return SheetRow(
    rowNo: rowNo,
    names: names,
    displayName: displayName,
    birthDate: birthDate,
    birthYear: birthYear,
    sex: sex,
    region: clip(text(SheetColumn.region)),
    team: clip(text(SheetColumn.team)),
    consent: consent,
    country: country == null ? null : countryCode(country),
    issues: issues,
  );
}

/// The same person twice in one file (same name and birth year): both rows
/// are held back until the file is fixed.
List<SheetRow> _markDuplicates(List<SheetRow> rows) {
  final seen = <String, int>{};
  String? key(SheetRow r) => r.names.isEmpty || r.birthYear == null
      ? null
      : '${r.displayName.toLowerCase()}|${r.birthYear}';
  for (final r in rows) {
    final k = key(r);
    if (k != null) seen[k] = (seen[k] ?? 0) + 1;
  }
  return [
    for (final r in rows)
      if ((seen[key(r)] ?? 0) > 1) r.withIssue(RowIssue.duplicateInFile) else r,
  ];
}

/// `kk` when the text has a Kazakh-only letter, `latin` when it has Latin
/// letters and no Cyrillic, otherwise `ru`.
String scriptOf(String text) {
  if (RegExp('[ӘәҒғҚқҢңӨөҰұҮүҺһІі]').hasMatch(text)) return 'kk';
  final cyr = RegExp('[А-Яа-яЁё]').hasMatch(text);
  final lat = RegExp('[A-Za-z]').hasMatch(text);
  return lat && !cyr ? 'latin' : 'ru';
}

/// «ИВАНОВ» and «иванов» → «Иванов»; mixed case («МакКензи») is kept.
/// Parts of a hyphenated name each get their capital.
String titleCaseName(String name) => name
    .split(' ')
    .map(
      (word) => word
          .split('-')
          .map((part) {
            if (part.isEmpty) return part;
            final allUpper = part == part.toUpperCase();
            final allLower = part == part.toLowerCase();
            if (!allUpper && !allLower) return part;
            return part[0].toUpperCase() + part.substring(1).toLowerCase();
          })
          .join('-'),
    )
    .join(' ');

/// A birth date, or a year alone.
typedef Birth = ({DateTime? date, int year});

/// A date cell, a year (`2010`, `2010 г.`), `dd.mm.yyyy`, `dd/mm/yyyy`,
/// `yyyy-mm-dd` or an Excel day number. Null when it is none of these, or
/// is before 1900 or in the future.
Birth? parseBirth(Object? value, DateTime now) {
  bool ok(int y) => y >= 1900 && y <= now.year;
  Birth? ofDate(DateTime d) {
    final date = DateTime(d.year, d.month, d.day);
    if (!ok(date.year) || date.isAfter(now)) return null;
    return (date: date, year: date.year);
  }

  switch (value) {
    case final DateTime d:
      return ofDate(d);
    case final num n:
      final i = n.toInt();
      if (i == n && ok(i)) return (date: null, year: i);
      // Excel stores dates as days since 1899-12-30.
      if (n > 3000 && n < 80000) {
        return ofDate(
          DateTime.utc(1899, 12, 30).add(Duration(days: n.floor())),
        );
      }
      return null;
  }
  final s = _text(value);
  if (s == null) return null;
  final year = RegExp(r'^(\d{4})\s*(г\.?|ж\.?|года|жыл)?$').firstMatch(s);
  if (year != null) {
    final y = int.parse(year.group(1)!);
    return ok(y) ? (date: null, year: y) : null;
  }
  DateTime? date;
  final dmy = RegExp(r'^(\d{1,2})[./-](\d{1,2})[./-](\d{4})').firstMatch(s);
  final ymd = RegExp(r'^(\d{4})-(\d{1,2})-(\d{1,2})').firstMatch(s);
  int? d, m, y;
  if (dmy != null) {
    d = int.parse(dmy.group(1)!);
    m = int.parse(dmy.group(2)!);
    y = int.parse(dmy.group(3)!);
  } else if (ymd != null) {
    y = int.parse(ymd.group(1)!);
    m = int.parse(ymd.group(2)!);
    d = int.parse(ymd.group(3)!);
  }
  if (d != null && m != null && y != null) {
    date = DateTime(y, m, d);
    // 31.02 rolls over: not a real date.
    if (date.day != d || date.month != m) return null;
    return ofDate(date);
  }
  return null;
}

/// `m` | `f`, from the ways lists write it.
String? parseSex(String text) {
  final t = _norm(text).replaceAll('.', '');
  const m = {
    'м',
    'муж',
    'мужской',
    'мужчина',
    'ер',
    'е',
    'ерлер',
    'm',
    'male',
    'man',
    'men',
  };
  const f = {
    'ж',
    'жен',
    'женский',
    'женщина',
    'әйел',
    'ә',
    'әйелдер',
    'f',
    'female',
    'w',
    'woman',
    'women',
  };
  if (m.contains(t)) return 'm';
  if (f.contains(t)) return 'f';
  return null;
}

/// Yes / no, as written on the list.
bool? parseConsent(String text) {
  final t = _norm(text).replaceAll('.', '');
  const yes = {
    'да',
    'иә',
    'иа',
    'ия',
    'yes',
    'y',
    '+',
    '1',
    'true',
    'v',
    '✓',
    '✔',
    'согласен',
    'согласна',
    'келісемін',
  };
  const no = {
    'нет',
    'жоқ',
    'жок',
    'no',
    'n',
    '-',
    '0',
    'false',
    'не согласен',
    'не согласна',
    'келіспеймін',
  };
  if (yes.contains(t)) return true;
  if (no.contains(t)) return false;
  return null;
}

/// A country as written → its ISO code when known, else as written.
String countryCode(String text) {
  final t = _norm(text);
  const known = {
    'kz': 'KZ',
    'kaz': 'KZ',
    'казахстан': 'KZ',
    'қазақстан': 'KZ',
    'kazakhstan': 'KZ',
    'рк': 'KZ',
    'kg': 'KG',
    'кыргызстан': 'KG',
    'киргизия': 'KG',
    'kyrgyzstan': 'KG',
    'uz': 'UZ',
    'узбекистан': 'UZ',
    'uzbekistan': 'UZ',
    'ru': 'RU',
    'россия': 'RU',
    'russia': 'RU',
  };
  return known[t] ?? text.trim().toUpperCase();
}
