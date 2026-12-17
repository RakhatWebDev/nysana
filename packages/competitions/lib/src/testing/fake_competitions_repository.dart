import '../data/competitions_repository.dart';
import '../data/models.dart';
import '../data/records.dart';

/// An in-memory [CompetitionsRepository]. Set [error] to make every read
/// fail with it; [reads] counts `tournament` reads (to check refreshes).
final class FakeCompetitionsRepository implements CompetitionsRepository {
  FakeCompetitionsRepository({
    List<TournamentData> tournaments = const [],
    this.own = const [],
    this.wards = const {},
    this.trophiesOf = const {},
    this.previews = const {},
    this.records = CountryRecords.empty,
    this.recordHolders = const {},
    this.titlesOf = const {},
    this.bestsOf = const {},
  }) : data = {for (final t in tournaments) t.tournament.slug: t};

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
  CompetitionsException? error;
  int reads = 0;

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
}
