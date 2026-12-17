import '../data/competitions_repository.dart';
import '../data/models.dart';
import '../data/records.dart';
import '../data/votes.dart';

/// An in-memory [CompetitionsRepository]. Set [error] to make every read
/// fail with it; [reads] counts `tournament` reads (to check refreshes).
final class FakeCompetitionsRepository implements CompetitionsRepository {
  FakeCompetitionsRepository({
    List<TournamentData> tournaments = const [],
    this.own = const [],
    this.wards = const {},
    this.trophiesOf = const {},
    this.prizesOf = const {},
    this.previews = const {},
    this.records = CountryRecords.empty,
    this.recordHolders = const {},
    this.titlesOf = const {},
    this.bestsOf = const {},
    this.beaten = const [],
    Map<String, MatchVotes>? votes,
    this.alias,
    this.predictors = const {},
  }) : votes = votes ?? {},
       data = {for (final t in tournaments) t.tournament.slug: t};

  /// By slug; tests may replace an entry between reads.
  final Map<String, TournamentData> data;

  /// What [ownEntries] returns.
  List<OwnEntry> own;

  /// What [ownEntries] returns for a managed profile, by its person id
  /// (none listed: no entries).
  Map<String, List<OwnEntry>> wards;

  /// What [trophies] and [publicTrophies] return: by person id, `''` for
  /// the signed-in person, `'#<number>'` for a public page.
  Map<String, List<Trophy>> trophiesOf;

  /// What [prizes] returns, by person id (`''` — the signed-in person).
  Map<String, List<OwnPrize>> prizesOf;

  /// What [matchPreview] returns, by match id (none: empty).
  Map<String, MatchPreview> previews;

  /// What [countryRecords] returns.
  CountryRecords records;

  /// What [tournamentRecordHolders] returns, by tournament id.
  Map<String, List<RecordHolderEntry>> recordHolders;

  /// What [recordTitles] and [publicRecordTitles] return, keyed like
  /// [trophiesOf].
  Map<String, List<RecordTitle>> titlesOf;

  /// What [officialBests] returns, by person id (`''` — signed-in person).
  Map<String, List<OfficialBest>> bestsOf;

  /// What [recordsBeaten] returns (filtered by the window).
  List<BeatenRecord> beaten;
  CompetitionsException? error;
  int reads = 0;

  /// Votes by match id (any tournament); [vote] changes them like the
  /// server: one vote of «me», refused when closed or without [alias].
  final Map<String, MatchVotes> votes;

  /// The signed-in person's pseudonym.
  String? alias;

  /// Pseudonyms someone else has ([setPredictorAlias] refuses them).
  Set<String> takenAliases = {};

  /// What [predictorTable] returns, by tournament id.
  Map<String, List<PredictorRow>> predictors;

  /// Makes [vote] and [setPredictorAlias] fail with it.
  VoteError? voteError;

  @override
  Future<List<TournamentSummary>> tournaments() async {
    if (error != null) throw error!;
    return [for (final t in data.values) t.tournament]
      ..sort((a, b) => b.startsOn.compareTo(a.startsOn));
  }

  @override
  Future<TournamentData?> tournament(String slug) async {
    reads++;
    if (error != null) throw error!;
    return data[slug];
  }

  @override
  Future<List<OwnEntry>> ownEntries({String? personId}) async {
    if (error != null) throw error!;
    if (personId == null) return own;
    return wards[personId] ?? const [];
  }

  @override
  Future<List<OwnPrize>> prizes({String? personId}) async {
    if (error != null) throw error!;
    return prizesOf[personId ?? ''] ?? const [];
  }

  @override
  Future<List<Trophy>> trophies({String? personId}) async {
    if (error != null) throw error!;
    return trophiesOf[personId ?? ''] ?? const [];
  }

  @override
  Future<List<Trophy>> publicTrophies(int nysanaNo) async {
    if (error != null) throw error!;
    return trophiesOf['#$nysanaNo'] ?? const [];
  }

  @override
  Future<MatchPreview> matchPreview(String matchId) async {
    if (error != null) throw error!;
    return previews[matchId] ?? const MatchPreview();
  }

  @override
  Future<CountryRecords> countryRecords() async {
    if (error != null) throw error!;
    return records;
  }

  @override
  Future<List<RecordHolderEntry>> tournamentRecordHolders(
    String tournamentId,
  ) async {
    if (error != null) throw error!;
    return recordHolders[tournamentId] ?? const [];
  }

  @override
  Future<List<RecordTitle>> recordTitles({String? personId}) async {
    if (error != null) throw error!;
    return titlesOf[personId ?? ''] ?? const [];
  }

  @override
  Future<List<RecordTitle>> publicRecordTitles(int nysanaNo) async {
    if (error != null) throw error!;
    return titlesOf['#$nysanaNo'] ?? const [];
  }

  @override
  Future<List<OfficialBest>> officialBests({String? personId}) async {
    if (error != null) throw error!;
    return bestsOf[personId ?? ''] ?? const [];
  }

  @override
  Future<List<BeatenRecord>> recordsBeaten(DateTime from, DateTime to) async {
    if (error != null) throw error!;
    return [
      for (final b in beaten)
        if (!b.beatenAt.isBefore(from) && b.beatenAt.isBefore(to)) b,
    ];
  }

  @override
  Future<Map<String, MatchVotes>> matchVotes(String tournamentId) async {
    if (error != null) throw error!;
    final ids = {
      for (final t in data.values)
        if (t.tournament.id == tournamentId)
          for (final m in t.matches) m.id,
    };
    return {
      for (final e in votes.entries)
        if (ids.contains(e.key)) e.key: e.value,
    };
  }

  @override
  Future<void> vote(String matchId, String? entryId) async {
    if (voteError != null) throw VoteException(voteError!);
    if (alias == null) throw const VoteException(VoteError.aliasRequired);
    final v = votes[matchId];
    if (v == null || !v.open) throw const VoteException(VoteError.closed);
    final match = [
      for (final t in data.values)
        for (final m in t.matches)
          if (m.id == matchId) m,
    ].first;
    int count(int side, String? entry) =>
        entry == (side == 1 ? match.entry1 : match.entry2) ? 1 : 0;
    votes[matchId] = MatchVotes(
      matchId: matchId,
      votes1: v.votes1 - count(1, v.myEntry) + count(1, entryId),
      votes2: v.votes2 - count(2, v.myEntry) + count(2, entryId),
      myEntry: entryId,
      open: v.open,
      points: v.points,
    );
  }

  @override
  Future<String?> myPredictorAlias() async => alias;

  @override
  Future<String> setPredictorAlias(String alias) async {
    if (voteError != null) throw VoteException(voteError!);
    final a = alias.trim();
    if (a.length < 2 || a.length > 24) {
      throw const VoteException(VoteError.aliasInvalid);
    }
    if (takenAliases.any((t) => t.toLowerCase() == a.toLowerCase())) {
      throw const VoteException(VoteError.aliasTaken);
    }
    return this.alias = a;
  }

  @override
  Future<List<PredictorRow>> predictorTable(String tournamentId) async {
    if (error != null) throw error!;
    return predictors[tournamentId] ?? const [];
  }
}
