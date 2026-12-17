// The operator console's server API: the operator_* functions,
// resolve_profile_request, merge_person and unmerge_person. Every method
// returns an [OpResult]; a failure carries an [OpError], never a raw SDK
// message.

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'operator_types.dart';

/// Why an operator call failed. Each value has a translated text
/// (`opError*` in the ARB files).
enum OpError {
  network,
  notAuthorized,
  unknownPerson,
  unknownRequest,
  requestNotPending,
  profileConflict,
  mergeInvalid,
  mergeSourceMerged,
  mergeTargetMerged,
  mergeAnonymized,
  notMerged,
  listExists,
  listInvalid,
  rowsInvalid,
  rowInvalid,
  rowNamesInvalid,
  rowPersonInvalid,
  rowDuplicate,
  unknownList,
  profileOwned,
  hideInvalid,
  anonymizeInvalid,
  anonymizeConfirm,
  anonymizeStaff,
  unknownTournament,
  slugTaken,
  badSlug,
  badDates,
  badProgram,
  programExists,
  hasEntries,
  entryExists,
  alreadyStarted,
  badTargets,
  badRole,
  judgeScopeRequired,
  notFound,
  prizePoolEmpty,
  invalidPrize,
  unknown,
}

@immutable
sealed class OpResult<T> {
  const OpResult();
}

final class OpOk<T> extends OpResult<T> {
  const OpOk(this.value);

  final T value;
}

final class OpFailed<T> extends OpResult<T> {
  const OpFailed(this.error, {this.row});

  final OpError error;

  /// The row of the organizer's file a list import failed on, if any.
  final int? row;
}

abstract interface class OperatorRepository {
  /// Requests with [status]: pending oldest first, resolved newest first.
  /// Names in [languageCode] (kk, ru, en).
  Future<OpResult<List<ProfileRequest>>> requests(
    RequestStatus status, {
    required String languageCode,
  });

  Future<OpResult<int>> pendingCount();

  /// Approves a request. For a profile hand-over the requester's account is
  /// linked to the person; [endManagers] closes the current managers.
  Future<OpResult<void>> approve(String requestId, {bool endManagers = true});

  /// Rejects a request with an optional [reason] the requester can read.
  Future<OpResult<void>> reject(String requestId, {String? reason});

  /// By number (`KZ-10001`, `10001`) or by every word of a name.
  Future<OpResult<List<PersonBrief>>> findPeople(
    String query, {
    required String languageCode,
  });

  Future<OpResult<PersonCard>> person(
    String personId, {
    required String languageCode,
  });

  /// Merges the duplicate [fromId] into the survivor [intoId]. The survivor
  /// keeps its Nysana ID.
  Future<OpResult<void>> merge({
    required String fromId,
    required String intoId,
  });

  Future<OpResult<void>> unmerge(String personId);

  /// Hides the person's name in results and the personal page ([hidden]),
  /// or shows it again. [note] — who asked and how (optional, ≤ 500).
  Future<OpResult<void>> setNameHidden(
    String personId, {
    required bool hidden,
    String? note,
  });

  /// Anonymizes the person and their merge tree on request: wipes personal
  /// data, deletes trainings, clubs and the login; results stay. Cannot be
  /// undone. [reason] — where the request came from, without a name
  /// (≤ 200); [confirmNo] — the Nysana ID the operator typed.
  /// Every tournament, newest first, with its «major» mark.
  Future<OpResult<List<OperatorTournament>>> tournaments();

  /// Marks the tournament major ([major]) or takes the mark off.
  Future<OpResult<void>> setTournamentMajor(
    String tournamentId, {
    required bool major,
  });

  /// «Кто победит?»: from which bracket round of each tournament voting is
  /// open, counted from the final (1 — final, 2 — semifinal …); a
  /// tournament not listed, or null, — every round.
  Future<OpResult<Map<String, int?>>> voteSettings();

  /// Sets that round for [tournamentId]; null — every round.
  Future<OpResult<void>> setVoteFromRound(String tournamentId, int? fromEnd);

  Future<OpResult<void>> anonymize(
    String personId, {
    required String reason,
    required String confirmNo,
  });
}

final operatorRepositoryProvider = Provider<OperatorRepository>(
  (ref) => throw UnimplementedError(
    'operatorRepositoryProvider is not set: override it in the ProviderScope.',
  ),
  name: 'operatorRepositoryProvider',
);
