import 'models.dart';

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
}
