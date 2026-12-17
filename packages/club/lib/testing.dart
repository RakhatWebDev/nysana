/// An in-memory [ClubRepository] for widget tests.
library;

import 'package:nysana_club/nysana_club.dart';

/// One signed-in person ([me]) and the clubs of a pretend server. Set
/// [offline] to make every call fail with [ClubError.network].
final class FakeClubRepository implements ClubRepository {
  FakeClubRepository({this.me = 'u1', this.meName = 'Я', this.hasId = true});

  final String me;
  final String meName;
  bool hasId;
  bool offline = false;

  /// Calls, in order: `create(Жебе)`, `join(ABC234)`, …
  final List<String> calls = [];

  final Map<String, _Club> _clubs = {};
  var _next = 0;

  /// Adds a club with [members] (user id → (name, roles, status)) and
  /// returns its id.
  String seed({
    required String name,
    String city = 'Алматы',
    String code = 'ABC234',
    Map<String, (String, Set<ClubRole>, MemberStatus)> members = const {},
  }) {
    final id = 'club${_next++}';
    _clubs[id] = _Club(id, name, city, code)
      ..members.addAll({
        for (final e in members.entries)
          e.key: _Member(e.key, e.value.$1, e.value.$2, e.value.$3),
      });
    return id;
  }

  void _guard() {
    if (offline) throw ClubError.network;
  }

  _Club _club(String id) => _clubs[id] ?? (throw ClubError.notFound);

  void _requireHead(_Club c) {
    if (c.members[me]?.roles.contains(ClubRole.head) != true) {
      throw ClubError.notHead;
    }
  }

  @override
  Future<String> create(String name, String city) async {
    _guard();
    calls.add('create($name)');
    if (!hasId) throw ClubError.noPerson;
    return seed(
      name: name,
      city: city,
      code: 'NEW${_next}AA'.substring(0, 6),
      members: {
        me: (meName, {ClubRole.head, ClubRole.leader}, MemberStatus.active),
      },
    );
  }

  @override
  Future<ClubPreview?> preview(String code) async {
    _guard();
    for (final c in _clubs.values) {
      if (c.code == code.toUpperCase()) {
        return (id: c.id, name: c.name, city: c.city);
      }
    }
    return null;
  }

  @override
  Future<void> join(String code) async {
    _guard();
    calls.add('join($code)');
    if (!hasId) throw ClubError.noPerson;
    final c = _clubs.values.where((c) => c.code == code.toUpperCase());
    if (c.isEmpty) throw ClubError.notFound;
    final m = c.first.members[me];
    if (m?.status == MemberStatus.removed) throw ClubError.removed;
    if (m == null || m.status == MemberStatus.left) {
      c.first.members[me] = _Member(me, meName, {}, MemberStatus.pending);
    }
  }

  @override
  Future<void> decide(
    String clubId,
    String userId, {
    required bool accept,
  }) async {
    _guard();
    calls.add('decide($userId, $accept)');
    final c = _club(clubId);
    _requireHead(c);
    c.members[userId]!.status = accept
        ? MemberStatus.active
        : MemberStatus.removed;
  }

  @override
  Future<void> setRoles(
    String clubId,
    String userId,
    Set<ClubRole> roles,
  ) async {
    _guard();
    calls.add('setRoles($userId, ${[for (final r in roles) r.name]..sort()})');
    final c = _club(clubId);
    _requireHead(c);
    if (roles.contains(ClubRole.head) && userId != me) {
      c.members[me]!.roles.remove(ClubRole.head);
    }
    c.members[userId]!.roles
      ..clear()
      ..addAll(roles);
  }

  @override
  Future<void> remove(String clubId, String userId) async {
    _guard();
    calls.add('remove($userId)');
    final c = _club(clubId);
    _requireHead(c);
    c.members[userId]!
      ..status = MemberStatus.removed
      ..roles.clear();
  }

  @override
  Future<void> leave(String clubId) async {
    _guard();
    calls.add('leave($clubId)');
    final c = _club(clubId);
    final m = c.members[me]!;
    if (m.roles.contains(ClubRole.head)) throw ClubError.headMustTransfer;
    m
      ..status = MemberStatus.left
      ..roles.clear();
  }

  @override
  Future<String> rotateCode(String clubId) async {
    _guard();
    final c = _club(clubId);
    _requireHead(c);
    return c.code = 'ROT${_next++}AA'.substring(0, 6);
  }

  @override
  Future<List<ClubSummary>> myClubs() async {
    _guard();
    return [
      for (final c in _clubs.values)
        if (c.members[me] case final m?
            when m.status == MemberStatus.active ||
                m.status == MemberStatus.pending)
          ClubSummary(
            id: c.id,
            name: c.name,
            city: c.city,
            joinCode:
                m.roles.contains(ClubRole.head) ||
                    m.roles.contains(ClubRole.leader)
                ? c.code
                : null,
            roles: {...m.roles},
            status: m.status,
          ),
    ];
  }

  @override
  Future<List<ClubMember>> roster(String clubId) async {
    _guard();
    final c = _club(clubId);
    final mine = c.members[me];
    if (mine?.status != MemberStatus.active) throw ClubError.notFound;
    final head = mine!.roles.contains(ClubRole.head);
    return [
      for (final m in c.members.values)
        if (m.status == MemberStatus.active ||
            (head && m.status == MemberStatus.pending))
          ClubMember(
            userId: m.id,
            nysanaNo: 'KZ-${10000 + m.id.hashCode % 9000}',
            displayName: m.name,
            nameHidden: false,
            roles: {...m.roles},
            status: m.status,
          ),
    ];
  }

