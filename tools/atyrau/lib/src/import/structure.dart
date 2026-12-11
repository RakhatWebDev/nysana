/// `atyrau import`, part 1: what is imported (the plan, from the export
/// only) and the tournament structure (core spec §7.4).
///
/// Structure written as `nysana_import` (core spec §2.2: configuration of the
/// role's own tournaments): the organiser ALTYN ORDA, the tournament (import
/// mode, protest board quorum `majority`), categories Mens/Womens, the three
/// disciplines on the ALTYN ORDA presets (Task 1) × two categories, a
/// qualification and a bracket stage per programme, delegations by country,
/// entries with their member, and the qualification places
/// (`target_puta/_jamby/_qalqan`, else `targetAssignment`). Every id is a
/// UUID v5 of a source key ([ImportIds]); a repeat run inserts only what is
/// missing and never touches a row frozen by `stage.started`.
library;

import 'dart:convert';

import 'package:nysana_core/nysana_core.dart' show altynOrdaPresetDrafts;
import 'package:postgres/postgres.dart' show Sql;

import '../firestore/model.dart';
import '../firestore/reader.dart';
import '../precheck.dart' show PrecheckDecisions, Resolution;
import 'session.dart';

/// The imported disciplines (Orta Azia is hidden in the old app and has no
/// preset: not imported).
const importedDisciplines = [
  Discipline.puta,
  Discipline.jamby,
  Discipline.qalqan,
];

const importedCategories = [Category.mens, Category.womens];

/// Bracket size of the presets (`bracket_size: {kind: fixed, size: 32}`).
const presetBracketSize = 32;

/// Timezone of the tournament (Atyrau, UTC+5 all year).
const tournamentTimezone = 'Asia/Atyrau';
const _utcOffsetHours = 5;

String presetKey(Discipline d) => switch (d) {
  Discipline.puta => 'puta',
  Discipline.jamby => 'jamby',
  Discipline.qalqan => 'qalqan',
  Discipline.ortaAzia => throw ArgumentError('Orta Azia is not imported'),
};

/// The ends of [a] in [d], by end number.
Map<int, int> endsOf(AthleteDoc a, Discipline d) => switch (d) {
  Discipline.puta => a.putaRounds,
  Discipline.jamby => a.jambyRounds,
  Discipline.qalqan => a.qalqanRounds,
  Discipline.ortaAzia => a.ortaAziaRounds,
};

/// The stored qualification total of [a] in [d].
int storedTotalOf(AthleteDoc a, Discipline d) => switch (d) {
  Discipline.puta => a.totalPuta,
  Discipline.jamby => a.totalJamby,
  Discipline.qalqan => a.totalQalqan,
  Discipline.ortaAzia => a.totalOrtaAzia,
};

/// The legacy shoot-off PRIORITY of [a] in [d] (higher = better; the old
/// judge_shootoff_screen writes `groupSize - i`). Not a shot score.
int? shootOffPriorityOf(AthleteDoc a, Discipline d) =>
    switch (d) {
      Discipline.puta => a.shootOffScorePuta,
      Discipline.jamby => a.shootOffScoreJamby,
      Discipline.qalqan => a.shootOffScoreQalqan,
      Discipline.ortaAzia => null,
    } ??
    a.shootOffScore;

/// The raw target string of [a] in [d]: the discipline field, else the
/// legacy shared `targetAssignment` (the old target_config.dart fallback).
String? rawTargetOf(AthleteDoc a, Discipline d) {
  final own = switch (d) {
    Discipline.puta => a.targetPuta,
    Discipline.jamby => a.targetJamby,
    Discipline.qalqan => a.targetQalqan,
    Discipline.ortaAzia => null,
  };
  if (own != null && own.isNotEmpty) return own;
  return a.targetAssignment.isEmpty ? null : a.targetAssignment;
}

final _target = RegExp(r'^\s*([0-9]{1,3})\s*([A-Ha-h])\s*$');

/// `12A` → (12, `A`); null when the string is not a target and position.
(int, String)? parseTarget(String raw) {
  final m = _target.firstMatch(raw);
  if (m == null) return null;
  final n = int.parse(m.group(1)!);
  if (n < 1) return null;
  return (n, m.group(2)!.toUpperCase());
}

