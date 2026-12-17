import 'package:flutter/foundation.dart';

/// Votes «Кто победит» of one bracket match (`match_vote_tally`).
@immutable
final class MatchVotes {
  const MatchVotes({
    required this.matchId,
    this.votes1 = 0,
    this.votes2 = 0,
    this.myEntry,
    this.open = false,
    this.points = 1,
  });

  factory MatchVotes.fromJson(Map<String, Object?> j) => MatchVotes(
    matchId: j['match_id']! as String,
    votes1: (j['votes1'] as num?)?.toInt() ?? 0,
    votes2: (j['votes2'] as num?)?.toInt() ?? 0,
    myEntry: j['my_entry'] as String?,
    open: j['open'] == true,
    points: (j['points'] as num?)?.toInt() ?? 1,
  );

  final String matchId;
  final int votes1;
  final int votes2;

  /// The signed-in person's choice; null — not voted (or a guest).
  final String? myEntry;

  /// Voting is open: both opponents known, no score yet, round allowed.
  final bool open;

  /// What a right guess gives: 1, semifinal and bronze 2, final 3.
  final int points;

  int get total => votes1 + votes2;

  /// Share of side 1 in whole percent (sides sum to 100); null without
  /// votes.
  int? get percent1 => total == 0 ? null : (votes1 * 100 / total).round();

  int? get percent2 => percent1 == null ? null : 100 - percent1!;

  @override
  bool operator ==(Object other) =>
      other is MatchVotes &&
      other.matchId == matchId &&
      other.votes1 == votes1 &&
      other.votes2 == votes2 &&
      other.myEntry == myEntry &&
      other.open == open &&
      other.points == points;

  @override
  int get hashCode =>
      Object.hash(matchId, votes1, votes2, myEntry, open, points);
}

/// One line of the predictors table of a tournament (`predictor_table`).
@immutable
final class PredictorRow {
  const PredictorRow({
    required this.rank,
    required this.alias,
    required this.points,
    required this.correct,
    required this.decided,
    required this.votes,
    this.isMe = false,
  });

  factory PredictorRow.fromJson(Map<String, Object?> j) => PredictorRow(
    rank: (j['rank']! as num).toInt(),
    alias: j['alias']! as String,
    points: (j['points'] as num?)?.toInt() ?? 0,
    correct: (j['correct'] as num?)?.toInt() ?? 0,
    decided: (j['decided'] as num?)?.toInt() ?? 0,
    votes: (j['votes'] as num?)?.toInt() ?? 0,
    isMe: j['is_me'] == true,
  );

  final int rank;
  final String alias;
  final int points;

  /// Right guesses among [decided] matches voted on.
  final int correct;
  final int decided;
  final int votes;
  final bool isMe;
}

/// Why a vote or an alias was refused.
enum VoteError {
  /// Not signed in.
  signedOut,

  /// No pseudonym yet: ask for one first.
  aliasRequired,

  /// The pseudonym is taken by someone else.
  aliasTaken,

  /// The pseudonym is not 2–24 characters.
  aliasInvalid,

  /// Voting on this match is closed (score entered, or the round is not
  /// open).
  closed,

  /// Anything else, including no connection.
  failed;

  /// The server's error message (`raise exception '<code>'`).
  static VoteError parse(String? message) => switch (message) {
    'not_signed_in' => signedOut,
    'alias_required' => aliasRequired,
    'alias_taken' => aliasTaken,
    'alias_invalid' => aliasInvalid,
    'vote_closed' || 'vote_invalid' => closed,
    _ => failed,
  };
}

/// A refused vote or alias.
final class VoteException implements Exception {
  const VoteException(this.error, [this.cause]);

  final VoteError error;
  final Object? cause;

  @override
  String toString() => 'VoteException($error, $cause)';
}
