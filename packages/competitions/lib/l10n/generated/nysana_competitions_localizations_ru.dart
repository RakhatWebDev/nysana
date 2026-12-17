// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'nysana_competitions_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Russian (`ru`).
class NysanaCompetitionsLocalizationsRu
    extends NysanaCompetitionsLocalizations {
  NysanaCompetitionsLocalizationsRu([String locale = 'ru']) : super(locale);

  @override
  String get competitionsLiveNow => 'Сейчас идут';

  @override
  String get competitionsUpcoming => 'Скоро';

  @override
  String get competitionsPast => 'Прошедшие';

  @override
  String get competitionsMine => 'Мои турниры';

  @override
  String get competitionsNotFound => 'Турнир не найден';

  @override
  String get competitionsStatusLive => 'Идёт';

  @override
  String get competitionsStatusUpcoming => 'Скоро';

  @override
  String get competitionsStatusFinished => 'Завершён';

  @override
  String competitionsUpdatedAt(String time) {
    return 'Обновлено в $time';
  }

  @override
  String get competitionsAutoRefresh =>
      'Результаты обновляются сами каждые 30 секунд';

  @override
  String competitionsDistance(String distance) {
    return 'Дистанция: $distance';
  }

  @override
  String competitionsParticipants(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count участника',
      many: '$count участников',
      few: '$count участника',
      one: '1 участник',
    );
    return '$_temp0';
  }

  @override
  String get competitionsTabQualification => 'Квалификация';

  @override
  String get competitionsTabBracket => 'Сетка';

  @override
  String get competitionsTabResults => 'Итоги';

  @override
  String get competitionsQualificationEmpty => 'Квалификация ещё не началась';

  @override
  String get competitionsBracketEmpty => 'Сетка ещё не составлена';

  @override
  String get competitionsResultsEmpty =>
      'Итоговые места появятся, когда закончится сетка';

  @override
  String get competitionsColumnPlace => 'Место';

  @override
  String get competitionsColumnAthlete => 'Спортсмен';

  @override
  String get competitionsColumnTotal => 'Очки';

  @override
  String get competitionsQualified => 'Прошёл в сетку';

  @override
  String get competitionsTie => 'Делёж места';

  @override
  String competitionsSeed(int seed) {
    return 'Посев $seed';
  }

  @override
  String get competitionsRoundFinal => 'Финал';

  @override
  String get competitionsRoundSemifinal => 'Полуфинал';

  @override
  String get competitionsRoundBronze => 'Матч за 3-е место';

  @override
  String competitionsRoundFraction(int denominator) {
    return '1/$denominator финала';
  }

  @override
  String competitionsAthleteHidden(String bib) {
    return 'Участник № $bib';
  }

  @override
  String get competitionsAthleteUnknown => 'Участник';

  @override
  String get competitionsTbd => 'Определится позже';

  @override
  String get competitionsBye => 'Без соперника';

  @override
  String competitionsMatchLive(int round) {
    return 'Сейчас раунд $round';
  }

  @override
  String get competitionsMeTitle => 'Я в турнире';

  @override
  String get competitionsMeBanner => 'Вы участвуете в этом турнире';

  @override
  String get competitionsMeOpen => 'Мои результаты';

  @override
  String get competitionsMeNotEntered =>
      'Вас нет среди участников этого турнира';

  @override
  String get competitionsMeSignIn =>
      'Войдите, чтобы видеть своё место, соперников и статистику';

  @override
  String competitionsMePlace(int place) {
    return '$place место';
  }

  @override
  String competitionsMeNext(String round) {
    return 'Дальше: $round';
  }

  @override
  String competitionsMeShootingNow(String round) {
    return 'Сейчас стреляете: $round';
  }

  @override
  String competitionsMeOut(String round) {
    return 'Выбыли: $round';
  }

  @override
  String competitionsMeQualification(int rank, int count) {
    return 'Квалификация: $rank место из $count';
  }

  @override
  String get competitionsMeQualificationNoRank => 'Идёт квалификация';

  @override
  String get competitionsMeNotStarted => 'Ещё не начинали';

  @override
  String competitionsMeOpponent(String name) {
    return 'против $name';
  }

  @override
  String get competitionsMePath => 'Мои матчи';

  @override
  String get competitionsOutcomeWon => 'Победа';

  @override
  String get competitionsOutcomeLost => 'Поражение';

  @override
  String get competitionsOutcomeLive => 'Идёт';

  @override
  String get competitionsOutcomeUpcoming => 'Впереди';

  @override
  String get competitionsOutcomeVoided => 'Не состоялся';

  @override
  String get competitionsMethodScore => 'по очкам';

  @override
  String get competitionsMethodShootoff => 'в перестрелке';

  @override
  String get competitionsMethodMeasured => 'по ближней стреле';

  @override
  String get competitionsMethodJudged => 'решением судей';

  @override
  String get competitionsMethodBye => 'без соперника';

  @override
  String get competitionsMethodWalkover => 'соперник не вышел';

  @override
  String get competitionsMethodLegacy => 'по протоколу';

  @override
  String get competitionsMeStats => 'Моя статистика';

  @override
  String get competitionsStatQualificationTotal => 'Сумма в квалификации';

  @override
  String get competitionsStatMatches => 'Матчи: победы / поражения';

  @override
  String get competitionsStatAverageRound => 'Среднее за раунд';

  @override
  String get competitionsStatBestRound => 'Лучший раунд';

  @override
  String get competitionsStatRoundsWon => 'Выиграно раундов';

  @override
  String get trophiesTitle => 'Трофеи';

  @override
  String get trophiesEmpty =>
      'Пока нет медалей. Здесь появятся места 1–3 в турнирах и значки больших турниров.';

  @override
  String trophiesPlace(int place) {
    return '$place место';
  }

  @override
  String get trophiesMajor => 'Участник большого турнира';

  @override
  String get competitionsTabLeague => 'Таблица';

  @override
  String get competitionsTabTours => 'Туры';

  @override
  String get competitionsLeagueEmpty => 'Лига ещё не началась';

  @override
  String get competitionsToursEmpty => 'Туров пока нет';

  @override
  String competitionsTour(int no) {
    return 'Тур $no';
  }

  @override
  String competitionsTarget(int no) {
    return 'Мишень $no';
  }

  @override
  String competitionsLeaguePoints(int points) {
    return '$points очк.';
  }

  @override
  String competitionsLeagueLine(
    int sets,
    int hits,
    int wins,
    int draws,
    int losses,
  ) {
    return 'Подходы $sets · попадания $hits · В-Н-П $wins-$draws-$losses';
  }

  @override
  String get recordsTitle => 'Рекорды Казахстана';

  @override
  String get recordsIntro =>
      'Лучшие результаты квалификации больших турниров. Отдельно мужчины и женщины и каждая мишень.';

  @override
  String get recordsMen => 'Мужчины';

  @override
  String get recordsWomen => 'Женщины';

  @override
  String get recordsNone => 'Рекорда пока нет';

  @override
  String get recordsEmpty =>
      'Рекордов пока нет. Они появятся после первого большого турнира.';

  @override
  String recordsOutOf(int total, int max) {
    return '$total из $max';
  }

  @override
  String recordsMax(int max) {
    return 'из $max';
  }

  @override
  String get recordsHistory => 'История рекорда';

  @override
  String get recordsEqualled => 'повторил рекорд';

  @override
  String recordsHeld(int days) {
    String _temp0 = intl.Intl.pluralLogic(
      days,
      locale: localeName,
      other: 'продержался $days дня',
      many: 'продержался $days дней',
      few: 'продержался $days дня',
      one: 'продержался $days день',
    );
    return '$_temp0';
  }

  @override
  String recordsStanding(int days) {
    String _temp0 = intl.Intl.pluralLogic(
      days,
      locale: localeName,
      other: 'держится $days дня',
      many: 'держится $days дней',
      few: 'держится $days дня',
      one: 'держится $days день',
    );
    return '$_temp0';
  }

  @override
  String get recordsHolderTitle => 'Рекордсмен Казахстана';

  @override
  String recordsTitleLine(String category, String result) {
    return '$category, $result';
  }

  @override
  String get competitionsMatchCardTitle => 'Карточка матча';

  @override
  String get competitionsMatchCardNotFound => 'Матч не найден';

  @override
  String get competitionsMatchCardCommentator => 'Режим комментатора';

  @override
  String competitionsMatchCardQual(int total, int rank, int count) {
    return 'Квалификация: $total, $rank место из $count';
  }

  @override
  String competitionsMatchCardQualNoRank(int total) {
    return 'Квалификация: $total';
  }

  @override
  String get competitionsMatchCardPath => 'Путь по сетке';

  @override
  String get competitionsMatchCardPathEmpty => 'Первый матч в сетке';

  @override
  String competitionsMatchCardAccuracy(int percent, int hits, int possible) {
    return 'Точность $percent % ($hits из $possible)';
  }

  @override
  String get competitionsMatchCardTrophies => 'Трофеи';

  @override
  String get competitionsMatchCardHeadToHead => 'Личные встречи';

  @override
  String get competitionsMatchCardHeadToHeadNone => 'Раньше не встречались';

  @override
  String competitionsMatchCardHeadToHeadLast(String tournament) {
    return 'В последний раз: $tournament';
  }

  @override
  String get competitionsMatchCardFacts => 'Факты';

  @override
  String get competitionsMatchCardVs => 'против';

  @override
  String get competitionsMatchCardOpen => 'Карточка матча';

  @override
  String get competitionsFactBestQualification =>
      'Лучший результат квалификации';

  @override
  String competitionsFactNoRoundLost(int count) {
    return 'Раундов в сетке без поражений: $count';
  }

  @override
  String competitionsFactPerfectRounds(int count) {
    return 'Идеальных раундов: $count';
  }

  @override
  String competitionsFactBeatHigherSeed(int seed) {
    return 'Победа над посевом № $seed';
  }

  @override
  String competitionsFactBetterAccuracy(int mine, int theirs) {
    return 'Точность $mine % против $theirs %';
  }

  @override
  String competitionsFactHeadToHead(int played, int won1, int won2) {
    return 'Встречались: $played, счёт $won1–$won2';
  }

  @override
  String get competitionsStoryTitle => 'Моё выступление';

  @override
  String competitionsStoryQual(int total, int max, int rank) {
    return 'Квалификация $total из $max, $rank-е место.';
  }

  @override
  String competitionsStoryQualNoMax(int total, int rank) {
    return 'Квалификация $total, $rank-е место.';
  }

  @override
  String competitionsStoryWon(String rounds) {
    return 'Победы: $rounds.';
  }

  @override
  String competitionsStoryLost(String round) {
    return 'Поражение: $round.';
  }

  @override
  String competitionsStoryLostToChampion(String round) {
    return 'Поражение: $round, от будущего чемпиона.';
  }

  @override
  String get competitionsStoryChampion => 'Победа в финале.';

  @override
  String get competitionsStoryBronze => 'Победа в матче за 3-е место.';

  @override
  String competitionsStoryPlace(int place) {
    return 'Итог — $place-е место.';
  }

  @override
  String competitionsStoryBestRound(int best, int max) {
    return 'Лучший раунд $best из $max';
  }

  @override
  String competitionsStoryAccuracy(int percent) {
    return 'Точность $percent %';
  }

  @override
  String get competitionsStoryShare => 'Поделиться';

  @override
  String get competitionsStoryShareFailed => 'Не удалось сделать картинку';

  @override
  String get competitionsStoryAccuracyLabel => 'Точность';

  @override
  String competitionsRecordChase(int need, int left) {
    return 'Идёт на рекорд: нужно $need из $left';
  }

  @override
  String competitionsRecordBeaten(int record) {
    return 'Новый рекорд (был $record)';
  }

  @override
  String get competitionsVoteTitle => 'Кто победит?';

  @override
  String competitionsVotePoints(int points) {
    return 'За верный прогноз — $points оч.';
  }

  @override
  String get competitionsVoteSignIn => 'Войдите, чтобы проголосовать';

  @override
  String get competitionsVoteMine => 'Ваш голос';

  @override
  String get competitionsVoteChange => 'Изменить голос';

  @override
  String competitionsVoteCount(int count) {
    return 'Голосов: $count';
  }

  @override
  String get competitionsVoteClosed => 'Голосование закрыто';

  @override
  String get competitionsVoteInvite => 'Кто победит? Голосуйте';

  @override
  String competitionsVoteShares(int p1, int p2) {
    return 'Голоса: $p1% – $p2%';
  }

  @override
  String get competitionsVoteFailed =>
      'Не удалось сохранить голос. Попробуйте ещё раз';

  @override
  String get competitionsVoteClosedNow =>
      'Голосование по этому матчу уже закрыто';

  @override
  String get competitionsAliasTitle => 'Ваше имя в таблице прогнозистов';

  @override
  String get competitionsAliasHint =>
      '2–24 знака, его увидят все вместо вашего имени';

  @override
  String get competitionsAliasTaken => 'Это имя уже занято';

  @override
  String get competitionsAliasInvalid => 'От 2 до 24 знаков';

  @override
  String get competitionsAliasSave => 'Сохранить и проголосовать';

  @override
  String get competitionsPredictorsTitle => 'Прогнозисты';

  @override
  String get competitionsPredictorsEmpty => 'Голосов пока нет';

  @override
  String competitionsPredictorsLine(int correct, int decided, int votes) {
    return 'Угадано $correct из $decided · голосов: $votes';
  }

  @override
  String get competitionsPredictorsRules =>
      'Финал — 3 очка, полуфинал и бронза — 2, ранние круги — 1. Без денег, просто интерес.';

  @override
  String get competitionsPredictorsMe => 'Вы';

  @override
  String competitionsMediaAbout(String time) {
    return 'около $time';
  }

  @override
  String get competitionsMediaNoTime => 'время неизвестно';

  @override
  String get competitionsMediaLive => 'идёт';

  @override
  String competitionsMediaShootoff(int a, int b) {
    return 'перестрелка после $a:$b';
  }

  @override
  String competitionsMediaComeback(int a, int b) {
    return 'победа после $a:$b перед последним раундом';
  }

  @override
  String competitionsMediaOneArrow(int a, int b) {
    return 'решила одна стрела, $a:$b';
  }

  @override
  String competitionsMediaUpset(int a, int b) {
    return 'посев № $a обыграл посев № $b';
  }

  @override
  String competitionsMediaRecord(int total) {
    return 'рекорд страны в квалификации: $total';
  }

  @override
  String competitionsMediaRecordEqualled(int total) {
    return 'повторён рекорд страны в квалификации: $total';
  }

  @override
  String competitionsMediaPerfectRound(String name, int round) {
    return '$name: идеальный раунд $round';
  }

  @override
  String competitionsMediaListTitle(String tournament) {
    return 'Моменты · $tournament';
  }

  @override
  String get competitionsMediaTimeNote =>
      'Время — когда записан счёт; выстрел был на минуту-две раньше.';

  @override
  String competitionsVideoMatchTitle(
    String a,
    String b,
    String round,
    String program,
    String event,
  ) {
    return '$a против $b · $round · $program · $event';
  }

  @override
  String competitionsVideoScore(String score) {
    return 'Счёт: $score';
  }

  @override
  String competitionsVideoRounds(String rounds) {
    return 'По раундам: $rounds';
  }

  @override
  String competitionsVideoWinner(String name) {
    return 'Победитель: $name';
  }

  @override
  String get competitionsVideoPodium => 'Призёры';

  @override
  String competitionsVideoResults(String url) {
    return 'Результаты турнира: $url';
  }

  @override
  String competitionsVideoMatchLink(String url) {
    return 'Карточка матча: $url';
  }

  @override
  String get competitionsVideoFooter =>
      'Nysana Live: турниры по традиционной стрельбе из лука, результаты и видео.';

  @override
  String get competitionsScoreboardShootoff => 'Победа в перестрелке';

  @override
  String competitionsMePrizeWon(String prize) {
    return 'Вы выиграли в розыгрыше: $prize';
  }

  @override
  String competitionsWardPrizeWon(String prize) {
    return 'Выигрыш в розыгрыше: $prize';
  }
}
