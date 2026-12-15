import 'package:nysana_admin/data/operator_repository.dart';
import 'package:nysana_admin/data/setup_repository.dart';
import 'package:nysana_admin/data/setup_types.dart';

/// An in-memory constructor with the server's rules that the screens show:
/// places, swaps, a judge's targets, a started programme.
class FakeSetupRepository implements SetupRepository {
  FakeSetupRepository({
    this.orgs = const [
      SetupOrganization(id: 'org1', names: {'ru': 'Алтын Орда'}),
    ],
    TournamentSetup? initial,
    this.listResult = const ListImportResult(
      added: 5,
      existing: 1,
      wrongSex: 2,
      noSex: 3,
    ),
    this.listPeople = 5,
  }) {
    if (initial != null) {
      _t = initial.tournament;
      _programs.addAll(initial.programs);
      _staff.addAll(initial.staff);
    }
  }

  final List<SetupOrganization> orgs;
  final ListImportResult listResult;

  /// How many people «from a list» adds.
  final int listPeople;
  final calls = <String>[];

  SetupTournament? _t;
  final _programs = <SetupProgram>[];
  final _staff = <SetupStaff>[];
  var _seq = 0;

  String _id(String p) => '$p${++_seq}';

  int _index(String competitionId) =>
      _programs.indexWhere((p) => p.competitionId == competitionId);

  SetupProgram _with(SetupProgram p, List<SetupEntry> entries) => SetupProgram(
    competitionId: p.competitionId,
    presetKey: p.presetKey,
    presetNames: p.presetNames,
    category: p.category,
    started: p.started,
    entries: entries,
  );

  SetupEntry _placed(SetupEntry e, int? target, String? position) => SetupEntry(
    entryId: e.entryId,
    personId: e.personId,
    nysanaNo: e.nysanaNo,
    name: e.name,
    country: e.country,
    target: target,
    position: position,
  );

  @override
  Future<OpResult<List<SetupOrganization>>> organizations() async => OpOk(orgs);

  @override
  Future<OpResult<String>> createTournament({
    required String orgId,
    required String slug,
    required Map<String, String> name,
    required DateTime startsOn,
    required DateTime endsOn,
    required String venue,
    String timezone = 'Asia/Almaty',
  }) async {
    calls.add('createTournament($slug)');
    if (endsOn.isBefore(startsOn)) return const OpFailed(OpError.badDates);
    _t = SetupTournament(
      id: 't1',
      slug: slug,
      names: name,
      startsOn: startsOn,
      endsOn: endsOn,
      venue: venue,
      timezone: timezone,
      visibility: 'private',
      status: 'draft',
    );
    return const OpOk('t1');
  }

  @override
  Future<OpResult<TournamentSetup>> setup(
    String tournamentId, {
    required String languageCode,
  }) async {
    final t = _t;
    if (t == null || t.id != tournamentId) {
      return const OpFailed(OpError.unknownTournament);
    }
    return OpOk(
      TournamentSetup(
        tournament: t,
        programs: List.of(_programs),
        staff: List.of(_staff),
      ),
    );
  }

  @override
  Future<OpResult<String>> addProgram(
    String tournamentId,
    String presetKey,
    SetupCategory category,
  ) async {
    calls.add('addProgram($presetKey, ${category.name})');
    if (_programs.any(
      (p) => p.presetKey == presetKey && p.category == category,
    )) {
      return const OpFailed(OpError.programExists);
    }
    final id = _id('c');
    _programs.add(
      SetupProgram(
        competitionId: id,
        presetKey: presetKey,
        presetNames: {'ru': presetKey == 'puta' ? 'Пута' : presetKey},
        category: category,
        started: false,
        entries: const [],
      ),
    );
    return OpOk(id);
  }

  @override
  Future<OpResult<void>> removeProgram(String competitionId) async {
    _programs.removeAt(_index(competitionId));
    return const OpOk(null);
  }

  @override
  Future<OpResult<String>> addEntry(
    String competitionId,
    String personId,
  ) async {
    calls.add('addEntry($competitionId, $personId)');
    final i = _index(competitionId);
    final p = _programs[i];
    if (p.entries.any((e) => e.personId == personId)) {
      return const OpFailed(OpError.entryExists);
    }
    final id = _id('e');
    _programs[i] = _with(p, [
      ...p.entries,
      SetupEntry(
        entryId: id,
        personId: personId,
        nysanaNo: 10000 + _seq,
        name: 'Лучник $personId',
        country: 'KZ',
        target: null,
        position: null,
      ),
    ]);
    return OpOk(id);
  }

  @override
  Future<OpResult<ListImportResult>> addFromList(
    String competitionId,
    String listId,
  ) async {
    calls.add('addFromList($competitionId, $listId)');
    for (var n = 1; n <= listPeople; n++) {
      await addEntry(competitionId, 'p$n');
    }
    return OpOk(listResult);
  }

  @override
  Future<OpResult<void>> removeEntry(String entryId) async {
    for (var i = 0; i < _programs.length; i++) {
      final p = _programs[i];
      _programs[i] = _with(p, [
        for (final e in p.entries)
          if (e.entryId != entryId) e,
      ]);
    }
    return const OpOk(null);
  }

  @override
  Future<OpResult<int>> placeInOrder(
    String competitionId, {
    int perTarget = 4,
  }) async {
    calls.add('placeInOrder($competitionId, $perTarget)');
    final i = _index(competitionId);
    final p = _programs[i];
    if (p.started) return const OpFailed(OpError.alreadyStarted);
    final placed = [
      for (var n = 0; n < p.entries.length; n++)
        _placed(p.entries[n], n ~/ perTarget + 1, 'ABCD'[n % perTarget]),
    ];
    _programs[i] = _with(p, placed);
    return OpOk((p.entries.length + perTarget - 1) ~/ perTarget);
  }

  @override
  Future<OpResult<void>> setPlace(
    String entryId,
    int target,
    String position,
  ) async {
    calls.add('setPlace($entryId, $target$position)');
    if (target < 1) return const OpFailed(OpError.badTargets);
    for (var i = 0; i < _programs.length; i++) {
      final p = _programs[i];
      final me = p.entries.where((e) => e.entryId == entryId).firstOrNull;
      if (me == null) continue;
      _programs[i] = _with(p, [
        for (final e in p.entries)
          if (e.entryId == entryId)
            _placed(e, target, position)
          else if (e.target == target && e.position == position)
            _placed(e, me.target, me.position)
          else
            e,
      ]);
    }
    return const OpOk(null);
  }

  @override
  Future<OpResult<String>> assignStaff(
    String tournamentId,
    String personId,
    String role, {
    String? competitionId,
    List<int>? targets,
  }) async {
    calls.add('assignStaff($personId, $role, $targets)');
    if (role == 'judge') {
      if (competitionId == null || targets == null || targets.isEmpty) {
        return const OpFailed(OpError.judgeScopeRequired);
      }
      final p = _programs[_index(competitionId)];
      if (targets.any((t) => t < 1 || t > p.targetCount)) {
        return const OpFailed(OpError.badTargets);
      }
    }
    final id = _id('s');
    _staff.add(
      SetupStaff(
        assignmentId: id,
        personId: personId,
        nysanaNo: 10500,
        name: 'Судья $personId',
        role: role,
        competitionId: competitionId,
        targets: targets ?? const [],
      ),
    );
    return OpOk(id);
  }

  @override
  Future<OpResult<void>> revokeStaff(String assignmentId) async {
    _staff.removeWhere((s) => s.assignmentId == assignmentId);
    return const OpOk(null);
  }
}
