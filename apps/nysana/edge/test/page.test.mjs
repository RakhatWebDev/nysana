import assert from 'node:assert/strict';
import { test } from 'node:test';

import { dateRange, participants, pickLanguage } from '../i18n.mjs';
import { esc, renderMessagePage, renderTournamentPage } from '../render.mjs';
import { buildProgramView, defaultSection, entryName, entryTeam, roundName, voteShares } from '../view.mjs';
import { C1, C2, sampleData } from './fixture.mjs';

const NOW = new Date('2026-10-10T07:30:00Z');
const render = (opts = {}) =>
  renderTournamentPage({ data: sampleData(), lang: 'ru', program: null, origin: 'https://nysana-live.pages.dev', now: NOW, ...opts });

test('language: ?lang wins, then Accept-Language, foreign browsers get en, none gets ru', () => {
  assert.equal(pickLanguage('kk', 'en-US'), 'kk');
  assert.equal(pickLanguage('xx', 'ru-RU,ru;q=0.9,en;q=0.8'), 'ru');
  assert.equal(pickLanguage(null, 'de-DE,de;q=0.9,en;q=0.5'), 'en');
  assert.equal(pickLanguage(null, 'fr-FR'), 'en');
  assert.equal(pickLanguage(null, 'kk-KZ'), 'kk');
  assert.equal(pickLanguage(null, 'en;q=0.3,kk;q=0.9'), 'kk');
  assert.equal(pickLanguage(null, ''), 'ru');
  assert.equal(pickLanguage(null, null), 'ru');
});

test('dates in three languages', () => {
  assert.equal(dateRange('ru', '2026-10-09', '2026-10-12'), '9–12 октября 2026');
  assert.equal(dateRange('en', '2026-10-09', '2026-10-12'), 'October 9–12, 2026');
  assert.equal(dateRange('kk', '2026-10-09', '2026-10-12'), '2026 ж. 9–12 қазан');
  assert.equal(dateRange('ru', '2026-11-30', '2026-12-02'), '30 ноября – 2 декабря 2026');
  assert.equal(dateRange('ru', '2027-01-25', '2027-01-25'), '25 января 2027');
  assert.equal(dateRange('ru', 'nonsense', null), '');
});

test('Russian plural of participants', () => {
  assert.deepEqual([1, 2, 5, 11, 21, 22, 112].map((n) => participants('ru', n)), [
    '1 участник',
    '2 участника',
    '5 участников',
    '11 участников',
    '21 участник',
    '22 участника',
    '112 участников',
  ]);
  assert.equal(participants('en', 1), '1 athlete');
});

test('names follow entry_display: published, hidden with bib, hidden without bib, team', () => {
  const d = sampleData();
  const byId = Object.fromEntries(d.entries.map((e) => [e.entry_id, e]));
  assert.equal(entryName(byId.e1, 'ru'), 'Ахметов Ерлан');
  assert.equal(entryName(byId.e1, 'en'), 'Akhmetov Yerlan');
  assert.equal(entryName(byId.e4, 'ru'), 'Участник № 10');
  assert.equal(entryName(byId.e4, 'en'), 'Athlete No. 10');
  assert.equal(entryName(byId.e6, 'ru'), 'Участник');
  assert.equal(entryName({ display: { ru: 'Сборная Атырау' } }, 'ru'), 'Сборная Атырау');
  assert.equal(entryName(null, 'kk'), 'Қатысушы');
  assert.equal(entryTeam(byId.e1, 'ru'), 'Атырау');
  assert.equal(entryTeam(byId.e2, 'en'), 'Kyrgyzstan · KGZ');
});

test('round names', () => {
  assert.equal(roundName('ru', 'main', 4, 4), 'Финал');
  assert.equal(roundName('ru', 'main', 3, 4), 'Полуфинал');
  assert.equal(roundName('ru', 'main', 1, 4), '1/8 финала');
  assert.equal(roundName('en', 'third', 4, 4), 'Bronze match');
});

test('programme view: qualification by rank then bib, bracket rounds, places', () => {
  const v = buildProgramView(sampleData(), C1);
  assert.deepEqual(v.qualification.map((l) => l.standing.entry_id), ['e1', 'e2', 'e3', 'e4']);
  assert.equal(v.mainRounds, 2);
  assert.deepEqual(v.bracket.map((r) => `${r.kind}${r.round}:${r.matches.length}`), ['main1:2', 'main2:1', 'third2:1']);
  assert.deepEqual(v.places.map((p) => p.place), [1, 2, 3, 4]);
  assert.equal(v.entryCount, 4);
  assert.equal(defaultSection(v), 'results');
  const v2 = buildProgramView(sampleData(), C2);
  assert.deepEqual(v2.qualification.map((l) => l.standing.entry_id), ['e5', 'e6']);
  assert.equal(defaultSection(v2), 'qualification');
});