/// Parses an old match id `<discipline>_<category>_<stage>_<n>`.
({Discipline discipline, Category category, MatchStage stage, int number})?
parseMatchId(String id) {
  for (final d in Discipline.values) {
    final prefix = '${d.wire.toLowerCase().replaceAll(' ', '_')}_';
    if (!id.startsWith(prefix)) continue;
    final rest = id.substring(prefix.length);
    final cut = rest.indexOf('_');
    if (cut < 0) return null;
    final c = wireValue(
      rest.substring(0, cut),
      Category.values,
      ignoreCase: true,
    );
    final tail = rest.substring(cut + 1);
    final last = tail.lastIndexOf('_');
    if (c == null || last < 0) return null;
    final stage = wireValue(tail.substring(0, last), MatchStage.values);
    final n = int.tryParse(tail.substring(last + 1));
    if (stage == null || n == null || n < 1) return null;
    return (discipline: d, category: c, stage: stage, number: n);
  }
  return null;
}

/// A line of the import report: a document path (ids only) and what
/// happened. Never a name or a raw value (raw values are masked).
class ImportNote {
  const ImportNote(this.section, this.path, this.message);

  /// Report section, e.g. `skipped`, `time_inferred`.
  final String section;
  final String path;
  final String message;
}

/// One programme: a discipline in a category.
class ProgramPlan {
  ProgramPlan(this.discipline, this.category, this.athleteIds);

  final Discipline discipline;
  final Category category;

  /// In-scope athletes (document ids, sorted).
  final List<String> athleteIds;

  String get key => '${discipline.wire}/${category.wire}';
}

/// What the import takes from the export (no database).
class ImportPlan {
  ImportPlan({
    required this.export,
    required this.programs,
    required this.athletes,
    required this.countries,
    required this.targets,
    required this.notes,
    required this.startsOn,
    required this.endsOn,
    this.bracketSizes = const {},
    this.live = false,
  });

  /// Planned for `import --live` (see [planImport]).
  final bool live;

  /// The same plan with the bracket sizes of an announced tournament.
  ImportPlan withBracketSizes(Map<(Discipline, Category), int> sizes) =>
      ImportPlan(
        export: export,
        programs: programs,
        athletes: athletes,
        countries: countries,
        targets: targets,
        notes: notes,
        startsOn: startsOn,
        endsOn: endsOn,
        bracketSizes: {...bracketSizes, ...sizes},
        live: live,
      );

  /// Programmes whose bracket is not the preset's 32: the `bracket_config`
  /// size, decided `format_param` in precheck
  /// (`format_param/bracket_size/<D>/<C>`).
  final Map<(Discipline, Category), int> bracketSizes;

  /// The bracket size the programme is imported with.
  int bracketSize(Discipline d, Category c) =>
      bracketSizes[(d, c)] ?? presetBracketSize;

  final FirestoreExport export;
  final List<ProgramPlan> programs;

  /// In-scope athletes (in at least one programme), by document id.
  final Map<String, AthleteDoc> athletes;

  /// Delegation countries, sorted.
  final List<String> countries;

  /// Qualification place per (discipline, athlete id).
  final Map<(Discipline, String), (int, String)> targets;
  final List<ImportNote> notes;
  final String startsOn;
  final String endsOn;

  /// The paths of documents the import reads (for the issue check).
  bool inScope(String path) {
    final parts = path.split('/');
    if (parts.length < 2) return false;
    final id = parts[1];
    return switch (parts.first) {
      'athletes' => athletes.containsKey(id) || _registered(id),
      'matches' => export.matches.containsKey(id) && _matchInScope(id),
      'protests' => export.protests.containsKey(id) && _protestInScope(id),
      'bracket_config' => _bracketConfigInScope(id),
      _ => false,
    };
  }

  bool _registered(String id) {
    final a = export.athletes[id];
    return a != null &&
        a.isTestData != true &&
        a.disciplines.any(importedDisciplines.contains);
  }

  bool _matchInScope(String id) =>
      importedDisciplines.any((d) => id.startsWith('${presetKey(d)}_'));

  bool _protestInScope(String id) {
    final p = export.protests[id]!;
    return p.discipline == null || importedDisciplines.contains(p.discipline);
  }

  bool _bracketConfigInScope(String id) =>
      importedDisciplines.any((d) => id.startsWith('${presetKey(d)}_'));
}

String _localDate(FsTimestamp t) => t.utc
    .add(const Duration(hours: _utcOffsetHours))
    .toIso8601String()
    .substring(0, 10);

