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

  @override
  String get competitionsMatchCardTitle => 'Сайыс картасы';

  @override
  String get competitionsMatchCardNotFound => 'Сайыс табылмады';

  @override
  String get competitionsMatchCardCommentator => 'Комментатор режимі';

  @override
  String competitionsMatchCardQual(int total, int rank, int count) {
    return 'Іріктеу: $total, $count ішінен $rank-орын';
  }

  @override
  String competitionsMatchCardQualNoRank(int total) {
    return 'Іріктеу: $total';
  }

  @override
  String get competitionsMatchCardPath => 'Тордағы жол';

  @override
  String get competitionsMatchCardPathEmpty => 'Тордағы алғашқы сайыс';

  @override
  String competitionsMatchCardAccuracy(int percent, int hits, int possible) {
    return 'Дәлдік $percent % ($possible ішінен $hits)';
  }

  @override
  String get competitionsMatchCardTrophies => 'Жүлделер';

  @override
  String get competitionsMatchCardHeadToHead => 'Бетпе-бет кездесулер';

  @override
  String get competitionsMatchCardHeadToHeadNone => 'Бұрын кездеспеген';

  @override
  String competitionsMatchCardHeadToHeadLast(String tournament) {
    return 'Соңғы рет: $tournament';
  }

  @override
  String get competitionsMatchCardFacts => 'Деректер';

  @override
  String get competitionsMatchCardVs => 'қарсы';

  @override
  String get competitionsMatchCardOpen => 'Сайыс картасы';

  @override
  String get competitionsFactBestQualification => 'Іріктеудегі ең үздік нәтиже';

  @override
  String competitionsFactNoRoundLost(int count) {
    return 'Торда жеңілмеген раундтар: $count';
  }

  @override
  String competitionsFactPerfectRounds(int count) {
    return 'Мінсіз раундтар: $count';
  }

  @override
  String competitionsFactBeatHigherSeed(int seed) {
    return '№ $seed себудегі қарсыласты жеңді';
  }

  @override
  String competitionsFactBetterAccuracy(int mine, int theirs) {
    return 'Дәлдік $mine %, қарсыласында $theirs %';
  }

  @override
  String competitionsFactHeadToHead(int played, int won1, int won2) {
    return 'Кездесулер: $played, есеп $won1–$won2';
  }

  @override
  String get competitionsStoryTitle => 'Менің өнерім';

  @override
  String competitionsStoryQual(int total, int max, int rank) {
    return 'Іріктеу: $max ішінен $total, $rank-орын.';
  }

  @override
  String competitionsStoryQualNoMax(int total, int rank) {
    return 'Іріктеу: $total, $rank-орын.';
  }

  @override
  String competitionsStoryWon(String rounds) {
    return 'Жеңістер: $rounds.';
  }

  @override
  String competitionsStoryLost(String round) {
    return 'Жеңіліс: $round.';
  }

  @override
  String competitionsStoryLostToChampion(String round) {
    return 'Жеңіліс: $round, болашақ чемпионнан.';
  }

  @override
  String get competitionsStoryChampion => 'Финалда жеңіс.';

  @override
  String get competitionsStoryBronze => '3-орын үшін сайыста жеңіс.';

  @override
  String competitionsStoryPlace(int place) {
    return 'Қорытынды — $place-орын.';
  }

  @override
  String competitionsStoryBestRound(int best, int max) {
    return 'Үздік раунд: $max ішінен $best';
  }

  @override
  String competitionsStoryAccuracy(int percent) {
    return 'Дәлдік $percent %';
  }

  @override
  String get competitionsStoryShare => 'Бөлісу';

  @override
  String get competitionsStoryShareFailed => 'Суретті жасау мүмкін болмады';

  @override
  String get competitionsStoryAccuracyLabel => 'Дәлдік';

  @override
  String competitionsRecordChase(int need, int left) {
    return 'Рекордқа барады: $left ішінен $need керек';
  }

  @override
  String competitionsRecordBeaten(int record) {
    return 'Жаңа рекорд ($record болатын)';
  }

  @override
  String get competitionsVoteTitle => 'Кім жеңеді?';

  @override
  String competitionsVotePoints(int points) {
    return 'Дұрыс болжамға — $points ұпай';
  }

  @override
  String get competitionsVoteSignIn => 'Дауыс беру үшін кіріңіз';

  @override
  String get competitionsVoteMine => 'Сіздің дауысыңыз';

  @override
  String get competitionsVoteChange => 'Дауысты өзгерту';

  @override
  String competitionsVoteCount(int count) {
    return 'Дауыс: $count';
  }

  @override
  String get competitionsVoteClosed => 'Дауыс беру жабылды';

  @override
  String get competitionsVoteInvite => 'Кім жеңеді? Дауыс беріңіз';

  @override
  String competitionsVoteShares(int p1, int p2) {
    return 'Дауыстар: $p1% – $p2%';
  }

  @override
  String get competitionsVoteFailed => 'Дауыс сақталмады. Қайталап көріңіз';

  @override
  String get competitionsVoteClosedNow => 'Бұл матч бойынша дауыс беру жабылды';

  @override
  String get competitionsAliasTitle => 'Болжаушылар кестесіндегі атыңыз';

  @override
  String get competitionsAliasHint =>
      '2–24 таңба, барлығы атыңыздың орнына осыны көреді';

  @override
  String get competitionsAliasTaken => 'Бұл атау бос емес';

  @override
  String get competitionsAliasInvalid => '2-ден 24-ке дейін таңба';

  @override
  String get competitionsAliasSave => 'Сақтап, дауыс беру';

  @override
  String get competitionsPredictorsTitle => 'Болжаушылар';

  @override
  String get competitionsPredictorsEmpty => 'Әзірге дауыс жоқ';

  @override
  String competitionsPredictorsLine(int correct, int decided, int votes) {
    return '$decided ішінен $correct дұрыс · дауыс: $votes';
  }

  @override
  String get competitionsPredictorsRules =>
      'Финал — 3 ұпай, жартылай финал мен қола — 2, алдыңғы айналымдар — 1. Ақшасыз, қызық үшін.';

  @override
  String get competitionsPredictorsMe => 'Сіз';

  @override
  String competitionsMediaAbout(String time) {
    return 'шамамен $time';
  }

  @override
  String get competitionsMediaNoTime => 'уақыты белгісіз';

  @override
  String get competitionsMediaLive => 'жүріп жатыр';

  @override
  String competitionsMediaShootoff(int a, int b) {
    return '$a:$b кейін қосымша ату';
  }

  @override
  String competitionsMediaComeback(int a, int b) {
    return 'соңғы раунд алдында $a:$b еді, жеңді';
  }

  @override
  String competitionsMediaOneArrow(int a, int b) {
    return 'бір жебе шешті, $a:$b';
  }

  @override
  String competitionsMediaUpset(int a, int b) {
    return '№ $a себу № $b себуді жеңді';
  }

  @override
  String competitionsMediaRecord(int total) {
    return 'іріктеуде ел рекорды: $total';
  }

  @override
  String competitionsMediaRecordEqualled(int total) {
    return 'іріктеуде ел рекорды қайталанды: $total';
  }

  @override
  String competitionsMediaPerfectRound(String name, int round) {
    return '$name: $round-раунд мінсіз';
  }

  @override
  String competitionsMediaListTitle(String tournament) {
    return 'Сәттер · $tournament';
  }

  @override
  String get competitionsMediaTimeNote =>
      'Уақыт — есеп жазылған сәт; ату бір-екі минут бұрын болды.';

  @override
  String competitionsVideoMatchTitle(
    String a,
    String b,
    String round,
    String program,
    String event,
  ) {
    return '$a – $b · $round · $program · $event';
  }

  @override
  String competitionsVideoScore(String score) {
    return 'Есеп: $score';
  }

  @override
  String competitionsVideoRounds(String rounds) {
    return 'Раундтар бойынша: $rounds';
  }

  @override
  String competitionsVideoWinner(String name) {
    return 'Жеңімпаз: $name';
  }

  @override
  String get competitionsVideoPodium => 'Жүлдегерлер';

  @override
  String competitionsVideoResults(String url) {
    return 'Турнир нәтижелері: $url';
  }

  @override
  String competitionsVideoMatchLink(String url) {
    return 'Сайыс картасы: $url';
  }

  @override
  String get competitionsVideoFooter =>
      'Nysana Live: дәстүрлі садақ ату турнирлері, нәтижелер мен бейне.';

  @override
  String get competitionsScoreboardShootoff => 'Қосымша атуда жеңді';

  @override
  String competitionsMePrizeWon(String prize) {
    return 'Сіз ұтыста ұттыңыз: $prize';
  }

  @override
  String competitionsWardPrizeWon(String prize) {
    return 'Ұтыстағы сыйлық: $prize';
  }
}