test('page: header, programmes, sections, results first when finished', () => {
  const html = render();
  assert.match(html, /<html lang="ru">/);
  assert.match(html, /<h1>ALTYN ORDA Атырау 2026<\/h1>/);
  assert.match(html, /9–12 октября 2026 · Атырау/);
  assert.match(html, /Завершён/);
  assert.match(html, /Пута · Мужчины/);
  assert.match(html, /Пута · Женщины/);
  assert.match(html, /4 участника · Дистанция: 30 m/);
  assert.ok(html.indexOf('id="results"') < html.indexOf('id="bracket"'));
  assert.ok(html.indexOf('id="bracket"') < html.indexOf('id="qualification"'));
  assert.match(html, /Полуфинал/);
  assert.match(html, /Финал/);
  assert.match(html, /Матч за 3-е место/);
  assert.match(html, /в перестрелке/);
  assert.match(html, /соперник не вышел/);
  assert.match(html, /Участник № 10/);
  assert.match(html, /Кыргызстан · KGZ/);
  assert.match(html, /<td class="pl">3=<\/td>|<span class="medal">3=<\/span>/);
  assert.doesNotMatch(html, /http-equiv="refresh"/);
});

test('page: every database value is escaped', () => {
  const html = render();
  assert.doesNotMatch(html, /<b>Хакер<\/b>/);
  assert.match(html, /&lt;b&gt;Хакер&lt;\/b&gt; Тест/);
  const evil = sampleData({ tournament: { name: { ru: '"><script>alert(1)</script>' }, venue: '<img src=x>' } });
  const page = renderTournamentPage({ data: evil, lang: 'ru', program: null, origin: 'https://x.dev', now: NOW });
  assert.doesNotMatch(page, /<script>alert/);
  assert.doesNotMatch(page, /<img src=x>/);
  assert.equal(esc(`<'&">`), '&lt;&#39;&amp;&quot;&gt;');
});

test('page: link preview tags', () => {
  const html = render({ lang: 'en' });
  assert.match(html, /<meta property="og:title" content="ALTYN ORDA Atyrau 2026">/);
  assert.match(html, /<meta property="og:description" content="October 9–12, 2026 · Атырау · Finished\. Results: qualification, bracket and final places">/);
  assert.match(html, /<meta property="og:url" content="https:\/\/nysana-live\.pages\.dev\/t\/altyn-orda-atyrau-2026\?lang=en">/);
  assert.match(html, /<meta property="og:image" content="https:\/\/nysana-live\.pages\.dev\/icons\/Icon-512\.png">/);
  assert.match(html, /<meta name="twitter:card" content="summary">/);
  assert.match(html, /hreflang="kk"/);
  assert.match(html, /"@type":"SportsEvent"/);
});

test('page: another programme by ?p, hidden names in the second one', () => {
  const html = render({ program: C2 });
  assert.match(html, new RegExp(`href="/t/altyn-orda-atyrau-2026\\?p=${C2}&amp;lang=ru" class="on"`));
  assert.match(html, /<h2>Пута · Женщины<\/h2>/);
  assert.match(html, /Участник № 7/);
  assert.match(html, /Сетка ещё не составлена/);
  assert.ok(html.indexOf('id="qualification"') < html.indexOf('id="results"'));
  // An unknown programme falls back to the first.
  assert.match(render({ program: 'nope' }), /<h2>Пута · Мужчины<\/h2>/);
});

test('page: a live tournament refreshes itself and says when it was read', () => {
  const data = sampleData({ tournament: { status: 'running' } });
  data.matches[2] = { ...data.matches[2], status: 'in_progress', winner_entry: null, live: { round: 3 } };
  const html = renderTournamentPage({ data, lang: 'ru', program: null, origin: 'https://x.dev', now: NOW });
  assert.match(html, /<meta http-equiv="refresh" content="60">/);
  assert.match(html, /class="chip live">Идёт/);
  assert.match(html, /Обновлено в 12:30/); // Asia/Atyrau is UTC+5
  assert.match(html, /Сейчас раунд 3/);
});

test('page: spectators\' vote shares under a match, none without votes', () => {
  const data = sampleData();
  data.votes = [
    { match_id: 'm3', votes1: 2, votes2: 1 },
    { match_id: 'm1', votes1: 0, votes2: 0 },
  ];
  const html = renderTournamentPage({ data, lang: 'ru', program: null, origin: 'https://x.dev', now: NOW });
  assert.match(html, /Голоса зрителей: 67% – 33% \(3\)/);
  assert.equal(html.match(/class="how vote"/g).length, 1);
  assert.doesNotMatch(render(), /Голоса зрителей/);
  assert.deepEqual(voteShares({ votes1: 1, votes2: 2 }), { p1: 33, p2: 67, total: 3 });
  assert.equal(voteShares({}), null);
});

test('message pages', () => {
  assert.match(renderMessagePage({ lang: 'en', kind: 'notFound' }), /Tournament not found/);
  assert.match(renderMessagePage({ lang: 'ru', kind: 'loadFailed' }), /Не удалось загрузить/);
  assert.match(renderMessagePage({ lang: 'ru', kind: 'notFound' }), /noindex/);
});
