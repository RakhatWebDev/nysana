import 'package:flutter/foundation.dart';

/// Text in several languages (`{"kk": …, "ru": …, "en": …}`), as the
/// database keeps names of tournaments, disciplines, categories and
/// delegations.
@immutable
final class LocalizedText {
  const LocalizedText(this.values);

  /// Reads a jsonb name: a map of language → text; anything else (null, a
  /// plain string) is accepted too, so an odd row never breaks a page.
  factory LocalizedText.fromJson(Object? json) {
    if (json is String) return LocalizedText({'': json});
    if (json is Map) {
      return LocalizedText({
        for (final MapEntry(:key, :value) in json.entries)
          if (key is String && value is String && value.trim().isNotEmpty)
            key: value.trim(),
      });
    }
    return const LocalizedText({});
  }

  final Map<String, String> values;

  bool get isEmpty => values.isEmpty;

  /// The text in [languageCode], else ru, en, kk, else any; '' when empty.
  String resolve(String languageCode) {
    for (final code in [languageCode, 'ru', 'en', 'kk', '']) {
      final v = values[code];
      if (v != null) return v;
    }
    return values.isEmpty ? '' : values.values.first;
  }

  @override
  bool operator ==(Object other) =>
      other is LocalizedText && mapEquals(other.values, values);

  @override
  int get hashCode => Object.hashAllUnordered(
    values.entries.map((e) => Object.hash(e.key, e.value)),
  );

  @override
  String toString() => 'LocalizedText($values)';
}

/// Where a tournament is in its life (`tournament_status`).
enum TournamentStatus {
  draft,
  entriesOpen,
  running,
  closed,
  archived;

  static TournamentStatus parse(Object? raw) => switch (raw) {
    'entries_open' => entriesOpen,
    'running' => running,
    'closed' => closed,
    'archived' => archived,
    _ => draft,
  };
}

/// A public tournament (`public_tournament`).
@immutable
final class TournamentSummary {
  const TournamentSummary({
    required this.id,
    required this.slug,
    required this.name,
    required this.startsOn,
    required this.endsOn,
    required this.status,
    this.venue,
  });

  factory TournamentSummary.fromJson(Map<String, Object?> j) =>
      TournamentSummary(
        id: j['id']! as String,
        slug: j['slug']! as String,
        name: LocalizedText.fromJson(j['name']),
        startsOn: DateTime.parse(j['starts_on']! as String),
        endsOn: DateTime.parse(j['ends_on']! as String),
        venue: j['venue'] as String?,
        status: TournamentStatus.parse(j['status']),
      );

  final String id;
  final String slug;
  final LocalizedText name;

  /// Local calendar days (no time).
  final DateTime startsOn;
  final DateTime endsOn;
  final String? venue;
  final TournamentStatus status;

  /// Results may still change: the tournament is under way.
  bool get isLive => status == TournamentStatus.running;

  @override
  bool operator ==(Object other) =>
      other is TournamentSummary &&
      other.id == id &&
      other.slug == slug &&
      other.name == name &&
      other.startsOn == startsOn &&
      other.endsOn == endsOn &&
      other.venue == venue &&
      other.status == status;

  @override
  int get hashCode =>
      Object.hash(id, slug, name, startsOn, endsOn, venue, status);
}

/// A programme: one discipline in one category (`tournament_programs`).
@immutable
final class Program {
  const Program({
    required this.competitionId,
    required this.disciplineKey,
    required this.disciplineName,
    required this.categoryKey,
    required this.categoryName,
    this.isTeam = false,
    this.sex,
    this.ageClass,
    this.distance,
  });

  factory Program.fromJson(Map<String, Object?> j) => Program(
    competitionId: j['competition_id']! as String,
    isTeam: j['kind'] == 'team',
    disciplineKey: j['discipline_key']! as String,
    disciplineName: LocalizedText.fromJson(j['discipline_name']),
    categoryKey: j['category_key']! as String,
    categoryName: LocalizedText.fromJson(j['category_name']),
    sex: j['sex'] as String?,
    ageClass: j['age_class'] as String?,
    distance: j['distance'] as String?,
  );