/// Builds the plan. An athlete is in a programme when it is not test data,
/// its category is known, the discipline is among its registered ones and it
/// has at least one end in that discipline; everything else is a note.
///
/// [decisions]: a `bracket_config` size other than 32 decided `format_param`
/// gives that programme its own bracket size (see [ImportPlan.bracketSizes]);
/// without the decision the core seeds the preset's 32.
///
/// [live] (`import --live`, a tournament still running): an athlete is in a
/// programme when registered there with a known category and a target place,
/// whether or not it has shot yet (the qualification field is fixed when the
/// stage starts, see the T03 design); a registered athlete without a place is
/// a note. Results without registration are still not imported.
ImportPlan planImport(
  FirestoreExport ex, {
  PrecheckDecisions? decisions,
  bool live = false,
}) {
  final notes = <ImportNote>[];
  final ids = ex.athletes.keys.toList()..sort();
  final byProgram = <(Discipline, Category), List<String>>{};
  final targets = <(Discipline, String), (int, String)>{};
  final inScope = <String, AthleteDoc>{};
  for (final id in ids) {
    final a = ex.athletes[id]!;
    final path = 'athletes/$id';
    if (a.isTestData == true) {
      notes.add(ImportNote('skipped', path, 'test athlete (isTestData)'));
      continue;
    }
    final c = a.category;
    for (final d in importedDisciplines) {
      final registered = a.disciplines.contains(d);
      final hasEnds = endsOf(a, d).isNotEmpty;
      if (!registered && !hasEnds) continue;
      if (c == null) {
        notes.add(
          ImportNote('skipped', path, '${d.wire}: category unknown (issue)'),
        );
        continue;
      }
      if (!registered) {
        notes.add(
          ImportNote(
            'skipped',
            path,
            '${d.wire}: results without registration, not imported',
          ),
        );
        continue;
      }
      final raw = rawTargetOf(a, d);
      final t = raw == null ? null : parseTarget(raw);
      if (live && t == null && !hasEnds) {
        notes.add(
          ImportNote(
            'skipped',
            path,
            '${d.wire}: registered without a target place yet, not in the '
                'field',
          ),
        );
        continue;
      }
      if (!live && !hasEnds) {
        notes.add(
          ImportNote(
            'skipped',
            path,
            '${d.wire}: registered without results, no entry',
          ),
        );
        continue;
      }
      byProgram.putIfAbsent((d, c), () => []).add(id);
      inScope[id] = a;
      if (t != null) {
        targets[(d, id)] = t;
      } else {
        notes.add(
          ImportNote(
            'target',
            path,
            raw == null
                ? '${d.wire}: no target stored, entry without a place'
                : '${d.wire}: target ${maskValue(raw)} is not a target and '
                      'position (A-H), entry without a place',
          ),
        );
      }
    }
  }

  final programs = [
    for (final d in importedDisciplines)
      for (final c in importedCategories)
        if (byProgram.containsKey((d, c)))
          ProgramPlan(d, c, byProgram[(d, c)]!),
  ];
  bool powerOfTwo(int n) => n >= 2 && (n & (n - 1)) == 0;
  final bracketSizes = <(Discipline, Category), int>{};
  for (final id in ex.bracketConfigs.keys.toList()..sort()) {
    final b = ex.bracketConfigs[id]!;
    if (b.size == presetBracketSize) continue;
    final d = b.discipline;
    final c = b.category;
    final decided =
        d != null &&
        c != null &&
        decisions
                ?.decisions['format_param/bracket_size/${d.wire}/${c.wire}']
                ?.resolution ==
            Resolution.formatParam;
    if (decided && !powerOfTwo(b.size)) {
      throw ImportException(
        'bracket_config/$id: size ${b.size} is decided format_param, but a '
        'bracket size must be a power of two (2, 4, 8, 16, 32…); decide it '
        'otherwise in precheck_decisions.yaml',
      );
    }
    if (decided) bracketSizes[(d, c)] = b.size;
    notes.add(
      ImportNote(
        'bracket',
        'bracket_config/$id',
        decided
            ? 'size ${b.size} (format_param decided in precheck): the '
                  'programme is imported with bracket_size fixed ${b.size}'
            : 'size ${b.size} differs from the preset bracket of '
                  '$presetBracketSize and is not decided format_param: the '
                  'core seeds $presetBracketSize',
      ),
    );
  }
  // A programme without bracket_config: the size the owner decided
  // (bracket_config_missing; the import refuses it until decided).
  for (final p in programs) {
    final d = p.discipline;
    final c = p.category;
    if (ex.bracketConfigs.values.any(
      (b) => b.discipline == d && b.category == c,
    )) {
      continue;
    }
    final size = decisions
        ?.decisions['bracket_config_missing/bracket_config/${d.wire}/${c.wire}']
        ?.bracketSize;
    if (size == null) continue;
    if (!powerOfTwo(size)) {
      throw ImportException(
        '${p.key}: the decided bracket_size $size is not a power of two',
      );
    }
    if (size != presetBracketSize) bracketSizes[(d, c)] = size;
    notes.add(
      ImportNote(
        'bracket',
        'bracket_config (${p.key})',
        'no bracket_config document: bracket_size $size as decided in '
            'precheck',
      ),
    );
  }

  // Dates: the qualification audit times of the imported athletes and the
  // matches of the imported programmes only (not Orta Azia, not programmes
  // without entries).
  final programmes = {for (final p in programs) (p.discipline, p.category)};
  final times = <FsTimestamp>[
    for (final a in inScope.values) ?a.lastEnteredAt,
    for (final e in ex.matches.entries)
      if (parseMatchId(e.key) case final m?
          when programmes.contains((m.discipline, m.category))) ...[
        ?e.value.lastEnteredAt,
        ?e.value.openedAt,
      ],
  ];
  if (times.isEmpty) {
    for (final a in inScope.values) {
      if (a.createdAt != null) times.add(a.createdAt!);
    }
  }
  if (times.isEmpty && !live) {
    throw const ImportException(
      'the export has no audit or creation time to date the tournament',
    );
  }
  times.sort((a, b) => a.seconds.compareTo(b.seconds));

  return ImportPlan(
    export: ex,
    programs: programs,
    athletes: inScope,
    countries: {for (final a in inScope.values) a.country}.toList()..sort(),
    targets: targets,
    notes: notes,
    // Live: the tournament is announced (its dates come from
    // tournament.yaml); these only date a tournament the import creates.
    startsOn: times.isEmpty ? '1970-01-01' : _localDate(times.first),
    endsOn: times.isEmpty ? '1970-01-01' : _localDate(times.last),
    bracketSizes: bracketSizes,
    live: live,
  );
}

