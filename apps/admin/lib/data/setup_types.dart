// What the tournament constructor reads (`operator_tournament_setup`,
// migration 20261222000600_tournament_setup.sql).

import 'package:flutter/foundation.dart';

Map<String, String> _names(Object? value) => switch (value) {
  final Map<String, dynamic> m => {
    for (final e in m.entries)
      if (e.value is String) e.key: e.value as String,
  },
  _ => const {},
};

String _pick(Map<String, String> names, String languageCode, String fallback) =>
    names[languageCode] ??
    names['ru'] ??
    names['kk'] ??
    (names.values.isEmpty ? fallback : names.values.first);

/// A programme's category: `men` or `women`, and for a league programme
/// its league (`top`, `a` … `h`) — wire key `men_top`, `women_a`, ….
@immutable
class SetupCategory {
  const SetupCategory._(this.isWomen, this.league);

  static const men = SetupCategory._(false, null);
  static const women = SetupCategory._(true, null);

  /// The sexes, without a league.
  static const values = [men, women];

  /// The leagues a league programme can be in, top first.
  static const leagues = ['top', 'a', 'b', 'c', 'd', 'e', 'f', 'g', 'h'];

  final bool isWomen;

  /// `top`, `a` … `h`; null outside a league.
  final String? league;

  SetupCategory inLeague(String? league) => SetupCategory._(isWomen, league);

  /// The wire key (`category.key`).
  String get name =>
      '${isWomen ? 'women' : 'men'}${league == null ? '' : '_$league'}';

  static SetupCategory parse(Object? wire) {
    final m = wire is String
        ? RegExp(r'^(men|women)(?:_(top|[a-h]))?$').firstMatch(wire)
        : null;
    if (m == null) throw FormatException('unknown category: $wire');
    return SetupCategory._(m.group(1) == 'women', m.group(2));
  }

  @override
  bool operator ==(Object other) =>
      other is SetupCategory &&
      other.isWomen == isWomen &&
      other.league == league;

  @override
  int get hashCode => Object.hash(isWomen, league);

  @override
  String toString() => name;
}

@immutable
class SetupTournament {
  const SetupTournament({
    required this.id,
    required this.slug,
    required this.names,
    required this.startsOn,
    required this.endsOn,
    required this.venue,
    required this.timezone,
    required this.visibility,
    required this.status,
  });

  factory SetupTournament.fromJson(Map<String, dynamic> json) =>
      SetupTournament(
        id: json['id'] as String,
        slug: json['slug'] as String,
        names: _names(json['name']),
        startsOn: DateTime.parse(json['starts_on'] as String),
        endsOn: DateTime.parse(json['ends_on'] as String),
        venue: json['venue'] as String? ?? '',
        timezone: json['timezone'] as String,
        visibility: json['visibility'] as String,
        status: json['status'] as String,
      );

  final String id;
  final String slug;
  final Map<String, String> names;
  final DateTime startsOn;
  final DateTime endsOn;
  final String venue;
  final String timezone;

  /// `public`, `unlisted` or `private`.
  final String visibility;

  /// `draft`, `entries_open`, `running`, `closed` or `archived`.
  final String status;

  String name(String languageCode) => _pick(names, languageCode, slug);
}

@immutable
class SetupEntry {
  const SetupEntry({
    required this.entryId,
    required this.personId,
    required this.nysanaNo,
    required this.name,
    required this.country,
    required this.target,
    required this.position,
  });

  factory SetupEntry.fromJson(Map<String, dynamic> json) => SetupEntry(
    entryId: json['entry_id'] as String,
    personId: json['person_id'] as String,
    nysanaNo: (json['nysana_no'] as num?)?.toInt(),
    name: json['name'] as String? ?? '',
    country: json['country'] as String?,
    target: (json['target_no'] as num?)?.toInt(),
    position: json['position'] as String?,
  );

  final String entryId;
  final String personId;
  final int? nysanaNo;
  final String name;
  final String? country;

  /// The qualification place; both null while not placed.
  final int? target;
  final String? position;

