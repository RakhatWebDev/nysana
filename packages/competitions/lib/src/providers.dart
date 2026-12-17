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

/// The entries in public tournaments of a profile the signed-in person
/// manages (a ward, `person_manager`, T09): `ownEntries` with the ward's
/// id; the server refuses anyone else's (`not_authorized`). Read afresh
/// each time a screen that shows them opens.
final wardEntriesProvider = FutureProvider.autoDispose
    .family<List<OwnEntry>, String>(
      (ref, personId) => ref
          .watch(competitionsRepositoryProvider)
          .ownEntries(personId: personId),
      name: 'wardEntriesProvider',
    );

/// Trophies of the signed-in person (`null`) or of a managed profile.
final trophiesProvider = FutureProvider.autoDispose
    .family<List<Trophy>, String?>(
      (ref, personId) => ref
          .watch(competitionsRepositoryProvider)
          .trophies(personId: personId),
      name: 'trophiesProvider',
    );

/// Trophies on the public page of a Nysana ID number.
final publicTrophiesProvider = FutureProvider.autoDispose
    .family<List<Trophy>, int>(
      (ref, nysanaNo) =>
          ref.watch(competitionsRepositoryProvider).publicTrophies(nysanaNo),
      name: 'publicTrophiesProvider',
    );

/// Trophies and past meetings of a bracket match's athletes (the match
/// card).
final matchPreviewProvider = FutureProvider.autoDispose
    .family<MatchPreview, String>(
      (ref, matchId) =>
          ref.watch(competitionsRepositoryProvider).matchPreview(matchId),
      name: 'matchPreviewProvider',
    );
