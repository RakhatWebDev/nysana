// Texts of the public tournament page, kk / ru / en.
//
// The table and bracket wording is the same as the app's
// (packages/competitions/lib/l10n/competitions_*.arb); keep them in step.

export const LANGUAGES = ['kk', 'ru', 'en'];

const TEXTS = {
  kk: {
    notFound: 'Турнир табылмады',
    notFoundHint: 'Сілтемені тексеріңіз немесе барлық турнирлерді қараңыз.',
    allTournaments: 'Барлық турнирлер',
    notConfigured: 'Бет әлі серверге қосылмаған.',
    loadFailed: 'Нәтижелерді жүктеу мүмкін болмады. Сәлден соң бетті жаңартыңыз.',
    statusLive: 'Өтуде',
    statusUpcoming: 'Жақында',
    statusFinished: 'Аяқталды',
    updatedAt: '{time} жаңартылды',
    autoRefresh: 'Бет әр минут сайын өздігінен жаңарады',
    distance: 'Қашықтық: {distance}',
    programs: 'Бағдарламалар',
    tabQualification: 'Іріктеу',
    tabBracket: 'Тор',
    tabResults: 'Қорытынды',
    qualificationEmpty: 'Іріктеу әлі басталған жоқ',
    bracketEmpty: 'Тор әлі құрылған жоқ',
    resultsEmpty: 'Қорытынды орындар тор аяқталғанда шығады',
    columnPlace: 'Орын',
    columnAthlete: 'Спортшы',
    columnTotal: 'Ұпай',
    qualified: 'Торға өтті',
    tie: 'Орын бөлісу',
    seed: 'Себу {seed}',
    roundFinal: 'Финал',
    roundSemifinal: 'Жартылай финал',
    roundBronze: '3-орын үшін сайыс',
    roundFraction: '1/{denominator} финал',
    athleteHidden: '№ {bib} қатысушы',
    athleteUnknown: 'Қатысушы',
    tbd: 'Кейін анықталады',
    bye: 'Қарсыласы жоқ',
    matchLive: 'Қазір {round}-раунд',
    votes: 'Көрермендер дауысы: {p1}% – {p2}% ({n})',
    live: 'Өтуде',
    methodScore: 'ұпай бойынша',
    methodShootoff: 'қосымша атуда',
    overlayShootoff: 'Қосымша атуда жеңді',
    methodMeasured: 'ең жақын жебе бойынша',
    methodJudged: 'төрешілер шешімімен',
    methodBye: 'қарсылассыз',
    methodWalkover: 'қарсылас шықпады',
    methodLegacy: 'хаттама бойынша',
    share: 'Бөлісу',
    copied: 'Сілтеме көшірілді',
    openApp: 'Nysana Live-та ашу',
    language: 'Тіл',
    ogDescription: 'Нәтижелер: іріктеу, тор және қорытынды',
  },
  ru: {
    notFound: 'Турнир не найден',
    notFoundHint: 'Проверьте ссылку или откройте список всех турниров.',
    allTournaments: 'Все турниры',
    notConfigured: 'Страница ещё не подключена к серверу.',
    loadFailed: 'Не удалось загрузить результаты. Обновите страницу чуть позже.',
    statusLive: 'Идёт',
    statusUpcoming: 'Скоро',
    statusFinished: 'Завершён',
    updatedAt: 'Обновлено в {time}',
    autoRefresh: 'Страница обновляется сама раз в минуту',
    distance: 'Дистанция: {distance}',
    programs: 'Программы',
    tabQualification: 'Квалификация',
    tabBracket: 'Сетка',
    tabResults: 'Итоги',
    qualificationEmpty: 'Квалификация ещё не началась',
    bracketEmpty: 'Сетка ещё не составлена',
    resultsEmpty: 'Итоговые места появятся, когда закончится сетка',
    columnPlace: 'Место',
    columnAthlete: 'Спортсмен',
    columnTotal: 'Очки',
    qualified: 'Прошёл в сетку',
    tie: 'Делёж места',
    seed: 'Посев {seed}',
    roundFinal: 'Финал',
    roundSemifinal: 'Полуфинал',
    roundBronze: 'Матч за 3-е место',
    roundFraction: '1/{denominator} финала',
    athleteHidden: 'Участник № {bib}',
    athleteUnknown: 'Участник',
    tbd: 'Определится позже',
    bye: 'Без соперника',
    matchLive: 'Сейчас раунд {round}',
    votes: 'Голоса зрителей: {p1}% – {p2}% ({n})',
    live: 'Идёт',
    methodScore: 'по очкам',
    methodShootoff: 'в перестрелке',
    overlayShootoff: 'Победа в перестрелке',
    methodMeasured: 'по ближней стреле',
    methodJudged: 'решением судей',
    methodBye: 'без соперника',
    methodWalkover: 'соперник не вышел',
    methodLegacy: 'по протоколу',
    share: 'Поделиться',
    copied: 'Ссылка скопирована',
    openApp: 'Открыть в Nysana Live',
    language: 'Язык',
    ogDescription: 'Результаты: квалификация, сетка и итоги',
  },
  en: {
    notFound: 'Tournament not found',
    notFoundHint: 'Check the link or see all tournaments.',
    allTournaments: 'All tournaments',
    notConfigured: 'This page is not connected to the server yet.',
    loadFailed: 'Could not load the results. Please reload the page a bit later.',
    statusLive: 'Live',
    statusUpcoming: 'Upcoming',
    statusFinished: 'Finished',
    updatedAt: 'Updated at {time}',
    autoRefresh: 'The page reloads itself every minute',
    distance: 'Distance: {distance}',
    programs: 'Events',
    tabQualification: 'Qualification',
    tabBracket: 'Bracket',
    tabResults: 'Results',
    qualificationEmpty: 'Qualification has not started yet',
    bracketEmpty: 'The bracket is not drawn yet',
    resultsEmpty: 'Final places appear when the bracket is finished',
    columnPlace: 'Place',
    columnAthlete: 'Athlete',
    columnTotal: 'Points',
    qualified: 'Qualified for the bracket',
    tie: 'Shared place',
    seed: 'Seed {seed}',
    roundFinal: 'Final',
    roundSemifinal: 'Semifinal',
    roundBronze: 'Bronze match',
    roundFraction: '1/{denominator} final',
    athleteHidden: 'Athlete No. {bib}',
    athleteUnknown: 'Athlete',
    tbd: 'To be decided',
    bye: 'Bye',
    matchLive: 'Round {round} now',
    votes: 'Spectators’ votes: {p1}% – {p2}% ({n})',
    live: 'Live',
    methodScore: 'on points',
    methodShootoff: 'in a shoot-off',
    overlayShootoff: 'Won in a shoot-off',
    methodMeasured: 'by the closest arrow',
    methodJudged: 'by the judges',
    methodBye: 'without an opponent',
    methodWalkover: 'opponent did not show',
    methodLegacy: 'from the protocol',
    share: 'Share',
    copied: 'Link copied',
    openApp: 'Open in Nysana Live',
    language: 'Language',
    ogDescription: 'Results: qualification, bracket and final places',
  },
};

