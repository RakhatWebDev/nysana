// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'nysana_competitions_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class NysanaCompetitionsLocalizationsEn
    extends NysanaCompetitionsLocalizations {
  NysanaCompetitionsLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get competitionsLiveNow => 'Live now';

  @override
  String get competitionsUpcoming => 'Coming up';

  @override
  String get competitionsPast => 'Past';

  @override
  String get competitionsMine => 'My tournaments';

  @override
  String get competitionsNotFound => 'Tournament not found';

  @override
  String get competitionsStatusLive => 'Live';

  @override
  String get competitionsStatusUpcoming => 'Upcoming';

  @override
  String get competitionsStatusFinished => 'Finished';

  @override
  String competitionsUpdatedAt(String time) {
    return 'Updated at $time';
  }

  @override
  String get competitionsAutoRefresh =>
      'Results update by themselves every 30 seconds';

  @override
  String competitionsDistance(String distance) {
    return 'Distance: $distance';
  }

  @override
  String competitionsParticipants(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count athletes',
      one: '1 athlete',
    );
    return '$_temp0';
  }

  @override
  String get competitionsTabQualification => 'Qualification';

  @override
  String get competitionsTabBracket => 'Bracket';

  @override
  String get competitionsTabResults => 'Results';

  @override
  String get competitionsQualificationEmpty =>
      'Qualification has not started yet';

  @override
  String get competitionsBracketEmpty => 'The bracket is not drawn yet';

  @override
  String get competitionsResultsEmpty =>
      'Final places appear when the bracket is finished';

  @override
  String get competitionsColumnPlace => 'Place';

  @override
  String get competitionsColumnAthlete => 'Athlete';

  @override
  String get competitionsColumnTotal => 'Points';

  @override
  String get competitionsQualified => 'Qualified for the bracket';

  @override
  String get competitionsTie => 'Shared place';

  @override
  String competitionsSeed(int seed) {
    return 'Seed $seed';
  }

  @override
  String get competitionsRoundFinal => 'Final';

  @override
  String get competitionsRoundSemifinal => 'Semifinal';

  @override
  String get competitionsRoundBronze => 'Bronze match';

  @override
  String competitionsRoundFraction(int denominator) {
    return '1/$denominator final';
  }

  @override
  String competitionsAthleteHidden(String bib) {
    return 'Athlete No. $bib';
  }

  @override
  String get competitionsAthleteUnknown => 'Athlete';

  @override
  String get competitionsTbd => 'To be decided';

  @override
  String get competitionsBye => 'Bye';

  @override
  String competitionsMatchLive(int round) {
    return 'Round $round now';
  }

  @override
  String get competitionsMeTitle => 'Me in the tournament';

  @override
  String get competitionsMeBanner => 'You are entered in this tournament';

  @override
  String get competitionsMeOpen => 'My results';

  @override
  String get competitionsMeNotEntered =>
      'You are not entered in this tournament';

  @override
  String get competitionsMeSignIn =>
      'Sign in to see your place, opponents and numbers';

  @override
  String competitionsMePlace(int place) {
    return 'Place $place';
  }

  @override
  String competitionsMeNext(String round) {
    return 'Next: $round';
  }

  @override
  String competitionsMeShootingNow(String round) {
    return 'Shooting now: $round';
  }

  @override
  String competitionsMeOut(String round) {
    return 'Out in the $round';
  }

  @override
  String competitionsMeQualification(int rank, int count) {
    return 'Qualification: place $rank of $count';
  }

  @override
  String get competitionsMeQualificationNoRank => 'Qualification is under way';

  @override
  String get competitionsMeNotStarted => 'Not started yet';

  @override
  String competitionsMeOpponent(String name) {
    return 'vs $name';
  }

  @override
  String get competitionsMePath => 'My matches';

  @override
  String get competitionsOutcomeWon => 'Won';

  @override
  String get competitionsOutcomeLost => 'Lost';

  @override
  String get competitionsOutcomeLive => 'Live';

  @override
  String get competitionsOutcomeUpcoming => 'Upcoming';

  @override
  String get competitionsOutcomeVoided => 'Not shot';

  @override
  String get competitionsMethodScore => 'on points';

  @override
  String get competitionsMethodShootoff => 'in a shoot-off';

  @override
  String get competitionsMethodMeasured => 'by the closest arrow';

  @override
  String get competitionsMethodJudged => 'by the judges';

  @override
  String get competitionsMethodBye => 'without an opponent';

  @override
  String get competitionsMethodWalkover => 'opponent did not show';

  @override
  String get competitionsMethodLegacy => 'from the protocol';

  @override
  String get competitionsMeStats => 'My numbers';

  @override
  String get competitionsStatQualificationTotal => 'Qualification total';

  @override
  String get competitionsStatMatches => 'Matches won / lost';

  @override
  String get competitionsStatAverageRound => 'Average per round';

  @override
  String get competitionsStatBestRound => 'Best round';

  @override
  String get competitionsStatRoundsWon => 'Rounds won';

  @override
  String get trophiesTitle => 'Trophies';

  @override
  String get trophiesEmpty =>
      'No medals yet. Places 1–3 in tournaments and badges of major tournaments appear here.';

  @override
  String trophiesPlace(int place) {
    return '$place place';
  }

  @override
  String get trophiesMajor => 'Major tournament participant';

  @override
  String get competitionsTabLeague => 'Table';

  @override
  String get competitionsTabTours => 'Rounds';

  @override
  String get competitionsLeagueEmpty => 'The league has not started yet';

  @override
  String get competitionsToursEmpty => 'No rounds yet';

  @override
  String competitionsTour(int no) {
    return 'Round $no';
  }

  @override
  String competitionsTarget(int no) {
    return 'Target $no';
  }

  @override
  String competitionsLeaguePoints(int points) {
    return '$points pts';
  }

  @override
  String competitionsLeagueLine(
    int sets,
    int hits,
    int wins,
    int draws,
    int losses,
  ) {
    return 'Ends $sets · hits $hits · W-D-L $wins-$draws-$losses';
  }

  @override
  String get recordsTitle => 'Kazakhstan records';

  @override
  String get recordsIntro =>
      'Best qualification results of major tournaments. Men and women and every target are kept apart.';

  @override
  String get recordsMen => 'Men';

  @override
  String get recordsWomen => 'Women';

  @override
  String get recordsNone => 'No record yet';

  @override
  String get recordsEmpty =>
      'No records yet. They appear after the first major tournament.';

  @override
  String recordsOutOf(int total, int max) {
    return '$total of $max';
  }

  @override
  String recordsMax(int max) {
    return 'out of $max';
  }

  @override
  String get recordsHistory => 'Record history';

  @override
  String get recordsEqualled => 'equalled the record';

  @override
  String recordsHeld(int days) {
    String _temp0 = intl.Intl.pluralLogic(
      days,
      locale: localeName,
      other: 'stood $days days',
      one: 'stood $days day',
    );
    return '$_temp0';
  }

  @override
  String recordsStanding(int days) {
    String _temp0 = intl.Intl.pluralLogic(
      days,
      locale: localeName,
      other: 'standing for $days days',
      one: 'standing for $days day',
    );
    return '$_temp0';
  }

  @override
  String get recordsHolderTitle => 'Kazakhstan record holder';

  @override
  String recordsTitleLine(String category, String result) {
    return '$category, $result';
  }

  @override
  String get competitionsMatchCardTitle => 'Match card';

  @override
  String get competitionsMatchCardNotFound => 'Match not found';

  @override
  String get competitionsMatchCardCommentator => 'Commentator mode';

  @override
  String competitionsMatchCardQual(int total, int rank, int count) {
    return 'Qualification: $total, place $rank of $count';
  }

  @override
  String competitionsMatchCardQualNoRank(int total) {
    return 'Qualification: $total';
  }

  @override
  String get competitionsMatchCardPath => 'Path in the bracket';

  @override
  String get competitionsMatchCardPathEmpty => 'First match in the bracket';

  @override
  String competitionsMatchCardAccuracy(int percent, int hits, int possible) {
    return 'Accuracy $percent % ($hits of $possible)';
  }

  @override
  String get competitionsMatchCardTrophies => 'Trophies';

  @override
  String get competitionsMatchCardHeadToHead => 'Head to head';

  @override
  String get competitionsMatchCardHeadToHeadNone => 'They have not met before';

  @override
  String competitionsMatchCardHeadToHeadLast(String tournament) {
    return 'Last time: $tournament';
  }

  @override
  String get competitionsMatchCardFacts => 'Facts';

  @override
  String get competitionsMatchCardVs => 'vs';

  @override
  String get competitionsMatchCardOpen => 'Match card';

  @override
  String get competitionsFactBestQualification => 'Best qualification score';

  @override
  String competitionsFactNoRoundLost(int count) {
    return 'Rounds in the bracket without a loss: $count';
  }

  @override
  String competitionsFactPerfectRounds(int count) {
    return 'Perfect rounds: $count';
  }

  @override
  String competitionsFactBeatHigherSeed(int seed) {
    return 'Beat seed No. $seed';
  }

  @override
  String competitionsFactBetterAccuracy(int mine, int theirs) {
    return 'Accuracy $mine % against $theirs %';
  }

  @override
  String competitionsFactHeadToHead(int played, int won1, int won2) {
    return 'Met $played times, $won1–$won2';
  }

  @override
  String get competitionsStoryTitle => 'My performance';

  @override
  String competitionsStoryQual(int total, int max, int rank) {
    return 'Qualification $total of $max, place $rank.';
  }

  @override
  String competitionsStoryQualNoMax(int total, int rank) {
    return 'Qualification $total, place $rank.';
  }

  @override
  String competitionsStoryWon(String rounds) {
    return 'Won: $rounds.';
  }

  @override
  String competitionsStoryLost(String round) {
    return 'Lost in: $round.';
  }

  @override
  String competitionsStoryLostToChampion(String round) {
    return 'Lost in: $round, to the future champion.';
  }

  @override
  String get competitionsStoryChampion => 'Won the final.';

  @override
  String get competitionsStoryBronze => 'Won the bronze match.';

  @override
  String competitionsStoryPlace(int place) {
    return 'Final place: $place.';
  }

  @override
  String competitionsStoryBestRound(int best, int max) {
    return 'Best round $best of $max';
  }

  @override
  String competitionsStoryAccuracy(int percent) {
    return 'Accuracy $percent %';
  }

  @override
  String get competitionsStoryShare => 'Share';

  @override
  String get competitionsStoryShareFailed => 'Could not make the picture';

  @override
  String get competitionsStoryAccuracyLabel => 'Accuracy';

  @override
  String competitionsRecordChase(int need, int left) {
    return 'On record pace: needs $need of $left';
  }

  @override
  String competitionsRecordBeaten(int record) {
    return 'New record (record $record)';
  }

  @override
  String get competitionsVoteTitle => 'Who will win?';

  @override
  String competitionsVotePoints(int points) {
    return 'A right guess: $points pts';
  }

  @override
  String get competitionsVoteSignIn => 'Sign in to vote';

  @override
  String get competitionsVoteMine => 'Your vote';

  @override
  String get competitionsVoteChange => 'Change vote';

  @override
  String competitionsVoteCount(int count) {
    return 'Votes: $count';
  }

  @override
  String get competitionsVoteClosed => 'Voting closed';

  @override
  String get competitionsVoteInvite => 'Who will win? Vote';

  @override
  String competitionsVoteShares(int p1, int p2) {
    return 'Votes: $p1% – $p2%';
  }

  @override
  String get competitionsVoteFailed => 'Could not save the vote. Try again';

  @override
  String get competitionsVoteClosedNow =>
      'Voting on this match is already closed';

  @override
  String get competitionsAliasTitle => 'Your name in the predictors table';

  @override
  String get competitionsAliasHint =>
      '2–24 characters, seen by everyone instead of your name';

  @override
  String get competitionsAliasTaken => 'This name is taken';

  @override
  String get competitionsAliasInvalid => 'From 2 to 24 characters';

  @override
  String get competitionsAliasSave => 'Save and vote';

  @override
  String get competitionsPredictorsTitle => 'Predictors';

  @override
  String get competitionsPredictorsEmpty => 'No votes yet';

  @override
  String competitionsPredictorsLine(int correct, int decided, int votes) {
    return 'Guessed $correct of $decided · votes: $votes';
  }

  @override
  String get competitionsPredictorsRules =>
      'Final 3 points, semifinal and bronze 2, earlier rounds 1. No money, just for fun.';

  @override
  String get competitionsPredictorsMe => 'You';

  @override
  String competitionsMediaAbout(String time) {
    return 'about $time';
  }

  @override
  String get competitionsMediaNoTime => 'time unknown';

  @override
  String get competitionsMediaLive => 'under way';

  @override
  String competitionsMediaShootoff(int a, int b) {
    return 'shoot-off after $a:$b';
  }

  @override
  String competitionsMediaComeback(int a, int b) {
    return 'won from $a:$b before the last round';
  }

  @override
  String competitionsMediaOneArrow(int a, int b) {
    return 'decided by one arrow, $a:$b';
  }

  @override
  String competitionsMediaUpset(int a, int b) {
    return 'seed $a beat seed $b';
  }

  @override
  String competitionsMediaRecord(int total) {
    return 'country record in qualification: $total';
  }

  @override
  String competitionsMediaRecordEqualled(int total) {
    return 'country record equalled in qualification: $total';
  }

  @override
  String competitionsMediaPerfectRound(String name, int round) {
    return '$name: perfect round $round';
  }

  @override
  String competitionsMediaListTitle(String tournament) {
    return 'Moments · $tournament';
  }

  @override
  String get competitionsMediaTimeNote =>
      'Times are when the score was entered; the shot was a minute or two earlier.';

  @override
  String competitionsVideoMatchTitle(
    String a,
    String b,
    String round,
    String program,
    String event,
  ) {
    return '$a vs $b · $round · $program · $event';
  }

  @override
  String competitionsVideoScore(String score) {
    return 'Score: $score';
  }

  @override
  String competitionsVideoRounds(String rounds) {
    return 'By rounds: $rounds';
  }

  @override
  String competitionsVideoWinner(String name) {
    return 'Winner: $name';
  }

  @override
  String get competitionsVideoPodium => 'Podium';

  @override
  String competitionsVideoResults(String url) {
    return 'Results: $url';
  }

  @override
  String competitionsVideoMatchLink(String url) {
    return 'Match card: $url';
  }

  @override
  String get competitionsVideoFooter =>
      'Nysana Live: traditional archery tournaments, results and video.';

  @override
  String get competitionsScoreboardShootoff => 'Won in a shoot-off';

  @override
  String competitionsMePrizeWon(String prize) {
    return 'You won in the prize draw: $prize';
  }

  @override
  String competitionsWardPrizeWon(String prize) {
    return 'Prize draw win: $prize';
  }
}
