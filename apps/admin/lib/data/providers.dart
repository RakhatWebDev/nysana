// Riverpod reads of the operator API. Each returns the [OpResult] itself, so
// a failure is a value the screen shows with its own text (and Riverpod
// does not retry it on its own).

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../shared/preferences.dart';
import 'operator_repository.dart';
import 'operator_types.dart';
import 'pilot_repository.dart';
import 'participant_list_types.dart';
import 'console_repository.dart';
import 'console_types.dart';
import 'participant_lists_repository.dart';
import 'setup_repository.dart';
import 'setup_types.dart';

String _language(Ref ref) => ref.watch(appLocaleProvider).languageCode;

final requestsProvider = FutureProvider.autoDispose
    .family<OpResult<List<ProfileRequest>>, RequestStatus>(
      (ref, status) => ref
          .watch(operatorRepositoryProvider)
          .requests(status, languageCode: _language(ref)),
      name: 'requestsProvider',
    );

final pendingCountProvider = FutureProvider.autoDispose<int?>((ref) async {
  final result = await ref.watch(operatorRepositoryProvider).pendingCount();
  return switch (result) {
    OpOk(:final value) => value,
    OpFailed() => null,
  };
}, name: 'pendingCountProvider');

final peopleSearchProvider = FutureProvider.autoDispose
    .family<OpResult<List<PersonBrief>>, String>(
      (ref, query) => ref
          .watch(operatorRepositoryProvider)
          .findPeople(query, languageCode: _language(ref)),
      name: 'peopleSearchProvider',
    );

final personCardProvider = FutureProvider.autoDispose
    .family<OpResult<PersonCard>, String>(
      (ref, id) => ref
          .watch(operatorRepositoryProvider)
          .person(id, languageCode: _language(ref)),
      name: 'personCardProvider',
    );

/// Every tournament with its «major» mark (T17).
final operatorTournamentsProvider = FutureProvider.autoDispose(
  (ref) => ref.watch(operatorRepositoryProvider).tournaments(),
  name: 'operatorTournamentsProvider',
);

/// «Кто победит?»: from which round voting is open, by tournament id.
final voteSettingsProvider = FutureProvider.autoDispose(
  (ref) => ref.watch(operatorRepositoryProvider).voteSettings(),
  name: 'voteSettingsProvider',
);

/// After a change: every list and card is read again.
void invalidateOperatorData(WidgetRef ref) {
  ref
    ..invalidate(requestsProvider)
    ..invalidate(pendingCountProvider)
    ..invalidate(peopleSearchProvider)
    ..invalidate(personCardProvider)
    ..invalidate(operatorTournamentsProvider)
    ..invalidate(voteSettingsProvider)
    ..invalidate(participantListsProvider)
    ..invalidate(participantListProvider)
    ..invalidate(tournamentSetupProvider)
    ..invalidate(consoleTournamentsProvider)
    ..invalidate(consoleCompetitionProvider)
    ..invalidate(consoleQueueProvider)
    ..invalidate(pilotReportsProvider)
    ..invalidate(pilotErrorsProvider)
    ..invalidate(pilotWeeklyProvider)
    ..invalidate(pilotOpenCountProvider);
}

/// Tournaments whose console the signed-in person may open (T22 part 2).
final consoleTournamentsProvider =
    FutureProvider.autoDispose<OpResult<List<ConsoleTournament>>>(
      (ref) => ref
          .watch(consoleRepositoryProvider)
          .tournaments(languageCode: _language(ref)),
      name: 'consoleTournamentsProvider',
    );

final consoleCompetitionProvider = FutureProvider.autoDispose
    .family<OpResult<ConsoleCompetition>, String>(
      (ref, id) => ref
          .watch(consoleRepositoryProvider)
          .competition(id, languageCode: _language(ref)),
      name: 'consoleCompetitionProvider',
    );

/// What waits for the head judge in one programme (T22 part 5).
final consoleQueueProvider = FutureProvider.autoDispose
    .family<OpResult<ConsoleQueue>, String>(
      (ref, id) => ref
          .watch(consoleRepositoryProvider)
          .queue(id, languageCode: _language(ref)),
      name: 'consoleQueueProvider',
    );

/// The constructor's view of one tournament (T22).
final tournamentSetupProvider = FutureProvider.autoDispose
    .family<OpResult<TournamentSetup>, String>(
      (ref, id) => ref
          .watch(setupRepositoryProvider)
          .setup(id, languageCode: _language(ref)),
      name: 'tournamentSetupProvider',
    );

final participantListsProvider = FutureProvider.autoDispose(
  (ref) => ref.watch(participantListsRepositoryProvider).lists(),
  name: 'participantListsProvider',
);

final participantListProvider = FutureProvider.autoDispose
    .family<OpResult<ParticipantList>, String>(
      (ref, id) => ref
          .watch(participantListsRepositoryProvider)
          .list(id, languageCode: _language(ref)),
      name: 'participantListProvider',
    );