const MONTHS = {
  kk: ['қаңтар', 'ақпан', 'наурыз', 'сәуір', 'мамыр', 'маусым', 'шілде', 'тамыз', 'қыркүйек', 'қазан', 'қараша', 'желтоқсан'],
  ru: ['января', 'февраля', 'марта', 'апреля', 'мая', 'июня', 'июля', 'августа', 'сентября', 'октября', 'ноября', 'декабря'],
  en: ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'],
};

/// A text of [lang] with `{name}` placeholders filled from [args].
export function t(lang, key, args = {}) {
  const text = (TEXTS[lang] ?? TEXTS.ru)[key] ?? TEXTS.ru[key] ?? key;
  return text.replace(/\{(\w+)\}/g, (_, k) => (k in args ? String(args[k]) : `{${k}}`));
}

/// «12 участников»: Russian plural forms; kk has one form; en has two.
export function participants(lang, count) {
  if (lang === 'kk') return `${count} қатысушы`;
  if (lang === 'en') return count === 1 ? '1 athlete' : `${count} athletes`;
  const n10 = count % 10;
  const n100 = count % 100;
  const word =
    n10 === 1 && n100 !== 11
      ? 'участник'
      : n10 >= 2 && n10 <= 4 && (n100 < 12 || n100 > 14)
        ? 'участника'
        : 'участников';
  return `${count} ${word}`;
}

