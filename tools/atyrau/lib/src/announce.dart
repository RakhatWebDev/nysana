/// `atyrau announce`: a tournament that will run on ALTYN ORDA, created in
/// Nysana ahead of time with its programmes and the announced participants
/// (system map T04, design
/// `docs/superpowers/specs/2026-12-11-january-tournament-announce-and-live-transfer-design.md`).
///
/// Input: `tournament.yaml` (no personal data) and `registration.csv` — the
/// ALTYN ORDA CSV import format (`FullName,Country,Category,Disciplines`) plus
/// a `NysanaId` column, so the same file goes into ALTYN ORDA. The file holds
/// names: messages and the report name rows by line number and Nysana ID only.
///
/// Writes as `nysana_import` through the same structure code as the import,
/// with the same ids: `import --live` later fills this tournament. People are
/// looked up read-only through the connecting login (`nysana_import` has no
/// grant on `person`).
library;

import 'dart:convert';
import 'dart:io';

import 'package:postgres/postgres.dart' show Sql;
import 'package:yaml/yaml.dart';

import 'cli.dart';
import 'firestore/model.dart';
import 'import/session.dart';
import 'import/structure.dart';

/// A malformed `tournament.yaml` or `registration.csv`.
class AnnounceFormatException implements Exception {
  const AnnounceFormatException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// One programme of the announced tournament.
class AnnouncedProgram {
  const AnnouncedProgram(this.discipline, this.category, this.bracketSize);

  final Discipline discipline;
  final Category category;
  final int bracketSize;

  String get key => '${discipline.wire}/${category.wire}';
}

final _slug = RegExp(r'^[a-z0-9-]{1,64}$');
final _date = RegExp(r'^\d{4}-\d{2}-\d{2}$');
const _visibilities = ['private', 'unlisted', 'public'];

/// `tournament.yaml`.
class TournamentSpec {
  const TournamentSpec({
    required this.slug,
    required this.name,
    required this.startsOn,
    required this.endsOn,
    required this.venue,
    required this.timezone,
    required this.visibility,
    required this.programs,
  });

  final String slug;
  final Map<String, String> name;
  final String startsOn;
  final String endsOn;
  final String? venue;
  final String timezone;
  final String visibility;
  final List<AnnouncedProgram> programs;

  AnnouncedProgram? program(Discipline d, Category c) =>
      programs.where((p) => p.discipline == d && p.category == c).firstOrNull;

