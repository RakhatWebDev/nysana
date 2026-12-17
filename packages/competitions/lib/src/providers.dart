import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'data/competitions_repository.dart';
import 'data/models.dart';
import 'data/records.dart';
import 'data/votes.dart';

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

/// Prizes from tournament draws of the signed-in person (`null`) or of a
/// managed profile.
final prizesProvider = FutureProvider.autoDispose
    .family<List<OwnPrize>, String?>(
      (ref, personId) =>
          ref.watch(competitionsRepositoryProvider).prizes(personId: personId),
      name: 'prizesProvider',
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

/// Country records (`/records`). Read afresh each time the screen opens.
final countryRecordsProvider = FutureProvider.autoDispose<CountryRecords>(
  (ref) => ref.watch(competitionsRepositoryProvider).countryRecords(),
  name: 'countryRecordsProvider',
);

/// Entries of a tournament (by id) whose person holds a country record:
/// the badge in its tables.
final tournamentRecordHoldersProvider = FutureProvider.autoDispose
    .family<List<RecordHolderEntry>, String>(
      (ref, tournamentId) => ref
          .watch(competitionsRepositoryProvider)
          .tournamentRecordHolders(tournamentId),
      name: 'tournamentRecordHoldersProvider',
    );

/// Country records held now by the signed-in person (`null`) or a managed
/// profile.
final recordTitlesProvider = FutureProvider.autoDispose
    .family<List<RecordTitle>, String?>(
      (ref, personId) => ref
          .watch(competitionsRepositoryProvider)
          .recordTitles(personId: personId),
      name: 'recordTitlesProvider',
    );

/// The same on the public page of a Nysana ID number.
final publicRecordTitlesProvider = FutureProvider.autoDispose
    .family<List<RecordTitle>, int>(
      (ref, nysanaNo) => ref
          .watch(competitionsRepositoryProvider)
          .publicRecordTitles(nysanaNo),
      name: 'publicRecordTitlesProvider',
    );

/// The signed-in person's best official qualification per category.
final officialBestsProvider = FutureProvider.autoDispose<List<OfficialBest>>(
  (ref) => ref.watch(competitionsRepositoryProvider).officialBests(),
  name: 'officialBestsProvider',
);

/// Votes «Кто победит» of a tournament (by id), by match id. A failed read
/// shows no voting; the page stays.
final matchVotesProvider = FutureProvider.autoDispose
    .family<Map<String, MatchVotes>, String>(
      (ref, tournamentId) =>
          ref.watch(competitionsRepositoryProvider).matchVotes(tournamentId),
      name: 'matchVotesProvider',
    );

/// The signed-in person's pseudonym in predictors tables.
final myPredictorAliasProvider = FutureProvider.autoDispose<String?>(
  (ref) => ref.watch(competitionsRepositoryProvider).myPredictorAlias(),
  name: 'myPredictorAliasProvider',
);

/// The predictors table of a tournament (by id).
final predictorTableProvider = FutureProvider.autoDispose
    .family<List<PredictorRow>, String>(
      (ref, tournamentId) => ref
          .watch(competitionsRepositoryProvider)
          .predictorTable(tournamentId),
      name: 'predictorTableProvider',
    );
