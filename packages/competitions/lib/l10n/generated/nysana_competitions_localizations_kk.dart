// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'nysana_competitions_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Kazakh (`kk`).
class NysanaCompetitionsLocalizationsKk
    extends NysanaCompetitionsLocalizations {
  NysanaCompetitionsLocalizationsKk([String locale = 'kk']) : super(locale);

  @override
  String get competitionsLiveNow => 'Қазір өтуде';

  @override
  String get competitionsUpcoming => 'Жақында';

  @override
  String get competitionsPast => 'Өткен';

  @override
  String get competitionsMine => 'Менің турнирлерім';

  @override
  String get competitionsNotFound => 'Турнир табылмады';

  @override
  String get competitionsStatusLive => 'Өтуде';

  @override
  String get competitionsStatusUpcoming => 'Жақында';

  @override
  String get competitionsStatusFinished => 'Аяқталды';

  @override
  String competitionsUpdatedAt(String time) {
    return '$time жаңартылды';
  }

  @override
  String get competitionsAutoRefresh =>
      'Нәтижелер әр 30 секунд сайын өздігінен жаңарады';

  @override
  String competitionsDistance(String distance) {
    return 'Қашықтық: $distance';
  }

  @override
  String competitionsParticipants(int count) {
    return '$count қатысушы';
  }

  @override
  String get competitionsTabQualification => 'Іріктеу';

  @override
  String get competitionsTabBracket => 'Тор';

  @override
  String get competitionsTabResults => 'Қорытынды';

  @override
  String get competitionsQualificationEmpty => 'Іріктеу әлі басталған жоқ';

  @override
  String get competitionsBracketEmpty => 'Тор әлі құрылған жоқ';

  @override
  String get competitionsResultsEmpty =>
      'Қорытынды орындар тор аяқталғанда шығады';

  @override
  String get competitionsColumnPlace => 'Орын';

  @override
  String get competitionsColumnAthlete => 'Спортшы';

  @override
  String get competitionsColumnTotal => 'Ұпай';

  @override
  String get competitionsQualified => 'Торға өтті';

  @override
  String get competitionsTie => 'Орын бөлісу';

  @override
  String competitionsSeed(int seed) {
    return 'Себу $seed';
  }

  @override
  String get competitionsRoundFinal => 'Финал';

  @override
  String get competitionsRoundSemifinal => 'Жартылай финал';

  @override
  String get competitionsRoundBronze => '3-орын үшін сайыс';

  @override
  String competitionsRoundFraction(int denominator) {
    return '1/$denominator финал';
  }

  @override
  String competitionsAthleteHidden(String bib) {
    return '№ $bib қатысушы';
  }

  @override
  String get competitionsAthleteUnknown => 'Қатысушы';

  @override
  String get competitionsTbd => 'Кейін анықталады';

  @override
  String get competitionsBye => 'Қарсыласы жоқ';

  @override
  String competitionsMatchLive(int round) {
    return 'Қазір $round-раунд';
  }

  @override
  String get competitionsMeTitle => 'Мен турнирде';

  @override
  String get competitionsMeBanner => 'Сіз осы турнирге қатысасыз';

  @override
  String get competitionsMeOpen => 'Менің нәтижелерім';

  @override
  String get competitionsMeNotEntered =>
      'Сіз бұл турнирдің қатысушылары арасында жоқсыз';

  @override
  String get competitionsMeSignIn =>
      'Орныңызды, қарсыластарыңызды және статистиканы көру үшін кіріңіз';

  @override
  String competitionsMePlace(int place) {
    return '$place-орын';
  }

  @override
  String competitionsMeNext(String round) {
    return 'Келесі: $round';
  }

  @override
  String competitionsMeShootingNow(String round) {
    return 'Қазір атып жатырсыз: $round';
  }

  @override
  String competitionsMeOut(String round) {
    return 'Шықтыңыз: $round';
  }

  @override
  String competitionsMeQualification(int rank, int count) {
    return 'Іріктеу: $count ішінен $rank-орын';
  }

  @override
  String get competitionsMeQualificationNoRank => 'Іріктеу жүріп жатыр';

  @override
  String get competitionsMeNotStarted => 'Әлі басталған жоқ';

  @override
  String competitionsMeOpponent(String name) {
    return 'қарсылас: $name';
  }

  @override
  String get competitionsMePath => 'Менің сайыстарым';

  @override
  String get competitionsOutcomeWon => 'Жеңіс';

  @override
  String get competitionsOutcomeLost => 'Жеңіліс';

  @override
  String get competitionsOutcomeLive => 'Жүріп жатыр';

  @override
  String get competitionsOutcomeUpcoming => 'Алда';

  @override
  String get competitionsOutcomeVoided => 'Өтпеді';

  @override
  String get competitionsMethodScore => 'ұпай бойынша';

  @override
  String get competitionsMethodShootoff => 'қосымша атуда';

  @override
  String get competitionsMethodMeasured => 'ең жақын жебе бойынша';

  @override
  String get competitionsMethodJudged => 'төрешілер шешімімен';

  @override
  String get competitionsMethodBye => 'қарсылассыз';

  @override
  String get competitionsMethodWalkover => 'қарсылас шықпады';

  @override
  String get competitionsMethodLegacy => 'хаттама бойынша';

  @override
  String get competitionsMeStats => 'Менің статистикам';

  @override
  String get competitionsStatQualificationTotal => 'Іріктеудегі қосынды';

  @override
  String get competitionsStatMatches => 'Сайыстар: жеңіс / жеңіліс';

  @override
  String get competitionsStatAverageRound => 'Раундтағы орташа';

  @override
  String get competitionsStatBestRound => 'Үздік раунд';

  @override
  String get competitionsStatRoundsWon => 'Жеңген раундтар';

  @override
  String get trophiesTitle => 'Жүлделер';

  @override
  String get trophiesEmpty =>
      'Әзірге медаль жоқ. Мұнда турнирлердегі 1–3 орындар мен үлкен турнир белгілері шығады.';

  @override
  String trophiesPlace(int place) {
    return '$place орын';
  }

  @override
  String get trophiesMajor => 'Үлкен турнирдің қатысушысы';

  @override
  String get competitionsTabLeague => 'Кесте';

  @override
  String get competitionsTabTours => 'Турлар';

  @override
  String get competitionsLeagueEmpty => 'Лига әлі басталған жоқ';

  @override
  String get competitionsToursEmpty => 'Турлар әлі жоқ';

  @override
  String competitionsTour(int no) {
    return '$no-тур';
  }

  @override
  String competitionsTarget(int no) {
    return 'Нысана $no';
  }

  @override
  String competitionsLeaguePoints(int points) {
    return '$points ұпай';
  }

  @override
  String competitionsLeagueLine(
    int sets,
    int hits,
    int wins,
    int draws,
    int losses,
  ) {
    return 'Сериялар $sets · тию $hits · Ж-Т-Ұ $wins-$draws-$losses';
  }

  @override
  String get recordsTitle => 'Қазақстан рекордтары';

  @override
  String get recordsIntro =>
      'Ірі турнирлердің іріктеуіндегі ең үздік нәтижелер. Ерлер мен әйелдер және әр нысана бөлек.';

  @override
  String get recordsMen => 'Ерлер';

  @override
  String get recordsWomen => 'Әйелдер';

  @override
  String get recordsNone => 'Рекорд әзірге жоқ';

  @override
  String get recordsEmpty =>
      'Әзірге рекорд жоқ. Олар алғашқы ірі турнирден кейін пайда болады.';

  @override
  String recordsOutOf(int total, int max) {
    return '$total / $max';
  }

  @override
  String recordsMax(int max) {
    return 'ең көбі $max';
  }

  @override
  String get recordsHistory => 'Рекорд тарихы';

  @override
  String get recordsEqualled => 'рекордты қайталады';

  @override
  String recordsHeld(int days) {
    String _temp0 = intl.Intl.pluralLogic(
      days,
      locale: localeName,
      other: '$days күн тұрды',
    );
    return '$_temp0';
  }

  @override
  String recordsStanding(int days) {
    String _temp0 = intl.Intl.pluralLogic(
      days,
      locale: localeName,
      other: '$days күннен бері тұр',
    );
    return '$_temp0';
  }

  @override
  String get recordsHolderTitle => 'Қазақстан рекордсмені';

  @override
  String recordsTitleLine(String category, String result) {
    return '$category, $result';
  }
}