  static TournamentSpec parse(String text) {
    final Object? doc;
    try {
      doc = loadYaml(text);
    } on YamlException catch (e) {
      throw AnnounceFormatException(
        'tournament.yaml: invalid YAML: ${e.message}',
      );
    }
    if (doc is! YamlMap) {
      throw const AnnounceFormatException('tournament.yaml: must be a map');
    }
    const keys = {
      'slug',
      'name',
      'starts_on',
      'ends_on',
      'venue',
      'timezone',
      'visibility',
      'programs',
    };
    for (final k in doc.keys) {
      if (!keys.contains(k)) {
        throw AnnounceFormatException('tournament.yaml: unknown key "$k"');
      }
    }
    final map = doc;
    String str(String key, {bool required = true}) {
      final v = map[key];
      if (v == null && !required) return '';
      // yaml reads 2027-01-28 as text; a number or a list is wrong.
      if (v is! String) {
        throw AnnounceFormatException('tournament.yaml: $key must be text');
      }
      return v.trim();
    }

    final slug = str('slug');
    if (!_slug.hasMatch(slug)) {
      throw const AnnounceFormatException(
        'tournament.yaml: slug must be 1–64 of a-z, 0-9 and "-"',
      );
    }
    final rawName = doc['name'];
    if (rawName is! YamlMap) {
      throw const AnnounceFormatException(
        'tournament.yaml: name must be a map {kk, ru, en}',
      );
    }
    final name = <String, String>{};
    for (final lang in ['kk', 'ru', 'en']) {
      final v = rawName[lang];
      if (v is! String || v.trim().isEmpty) {
        throw AnnounceFormatException('tournament.yaml: name.$lang is missing');
      }
      name[lang] = v.trim();
    }
    for (final k in rawName.keys) {
      if (!name.containsKey(k)) {
        throw AnnounceFormatException('tournament.yaml: unknown name.$k');
      }
    }
    final startsOn = str('starts_on');
    final endsOn = str('ends_on');
    for (final (k, v) in [('starts_on', startsOn), ('ends_on', endsOn)]) {
      if (!_date.hasMatch(v) || DateTime.tryParse(v) == null) {
        throw AnnounceFormatException('tournament.yaml: $k must be YYYY-MM-DD');
      }
    }
    if (endsOn.compareTo(startsOn) < 0) {
      throw const AnnounceFormatException(
        'tournament.yaml: ends_on is before starts_on',
      );
    }
    final venue = str('venue', required: false);
    final timezone = str('timezone');
    if (timezone.isEmpty) {
      throw const AnnounceFormatException(
        'tournament.yaml: timezone is missing',
      );
    }
    final visibility = doc['visibility'] == null
        ? 'private'
        : str('visibility');
    if (!_visibilities.contains(visibility)) {
      throw AnnounceFormatException(
        'tournament.yaml: visibility must be one of ${_visibilities.join(', ')}',
      );
    }
    final rawPrograms = doc['programs'];
    if (rawPrograms is! YamlList || rawPrograms.isEmpty) {
      throw const AnnounceFormatException(
        'tournament.yaml: programs must be a non-empty list',
      );
    }
    final programs = <AnnouncedProgram>[];
    for (var i = 0; i < rawPrograms.length; i++) {
      final p = rawPrograms[i];
      final where = 'tournament.yaml: programs[$i]';
      if (p is! YamlMap) {
        throw AnnounceFormatException(
          '$where must be {discipline, category[, bracket_size]}',
        );
      }
      for (final k in p.keys) {
        if (k != 'discipline' && k != 'category' && k != 'bracket_size') {
          throw AnnounceFormatException('$where: unknown key "$k"');
        }
      }
      final d = importedDisciplines
          .where((d) => d.wire == p['discipline'])
          .firstOrNull;
      if (d == null) {
        throw AnnounceFormatException(
          '$where: discipline must be one of '
          '${importedDisciplines.map((d) => d.wire).join(', ')}',
        );
      }
      final c = Category.values
          .where((c) => c.wire == p['category'])
          .firstOrNull;
      if (c == null) {
        throw AnnounceFormatException(
          '$where: category must be Mens or Womens',
        );
      }
      final size = p['bracket_size'] ?? presetBracketSize;
      if (size is! int || size < 2 || (size & (size - 1)) != 0) {
        throw AnnounceFormatException(
          '$where: bracket_size must be a power of two (2, 4, … 32)',
        );
      }
      if (programs.any((x) => x.discipline == d && x.category == c)) {
        throw AnnounceFormatException('$where: ${d.wire}/${c.wire} twice');
      }
      programs.add(AnnouncedProgram(d, c, size));
    }
    return TournamentSpec(
      slug: slug,
      name: name,
      startsOn: startsOn,
      endsOn: endsOn,
      venue: venue.isEmpty ? null : venue,
      timezone: timezone,
      visibility: visibility,
      programs: programs,
    );
  }
}

/// One row of `registration.csv`. [fullName] is personal data: never print.
class RegistrationRow {
  const RegistrationRow({
    required this.line,
    required this.fullName,
    required this.country,
    required this.category,
    required this.disciplines,
    required this.nysanaNo,
  });

  /// Line number in the file (the header is line 1).
  final int line;
  final String fullName;
  final String country;
  final Category category;
  final List<Discipline> disciplines;

  /// Null when the row has no Nysana ID (allowed for `import --live` link
  /// matching only; `announce` refuses it).
  final int? nysanaNo;

