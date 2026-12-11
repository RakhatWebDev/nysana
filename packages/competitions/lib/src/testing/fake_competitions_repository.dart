import '../data/competitions_repository.dart';
import '../data/models.dart';

/// An in-memory [CompetitionsRepository]. Set [error] to make every read
/// fail with it; [reads] counts `tournament` reads (to check refreshes).
final class FakeCompetitionsRepository implements CompetitionsRepository {
  FakeCompetitionsRepository({
    List<TournamentData> tournaments = const [],
    this.own = const [],
    this.wards = const {},
  }) : data = {for (final t in tournaments) t.tournament.slug: t};

  /// By slug; tests may replace an entry between reads.
  final Map<String, TournamentData> data;

  /// What [ownEntries] returns.
  List<OwnEntry> own;

  /// What [ownEntries] returns for a managed profile, by its person id
  /// (none listed: no entries).
  Map<String, List<OwnEntry>> wards;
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
}
