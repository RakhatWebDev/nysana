/// A role in a club (`club_member.roles`).
enum ClubRole {
  head,
  leader,
  coach;

  static ClubRole? tryWire(String s) {
    for (final r in values) {
      if (r.name == s) return r;
    }
    return null;
  }
}

/// A membership state (`club_member.status`).
enum MemberStatus {
  pending,
  active,
  left,
  removed;

  static MemberStatus fromWire(String s) =>
      values.firstWhere((v) => v.name == s, orElse: () => removed);
}

Set<ClubRole> _roles(Object? raw) => {
  for (final r in (raw as List<Object?>? ?? const []))
    ?ClubRole.tryWire(r! as String),
};

/// A club the signed-in person belongs to or asked to join (`my_clubs`).
final class ClubSummary {
  const ClubSummary({
    required this.id,
    required this.name,
    required this.city,
    required this.roles,
    required this.status,
    this.logoUrl,
    this.joinCode,
    this.region,
  });

  factory ClubSummary.fromJson(Map<String, Object?> j) => ClubSummary(
    id: j['club_id']! as String,
    name: j['name']! as String,
    city: j['city']! as String,
    logoUrl: j['logo_url'] as String?,
    joinCode: j['join_code'] as String?,
    roles: _roles(j['roles']),
    status: MemberStatus.fromWire(j['status']! as String),
    region: j['region'] as String?,
  );

  final String id;
  final String name;
  final String city;

  /// Region code (`kzRegions`); `null` — not set yet.
  final String? region;
  final String? logoUrl;

  /// Only the head and leaders get it (to invite people).
  final String? joinCode;
  final Set<ClubRole> roles;
  final MemberStatus status;

  bool get isHead => roles.contains(ClubRole.head);

  /// Can run club competitions.
  bool get canLead =>
      status == MemberStatus.active &&
      (roles.contains(ClubRole.head) || roles.contains(ClubRole.leader));
}

/// A person in a club roster (`club_roster`).
final class ClubMember {
  const ClubMember({
    required this.userId,
    required this.nysanaNo,
    required this.displayName,
    required this.nameHidden,
    required this.roles,
    required this.status,
  });

  factory ClubMember.fromJson(Map<String, Object?> j) => ClubMember(
    userId: j['user_id']! as String,
    nysanaNo: j['nysana_no']! as String,
    displayName: j['display_name'] as String?,
    nameHidden: j['name_hidden'] == true,
    roles: _roles(j['roles']),
    status: MemberStatus.fromWire(j['status']! as String),
  );

  Map<String, Object?> toJson() => {
    'user_id': userId,
    'nysana_no': nysanaNo,
    'display_name': displayName,
    'name_hidden': nameHidden,
    'roles': [for (final r in roles) r.name],
    'status': status.name,
  };

  final String userId;
  final String nysanaNo;

  /// `null` when the name is hidden ([nameHidden]); show the number then.
  final String? displayName;
  final bool nameHidden;
  final Set<ClubRole> roles;
  final MemberStatus status;

  /// The name to show: the display name, or the Nysana number if hidden.
  String get label => displayName ?? nysanaNo;
}

/// A finished club competition in the club's list (`club_competitions`).
final class ClubCompetitionSummary {
  const ClubCompetitionSummary({
    required this.compId,
    required this.startedAt,
    required this.entrants,
    this.finishedAt,
    this.disciplineKey,
    this.disciplineLabel,
    this.distanceM,
    this.winner,
  });

  factory ClubCompetitionSummary.fromJson(Map<String, Object?> j) =>
      ClubCompetitionSummary(
        compId: j['comp_id']! as String,
        startedAt: DateTime.parse(j['started_at']! as String),
        finishedAt: switch (j['finished_at']) {
          final String s => DateTime.parse(s),
          _ => null,
        },
        disciplineKey: j['discipline_key'] as String?,
        disciplineLabel: j['discipline_label'] as String?,
        distanceM: (j['distance_m'] as num?)?.toDouble(),
        entrants: (j['entrants'] as num?)?.toInt() ?? 0,
        winner: j['winner'] as String?,
      );

  final String compId;
  final DateTime startedAt;
  final DateTime? finishedAt;
  final String? disciplineKey;
  final String? disciplineLabel;
  final double? distanceM;
  final int entrants;
  final String? winner;
}

/// One archer of a finished competition: the qualification total and seed.
final class ClubCompetitionEntry {
  const ClubCompetitionEntry({
    required this.entryId,
    required this.name,
    required this.guest,
    required this.total,
    this.seed,
  });

  final String entryId;
  final String name;
  final bool guest;
  final int total;
  final int? seed;
}

/// A bracket match of a finished competition.
final class ClubCompetitionMatch {
  const ClubCompetitionMatch({
    required this.round,
    required this.slot,
    required this.sumA,
    required this.sumB,
    this.entryA,
    this.entryB,
    this.shootoffWinner,
  });

  final int round;
  final int slot;
  final String? entryA;
  final String? entryB;
  final int sumA;
  final int sumB;
  final String? shootoffWinner;
}

/// A finished competition for the club page (`club_competition`).
final class ClubCompetition {
  const ClubCompetition({
    required this.compId,
    required this.startedAt,
    required this.bracketSize,
    required this.entries,
    required this.matches,
    required this.places,
    this.disciplineKey,
    this.disciplineLabel,
    this.distanceM,
    this.ladder = false,
  });

  factory ClubCompetition.fromJson(Map<String, Object?> j) {
    int i(Object? v) => (v as num?)?.toInt() ?? 0;
    List<Map<String, Object?>> rows(Object? v) => [
      for (final r in (v as List?) ?? const []) (r as Map).cast(),
    ];
    return ClubCompetition(
      compId: j['comp_id']! as String,
      startedAt: DateTime.parse(j['started_at']! as String),
      disciplineKey: j['discipline_key'] as String?,
      disciplineLabel: j['discipline_label'] as String?,
      distanceM: (j['distance_m'] as num?)?.toDouble(),
      bracketSize: i(j['bracket_size']),
      ladder: j['final_format'] == 'ladder',
      entries: [
        for (final r in rows(j['entries']))
          ClubCompetitionEntry(
            entryId: r['entry_id']! as String,
            name: r['name'] as String? ?? '',
            guest: r['guest'] == true,
            total: i(r['total']),
            seed: (r['seed'] as num?)?.toInt(),
          ),
      ],
      matches: [
        for (final r in rows(j['matches']))
          ClubCompetitionMatch(
            round: i(r['round']),
            slot: i(r['slot']),
            entryA: r['entry_a'] as String?,
            entryB: r['entry_b'] as String?,
            sumA: i(r['sum_a']),
            sumB: i(r['sum_b']),
            shootoffWinner: r['shootoff_winner'] as String?,
          ),
      ],
      places: [
        for (final r in rows(j['places']))
          (entryId: r['entry_id']! as String, place: i(r['place'])),
      ],
    );
  }

  final String compId;
  final DateTime startedAt;
  final String? disciplineKey;
  final String? disciplineLabel;
  final double? distanceM;
  final int bracketSize;

  /// Финал лесенкой: матч — ступень (`round`), [bracketSize] — мест в ней.
  final bool ladder;
  final List<ClubCompetitionEntry> entries;
  final List<ClubCompetitionMatch> matches;
  final List<({String entryId, int place})> places;

  ClubCompetitionEntry? entry(String? id) {
    for (final e in entries) {
      if (e.entryId == id) return e;
    }
    return null;
  }
}
