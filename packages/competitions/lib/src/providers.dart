import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'data/competitions_repository.dart';
import 'data/models.dart';

/// The app's [CompetitionsRepository]. Throws until the app overrides it
/// (`SupabaseCompetitionsRepository`, or
/// `UnconfiguredCompetitionsRepository` in a build without a server).
final competitionsRepositoryProvider = Provider<CompetitionsRepository>(
  (ref) => throw UnimplementedError(
    'competitionsRepositoryProvider is not set: override it in the '
    'ProviderScope.',
  ),
  name: 'competitionsRepositoryProvider',
);

/// Public tournaments, newest first.
final publicTournamentsProvider = FutureProvider<List<TournamentSummary>>(
  (ref) => ref.watch(competitionsRepositoryProvider).tournaments(),
  name: 'publicTournamentsProvider',
);

/// One tournament by slug; null — no public tournament with it.
final tournamentDataProvider = FutureProvider.family<TournamentData?, String>(
  (ref, slug) => ref.watch(competitionsRepositoryProvider).tournament(slug),
  name: 'tournamentDataProvider',
);