  final String competitionId;
  final bool isTeam;
  final String disciplineKey;
  final LocalizedText disciplineName;
  final String categoryKey;
  final LocalizedText categoryName;
  final String? sex;
  final String? ageClass;

  /// Descriptive distance of the discipline (e.g. "30 m"); not scored.
  final String? distance;

  /// "Puta · Men" in [languageCode].
  String label(String languageCode) => [
    disciplineName.resolve(languageCode),
    categoryName.resolve(languageCode),
  ].where((s) => s.isNotEmpty).join(' · ');
}

enum StageKind {
  qualification,
  elimination,
  aggregate,

  /// A league's round robin (`round_robin`).
  league;

  static StageKind parse(Object? raw) => switch (raw) {
    'elimination' => elimination,
    'aggregate' => aggregate,
    'round_robin' => league,
    _ => qualification,
  };
}

/// A stage of a programme (`public_stage`).
@immutable
final class StageInfo {
  const StageInfo({
    required this.id,
    required this.competitionId,
    required this.kind,
    required this.seq,
    required this.lifecycle,
    this.startedAt,
  });

  factory StageInfo.fromJson(Map<String, Object?> j) => StageInfo(
    id: j['id']! as String,
    competitionId: j['competition_id']! as String,
    kind: StageKind.parse(j['kind']),
    seq: (j['seq']! as num).toInt(),
    lifecycle: (j['lifecycle'] as String?) ?? 'open',
    startedAt: j['started_at'] == null
        ? null
        : DateTime.parse(j['started_at']! as String),
  );

  final String id;
  final String competitionId;
  final StageKind kind;
  final int seq;

  /// open, validated, certified or published.
  final String lifecycle;
  final DateTime? startedAt;

  bool get isStarted => startedAt != null;

  /// Results of the stage are signed off (no longer provisional).
  bool get isFinal => lifecycle == 'certified' || lifecycle == 'published';
}

/// How an entry's name is shown (`entry_display`): the name when the
/// person agreed to publication, else only the bib.
@immutable
final class EntryDisplay {
  const EntryDisplay({
    this.familyName,
    this.givenName,
    this.latinName,
    this.teamName,
    this.bib,
  });

  factory EntryDisplay.fromJson(Object? json) {
    if (json is! Map) return const EntryDisplay();
    if (json['placeholder'] == true) {
      return EntryDisplay(bib: json['bib'] as String?);
    }
    if (json.containsKey('family_name') || json.containsKey('given_name')) {
      return EntryDisplay(
        familyName: json['family_name'] as String?,
        givenName: json['given_name'] as String?,
        latinName: json['latin_name'] as String?,
      );
    }
    // A team: entry.name is a language map.
    return EntryDisplay(teamName: LocalizedText.fromJson(json));
  }

  final String? familyName;
  final String? givenName;
  final String? latinName;
  final LocalizedText? teamName;

  /// Set when the name is hidden.
  final String? bib;

  bool get isHidden =>
      teamName == null &&
      (familyName ?? '').isEmpty &&
      (givenName ?? '').isEmpty &&
      (latinName ?? '').isEmpty;

  /// The name in [languageCode] (en prefers the Latin form); null when
  /// hidden.
  String? name(String languageCode) {
    final team = teamName;
    if (team != null) {
      final t = team.resolve(languageCode);
      return t.isEmpty ? null : t;
    }
    final latin = latinName?.trim() ?? '';
    final local = [
      familyName,
      givenName,
    ].whereType<String>().map((s) => s.trim()).where((s) => s.isNotEmpty);
    final localName = local.join(' ');
    if (languageCode == 'en' && latin.isNotEmpty) return latin;
    if (localName.isNotEmpty) return localName;
    return latin.isEmpty ? null : latin;
  }
}

enum EntryStatus {
  active,
  withdrawn,
  dns,
  dsq;

  static EntryStatus parse(Object? raw) => switch (raw) {
    'withdrawn' => withdrawn,
    'dns' => dns,
    'dsq' => dsq,
    _ => active,
  };
}