/// The parameters of an imported discipline: the Task 1 preset with
/// qualification and match input `end_total` (the old system stored one
/// integer per end and per duel round; controller ruling after Tasks 2–3 for
/// the qualification, and the duel round for the same reason, see the task
/// 7–8 report). [bracketSize]: `bracket_size {kind: fixed}` of the bracket
/// (a programme decided `format_param/bracket_size`). Presets for new
/// tournaments are unchanged.
Map<String, Object?> importedParams(
  Discipline d, {
  int bracketSize = presetBracketSize,
}) {
  final preset = altynOrdaPresetDrafts.firstWhere((p) => p.key == presetKey(d));
  final params = jsonDecode(jsonEncode(preset.params)) as Map<String, Object?>;
  for (final stage
      in (params['stages']! as List).cast<Map<String, Object?>>()) {
    final p = stage['params']! as Map<String, Object?>;
    if (stage['format'] == 'qualification.ends@1') {
      p['input'] = 'end_total';
    } else {
      final match = p['match']! as Map<String, Object?>;
      (match['params']! as Map<String, Object?>)['input'] = 'end_total';
      p['bracket_size'] = {'kind': 'fixed', 'size': bracketSize};
    }
  }
  return params;
}

List<Map<String, Object?>> _stages(Map<String, Object?> params) =>
    (params['stages']! as List).cast<Map<String, Object?>>();

/// Ids of the structure rows (all derived, see [ImportIds]).
class StructureIds {
  StructureIds(this.ids);

  final ImportIds ids;

  String get tournament => ids.tournament;
  String category(Category c) => ids.of('category/${c.wire}');
  String tournamentDiscipline(Discipline d) =>
      ids.of('tournament_discipline/${d.wire}');

