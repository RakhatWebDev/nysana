import 'operator_repository.dart';
import 'operator_types.dart';

/// A build without server settings: nobody can sign in, so nothing here is
/// ever reached; every call fails as [OpError.notAuthorized].
final class UnconfiguredOperatorRepository implements OperatorRepository {
  const UnconfiguredOperatorRepository();

  static const _no = OpError.notAuthorized;

  @override
  Future<OpResult<List<ProfileRequest>>> requests(
    RequestStatus status, {
    required String languageCode,
  }) async => const OpFailed(_no);

  @override
  Future<OpResult<int>> pendingCount() async => const OpFailed(_no);

  @override
  Future<OpResult<void>> approve(
    String requestId, {
    bool endManagers = true,
  }) async => const OpFailed(_no);

  @override
  Future<OpResult<void>> reject(String requestId, {String? reason}) async =>
      const OpFailed(_no);

  @override
  Future<OpResult<List<PersonBrief>>> findPeople(
    String query, {
    required String languageCode,
  }) async => const OpFailed(_no);

  @override
  Future<OpResult<PersonCard>> person(
    String personId, {
    required String languageCode,
  }) async => const OpFailed(_no);

  @override
  Future<OpResult<void>> merge({
    required String fromId,
    required String intoId,
  }) async => const OpFailed(_no);

  @override
  Future<OpResult<void>> unmerge(String personId) async => const OpFailed(_no);

  @override
  Future<OpResult<void>> setNameHidden(
    String personId, {
    required bool hidden,
    String? note,
  }) async => const OpFailed(_no);

  @override
  Future<OpResult<List<OperatorTournament>>> tournaments() async =>
      const OpFailed(_no);

  @override
  Future<OpResult<void>> setTournamentMajor(
    String tournamentId, {
    required bool major,
  }) async => const OpFailed(_no);

  @override
  Future<OpResult<Map<String, int?>>> voteSettings() async =>
      const OpFailed(_no);

  @override
  Future<OpResult<void>> setVoteFromRound(
    String tournamentId,
    int? fromEnd,
  ) async => const OpFailed(_no);

  @override
  Future<OpResult<void>> anonymize(
    String personId, {
    required String reason,
    required String confirmNo,
  }) async => const OpFailed(_no);
}
