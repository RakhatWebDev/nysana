// Агрегаты report.sql → то, что показывает страница. Чистые функции, тесты —
// model.test.mjs (node --test tools/annual_report/).
export const DISCIPLINE = { jamby: 'Жамбы', qalqan: 'Қалқан', qalqan_tr: 'Қалқан түрік', puta: 'Пута', orta_asia: '«Орта Азия»' };
export const SEX = { m: 'мужчины', f: 'женщины', x: 'смешанная' };
const ORDER = ['puta', 'qalqan', 'qalqan_tr', 'jamby', 'orta_asia'];
const AGES = [['u18', 'до 18'], ['18_29', '18–29'], ['30_44', '30–44'], ['45_59', '45–59'], ['60p', '60 и старше']];
const COUNTRY = { Kazakhstan: 'Казахстан', Russia: 'Россия', Turkey: 'Турция', Kyrgyzstan: 'Кыргызстан', Malaysia: 'Малайзия', Iran: 'Иран', Uzbekistan: 'Узбекистан', 'Northern Cyprus': 'Северный Кипр', 'South Korea': 'Корея', Japan: 'Япония', Mongolia: 'Монголия', Thailand: 'Таиланд', UAE: 'ОАЭ', 'United Kingdom': 'Великобритания', India: 'Индия', Italy: 'Италия', France: 'Франция', Hungary: 'Венгрия', China: 'Китай', KZ: 'Казахстан', RU: 'Россия', UZ: 'Узбекистан', KG: 'Кыргызстан', TR: 'Турция', HU: 'Венгрия', KR: 'Корея', MN: 'Монголия', IR: 'Иран', IN: 'Индия', GB: 'Великобритания', FR: 'Франция', MA: 'Марокко', TJ: 'Таджикистан', TM: 'Туркменистан', AZ: 'Азербайджан', CN: 'Китай', DE: 'Германия', US: 'США' };
export const BRACKET = 32;

export function qualRow(x) {
  const totals = [...(x.totals || [])].sort((a, b) => b - a);
  const nz = totals.filter((t) => t > 0);
  const maxPossible = (x.ends || 0) * (x.arrows || 0) * (x.max_zone || 1);
  const cut = totals.length > BRACKET ? totals[BRACKET - 1] : null;
  return {
    discipline: x.discipline, sex: x.sex,
    name: DISCIPLINE[x.discipline] || x.discipline, sexName: SEX[x.sex] || '',
    ends: x.ends, arrows: x.arrows, max_zone: x.max_zone || 1,
    n: totals.length, max: totals[0] ?? 0, max_possible: maxPossible || Math.max(1, totals[0] ?? 1),
    totals, zeros: totals.length - nz.length, median_nz: median(nz),
    cut, above: cut == null ? 0 : totals.filter((t) => t > cut).length,
    atCut: cut == null ? 0 : totals.filter((t) => t === cut).length,
  };
}

export function median(a) {
  if (!a.length) return 0;
  const s = [...a].sort((x, y) => x - y), h = s.length >> 1;
  return s.length % 2 ? s[h] : (s[h - 1] + s[h]) / 2;
}

// Самая плотная граница прохода: больше всего лучников с одинаковым итогом
// борются за последние места сетки.
export function cutStory(q) {
  const c = q.filter((x) => x.cut != null && x.atCut > 1).sort((a, b) => b.atCut - a.atCut)[0];
  if (!c) return null;
  const places = BRACKET - c.above;
  return { big: `${c.atCut} на ${places}`, text: `лучников с итогом ${c.cut} из ${c.max_possible} разыгрывали последние ${places} мест сетки в ${c.name} (${c.sexName}) — самая плотная граница года` };
}

export function model(r) {
  const qual = (r.qualification || []).map(qualRow)
    .filter((x) => x.n > 0)
    .sort((a, b) => ORDER.indexOf(a.discipline) - ORDER.indexOf(b.discipline) || (a.sex < b.sex ? 1 : -1));
  const p = r.people || {};
  const total = p.total || 0;
  const multi = Object.entries(p.disciplines_per_person || {}).filter(([k]) => Number(k) > 1).reduce((s, [, v]) => s + v, 0);
  const ageMax = Math.max(1, ...AGES.map(([k]) => p.by_age?.[k] || 0));
  const ages = p.by_age ? AGES.filter(([k]) => p.by_age[k]).map(([k, label]) => ({ label, n: p.by_age[k], w: (100 * p.by_age[k]) / ageMax })) : [];
  const cEntries = Object.entries(p.by_country || {}).sort((a, b) => b[1] - a[1]);
  const cMax = Math.max(1, ...cEntries.map(([, v]) => v));
  const countries = cEntries.slice(0, 20).map(([k, n]) => ({ label: COUNTRY[k] || (k === '?' ? 'не указана' : k), n, w: (100 * n) / cMax }));
  const mt = r.matches || {};
  const margins = mt.margins || {};
  const scored = Object.values(margins).reduce((s, v) => s + v, 0);
  const closeN = (margins['0'] || 0) + (margins['1'] || 0);
  const pub = r.tournaments?.list || [];
  const women = p.by_sex?.f || 0;
  return {
    year: r.year,
    generated: String(r.generated_at || '').slice(0, 10).split('-').reverse().join('.'),
    tournaments: { total: r.tournaments?.total || 0, list: pub },
    tournamentLabel: pub.length === 1 ? (pub[0].name?.ru || pub[0].name?.kk || pub[0].slug) : `${pub.length} опубликованных турниров`,
    qual,
    qualHeadline: qual.length ? headlineQual(qual) : '',
    cutStory: cutStory(qual),
    people: { ...p, total, multi, countries: cEntries.filter(([k]) => k !== '?').length, home: (p.by_country?.Kazakhstan || 0) + (p.by_country?.KZ || 0) },
    peopleHeadline: total ? (women ? `Каждый ${Math.round(total / women) === 3 ? 'третий' : `${Math.round(total / women)}-й`} лучник — женщина` : `${total} лучников`) : '',
    ages, countries,
    matches: mt,
    close: scored ? { n: closeN, of: scored } : null,
    matchHeadline: mt.seeded_decided ? `Посев не гарантирует победу: ${Math.round((100 * mt.upsets) / mt.seeded_decided)}% матчей выиграл аутсайдер` : 'Матчи плей-офф',
  };
}

function headlineQual(q) {
  const j = q.filter((x) => x.discipline === 'jamby');
  const others = q.filter((x) => x.discipline !== 'jamby');
  const rate = (xs) => xs.reduce((s, x) => s + x.median_nz / x.max_possible, 0) / xs.length;
  if (j.length && others.length) {
    const r1 = Math.round(100 * rate(j)), r2 = Math.round(100 * rate(others));
    if (r1 < r2) return `Жамбы — самая трудная мишень: типичный лучник попадает в ${r1}% выстрелов против ${r2}% в остальных`;
  }
  return 'Квалификация: кто сколько попал';
}