  /// The tournament discipline of a programme: the shared one of [d], or,
  /// for a programme with its own bracket size, one of its own (the bracket
  /// size lives in the discipline params, which both categories share).
  String tournamentDisciplineOf(Discipline d, Category c, int bracketSize) =>
      bracketSize == presetBracketSize
      ? tournamentDiscipline(d)
      : ids.of('tournament_discipline/${d.wire}/${c.wire}');
  String competition(Discipline d, Category c) =>
      ids.of('competition/${d.wire}/${c.wire}');
  String qualificationStage(Discipline d, Category c) =>
      ids.of('stage/${d.wire}/${c.wire}/qualification');
  String bracketStage(Discipline d, Category c) =>
      ids.of('stage/${d.wire}/${c.wire}/bracket');
  String delegation(String country) => ids.of('delegation/$country');

  /// The entry of an old athlete in [d]: its announced entry when the athlete
  /// is linked to one ([entryOverrides], `import --live`), else its own.
  String entry(Discipline d, String athleteId) =>
      entryOverrides[(d, athleteId)] ?? ids.of('entry/${d.wire}/$athleteId');

  /// (discipline, Firestore athlete id) → the announced entry the athlete
  /// was linked to.
  final Map<(Discipline, String), String> entryOverrides = {};

  /// The entry `announce` creates for a person (by Nysana ID) in [d].
  String announcedEntry(Discipline d, int nysanaNo) =>
      ids.of('entry/${d.wire}/nysana/$nysanaNo');

  /// A bracket match (`kind` main or third) of the programme.
  String match(
    Discipline d,
    Category c,
    String kind,
    int round,
    int position,
  ) => ids.of('match/${d.wire}/${c.wire}/$kind/$round/$position');
}

const _names = {
  Category.mens: {'kk': 'Ерлер', 'ru': 'Мужчины', 'en': 'Men'},
  Category.womens: {'kk': 'Әйелдер', 'ru': 'Женщины', 'en': 'Women'},
};

/// The tournament row as the import creates it.
class TournamentHeader {
  const TournamentHeader({
    required this.name,
    required this.startsOn,
    required this.endsOn,
    required this.venue,
    required this.timezone,
    this.visibility = 'private',
    this.status = 'draft',
  });

  /// `{kk, ru, en}`.
  final Map<String, String> name;
  final String startsOn;
  final String endsOn;
  final String? venue;
  final String timezone;

  /// `private` | `unlisted` | `public`.
  final String visibility;

  /// `draft` (Atyrau, closed at the end) or `entries_open` (announced).
  final String status;
}

/// What [createStructureFrom] builds: the tournament, its programmes with
/// their bracket sizes, and the delegations.
class StructureInput {
  const StructureInput({
    required this.header,
    required this.programs,
    required this.bracketSizes,
    required this.countries,
  });

  final TournamentHeader header;
  final List<(Discipline, Category)> programs;

  /// Programmes whose bracket is not the preset's 32.
  final Map<(Discipline, Category), int> bracketSizes;
  final List<String> countries;

  int bracketSize(Discipline d, Category c) =>
      bracketSizes[(d, c)] ?? presetBracketSize;
}

/// The structure of the Atyrau import: dated by the export, in Atyrau,
/// private and `draft` until the import closes it.
StructureInput atyrauStructure(ImportPlan plan) {
  final year = plan.startsOn.substring(0, 4);
  return StructureInput(
    header: TournamentHeader(
      name: {
        'kk': 'ALTYN ORDA — Атырау $year',
        'ru': 'ALTYN ORDA — Атырау $year',
        'en': 'ALTYN ORDA — Atyrau $year',
      },
      startsOn: plan.startsOn,
      endsOn: plan.endsOn,
      venue: 'Atyrau',
      timezone: tournamentTimezone,
    ),
    programs: [for (final p in plan.programs) (p.discipline, p.category)],
    bracketSizes: plan.bracketSizes,
    countries: plan.countries,
  );
}

/// Creates (or finds) everything up to the delegations. Throws
/// [ImportException] when the tournament exists but is not open for import.
Future<StructureIds> createStructure(
  ImportSession s,
  ImportPlan plan,
  ImportIds ids,
) => createStructureFrom(s, atyrauStructure(plan), ids);