  /// `KZ-10001`, or empty without a number.
  String get nysanaId => nysanaNo == null ? '' : 'KZ-$nysanaNo';
}

@immutable
class SetupProgram {
  const SetupProgram({
    required this.competitionId,
    required this.presetKey,
    required this.presetNames,
    required this.category,
    required this.started,
    required this.entries,
  });

  factory SetupProgram.fromJson(Map<String, dynamic> json) => SetupProgram(
    competitionId: json['competition_id'] as String,
    presetKey: json['preset_key'] as String,
    presetNames: _names(json['preset_name']),
    category: SetupCategory.parse(json['category']),
    started: json['started'] == true,
    entries: [
      for (final e in json['entries'] as List<dynamic>? ?? const [])
        SetupEntry.fromJson(e as Map<String, dynamic>),
    ],
  );

  final String competitionId;
  final String presetKey;
  final Map<String, String> presetNames;
  final SetupCategory category;

  /// The qualification has started: the structure is read only.
  final bool started;
  final List<SetupEntry> entries;

  String presetName(String languageCode) =>
      _pick(presetNames, languageCode, presetKey);

  /// Targets in use: the highest placed target number, 0 when none.
  int get targetCount => entries.fold(
    0,
    (m, e) => e.target != null && e.target! > m ? e.target! : m,
  );
}

@immutable
class SetupStaff {
  const SetupStaff({
    required this.assignmentId,
    required this.personId,
    required this.nysanaNo,
    required this.name,
    required this.role,
    required this.competitionId,
    required this.targets,
  });

  factory SetupStaff.fromJson(Map<String, dynamic> json) => SetupStaff(
    assignmentId: json['assignment_id'] as String,
    personId: json['person_id'] as String,
    nysanaNo: (json['nysana_no'] as num?)?.toInt(),
    name: json['name'] as String? ?? '',
    role: json['role'] as String,
    competitionId: json['competition_id'] as String?,
    targets: [
      for (final t in json['targets'] as List<dynamic>? ?? const [])
        (t as num).toInt(),
    ],
  );

  final String assignmentId;
  final String personId;
  final int? nysanaNo;
  final String name;

  /// `director`, `head_judge`, `judge` or `secretary`.
  final String role;

  /// A judge's programme; null for the other roles.
  final String? competitionId;
  final List<int> targets;
}

@immutable
class TournamentSetup {
  const TournamentSetup({
    required this.tournament,
    required this.programs,
    required this.staff,
  });

  factory TournamentSetup.fromJson(Map<String, dynamic> json) =>
      TournamentSetup(
        tournament: SetupTournament.fromJson(
          json['tournament'] as Map<String, dynamic>,
        ),
        programs: [
          for (final p in json['programs'] as List<dynamic>? ?? const [])
            SetupProgram.fromJson(p as Map<String, dynamic>),
        ],
        staff: [
          for (final s in json['staff'] as List<dynamic>? ?? const [])
            SetupStaff.fromJson(s as Map<String, dynamic>),
        ],
      );

  final SetupTournament tournament;
  final List<SetupProgram> programs;
  final List<SetupStaff> staff;
}

/// The result of adding an Excel list to a programme.
@immutable
class ListImportResult {
  const ListImportResult({
    required this.added,
    required this.existing,
    required this.wrongSex,
    required this.noSex,
  });

  factory ListImportResult.fromJson(Map<String, dynamic> json) =>
      ListImportResult(
        added: (json['added'] as num).toInt(),
        existing: (json['existing'] as num).toInt(),
        wrongSex: (json['wrong_sex'] as num).toInt(),
        noSex: (json['no_sex'] as num).toInt(),
      );

  final int added;
  final int existing;
  final int wrongSex;
  final int noSex;
}

@immutable
class SetupOrganization {
  const SetupOrganization({required this.id, required this.names});

  factory SetupOrganization.fromJson(Map<String, dynamic> json) =>
      SetupOrganization(id: json['id'] as String, names: _names(json['name']));

  final String id;
  final Map<String, String> names;

  String name(String languageCode) => _pick(names, languageCode, id);
}
