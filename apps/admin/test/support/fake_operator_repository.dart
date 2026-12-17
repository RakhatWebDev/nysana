import 'package:nysana_admin/data/operator_repository.dart';
import 'package:nysana_admin/data/operator_types.dart';

/// An in-memory [OperatorRepository]: lists what it is given, records every
/// command in [calls], and answers commands with [commandResult].
final class FakeOperatorRepository implements OperatorRepository {
  FakeOperatorRepository({
    Map<RequestStatus, List<ProfileRequest>>? requests,
    this.people = const [],
    Map<String, PersonCard>? cards,
  }) : requestsByStatus = requests ?? {},
       cards = cards ?? {};

  final Map<RequestStatus, List<ProfileRequest>> requestsByStatus;
  List<PersonBrief> people;
  final Map<String, PersonCard> cards;
  final List<String> calls = [];
  OpResult<void> commandResult = const OpOk(null);
  OpError? readError;

  @override
  Future<OpResult<List<ProfileRequest>>> requests(
    RequestStatus status, {
    required String languageCode,
  }) async {
    calls.add('requests(${status.wire}, $languageCode)');
    if (readError case final e?) return OpFailed(e);
    return OpOk(requestsByStatus[status] ?? const []);
  }

  @override
  Future<OpResult<int>> pendingCount() async =>
      OpOk(requestsByStatus[RequestStatus.pending]?.length ?? 0);

  @override
  Future<OpResult<void>> approve(
    String requestId, {
    bool endManagers = true,
  }) async {
    calls.add('approve($requestId, endManagers: $endManagers)');
    return commandResult;
  }

  @override
  Future<OpResult<void>> reject(String requestId, {String? reason}) async {
    calls.add('reject($requestId, reason: $reason)');
    return commandResult;
  }

  @override
  Future<OpResult<List<PersonBrief>>> findPeople(
    String query, {
    required String languageCode,
  }) async {
    calls.add('findPeople($query)');
    return OpOk(people);
  }

  @override
  Future<OpResult<PersonCard>> person(
    String personId, {
    required String languageCode,
  }) async {
    final card = cards[personId];
    return card == null ? const OpFailed(OpError.unknownPerson) : OpOk(card);
  }

  @override
  Future<OpResult<void>> merge({
    required String fromId,
    required String intoId,
  }) async {
    calls.add('merge($fromId -> $intoId)');
    return commandResult;
  }

  @override
  Future<OpResult<void>> unmerge(String personId) async {
    calls.add('unmerge($personId)');
    return commandResult;
  }

  @override
  Future<OpResult<void>> setNameHidden(
    String personId, {
    required bool hidden,
    String? note,
  }) async {
    calls.add('setNameHidden($personId, hidden: $hidden, note: $note)');
    return commandResult;
  }

  /// What [tournaments] returns.
  List<OperatorTournament> tournamentList = const [];

  @override
  Future<OpResult<List<OperatorTournament>>> tournaments() async {
    calls.add('tournaments');
    return OpOk(tournamentList);
  }

  @override
  Future<OpResult<void>> setTournamentMajor(
    String tournamentId, {
    required bool major,
  }) async {
    calls.add('setTournamentMajor($tournamentId, major: $major)');
    return commandResult;
  }

  /// What [voteSettings] returns.
  Map<String, int?> votes = {};

  @override
  Future<OpResult<Map<String, int?>>> voteSettings() async => OpOk(votes);

  @override
  Future<OpResult<void>> setVoteFromRound(
    String tournamentId,
    int? fromEnd,
  ) async {
    calls.add('setVoteFromRound($tournamentId, $fromEnd)');
    if (commandResult is OpOk) votes = {...votes, tournamentId: fromEnd};
    return commandResult;
  }

  @override
  Future<OpResult<void>> anonymize(
    String personId, {
    required String reason,
    required String confirmNo,
  }) async {
    calls.add('anonymize($personId, reason: $reason, confirm: $confirmNo)');
    return commandResult;
  }
}