/// [createStructure] from an explicit [input] (`announce` builds it from
/// tournament.yaml). A tournament that exists keeps its row; only what is
/// missing is added.
Future<StructureIds> createStructureFrom(
  ImportSession s,
  StructureInput input,
  ImportIds ids,
) async {
  final st = StructureIds(ids);
  final h = input.header;
  final org = ImportIds.organization;
  await s.query(
    '''
insert into public.organization (id, kind, name, country)
values (@id::uuid, 'organizer', @name::jsonb, 'KZ')
on conflict (id) do nothing''',
    {
      'id': org,
      'name': jsonEncode({
        'kk': 'ALTYN ORDA',
        'ru': 'ALTYN ORDA',
        'en': 'ALTYN ORDA',
      }),
    },
  );

  final disciplineIds = <Discipline, String>{};
  for (final d in importedDisciplines) {
    final preset = altynOrdaPresetDrafts.firstWhere(
      (p) => p.key == presetKey(d),
    );
    await s.query(
      '''
insert into public.discipline (id, org_id, key, name, format_key, format_version, params)
values (@id::uuid, @org::uuid, @key, @name::jsonb, @format, 1, @params::jsonb)
on conflict (org_id, key) do nothing''',
      {
        'id': ImportIds.global('discipline/${preset.key}'),
        'org': org,
        'key': preset.key,
        'name': jsonEncode(preset.name),
        'format': 'altyn_orda.${preset.key}',
        'params': jsonEncode(preset.params),
      },
    );
    final r = await s.query(
      'select id::text from public.discipline '
      'where org_id = @org::uuid and key = @key',
      {'org': org, 'key': preset.key},
    );
    disciplineIds[d] = r.first.first! as String;
  }

  await s.query(
    '''
insert into public.tournament
  (id, org_id, slug, name, starts_on, ends_on, venue, timezone, visibility, status, settings)
values (@id::uuid, @org::uuid, @slug, @name::jsonb, @starts::date, @ends::date, @venue,
        @tz, @visibility::public.visibility, @status::public.tournament_status,
        @settings::jsonb)
on conflict (id) do nothing''',
    {
      'id': st.tournament,
      'org': org,
      'slug': ids.slug,
      'name': jsonEncode(h.name),
      'starts': h.startsOn,
      'ends': h.endsOn,
      'venue': h.venue,
      'tz': h.timezone,
      'visibility': h.visibility,
      'status': h.status,
      'settings': jsonEncode({
        'import_mode': true,
        // Owner answer 3: the protest board decides by majority.
        'protest_board': {
          'roles': ['credentials_chair', 'head_judge', 'chief_secretary'],
          'quorum': 'majority',
        },
        'certification': {
          'required_signers': 1,
          'signer_roles': ['technical_delegate', 'head_judge'],
        },
        'appeals': {'enabled': false},
      }),
    },
  );
  final t = await s.query(
    "select (settings ->> 'import_mode')::boolean from public.tournament "
    'where id = @id::uuid',
    {'id': st.tournament},
  );
  if (t.isEmpty || t.first.first != true) {
    throw ImportException(
      'tournament ${ids.slug} exists and is not open for import '
      '(import_mode is off; only an operator can reopen it)',
    );
  }

  for (final c in importedCategories) {
    await s.query(
      '''
insert into public.category (id, tournament_id, key, name, sex)
values (@id::uuid, @t::uuid, @key, @name::jsonb, @sex)
on conflict (id) do nothing''',
      {
        'id': st.category(c),
        't': st.tournament,
        'key': c == Category.mens ? 'men' : 'women',
        'name': jsonEncode(_names[c]),
        'sex': c == Category.mens ? 'm' : 'f',
      },
    );
  }

  final tds = <String, (Discipline, int)>{
    for (final (d, c) in input.programs)
      st.tournamentDisciplineOf(d, c, input.bracketSize(d, c)): (
        d,
        input.bracketSize(d, c),
      ),
  };
  for (final MapEntry(key: id, value: (d, size)) in tds.entries) {
    await s.query(
      '''
insert into public.tournament_discipline (id, tournament_id, discipline_id, params, format_version)
values (@id::uuid, @t::uuid, @disc::uuid, @params::jsonb, 1)
on conflict (id) do nothing''',
      {
        'id': id,
        't': st.tournament,
        'disc': disciplineIds[d],
        'params': jsonEncode(importedParams(d, bracketSize: size)),
      },
    );
  }

  for (final (d, c) in input.programs) {
    final size = input.bracketSize(d, c);
    await s.query(
      '''
insert into public.competition (id, tournament_id, tournament_discipline_id, category_id, kind)
values (@id::uuid, @t::uuid, @td::uuid, @cat::uuid, 'individual')
on conflict (id) do nothing''',
      {
        'id': st.competition(d, c),
        't': st.tournament,
        'td': st.tournamentDisciplineOf(d, c, size),
        'cat': st.category(c),
      },
    );
    final stages = _stages(importedParams(d, bracketSize: size));
    for (final (seq, kind, id) in [
      (1, 'qualification', st.qualificationStage(d, c)),
      (2, 'elimination', st.bracketStage(d, c)),
    ]) {
      final spec = stages[seq - 1];
      final window =
          (spec['params']! as Map<String, Object?>)['protest_window'];
      await s.query(
        '''
insert into public.stage (id, competition_id, tournament_id, kind, seq, params, protest_window)
values (@id::uuid, @comp::uuid, @t::uuid, @kind::public.stage_kind, @seq, @params::jsonb,
        @window::jsonb)
on conflict (id) do nothing''',
        {
          'id': id,
          'comp': st.competition(d, c),
          't': st.tournament,
          'kind': kind,
          'seq': seq,
          'params': jsonEncode(spec),
          'window': window == null ? null : jsonEncode(window),
        },
      );
    }
  }

  for (final country in input.countries) {
    await s.query(
      '''
insert into public.delegation (id, tournament_id, name, country)
values (@id::uuid, @t::uuid, @name::jsonb, @country)
on conflict (id) do nothing''',
      {
        'id': st.delegation(country),
        't': st.tournament,
        'name': jsonEncode({'en': country}),
        'country': country,
      },
    );
  }
  return st;
}

