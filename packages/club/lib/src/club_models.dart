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
  });

  factory ClubSummary.fromJson(Map<String, Object?> j) => ClubSummary(
    id: j['club_id']! as String,
    name: j['name']! as String,
    city: j['city']! as String,
    logoUrl: j['logo_url'] as String?,
    joinCode: j['join_code'] as String?,
    roles: _roles(j['roles']),
    status: MemberStatus.fromWire(j['status']! as String),
  );

  final String id;
  final String name;
  final String city;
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