  String get nysanaId => nysanaNo == null ? '-' : nysanaIdText(nysanaNo!);
}

/// `KZ-10004` (the format of `public.nysana_no_text`).
String nysanaIdText(int no) => 'KZ-${'$no'.padLeft(4, '0')}';

final _nysanaId = RegExp(r'^(?:KZ-?)?0*(\d{1,12})$', caseSensitive: false);

/// `KZ-10004`, `kz10004` or `10004` → 10004; null when not an ID.
int? parseNysanaId(String raw) {
  final m = _nysanaId.firstMatch(raw.trim());
  if (m == null) return null;
  final n = int.parse(m.group(1)!);
  return n > 0 ? n : null;
}

/// A name compared the way people retype it: case, extra spaces, ё/е and
/// Latin/Cyrillic look-alike case differences do not matter.
String normalizeName(String raw) => raw
    .trim()
    .toUpperCase()
    .replaceAll('Ё', 'Е')
    .replaceAll(RegExp(r'\s+'), ' ');

Category? _category(String raw) => switch (raw.trim().toLowerCase()) {
  'mens' || 'муж' || 'мужчины' || 'м' => Category.mens,
  'womens' || 'жен' || 'женщины' || 'ж' => Category.womens,
  _ => null,
};

/// Parses `registration.csv`: comma separated (the ALTYN ORDA importer splits
/// on commas), header names in any case and order, a UTF-8 BOM allowed.
/// Required columns: FullName, Country, Category, Disciplines; NysanaId is
/// optional per row. Errors name the line, never the content of a name.
List<RegistrationRow> parseRegistration(String text) {
  if (text.startsWith('﻿')) text = text.substring(1);
  final lines = text.split(RegExp(r'\r\n|\r|\n'));
  final header = lines.isEmpty
      ? <String>[]
      : [for (final h in lines.first.split(',')) h.trim().toLowerCase()];
  int col(String name) => header.indexOf(name);
  final name = col('fullname');
  final country = col('country');
  final category = col('category');
  final disciplines = col('disciplines');
  final id = col('nysanaid');
  if ([name, country, category, disciplines].contains(-1)) {
    throw const AnnounceFormatException(
      'registration.csv: the header must have FullName, Country, Category, '
      'Disciplines (and NysanaId), comma separated',
    );
  }
  final rows = <RegistrationRow>[];
  for (var i = 1; i < lines.length; i++) {
    final line = i + 1;
    if (lines[i].trim().isEmpty) continue;
    final cells = [for (final c in lines[i].split(',')) c.trim()];
    if (cells.length != header.length) {
      throw AnnounceFormatException(
        'registration.csv line $line: ${cells.length} cells, the header has '
        '${header.length} (a comma inside a name?)',
      );
    }
    if (cells[name].isEmpty) {
      throw AnnounceFormatException(
        'registration.csv line $line: empty FullName',
      );
    }
    final cat = _category(cells[category]);
    if (cat == null) {
      throw AnnounceFormatException(
        'registration.csv line $line: Category must be Mens or Womens',
      );
    }
    final ds = <Discipline>[];
    for (final raw in cells[disciplines].split('|')) {
      if (raw.trim().isEmpty) continue;
      final d = importedDisciplines
          .where((d) => d.wire == raw.trim())
          .firstOrNull;
      if (d == null) {
        throw AnnounceFormatException(
          'registration.csv line $line: unknown discipline (expected '
          '${importedDisciplines.map((d) => d.wire).join('|')})',
        );
      }
      if (!ds.contains(d)) ds.add(d);
    }
    if (ds.isEmpty) {
      throw AnnounceFormatException(
        'registration.csv line $line: no discipline',
      );
    }
    int? no;
    if (id >= 0 && cells[id].isNotEmpty) {
      no = parseNysanaId(cells[id]);
      if (no == null) {
        throw AnnounceFormatException(
          'registration.csv line $line: NysanaId is not a Nysana ID (KZ-10004)',
        );
      }
    }
    rows.add(
      RegistrationRow(
        line: line,
        fullName: cells[name],
        country: cells[country],
        category: cat,
        disciplines: ds,
        nysanaNo: no,
      ),
    );
  }
  return rows;
}

/// A person found by Nysana ID: the record that survives merges.
class AnnouncedPerson {
  const AnnouncedPerson(this.nysanaNo, this.personId, this.sex);

  final int nysanaNo;
  final String personId;
  final String? sex;
}

/// Looks people up by Nysana ID with the connecting login (read only),
/// following `merged_into` to the surviving record. Returns found people
/// and the IDs that are unknown or anonymised.
Future<(Map<int, AnnouncedPerson>, List<int>)> lookupPeople(
  String dbUrl,
  Iterable<int> numbers,
) async {
  final nos = numbers.toSet().toList()..sort();
  final c = await openDb(dbUrl);
  try {
    final r = await c.execute(
      Sql.named('''
with recursive chain (no, id, merged_into, anonymized, sex, depth) as (
  select p.nysana_no, p.id, p.merged_into, p.anonymized_at is not null, p.sex, 0
  from public.person p where p.nysana_no = any(@nos::bigint[])
  union all
  select ch.no, p.id, p.merged_into, p.anonymized_at is not null, p.sex, ch.depth + 1
  from chain ch join public.person p on p.id = ch.merged_into
  where ch.depth < 32)
select no, id::text, anonymized, sex from chain where merged_into is null'''),
      parameters: {'nos': nos},
    );
    final found = <int, AnnouncedPerson>{};
    final bad = <int>[];
    for (final row in r) {
      final no = row[0]! as int;
      if (row[2]! as bool) {
        bad.add(no);
      } else {
        found[no] = AnnouncedPerson(no, row[1]! as String, row[3] as String?);
      }
    }
    for (final no in nos) {
      if (!found.containsKey(no) && !bad.contains(no)) bad.add(no);
    }
    bad.sort();
    return (found, bad);
  } finally {
    await c.close();
  }
}

/// What `announce` did, for the report.
class AnnounceResult {
  AnnounceResult({required this.spec, required this.tournamentId});