/// Entries, their member ([personOf]: athlete id → person id) and the
/// qualification places. Rows that exist are left alone; a programme whose
/// stage already started is frozen (`stage.started`), so a row missing there
/// is a note, not a write.
Future<void> createEntries(
  ImportSession s,
  ImportPlan plan,
  StructureIds st,
  Map<String, String> personOf,
  List<ImportNote> notes,
) async {
  final existing = {
    for (final r in await s.query(
      'select id::text from public.entry where tournament_id = @t::uuid',
      {'t': st.tournament},
    ))
      r.first! as String,
  };
  for (final p in plan.programs) {
    final d = p.discipline;
    final c = p.category;
    final qual = st.qualificationStage(d, c);
    final started = (await s.query(
      'select started_at is not null from public.stage '
      'where competition_id = @c::uuid and started_at is not null',
      {'c': st.competition(d, c)},
    )).isNotEmpty;
    final placed = {
      for (final r in await s.query(
        'select entry_id::text from public.target_assignment '
        'where stage_id = @s::uuid',
        {'s': qual},
      ))
        r.first! as String,
    };
    for (final id in p.athleteIds) {
      final a = plan.athletes[id]!;
      final entry = st.entry(d, id);
      final target = plan.targets[(d, id)];
      final needsEntry = !existing.contains(entry);
      final needsPlace = target != null && !placed.contains(entry);
      if (!needsEntry && !needsPlace) continue;
      if (started) {
        notes.add(
          ImportNote(
            'skipped',
            'athletes/$id',
            '${p.key}: ${needsEntry ? 'entry' : 'place'} missing after the '
                'programme started (frozen), not written',
          ),
        );
        continue;
      }
      await s.connection.runTx((tx) async {
        if (needsEntry) {
          await tx.execute(
            Sql.named('''
insert into public.entry (id, tournament_id, competition_id, delegation_id, kind)
values (@id::uuid, @t::uuid, @comp::uuid, @del::uuid, 'individual')'''),
            parameters: {
              'id': entry,
              't': st.tournament,
              'comp': st.competition(d, c),
              'del': st.delegation(a.country),
            },
          );
          await tx.execute(
            Sql.named('''
insert into public.entry_member (entry_id, tournament_id, person_id)
values (@e::uuid, @t::uuid, @p::uuid)'''),
            parameters: {'e': entry, 't': st.tournament, 'p': personOf[id]},
          );
        }
        if (needsPlace) {
          await tx.execute(
            Sql.named('''
insert into public.target_assignment (entry_id, stage_id, tournament_id, target_no, position)
values (@e::uuid, @s::uuid, @t::uuid, @n, @pos)'''),
            parameters: {
              'e': entry,
              's': qual,
              't': st.tournament,
              'n': target.$1,
              'pos': target.$2,
            },
          );
        }
      });
    }
  }
}
