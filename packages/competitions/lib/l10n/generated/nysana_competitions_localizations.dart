import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'nysana_competitions_localizations_en.dart';
import 'nysana_competitions_localizations_kk.dart';
import 'nysana_competitions_localizations_ru.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of NysanaCompetitionsLocalizations
/// returned by `NysanaCompetitionsLocalizations.of(context)`.
///
/// Applications need to include `NysanaCompetitionsLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'generated/nysana_competitions_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: NysanaCompetitionsLocalizations.localizationsDelegates,
///   supportedLocales: NysanaCompetitionsLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the NysanaCompetitionsLocalizations.supportedLocales
/// property.
abstract class NysanaCompetitionsLocalizations {
  NysanaCompetitionsLocalizations(String locale)
    : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static NysanaCompetitionsLocalizations of(BuildContext context) {
    return Localizations.of<NysanaCompetitionsLocalizations>(
      context,
      NysanaCompetitionsLocalizations,
    )!;
  }

  static const LocalizationsDelegate<NysanaCompetitionsLocalizations> delegate =
      _NysanaCompetitionsLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegate, GlobalCupertinoLocalizations.delegate,
  /// and GlobalWidgetsLocalizations.delegate.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
        delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('kk'),
    Locale('ru'),
    Locale('en'),
  ];

  /// List section: tournaments under way.
  ///
  /// In en, this message translates to:
  /// **'Live now'**
  String get competitionsLiveNow;

  /// List section: tournaments that have not started.
  ///
  /// In en, this message translates to:
  /// **'Coming up'**
  String get competitionsUpcoming;

  /// List section: finished tournaments.
  ///
  /// In en, this message translates to:
  /// **'Past'**
  String get competitionsPast;

  /// List section: tournaments the signed-in athlete is entered in.
  ///
  /// In en, this message translates to:
  /// **'My tournaments'**
  String get competitionsMine;

  /// A tournament address that matches no public tournament.
  ///
  /// In en, this message translates to:
  /// **'Tournament not found'**
  String get competitionsNotFound;

  /// Status chip of a tournament under way.
  ///
  /// In en, this message translates to:
  /// **'Live'**
  String get competitionsStatusLive;

  /// Status chip of a tournament not started.
  ///
  /// In en, this message translates to:
  /// **'Upcoming'**
  String get competitionsStatusUpcoming;

  /// Status chip of a finished tournament.
  ///
  /// In en, this message translates to:
  /// **'Finished'**
  String get competitionsStatusFinished;

  /// When the results on screen were read; time is HH:mm.
  ///
  /// In en, this message translates to:
  /// **'Updated at {time}'**
  String competitionsUpdatedAt(String time);

  /// Note on a live tournament page.
  ///
  /// In en, this message translates to:
  /// **'Results update by themselves every 30 seconds'**
  String get competitionsAutoRefresh;

  /// The descriptive distance of a discipline, e.g. 30 m.
  ///
  /// In en, this message translates to:
  /// **'Distance: {distance}'**
  String competitionsDistance(String distance);

  /// Number of entries in a programme.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 athlete} other{{count} athletes}}'**
  String competitionsParticipants(int count);

  /// Tab: qualification table.
  ///
  /// In en, this message translates to:
  /// **'Qualification'**
  String get competitionsTabQualification;

  /// Tab: elimination bracket.
  ///
  /// In en, this message translates to:
  /// **'Bracket'**
  String get competitionsTabBracket;

  /// Tab: final places.
  ///
  /// In en, this message translates to:
  /// **'Results'**
  String get competitionsTabResults;

  /// Empty qualification table.
  ///
  /// In en, this message translates to:
  /// **'Qualification has not started yet'**
  String get competitionsQualificationEmpty;

  /// Empty bracket.
  ///
  /// In en, this message translates to:
  /// **'The bracket is not drawn yet'**
  String get competitionsBracketEmpty;

  /// Empty final places.
  ///
  /// In en, this message translates to:
  /// **'Final places appear when the bracket is finished'**
  String get competitionsResultsEmpty;

  /// Table column: place.
  ///
  /// In en, this message translates to:
  /// **'Place'**
  String get competitionsColumnPlace;

  /// Table column: athlete and region.
  ///
  /// In en, this message translates to:
  /// **'Athlete'**
  String get competitionsColumnAthlete;

  /// Table column: total points.
  ///
  /// In en, this message translates to:
  /// **'Points'**
  String get competitionsColumnTotal;

  /// Mark of an athlete who qualified for the bracket.
  ///
  /// In en, this message translates to:
  /// **'Qualified for the bracket'**
  String get competitionsQualified;

  /// Mark of a place shared by several athletes (tie not broken).
  ///
  /// In en, this message translates to:
  /// **'Shared place'**
  String get competitionsTie;

  /// The athlete's seed in the bracket draw.
  ///
  /// In en, this message translates to:
  /// **'Seed {seed}'**
  String competitionsSeed(int seed);

  /// Bracket round: final.
  ///
  /// In en, this message translates to:
  /// **'Final'**
  String get competitionsRoundFinal;

  /// Bracket round: semifinal.
  ///
  /// In en, this message translates to:
  /// **'Semifinal'**
  String get competitionsRoundSemifinal;

  /// Bracket: the match for third place.
  ///
  /// In en, this message translates to:
  /// **'Bronze match'**
  String get competitionsRoundBronze;

  /// Bracket round named by its fraction of the final: 1/8 final.
  ///
  /// In en, this message translates to:
  /// **'1/{denominator} final'**
  String competitionsRoundFraction(int denominator);

  /// An athlete whose name is not published: only the bib.
  ///
  /// In en, this message translates to:
  /// **'Athlete No. {bib}'**
  String competitionsAthleteHidden(String bib);

  /// An athlete without a published name or bib.
  ///
  /// In en, this message translates to:
  /// **'Athlete'**
  String get competitionsAthleteUnknown;

  /// Bracket slot whose athlete is not known yet.
  ///
  /// In en, this message translates to:
  /// **'To be decided'**
  String get competitionsTbd;

  /// Bracket slot left empty: the other athlete goes through.
  ///
  /// In en, this message translates to:
  /// **'Bye'**
  String get competitionsBye;

  /// A match being shot: which round.
  ///
  /// In en, this message translates to:
  /// **'Round {round} now'**
  String competitionsMatchLive(int round);

  /// Title of the athlete's own tournament screen.
  ///
  /// In en, this message translates to:
  /// **'Me in the tournament'**
  String get competitionsMeTitle;

  /// Card on the tournament page for a signed-in participant.
  ///
  /// In en, this message translates to:
  /// **'You are entered in this tournament'**
  String get competitionsMeBanner;

  /// Button that opens the athlete's own screen.
  ///
  /// In en, this message translates to:
  /// **'My results'**
  String get competitionsMeOpen;

  /// The own screen for someone not entered.
  ///
  /// In en, this message translates to:
  /// **'You are not entered in this tournament'**
  String get competitionsMeNotEntered;

  /// The own screen for a guest.
  ///
  /// In en, this message translates to:
  /// **'Sign in to see your place, opponents and numbers'**
  String get competitionsMeSignIn;

  /// The athlete's final place in a programme.
  ///
  /// In en, this message translates to:
  /// **'Place {place}'**
  String competitionsMePlace(int place);

  /// The athlete's next match round.
  ///
  /// In en, this message translates to:
  /// **'Next: {round}'**
  String competitionsMeNext(String round);

  /// The athlete's match being shot now.
  ///
  /// In en, this message translates to:
  /// **'Shooting now: {round}'**
  String competitionsMeShootingNow(String round);

  /// The round where the athlete lost (no final place yet).
  ///
  /// In en, this message translates to:
  /// **'Out in the {round}'**
  String competitionsMeOut(String round);

  /// The athlete's qualification place.
  ///
  /// In en, this message translates to:
  /// **'Qualification: place {rank} of {count}'**
  String competitionsMeQualification(int rank, int count);

  /// The athlete has a qualification row without a place yet.
  ///
  /// In en, this message translates to:
  /// **'Qualification is under way'**
  String get competitionsMeQualificationNoRank;

  /// The athlete has not shot yet.
  ///
  /// In en, this message translates to:
  /// **'Not started yet'**
  String get competitionsMeNotStarted;

  /// The opponent of a match.
  ///
  /// In en, this message translates to:
  /// **'vs {name}'**
  String competitionsMeOpponent(String name);

  /// Section: the athlete's bracket matches.
  ///
  /// In en, this message translates to:
  /// **'My matches'**
  String get competitionsMePath;

  /// Match outcome for the athlete: won.
  ///
  /// In en, this message translates to:
  /// **'Won'**
  String get competitionsOutcomeWon;

  /// Match outcome for the athlete: lost.
  ///
  /// In en, this message translates to:
  /// **'Lost'**
  String get competitionsOutcomeLost;

  /// Match being shot now.
  ///
  /// In en, this message translates to:
  /// **'Live'**
  String get competitionsOutcomeLive;

  /// Match not started.
  ///
  /// In en, this message translates to:
  /// **'Upcoming'**
  String get competitionsOutcomeUpcoming;

  /// Match where neither side won.
  ///
  /// In en, this message translates to:
  /// **'Not shot'**
  String get competitionsOutcomeVoided;

  /// How a match was decided: on points.
  ///
  /// In en, this message translates to:
  /// **'on points'**
  String get competitionsMethodScore;

  /// How a match was decided: a shoot-off.
  ///
  /// In en, this message translates to:
  /// **'in a shoot-off'**
  String get competitionsMethodShootoff;

  /// How a match was decided: measured closest arrow.
  ///
  /// In en, this message translates to:
  /// **'by the closest arrow'**
  String get competitionsMethodMeasured;

  /// How a match was decided: the judges' decision.
  ///
  /// In en, this message translates to:
  /// **'by the judges'**
  String get competitionsMethodJudged;

  /// How a match was decided: a bye.
  ///
  /// In en, this message translates to:
  /// **'without an opponent'**
  String get competitionsMethodBye;

  /// How a match was decided: the opponent did not show up.
  ///
  /// In en, this message translates to:
  /// **'opponent did not show'**
  String get competitionsMethodWalkover;

  /// Result transferred from the paper protocol, without a scoring method.
  ///
  /// In en, this message translates to:
  /// **'from the protocol'**
  String get competitionsMethodLegacy;

  /// Section: the athlete's own numbers.
  ///
  /// In en, this message translates to:
  /// **'My numbers'**
  String get competitionsMeStats;

  /// Stat: qualification points.
  ///
  /// In en, this message translates to:
  /// **'Qualification total'**
  String get competitionsStatQualificationTotal;

  /// Stat: matches won and lost.
  ///
  /// In en, this message translates to:
  /// **'Matches won / lost'**
  String get competitionsStatMatches;

  /// Stat: mean bracket round total.
  ///
  /// In en, this message translates to:
  /// **'Average per round'**
  String get competitionsStatAverageRound;

  /// Stat: best bracket round total.
  ///
  /// In en, this message translates to:
  /// **'Best round'**
  String get competitionsStatBestRound;

  /// Stat: rounds where the athlete outscored the opponent.
  ///
  /// In en, this message translates to:
  /// **'Rounds won'**
  String get competitionsStatRoundsWon;

  /// T17: trophies block in a profile.
  ///
  /// In en, this message translates to:
  /// **'Trophies'**
  String get trophiesTitle;

  /// T17: trophies block in a profile.
  ///
  /// In en, this message translates to:
  /// **'No medals yet. Places 1–3 in tournaments and badges of major tournaments appear here.'**
  String get trophiesEmpty;

  /// T17: trophies block in a profile.
  ///
  /// In en, this message translates to:
  /// **'{place} place'**
  String trophiesPlace(int place);

  /// T17: trophies block in a profile.
  ///
  /// In en, this message translates to:
  /// **'Major tournament participant'**
  String get trophiesMajor;

  /// No description provided for @competitionsTabLeague.
  ///
  /// In en, this message translates to:
  /// **'Table'**
  String get competitionsTabLeague;

  /// No description provided for @competitionsTabTours.
  ///
  /// In en, this message translates to:
  /// **'Rounds'**
  String get competitionsTabTours;

  /// No description provided for @competitionsLeagueEmpty.
  ///
  /// In en, this message translates to:
  /// **'The league has not started yet'**
  String get competitionsLeagueEmpty;

  /// No description provided for @competitionsToursEmpty.
  ///
  /// In en, this message translates to:
  /// **'No rounds yet'**
  String get competitionsToursEmpty;

  /// No description provided for @competitionsTour.
  ///
  /// In en, this message translates to:
  /// **'Round {no}'**
  String competitionsTour(int no);

  /// No description provided for @competitionsTarget.
  ///
  /// In en, this message translates to:
  /// **'Target {no}'**
  String competitionsTarget(int no);

  /// No description provided for @competitionsLeaguePoints.
  ///
  /// In en, this message translates to:
  /// **'{points} pts'**
  String competitionsLeaguePoints(int points);

  /// No description provided for @competitionsLeagueLine.
  ///
  /// In en, this message translates to:
  /// **'Ends {sets} · hits {hits} · W-D-L {wins}-{draws}-{losses}'**
  String competitionsLeagueLine(
    int sets,
    int hits,
    int wins,
    int draws,
    int losses,
  );

  /// Records (country records, record holder title).
  ///
  /// In en, this message translates to:
  /// **'Kazakhstan records'**
  String get recordsTitle;

  /// Records (country records, record holder title).
  ///
  /// In en, this message translates to:
  /// **'Best qualification results of major tournaments. Men and women and every target are kept apart.'**
  String get recordsIntro;

  /// Records (country records, record holder title).
  ///
  /// In en, this message translates to:
  /// **'Men'**
  String get recordsMen;

  /// Records (country records, record holder title).
  ///
  /// In en, this message translates to:
  /// **'Women'**
  String get recordsWomen;

  /// Records (country records, record holder title).
  ///
  /// In en, this message translates to:
  /// **'No record yet'**
  String get recordsNone;

  /// Records (country records, record holder title).
  ///
  /// In en, this message translates to:
  /// **'No records yet. They appear after the first major tournament.'**
  String get recordsEmpty;

  /// Records (country records, record holder title).
  ///
  /// In en, this message translates to:
  /// **'{total} of {max}'**
  String recordsOutOf(int total, int max);

  /// Records (country records, record holder title).
  ///
  /// In en, this message translates to:
  /// **'out of {max}'**
  String recordsMax(int max);

  /// Records (country records, record holder title).
  ///
  /// In en, this message translates to:
  /// **'Record history'**
  String get recordsHistory;

  /// Records (country records, record holder title).
  ///
  /// In en, this message translates to:
  /// **'equalled the record'**
  String get recordsEqualled;

  /// Records (country records, record holder title).
  ///
  /// In en, this message translates to:
  /// **'{days, plural, one{stood {days} day} other{stood {days} days}}'**
  String recordsHeld(int days);

  /// Records (country records, record holder title).
  ///
  /// In en, this message translates to:
  /// **'{days, plural, one{standing for {days} day} other{standing for {days} days}}'**
  String recordsStanding(int days);

  /// Records (country records, record holder title).
  ///
  /// In en, this message translates to:
  /// **'Kazakhstan record holder'**
  String get recordsHolderTitle;

  /// Records (country records, record holder title).
  ///
  /// In en, this message translates to:
  /// **'{category}, {result}'**
  String recordsTitleLine(String category, String result);

  /// Tournament day (match card / performance story).
  ///
  /// In en, this message translates to:
  /// **'Match card'**
  String get competitionsMatchCardTitle;

  /// Tournament day (match card / performance story).
  ///
  /// In en, this message translates to:
  /// **'Match not found'**
  String get competitionsMatchCardNotFound;

  /// Tournament day (match card / performance story).
  ///
  /// In en, this message translates to:
  /// **'Commentator mode'**
  String get competitionsMatchCardCommentator;

  /// Tournament day (match card / performance story).
  ///
  /// In en, this message translates to:
  /// **'Qualification: {total}, place {rank} of {count}'**
  String competitionsMatchCardQual(int total, int rank, int count);

  /// Tournament day (match card / performance story).
  ///
  /// In en, this message translates to:
  /// **'Qualification: {total}'**
  String competitionsMatchCardQualNoRank(int total);

  /// Tournament day (match card / performance story).
  ///
  /// In en, this message translates to:
  /// **'Path in the bracket'**
  String get competitionsMatchCardPath;

  /// Tournament day (match card / performance story).
  ///
  /// In en, this message translates to:
  /// **'First match in the bracket'**
  String get competitionsMatchCardPathEmpty;

  /// Tournament day (match card / performance story).
  ///
  /// In en, this message translates to:
  /// **'Accuracy {percent} % ({hits} of {possible})'**
  String competitionsMatchCardAccuracy(int percent, int hits, int possible);

  /// Tournament day (match card / performance story).
  ///
  /// In en, this message translates to:
  /// **'Trophies'**
  String get competitionsMatchCardTrophies;

  /// Tournament day (match card / performance story).
  ///
  /// In en, this message translates to:
  /// **'Head to head'**
  String get competitionsMatchCardHeadToHead;

  /// Tournament day (match card / performance story).
  ///
  /// In en, this message translates to:
  /// **'They have not met before'**
  String get competitionsMatchCardHeadToHeadNone;

  /// Tournament day (match card / performance story).
  ///
  /// In en, this message translates to:
  /// **'Last time: {tournament}'**
  String competitionsMatchCardHeadToHeadLast(String tournament);

  /// Tournament day (match card / performance story).
  ///
  /// In en, this message translates to:
  /// **'Facts'**
  String get competitionsMatchCardFacts;

  /// Tournament day (match card / performance story).
  ///
  /// In en, this message translates to:
  /// **'vs'**
  String get competitionsMatchCardVs;

  /// Tournament day (match card / performance story).
  ///
  /// In en, this message translates to:
  /// **'Match card'**
  String get competitionsMatchCardOpen;

  /// Tournament day (match card / performance story).
  ///
  /// In en, this message translates to:
  /// **'Best qualification score'**
  String get competitionsFactBestQualification;

  /// Tournament day (match card / performance story).
  ///
  /// In en, this message translates to:
  /// **'Rounds in the bracket without a loss: {count}'**
  String competitionsFactNoRoundLost(int count);

  /// Tournament day (match card / performance story).
  ///
  /// In en, this message translates to:
  /// **'Perfect rounds: {count}'**
  String competitionsFactPerfectRounds(int count);

  /// Tournament day (match card / performance story).
  ///
  /// In en, this message translates to:
  /// **'Beat seed No. {seed}'**
  String competitionsFactBeatHigherSeed(int seed);

  /// Tournament day (match card / performance story).
  ///
  /// In en, this message translates to:
  /// **'Accuracy {mine} % against {theirs} %'**
  String competitionsFactBetterAccuracy(int mine, int theirs);

  /// Tournament day (match card / performance story).
  ///
  /// In en, this message translates to:
  /// **'Met {played} times, {won1}–{won2}'**
  String competitionsFactHeadToHead(int played, int won1, int won2);

  /// Tournament day (match card / performance story).
  ///
  /// In en, this message translates to:
  /// **'My performance'**
  String get competitionsStoryTitle;

  /// Tournament day (match card / performance story).
  ///
  /// In en, this message translates to:
  /// **'Qualification {total} of {max}, place {rank}.'**
  String competitionsStoryQual(int total, int max, int rank);

  /// Tournament day (match card / performance story).
  ///
  /// In en, this message translates to:
  /// **'Qualification {total}, place {rank}.'**
  String competitionsStoryQualNoMax(int total, int rank);

  /// Tournament day (match card / performance story).
  ///
  /// In en, this message translates to:
  /// **'Won: {rounds}.'**
  String competitionsStoryWon(String rounds);

  /// Tournament day (match card / performance story).
  ///
  /// In en, this message translates to:
  /// **'Lost in: {round}.'**
  String competitionsStoryLost(String round);

  /// Tournament day (match card / performance story).
  ///
  /// In en, this message translates to:
  /// **'Lost in: {round}, to the future champion.'**
  String competitionsStoryLostToChampion(String round);

  /// Tournament day (match card / performance story).
  ///
  /// In en, this message translates to:
  /// **'Won the final.'**
  String get competitionsStoryChampion;

  /// Tournament day (match card / performance story).
  ///
  /// In en, this message translates to:
  /// **'Won the bronze match.'**
  String get competitionsStoryBronze;

  /// Tournament day (match card / performance story).
  ///
  /// In en, this message translates to:
  /// **'Final place: {place}.'**
  String competitionsStoryPlace(int place);

  /// Tournament day (match card / performance story).
  ///
  /// In en, this message translates to:
  /// **'Best round {best} of {max}'**
  String competitionsStoryBestRound(int best, int max);

  /// Tournament day (match card / performance story).
  ///
  /// In en, this message translates to:
  /// **'Accuracy {percent} %'**
  String competitionsStoryAccuracy(int percent);

  /// Tournament day (match card / performance story).
  ///
  /// In en, this message translates to:
  /// **'Share'**
  String get competitionsStoryShare;

  /// Tournament day (match card / performance story).
  ///
  /// In en, this message translates to:
  /// **'Could not make the picture'**
  String get competitionsStoryShareFailed;

  /// Label of the accuracy number on the share picture.
  ///
  /// In en, this message translates to:
  /// **'Accuracy'**
  String get competitionsStoryAccuracyLabel;

  /// Qualification row: a total on its way past the country record (T47).
  ///
  /// In en, this message translates to:
  /// **'On record pace: needs {need} of {left}'**
  String competitionsRecordChase(int need, int left);

  /// Qualification row: the total is above the country record; official after the protocol.
  ///
  /// In en, this message translates to:
  /// **'New record (record {record})'**
  String competitionsRecordBeaten(int record);

  /// Vote block on a bracket match.
  ///
  /// In en, this message translates to:
  /// **'Who will win?'**
  String get competitionsVoteTitle;

  /// How many points a right guess gives.
  ///
  /// In en, this message translates to:
  /// **'A right guess: {points} pts'**
  String competitionsVotePoints(int points);

  /// Button for a guest.
  ///
  /// In en, this message translates to:
  /// **'Sign in to vote'**
  String get competitionsVoteSignIn;

  /// Mark at the side the person voted for.
  ///
  /// In en, this message translates to:
  /// **'Your vote'**
  String get competitionsVoteMine;

  /// Button: pick the other side again.
  ///
  /// In en, this message translates to:
  /// **'Change vote'**
  String get competitionsVoteChange;

  /// Total votes on a match.
  ///
  /// In en, this message translates to:
  /// **'Votes: {count}'**
  String competitionsVoteCount(int count);

  /// The match has a score: no more votes.
  ///
  /// In en, this message translates to:
  /// **'Voting closed'**
  String get competitionsVoteClosed;

  /// Line under a bracket match while voting is open.
  ///
  /// In en, this message translates to:
  /// **'Who will win? Vote'**
  String get competitionsVoteInvite;

  /// Line under a bracket match: shares of the two sides.
  ///
  /// In en, this message translates to:
  /// **'Votes: {p1}% – {p2}%'**
  String competitionsVoteShares(int p1, int p2);

  /// Snack bar.
  ///
  /// In en, this message translates to:
  /// **'Could not save the vote. Try again'**
  String get competitionsVoteFailed;

  /// Snack bar: closed meanwhile.
  ///
  /// In en, this message translates to:
  /// **'Voting on this match is already closed'**
  String get competitionsVoteClosedNow;

  /// Dialog title before the first vote.
  ///
  /// In en, this message translates to:
  /// **'Your name in the predictors table'**
  String get competitionsAliasTitle;

  /// Dialog helper text.
  ///
  /// In en, this message translates to:
  /// **'2–24 characters, seen by everyone instead of your name'**
  String get competitionsAliasHint;

  /// Alias error.
  ///
  /// In en, this message translates to:
  /// **'This name is taken'**
  String get competitionsAliasTaken;

  /// Alias error.
  ///
  /// In en, this message translates to:
  /// **'From 2 to 24 characters'**
  String get competitionsAliasInvalid;

  /// Dialog button.
  ///
  /// In en, this message translates to:
  /// **'Save and vote'**
  String get competitionsAliasSave;

  /// Predictors table screen title and app bar action.
  ///
  /// In en, this message translates to:
  /// **'Predictors'**
  String get competitionsPredictorsTitle;

  /// Predictors table empty state.
  ///
  /// In en, this message translates to:
  /// **'No votes yet'**
  String get competitionsPredictorsEmpty;

  /// Predictors row subtitle.
  ///
  /// In en, this message translates to:
  /// **'Guessed {correct} of {decided} · votes: {votes}'**
  String competitionsPredictorsLine(int correct, int decided, int votes);

  /// Predictors screen: how points are counted.
  ///
  /// In en, this message translates to:
  /// **'Final 3 points, semifinal and bronze 2, earlier rounds 1. No money, just for fun.'**
  String get competitionsPredictorsRules;

  /// Mark on own row.
  ///
  /// In en, this message translates to:
  /// **'You'**
  String get competitionsPredictorsMe;

  /// Media helper (admin «Медиа» tab): moments list and video titles.
  ///
  /// In en, this message translates to:
  /// **'about {time}'**
  String competitionsMediaAbout(String time);

  /// Media helper (admin «Медиа» tab): moments list and video titles.
  ///
  /// In en, this message translates to:
  /// **'time unknown'**
  String get competitionsMediaNoTime;

  /// Media helper (admin «Медиа» tab): moments list and video titles.
  ///
  /// In en, this message translates to:
  /// **'under way'**
  String get competitionsMediaLive;

  /// Media helper (admin «Медиа» tab): moments list and video titles.
  ///
  /// In en, this message translates to:
  /// **'shoot-off after {a}:{b}'**
  String competitionsMediaShootoff(int a, int b);

  /// Media helper (admin «Медиа» tab): moments list and video titles.
  ///
  /// In en, this message translates to:
  /// **'won from {a}:{b} before the last round'**
  String competitionsMediaComeback(int a, int b);

  /// Media helper (admin «Медиа» tab): moments list and video titles.
  ///
  /// In en, this message translates to:
  /// **'decided by one arrow, {a}:{b}'**
  String competitionsMediaOneArrow(int a, int b);

  /// Media helper (admin «Медиа» tab): moments list and video titles.
  ///
  /// In en, this message translates to:
  /// **'seed {a} beat seed {b}'**
  String competitionsMediaUpset(int a, int b);

  /// Media helper (admin «Медиа» tab): moments list and video titles.
  ///
  /// In en, this message translates to:
  /// **'country record in qualification: {total}'**
  String competitionsMediaRecord(int total);

  /// Media helper (admin «Медиа» tab): moments list and video titles.
  ///
  /// In en, this message translates to:
  /// **'country record equalled in qualification: {total}'**
  String competitionsMediaRecordEqualled(int total);

  /// Media helper (admin «Медиа» tab): moments list and video titles.
  ///
  /// In en, this message translates to:
  /// **'{name}: perfect round {round}'**
  String competitionsMediaPerfectRound(String name, int round);

  /// Media helper (admin «Медиа» tab): moments list and video titles.
  ///
  /// In en, this message translates to:
  /// **'Moments · {tournament}'**
  String competitionsMediaListTitle(String tournament);

  /// Media helper (admin «Медиа» tab): moments list and video titles.
  ///
  /// In en, this message translates to:
  /// **'Times are when the score was entered; the shot was a minute or two earlier.'**
  String get competitionsMediaTimeNote;

  /// Media helper (admin «Медиа» tab): moments list and video titles.
  ///
  /// In en, this message translates to:
  /// **'{a} vs {b} · {round} · {program} · {event}'**
  String competitionsVideoMatchTitle(
    String a,
    String b,
    String round,
    String program,
    String event,
  );

  /// Media helper (admin «Медиа» tab): moments list and video titles.
  ///
  /// In en, this message translates to:
  /// **'Score: {score}'**
  String competitionsVideoScore(String score);

  /// Media helper (admin «Медиа» tab): moments list and video titles.
  ///
  /// In en, this message translates to:
  /// **'By rounds: {rounds}'**
  String competitionsVideoRounds(String rounds);

  /// Media helper (admin «Медиа» tab): moments list and video titles.
  ///
  /// In en, this message translates to:
  /// **'Winner: {name}'**
  String competitionsVideoWinner(String name);

  /// Media helper (admin «Медиа» tab): moments list and video titles.
  ///
  /// In en, this message translates to:
  /// **'Podium'**
  String get competitionsVideoPodium;

  /// Media helper (admin «Медиа» tab): moments list and video titles.
  ///
  /// In en, this message translates to:
  /// **'Results: {url}'**
  String competitionsVideoResults(String url);

  /// Media helper (admin «Медиа» tab): moments list and video titles.
  ///
  /// In en, this message translates to:
  /// **'Match card: {url}'**
  String competitionsVideoMatchLink(String url);

  /// Media helper (admin «Медиа» tab): moments list and video titles.
  ///
  /// In en, this message translates to:
  /// **'Nysana Live: traditional archery tournaments, results and video.'**
  String get competitionsVideoFooter;

  /// Under the scoreboard plate of a match won in a shoot-off.
  ///
  /// In en, this message translates to:
  /// **'Won in a shoot-off'**
  String get competitionsScoreboardShootoff;

  /// «Я в турнире»: a prize from the tournament draw (T54).
  ///
  /// In en, this message translates to:
  /// **'You won in the prize draw: {prize}'**
  String competitionsMePrizeWon(String prize);

  /// «Я в турнире»: a prize from the tournament draw (T54).
  ///
  /// In en, this message translates to:
  /// **'Prize draw win: {prize}'**
  String competitionsWardPrizeWon(String prize);
}

class _NysanaCompetitionsLocalizationsDelegate
    extends LocalizationsDelegate<NysanaCompetitionsLocalizations> {
  const _NysanaCompetitionsLocalizationsDelegate();

  @override
  Future<NysanaCompetitionsLocalizations> load(Locale locale) {
    return SynchronousFuture<NysanaCompetitionsLocalizations>(
      lookupNysanaCompetitionsLocalizations(locale),
    );
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['en', 'kk', 'ru'].contains(locale.languageCode);

  @override
  bool shouldReload(_NysanaCompetitionsLocalizationsDelegate old) => false;
}

NysanaCompetitionsLocalizations lookupNysanaCompetitionsLocalizations(
  Locale locale,
) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'en':
      return NysanaCompetitionsLocalizationsEn();
    case 'kk':
      return NysanaCompetitionsLocalizationsKk();
    case 'ru':
      return NysanaCompetitionsLocalizationsRu();
  }

  throw FlutterError(
    'NysanaCompetitionsLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