/// A prize the person won in a tournament's draw (`person_prizes`, T54).
@immutable
final class OwnPrize {
  const OwnPrize({
    required this.tournamentId,
    required this.prize,
    required this.drawnAt,
  });

  factory OwnPrize.fromJson(Map<String, Object?> j) => OwnPrize(
    tournamentId: j['tournament_id']! as String,
    prize: j['prize']! as String,
    drawnAt: DateTime.parse(j['drawn_at']! as String),
  );

  final String tournamentId;
  final String prize;
  final DateTime drawnAt;
}

/// A participant of a programme (`public_entry`).
@immutable
final class EntryInfo {
  const EntryInfo({
    required this.id,
    required this.competitionId,
    required this.display,
    this.bib,
    this.status = EntryStatus.active,
    this.delegationName = const LocalizedText({}),
    this.country,
  });

  factory EntryInfo.fromJson(Map<String, Object?> j) => EntryInfo(
    id: j['entry_id']! as String,
    competitionId: j['competition_id']! as String,
    bib: j['bib'] as String?,
    status: EntryStatus.parse(j['status']),
    delegationName: LocalizedText.fromJson(j['delegation_name']),
    country: j['country'] as String?,
    display: EntryDisplay.fromJson(j['display']),
  );

  final String id;
  final String competitionId;
  final String? bib;
  final EntryStatus status;

  /// The region or team the athlete represents.
  final LocalizedText delegationName;
  final String? country;
  final EntryDisplay display;
}

/// A row of a qualification table (`public_standing`).
@immutable
final class StandingRow {
  const StandingRow({
    required this.stageId,
    required this.entryId,
    this.rank,
    this.total,
    this.tieGroup,
    this.qualified = false,
    this.seed,
    this.tiebreak = const {},
  });

  factory StandingRow.fromJson(Map<String, Object?> j) => StandingRow(
    stageId: j['stage_id']! as String,
    entryId: j['entry_id']! as String,
    rank: (j['rank'] as num?)?.toInt(),
    total: (j['total'] as num?)?.toInt(),
    tieGroup: j['tie_group'] as String?,
    qualified: j['qualified'] == true,
    seed: (j['seed'] as num?)?.toInt(),
    tiebreak: {
      if (j['tiebreak'] case final Map<String, Object?> t)
        for (final MapEntry(:key, :value) in t.entries)
          if (value is num) key: value.toInt(),
    },
  );

  final String stageId;
  final String entryId;
  final int? rank;
  final int? total;

  /// Set when the entry shares its place with others (a tie not broken).
  final String? tieGroup;
  final bool qualified;

  /// Place in the bracket draw.
  final int? seed;

  /// League numbers behind the points (`sets`, `hits`, `wins`, `draws`,
  /// `losses`, `played`); empty outside a league.
  final Map<String, int> tiebreak;
}

/// Where a bracket match is: main draw or the bronze match.
enum BracketKind { main, third }

/// The state of a bracket match (`proj_match.status`).
enum MatchStatus {
  pending,
  inProgress,
  decided,
  voided;

  static MatchStatus parse(Object? raw) => switch (raw) {
    'in_progress' => inProgress,
    'decided' => decided,
    'void' => voided,
    _ => pending,
  };
}

/// How a decided match was won (`MatchResult.method` of the core).
enum MatchMethod {
  none,
  score,
  shootoff,
  measured,
  judged,
  bye,
  walkover,
  doubleWalkover,
  legacy;

  static MatchMethod parse(Object? raw) => switch (raw) {
    'score' => score,
    'shootoff' => shootoff,
    'measured' => measured,
    'judged' => judged,
    'bye' => bye,
    'walkover' => walkover,
    'double_walkover' => doubleWalkover,
    'legacy' => legacy,
    _ => none,
  };
}

/// A bracket match with its result (`public_bracket_match`).
@immutable
final class BracketMatch {
  const BracketMatch({
    required this.id,
    required this.stageId,
    required this.kind,
    required this.round,
    required this.position,
    this.entry1,
    this.entry2,
    this.status = MatchStatus.pending,
    this.winnerEntry,
    this.method = MatchMethod.none,
    this.rounds1 = const [],
    this.rounds2 = const [],
    this.total1,
    this.total2,
    this.liveRound,
    this.sets1,
    this.sets2,
    this.target,
  });

