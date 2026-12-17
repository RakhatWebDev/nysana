import 'models.dart';
import 'records.dart';
import 'votes.dart';

/// Why a read of the Competitions section failed.
enum CompetitionsError {
  /// The server could not be reached.
  network,

  /// This build is not connected to a server.
  unconfigured,

  /// Anything else (the error is logged).
  unknown,
}

/// A failed read; [error] says which kind.
final class CompetitionsException implements Exception {
  const CompetitionsException(this.error, [this.cause]);

  final CompetitionsError error;
  final Object? cause;

  @override
  String toString() => 'CompetitionsException($error, $cause)';
}

/// Reads public tournaments and the signed-in person's entries. Only the
/// public snapshots are read: what a guest sees, the athlete sees too, plus
/// which entries are theirs.
abstract interface class CompetitionsRepository {
  /// Public tournaments, newest first.
  Future<List<TournamentSummary>> tournaments();

  /// The whole tournament by its [slug]; null when there is no public
  /// tournament with that slug.
  Future<TournamentData?> tournament(String slug);

  /// The signed-in person's own entries in public tournaments, or those of
  /// a profile they manage ([personId]). Empty for a guest.
  Future<List<OwnEntry>> ownEntries({String? personId});

  /// Medals (places 1–3) and major-tournament badges of the signed-in
  /// person, or of a profile they manage ([personId]), newest first.
  /// Empty for a guest.
  Future<List<Trophy>> trophies({String? personId});

  /// The same for the public page of Nysana ID [nysanaNo]; empty unless
  /// that page is open.
  Future<List<Trophy>> publicTrophies(int nysanaNo);

  /// Trophies and past meetings of the two athletes of bracket match
  /// [matchId] (the match card); empty for hidden names.
  Future<MatchPreview> matchPreview(String matchId);

  /// Country records: every category, and the records that exist (from
  /// the qualification of major tournaments). Open to a guest.
  Future<CountryRecords> countryRecords();

  /// Entries of tournament [tournamentId] whose person holds a country
  /// record now (the badge in its tables). Open to a guest.
  Future<List<RecordHolderEntry>> tournamentRecordHolders(String tournamentId);

  /// Country records the signed-in person, or a managed profile
  /// ([personId]), holds now. Empty for a guest.
  Future<List<RecordTitle>> recordTitles({String? personId});

  /// The same for the public page of [nysanaNo]; empty unless it is open.
  Future<List<RecordTitle>> publicRecordTitles(int nysanaNo);

  /// The best official qualification in each category of the signed-in
  /// person or of [personId]. Empty for a guest.
  Future<List<OfficialBest>> officialBests({String? personId});

  /// Country and club records the signed-in person held and someone else
  /// beat in [from]..[to] (at most about five weeks). Empty for a guest.
  Future<List<BeatenRecord>> recordsBeaten(DateTime from, DateTime to);

  /// Votes «Кто победит» of tournament [tournamentId], by match id: every
  /// match with votes or with voting open. Open to a guest.
  Future<Map<String, MatchVotes>> matchVotes(String tournamentId);

  /// Votes for [entryId] in bracket match [matchId]; null takes the vote
  /// back. Throws [VoteException].
  Future<void> vote(String matchId, String? entryId);

  /// The signed-in person's pseudonym in predictors tables; null — none
  /// yet (or a guest).
  Future<String?> myPredictorAlias();

  /// Sets the pseudonym; returns it as stored. Throws [VoteException].
  Future<String> setPredictorAlias(String alias);

  /// The predictors table of tournament [tournamentId]. Open to a guest.
  Future<List<PredictorRow>> predictorTable(String tournamentId);

  /// Prizes the signed-in person, or a managed profile ([personId]), won
  /// in tournament draws (handed ones only). Empty for a guest.
  Future<List<OwnPrize>> prizes({String? personId});
}

/// A build without a server: nothing to show, never an error on the list.
final class UnconfiguredCompetitionsRepository
    implements CompetitionsRepository {
  const UnconfiguredCompetitionsRepository();

  @override
  Future<List<TournamentSummary>> tournaments() async => const [];

  @override
  Future<TournamentData?> tournament(String slug) async => null;

  @override
  Future<List<OwnEntry>> ownEntries({String? personId}) async => const [];

  @override
  Future<List<OwnPrize>> prizes({String? personId}) async => const [];

  @override
  Future<List<Trophy>> trophies({String? personId}) async => const [];

  @override
  Future<List<Trophy>> publicTrophies(int nysanaNo) async => const [];

  @override
  Future<MatchPreview> matchPreview(String matchId) async =>
      const MatchPreview();

  @override
  Future<CountryRecords> countryRecords() async => CountryRecords.empty;

  @override
  Future<List<RecordHolderEntry>> tournamentRecordHolders(
    String tournamentId,
  ) async => const [];

  @override
  Future<List<RecordTitle>> recordTitles({String? personId}) async => const [];

  @override
  Future<List<RecordTitle>> publicRecordTitles(int nysanaNo) async => const [];

  @override
  Future<List<OfficialBest>> officialBests({String? personId}) async =>
      const [];

  @override
  Future<List<BeatenRecord>> recordsBeaten(DateTime from, DateTime to) async =>
      const [];

  @override
  Future<Map<String, MatchVotes>> matchVotes(String tournamentId) async =>
      const {};

  @override
  Future<void> vote(String matchId, String? entryId) async =>
      throw const VoteException(VoteError.failed);

  @override
  Future<String?> myPredictorAlias() async => null;

  @override
  Future<String> setPredictorAlias(String alias) async =>
      throw const VoteException(VoteError.failed);

  @override
  Future<List<PredictorRow>> predictorTable(String tournamentId) async =>
      const [];
}