/// The page's language: `?lang=` if valid, else the first of the browser's
/// Accept-Language we speak, else ru (most visitors are from Kazakhstan;
/// a foreign browser asks for en and gets it).
export function pickLanguage(queryLang, acceptLanguage) {
  if (LANGUAGES.includes(queryLang)) return queryLang;
  const wanted = String(acceptLanguage ?? '')
    .split(',')
    .map((part) => {
      const [tag, ...params] = part.trim().split(';');
      const q = params.map((p) => p.trim()).find((p) => p.startsWith('q='));
      return { lang: tag.trim().toLowerCase().split('-')[0], q: q ? Number(q.slice(2)) || 0 : 1 };
    })
    .filter((w) => w.lang)
    .sort((a, b) => b.q - a.q);
  for (const w of wanted) {
    if (w.q <= 0) continue;
    if (LANGUAGES.includes(w.lang)) return w.lang;
    if (w.lang === 'kz') return 'kk';
  }
  return wanted.length > 0 && wanted.some((w) => w.q > 0) ? 'en' : 'ru';
}

/// «9–12 декабря 2026», «30 ноября – 2 декабря 2026», «9 декабря 2026».
/// [from] and [to] are `YYYY-MM-DD` calendar days.
export function dateRange(lang, from, to) {
  const months = MONTHS[lang] ?? MONTHS.ru;
  const parse = (s) => {
    const m = /^(\d{4})-(\d{2})-(\d{2})/.exec(String(s ?? ''));
    return m ? { y: +m[1], m: +m[2], d: +m[3] } : null;
  };
  const a = parse(from);
  const b = parse(to) ?? a;
  if (!a) return '';
  const day = (x, withYear) => {
    if (lang === 'en') return `${months[x.m - 1]} ${x.d}${withYear ? `, ${x.y}` : ''}`;
    if (lang === 'kk') return `${withYear ? `${x.y} ж. ` : ''}${x.d} ${months[x.m - 1]}`;
    return `${x.d} ${months[x.m - 1]}${withYear ? ` ${x.y}` : ''}`;
  };
  const same = a.y === b.y && a.m === b.m && a.d === b.d;
  if (same) return day(a, true);
  if (lang === 'kk') {
    if (a.y === b.y && a.m === b.m) return `${a.y} ж. ${a.d}–${b.d} ${months[a.m - 1]}`;
    if (a.y === b.y) return `${a.y} ж. ${day(a, false)} – ${day(b, false)}`;
    return `${day(a, true)} – ${day(b, true)}`;
  }
  if (lang === 'en') {
    if (a.y === b.y && a.m === b.m) return `${months[a.m - 1]} ${a.d}–${b.d}, ${a.y}`;
    if (a.y === b.y) return `${day(a, false)} – ${day(b, false)}, ${a.y}`;
    return `${day(a, true)} – ${day(b, true)}`;
  }
  if (a.y === b.y && a.m === b.m) return `${a.d}–${b.d} ${months[a.m - 1]} ${a.y}`;
  if (a.y === b.y) return `${day(a, false)} – ${day(b, false)} ${a.y}`;
  return `${day(a, true)} – ${day(b, true)}`;
}