  factory BracketMatch.fromJson(Map<String, Object?> j) {
    final state = j['state'];
    final s = state is Map<String, Object?> ? state : const <String, Object?>{};
    List<int?> rounds(Object? raw) => raw is List
        ? [for (final v in raw) (v as num?)?.toInt()]
        : const <int?>[];
    final live = j['live'];
    return BracketMatch(
      id: j['match_id']! as String,
      stageId: j['stage_id']! as String,
      kind: j['kind'] == 'third' ? BracketKind.third : BracketKind.main,
      round: (j['round']! as num).toInt(),
      position: (j['position']! as num).toInt(),
      entry1: j['entry1'] as String?,
      entry2: j['entry2'] as String?,
      status: MatchStatus.parse(j['status'] ?? s['status']),
      winnerEntry: j['winner_entry'] as String?,
      method: MatchMethod.parse(s['method']),
      rounds1: rounds(s['rounds1'] ?? s['ends1']),
      rounds2: rounds(s['rounds2'] ?? s['ends2']),
      sets1: (s['sets1'] as num?)?.toInt(),
      sets2: (s['sets2'] as num?)?.toInt(),
      target: (s['target'] as num?)?.toInt(),
      total1: (s['total1'] as num?)?.toInt(),
      total2: (s['total2'] as num?)?.toInt(),
      liveRound: live is Map ? (live['round'] as num?)?.toInt() : null,
    );
  }

  final String id;
  final String stageId;
  final BracketKind kind;
  final int round;
  final int position;
  final String? entry1;
  final String? entry2;
  final MatchStatus status;
  final String? winnerEntry;
  final MatchMethod method;

  /// Per-round totals of each side (null — not shot yet).
  final List<int?> rounds1;
  final List<int?> rounds2;
  final int? total1;
  final int? total2;

  /// The round being shot now; null unless in progress.
  final int? liveRound;

  /// Ends won in a league match (null outside a league).
  final int? sets1;
  final int? sets2;

  /// The target of a league match.
  final int? target;

  bool involves(String entryId) => entry1 == entryId || entry2 == entryId;

  /// 1 or 2 for [entryId], null when not in this match.
  int? sideOf(String entryId) => entry1 == entryId
      ? 1
      : entry2 == entryId
      ? 2
      : null;
}

/// A final place in a programme (`public_final_ranking`).
@immutable
final class FinalPlace {
  const FinalPlace({
    required this.competitionId,
    required this.entryId,
    required this.place,
  });

  factory FinalPlace.fromJson(Map<String, Object?> j) => FinalPlace(
    competitionId: j['competition_id']! as String,
    entryId: j['entry_id']! as String,
    place: (j['place']! as num).toInt(),
  );

  final String competitionId;
  final String entryId;
  final int place;
}

/// One of the signed-in person's entries (`person_competition_entries`).
@immutable
final class OwnEntry {
  const OwnEntry({
    required this.tournamentId,
    required this.competitionId,
    required this.entryId,
  });

  factory OwnEntry.fromJson(Map<String, Object?> j) => OwnEntry(
    tournamentId: j['tournament_id']! as String,
    competitionId: j['competition_id']! as String,
    entryId: j['entry_id']! as String,
  );

  final String tournamentId;
  final String competitionId;
  final String entryId;

  @override
  bool operator ==(Object other) =>
      other is OwnEntry &&
      other.tournamentId == tournamentId &&
      other.competitionId == competitionId &&
      other.entryId == entryId;

  @override
  int get hashCode => Object.hash(tournamentId, competitionId, entryId);
}

/// What a trophy is: a medal (place 1–3 in a program) or the badge of a
/// major tournament.
enum TrophyKind { medal, major }