  final _competitions = <String, List<ClubCompetition>>{};

  /// A finished competition of club [clubId] for [competitions] and
  /// [competition].
  void seedCompetition(String clubId, ClubCompetition c) =>
      (_competitions[clubId] ??= []).add(c);

  @override
  Future<List<ClubCompetitionSummary>> competitions(String clubId) async {
    _guard();
    final c = _club(clubId);
    if (c.members[me]?.status != MemberStatus.active) throw ClubError.notFound;
    return [
      for (final x
          in (_competitions[clubId] ?? const <ClubCompetition>[]).reversed)
        ClubCompetitionSummary(
          compId: x.compId,
          startedAt: x.startedAt,
          disciplineKey: x.disciplineKey,
          distanceM: x.distanceM,
          entrants: x.entries.length,
          winner: x
              .entry(x.places.where((p) => p.place == 1).firstOrNull?.entryId)
              ?.name,
        ),
    ];
  }

  @override
  Future<ClubCompetition> competition(String compId) async {
    _guard();
    for (final MapEntry(:key, :value) in _competitions.entries) {
      for (final c in value) {
        if (c.compId == compId &&
            _club(key).members[me]?.status == MemberStatus.active) {
          return c;
        }
      }
    }
    throw ClubError.notFound;
  }

  final _schedules = <String, List<ClubTraining>>{};

  void _requireLead(_Club c) {
    final r = c.members[me]?.roles ?? const {};
    if (c.members[me]?.status != MemberStatus.active ||
        !(r.contains(ClubRole.head) || r.contains(ClubRole.leader))) {
      throw ClubError.notLead;
    }
  }

  /// A schedule row of club [clubId] for [schedule] and [mySchedules].
  void seedSchedule(ClubTraining t) => (_schedules[t.clubId] ??= []).add(t);

  @override
  Future<List<ClubTraining>> schedule(String clubId) async {
    _guard();
    final c = _club(clubId);
    if (c.members[me]?.status != MemberStatus.active) throw ClubError.notFound;
    return [...?_schedules[clubId]];
  }

  @override
  Future<List<ClubTraining>> mySchedules() async {
    _guard();
    return [
      for (final MapEntry(:key, :value) in _schedules.entries)
        if (_clubs[key]?.members[me]?.status == MemberStatus.active)
          for (final t in value)
            ClubTraining(
              id: t.id,
              clubId: t.clubId,
              clubName: _clubs[key]!.name,
              weekdays: t.weekdays,
              hour: t.hour,
              minute: t.minute,
              place: t.place,
              note: t.note,
              skips: t.skips,
            ),
    ];
  }

  @override
  Future<String> saveSchedule(
    String clubId, {
    required Set<int> weekdays,
    required String time,
    String? id,
    String place = '',
    String note = '',
  }) async {
    _guard();
    calls.add(
      'saveSchedule(${id ?? 'new'}, ${[...weekdays.toList()..sort()]}, $time)',
    );
    final c = _club(clubId);
    _requireLead(c);
    if (weekdays.isEmpty) throw ClubError.invalid;
    final parts = time.split(':');
    final list = _schedules[clubId] ??= [];
    final old = list.indexWhere((t) => t.id == id);
    final row = ClubTraining(
      id: id ?? 'sch${_next++}',
      clubId: clubId,
      weekdays: weekdays,
      hour: int.parse(parts[0]),
      minute: int.parse(parts[1]),
      place: place.trim(),
      note: note.trim(),
      skips: old >= 0 ? list[old].skips : const {},
    );
    if (old >= 0) {
      list[old] = row;
    } else {
      if (id != null) throw ClubError.notFound;
      list.add(row);
    }
    return row.id;
  }

  @override
  Future<void> deleteSchedule(String clubId, String id) async {
    _guard();
    calls.add('deleteSchedule($id)');
    _requireLead(_club(clubId));
    _schedules[clubId]?.removeWhere((t) => t.id == id);
  }

  @override
  Future<void> skipDay(
    String clubId,
    String id,
    DateTime day, {
    required bool skip,
  }) async {
    _guard();
    calls.add('skipDay($id, ${day.month}-${day.day}, $skip)');
    _requireLead(_club(clubId));
    final list = _schedules[clubId] ?? (throw ClubError.notFound);
    final i = list.indexWhere((t) => t.id == id);
    if (i < 0) throw ClubError.notFound;
    final t = list[i];
    final d = dayOf(day);
    list[i] = ClubTraining(
      id: t.id,
      clubId: t.clubId,
      weekdays: t.weekdays,
      hour: t.hour,
      minute: t.minute,
      place: t.place,
      note: t.note,
      skips: skip ? {...t.skips, d} : ({...t.skips}..remove(d)),
    );
  }
}

final class _Club {
  _Club(this.id, this.name, this.city, this.code);
  final String id;
  final String name;
  final String city;
  String code;
  final Map<String, _Member> members = {};
}

final class _Member {
  _Member(this.id, this.name, Set<ClubRole> roles, this.status)
    : roles = {...roles};
  final String id;
  final String name;
  final Set<ClubRole> roles;
  MemberStatus status;
}