  final TournamentSpec spec;
  final String tournamentId;

  /// Programme key → announced entries (in Nysana after the run).
  final Map<String, int> entries = {};

  /// Entries written by this run.
  int added = 0;

  /// Lines of notes (ids, line numbers, Nysana IDs; never names).
  final List<String> notes = [];

  String status = '';
}

/// The whole announce against [dbUrl]. Throws [AnnounceFormatException] or
/// [ImportException] before writing when the input does not fit.
Future<AnnounceResult> runAnnounce({
  required TournamentSpec spec,
  required List<RegistrationRow> rows,
  required String dbUrl,
  required String operator,
}) async {
  final problems = <String>[];
  for (final r in rows) {
    if (r.nysanaNo == null) {
      problems.add('line ${r.line}: no NysanaId (announce needs every ID)');
    }
    for (final d in r.disciplines) {
      if (spec.program(d, r.category) == null) {
        problems.add(
          'line ${r.line}: ${d.wire}/${r.category.wire} is not a programme '
          'of tournament.yaml',
        );
      }
    }
  }
  if (problems.isNotEmpty) {
    throw AnnounceFormatException(
      'registration.csv does not fit, nothing written:\n  '
      '${problems.join('\n  ')}',
    );
  }
  final (people, unknown) = await lookupPeople(dbUrl, [
    for (final r in rows) r.nysanaNo!,
  ]);
  if (unknown.isNotEmpty) {
    throw AnnounceFormatException(
      'unknown or removed Nysana IDs, nothing written: '
      '${unknown.map(nysanaIdText).join(', ')}',
    );
  }
  // The same person twice in a programme (two rows, or two IDs merged into
  // one person).
  final seen = <(Discipline, String), int>{};
  for (final r in rows) {
    final person = people[r.nysanaNo!]!.personId;
    for (final d in r.disciplines) {
      final first = seen[(d, person)];
      if (first != null) {
        problems.add(
          'lines $first and ${r.line}: the same person in ${d.wire}',
        );
      } else {
        seen[(d, person)] = r.line;
      }
    }
  }
  if (problems.isNotEmpty) {
    throw AnnounceFormatException(
      'registration.csv has duplicates, nothing written:\n  '
      '${problems.join('\n  ')}',
    );
  }

  final ids = ImportIds(spec.slug);
  final result = AnnounceResult(spec: spec, tournamentId: ids.tournament);
  final s = await ImportSession.open(dbUrl, operatorUserId: operator);
  try {
    final input = StructureInput(
      header: TournamentHeader(
        name: spec.name,
        startsOn: spec.startsOn,
        endsOn: spec.endsOn,
        venue: spec.venue,
        timezone: spec.timezone,
        visibility: spec.visibility,
        status: 'entries_open',
      ),
      programs: [for (final p in spec.programs) (p.discipline, p.category)],
      bracketSizes: {
        for (final p in spec.programs)
          if (p.bracketSize != presetBracketSize)
            (p.discipline, p.category): p.bracketSize,
      },
      countries: {for (final r in rows) r.country}.toList()..sort(),
    );
    final st = await createStructureFrom(s, input, ids);
    // A repeat run: the header follows the file (visibility too: the
    // tournament goes public by rerunning with `public`); a draft becomes
    // announced, a running or closed tournament keeps its status.
    await s.query(
      '''
update public.tournament
set name = @name::jsonb, starts_on = @starts::date, ends_on = @ends::date,
    venue = @venue, timezone = @tz, visibility = @visibility::public.visibility,
    status = case when status = 'draft' then 'entries_open'::public.tournament_status
                  else status end
where id = @id::uuid''',
      {
        'id': st.tournament,
        'name': jsonEncode(spec.name),
        'starts': spec.startsOn,
        'ends': spec.endsOn,
        'venue': spec.venue,
        'tz': spec.timezone,
        'visibility': spec.visibility,
      },
    );
    final t = await s.query(
      "select status::text, visibility::text from public.tournament where id = @id::uuid",
      {'id': st.tournament},
    );
    result.status = '${t.first[0]}, ${t.first[1]}';

    final existing = {
      for (final r in await s.query(
        'select id::text from public.entry where tournament_id = @t::uuid',
        {'t': st.tournament},
      ))
        r.first! as String,
    };
    final wanted = <String>{};
    for (final p in spec.programs) {
      final d = p.discipline;
      final c = p.category;
      final started = (await s.query(
        'select 1 from public.stage where competition_id = @c::uuid '
        'and started_at is not null',
        {'c': st.competition(d, c)},
      )).isNotEmpty;
      var count = 0;
      for (final r in rows) {
        if (r.category != c || !r.disciplines.contains(d)) continue;
        final person = people[r.nysanaNo!]!;
        final entry = st.announcedEntry(d, r.nysanaNo!);
        wanted.add(entry);
        count++;
        final sex = c == Category.mens ? 'm' : 'f';
        if (person.sex != null && person.sex != sex) {
          result.notes.add(
            'line ${r.line} (${r.nysanaId}): the profile\'s sex differs from '
            'the category ${c.wire}',
          );
        }
        if (existing.contains(entry)) continue;
        if (started) {
          result.notes.add(
            'line ${r.line} (${r.nysanaId}): ${p.key} already started, the '
            'entry is not added',
          );
          count--;
          continue;
        }
        await s.connection.runTx((tx) async {
          await tx.execute(
            Sql.named('''
insert into public.entry (id, tournament_id, competition_id, delegation_id, kind)
values (@id::uuid, @t::uuid, @comp::uuid, @del::uuid, 'individual')'''),
            parameters: {
              'id': entry,
              't': st.tournament,
              'comp': st.competition(d, c),
              'del': st.delegation(r.country),
            },
          );
          await tx.execute(
            Sql.named('''
insert into public.entry_member (entry_id, tournament_id, person_id)
values (@e::uuid, @t::uuid, @p::uuid)'''),
            parameters: {'e': entry, 't': st.tournament, 'p': person.personId},
          );
        });
        result.added++;
      }
      result.entries[p.key] = count;
    }
    final orphan = await s.query(
      '''
select count(*)::int from public.entry e
where e.tournament_id = @t::uuid and not (e.id::text = any(@wanted::text[]))''',
      {'t': st.tournament, 'wanted': wanted.toList()},
    );
    final extra = orphan.first.first! as int;
    if (extra > 0) {
      result.notes.add(
        '$extra entr${extra == 1 ? 'y' : 'ies'} in Nysana not in this file '
        '(dropped from the list, or created by import --live for athletes '
        'without a Nysana ID): not deleted',
      );
    }
    return result;
  } finally {
    await s.close();
  }
}

/// `announce_report.md` (no names).
String renderAnnounceReport(AnnounceResult r) {
  final b = StringBuffer()
    ..writeln('# Announce report: ${r.spec.slug}')
    ..writeln()
    ..writeln(
      '- Tournament `${r.tournamentId}`: ${r.spec.startsOn} – '
      '${r.spec.endsOn}, status and visibility: ${r.status}',
    )
    ..writeln('- Entries added by this run: ${r.added}')
    ..writeln()
    ..writeln('| programme | entries |')
    ..writeln('|---|---|');
  for (final e in r.entries.entries) {
    b.writeln('| ${e.key} | ${e.value} |');
  }
  b
    ..writeln()
    ..writeln('## Notes')
    ..writeln();
  if (r.notes.isEmpty) {
    b.writeln('None.');
  } else {
    for (final n in r.notes) {
      b.writeln('- $n');
    }
  }
  return b.toString();
}

/// `atyrau announce`.
Future<int> announceCommand(
  CommandArgs args,
  StringSink out,
  StringSink err,
) async {
  final a = args as AnnounceArgs;
  final TournamentSpec spec;
  final List<RegistrationRow> rows;
  try {
    spec = TournamentSpec.parse(File(a.tournament).readAsStringSync());
    rows = parseRegistration(File(a.registration).readAsStringSync());
  } on AnnounceFormatException catch (e) {
    err.writeln('atyrau announce: $e');
    return ExitCodes.error;
  }
  final AnnounceResult result;
  try {
    result = await runAnnounce(
      spec: spec,
      rows: rows,
      dbUrl: a.dbUrl,
      operator: a.operator,
    );
  } on AnnounceFormatException catch (e) {
    err.writeln('atyrau announce: $e');
    return ExitCodes.error;
  }
  File(a.report).writeAsStringSync(renderAnnounceReport(result));
  out.writeln(
    'announce: ${spec.slug} (${result.status}), '
    '${result.entries.values.fold(0, (a, b) => a + b)} entr(ies) in '
    '${result.entries.length} programme(s), ${result.added} added now; '
    'report ${a.report}',
  );
  return ExitCodes.ok;
}