/// One trophy of a person (`person_trophies`, `public_person_trophies`):
/// a medal with its program and place, or a major tournament's badge.
@immutable
final class Trophy {
  const Trophy({
    required this.kind,
    required this.tournamentId,
    required this.tournamentSlug,
    required this.tournamentName,
    required this.startsOn,
    this.competitionId,
    this.disciplineName = const LocalizedText({}),
    this.categoryName = const LocalizedText({}),
    this.place,
  });

  factory Trophy.fromJson(Map<String, Object?> j) => Trophy(
    kind: j['kind'] == 'major' ? TrophyKind.major : TrophyKind.medal,
    tournamentId: j['tournament_id']! as String,
    tournamentSlug: j['tournament_slug']! as String,
    tournamentName: LocalizedText.fromJson(j['tournament_name']),
    startsOn: DateTime.parse(j['starts_on']! as String),
    competitionId: j['competition_id'] as String?,
    disciplineName: LocalizedText.fromJson(j['discipline_name']),
    categoryName: LocalizedText.fromJson(j['category_name']),
    place: (j['place'] as num?)?.toInt(),
  );

  final TrophyKind kind;
  final String tournamentId;
  final String tournamentSlug;
  final LocalizedText tournamentName;
  final DateTime startsOn;

  /// The program of a medal; null for a badge.
  final String? competitionId;
  final LocalizedText disciplineName;
  final LocalizedText categoryName;

  /// 1, 2 or 3 for a medal; null for a badge.
  final int? place;

  @override
  bool operator ==(Object other) =>
      other is Trophy &&
      other.kind == kind &&
      other.tournamentId == tournamentId &&
      other.competitionId == competitionId &&
      other.place == place;

  @override
  int get hashCode => Object.hash(kind, tournamentId, competitionId, place);
}

/// How a programme is shot (`program_formats`): ends and arrows of the
/// qualification and of a bracket match, and the value of the best arrow.
/// Any number may be unknown (null).
@immutable
final class ProgramFormat {
  const ProgramFormat({
    required this.competitionId,
    this.qualEnds,
    this.qualArrows,
    this.matchRounds,
    this.matchArrows,
    this.arrowMax,
  });

  factory ProgramFormat.fromJson(Map<String, Object?> j) => ProgramFormat(
    competitionId: j['competition_id']! as String,
    qualEnds: (j['qual_ends'] as num?)?.toInt(),
    qualArrows: (j['qual_arrows'] as num?)?.toInt(),
    matchRounds: (j['match_rounds'] as num?)?.toInt(),
    matchArrows: (j['match_arrows'] as num?)?.toInt(),
    arrowMax: (j['arrow_max'] as num?)?.toInt(),
  );

  final String competitionId;
  final int? qualEnds;
  final int? qualArrows;
  final int? matchRounds;
  final int? matchArrows;
  final int? arrowMax;

  /// The best possible qualification total; null when unknown.
  int? get qualMax => qualEnds == null || qualArrows == null || arrowMax == null
      ? null
      : qualEnds! * qualArrows! * arrowMax!;

  /// The best possible total of one bracket round; null when unknown.
  int? get roundMax =>
      matchArrows == null || arrowMax == null ? null : matchArrows! * arrowMax!;

  /// Arrows of one bracket round (for «N из M» texts).
  int? get roundArrows => matchArrows;

  @override
  bool operator ==(Object other) =>
      other is ProgramFormat &&
      other.competitionId == competitionId &&
      other.qualEnds == qualEnds &&
      other.qualArrows == qualArrows &&
      other.matchRounds == matchRounds &&
      other.matchArrows == matchArrows &&
      other.arrowMax == arrowMax;

  @override
  int get hashCode => Object.hash(
    competitionId,
    qualEnds,
    qualArrows,
    matchRounds,
    matchArrows,
    arrowMax,
  );
}

/// The past meetings of a match's two athletes (`match_preview.h2h`).
@immutable
final class HeadToHead {
  const HeadToHead({
    this.played = 0,
    this.won1 = 0,
    this.won2 = 0,
    this.lastTournamentSlug,
    this.lastTournamentName = const LocalizedText({}),
    this.lastStartsOn,
    this.lastWinnerSide,
  });

  factory HeadToHead.fromJson(Object? json) {
    if (json is! Map) return const HeadToHead();
    final last = json['last'];
    final l = last is Map ? last : const <String, Object?>{};
    return HeadToHead(
      played: (json['played'] as num?)?.toInt() ?? 0,
      won1: (json['won1'] as num?)?.toInt() ?? 0,
      won2: (json['won2'] as num?)?.toInt() ?? 0,
      lastTournamentSlug: l['tournament_slug'] as String?,
      lastTournamentName: LocalizedText.fromJson(l['tournament_name']),
      lastStartsOn: l['starts_on'] is String
          ? DateTime.parse(l['starts_on'] as String)
          : null,
      lastWinnerSide: (l['winner_side'] as num?)?.toInt(),
    );
  }

  final int played;
  final int won1;
  final int won2;
  final String? lastTournamentSlug;
  final LocalizedText lastTournamentName;
  final DateTime? lastStartsOn;

  /// 1 or 2; null when unknown.
  final int? lastWinnerSide;
}

/// What the server knows about a match's athletes beyond this tournament
/// (`match_preview`): their trophies and their past meetings. Empty for a
/// hidden name.
@immutable
final class MatchPreview {
  const MatchPreview({
    this.trophies1 = const [],
    this.trophies2 = const [],
    this.headToHead = const HeadToHead(),
  });

  factory MatchPreview.fromJson(Object? json) {
    if (json is! Map) return const MatchPreview();
    List<Trophy> trophies(Object? side) {
      final raw = side is Map ? side['trophies'] : null;
      return raw is List
          ? [
              for (final t in raw)
                if (t is Map) Trophy.fromJson(t.cast<String, Object?>()),
            ]
          : const [];
    }

    return MatchPreview(
      trophies1: trophies(json['side1']),
      trophies2: trophies(json['side2']),
      headToHead: HeadToHead.fromJson(json['h2h']),
    );
  }

  final List<Trophy> trophies1;
  final List<Trophy> trophies2;
  final HeadToHead headToHead;

  List<Trophy> trophiesOf(int side) => side == 1 ? trophies1 : trophies2;
}

/// Everything the tournament page shows, read in one go.
@immutable
final class TournamentData {
  TournamentData({
    required this.tournament,
    required List<Program> programs,
    required List<StageInfo> stages,
    required List<EntryInfo> entries,
    required List<StandingRow> standings,
    required List<BracketMatch> matches,
    required List<FinalPlace> finalPlaces,
    required this.loadedAt,
    List<ProgramFormat> formats = const [],
    Map<String, int> endsShot = const {},
  }) : formats = {for (final f in formats) f.competitionId: f},
       endsShot = Map.unmodifiable(endsShot),
       programs = List.unmodifiable(programs),
       stages = List.unmodifiable(stages),
       entries = {for (final e in entries) e.id: e},
       standings = List.unmodifiable(standings),
       matches = List.unmodifiable(matches),
       finalPlaces = List.unmodifiable(finalPlaces);

  final TournamentSummary tournament;
  final List<Program> programs;
  final List<StageInfo> stages;

  /// By entry id.
  final Map<String, EntryInfo> entries;
  final List<StandingRow> standings;
  final List<BracketMatch> matches;
  final List<FinalPlace> finalPlaces;

  /// When this snapshot was read (shown as «updated at»).
  final DateTime loadedAt;

  /// How each programme is shot, by competition id; a programme may have
  /// none (an older server, or no params).
  final Map<String, ProgramFormat> formats;

  /// Qualification ends with a score, by entry id (`qualification_progress`);
  /// empty on an older server.
  final Map<String, int> endsShot;

  List<StageInfo> stagesOf(String competitionId) => [
    for (final s in stages)
      if (s.competitionId == competitionId) s,
  ]..sort((a, b) => a.seq.compareTo(b.seq));

  StageInfo? stageOf(String competitionId, StageKind kind) {
    for (final s in stagesOf(competitionId)) {
      if (s.kind == kind) return s;
    }
    return null;
  }
}
