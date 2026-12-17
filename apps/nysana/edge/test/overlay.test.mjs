import assert from 'node:assert/strict';
import { test } from 'node:test';

import { CACHE_DONE, handle } from '../app.mjs';
import { OVERLAY_REFRESH_S, buildOverlay, renderOverlayPage } from '../overlay.mjs';
import { fakeRest, sampleData } from './fixture.mjs';

const ENV = {
  NYSANA_API_URL: 'https://db.example.co',
  NYSANA_ANON_KEY: 'anon-key',
  ASSETS: { fetch: async () => new Response('app') },
};

function deps(data) {
  const rest = fakeRest(data);
  return { rest, fetch: rest.impl, now: () => new Date(), cache: null, waitUntil: () => {}, log: () => {} };
}

const get = (path) => new Request(`https://nysana-live.pages.dev${path}`);

test('the plate shows seeds, names, round scores, total and the winner', () => {
  const o = buildOverlay(sampleData(), 'm1', 'ru');
  assert.equal(o.round, 'Полуфинал');
  assert.deepEqual(o.sides[0].rounds, [28, 29, 27]);
  assert.equal(o.sides[0].total, 6);
  assert.equal(o.sides[0].seed, 1);
  assert.equal(o.sides[1].seed, 4);
  assert.equal(o.sides[0].winner, true);
  assert.equal(o.sides[1].winner, false);
  assert.equal(o.frozen, false);
  const html = renderOverlayPage({ overlay: o, lang: 'ru' });
  assert.match(html, /<div class="row win">/);
  assert.match(html, /Akhmetov|Ахметов/);
  assert.doesNotMatch(html, /overlay\.js/, 'a closed tournament page does not refresh itself');
});

test('?round=N freezes the plate: rounds so far, sum as total, no winner yet', () => {
  const o = buildOverlay(sampleData(), 'm1', 'ru', 2);
  assert.deepEqual(o.sides[0].rounds, [28, 29]);
  assert.deepEqual(o.sides[1].rounds, [25, 26]);
  assert.equal(o.sides[0].total, 57);
  assert.equal(o.sides[1].total, 51);
  assert.equal(o.sides[0].winner, false);
  assert.equal(o.frozen, true);
  const before = buildOverlay(sampleData(), 'm1', 'ru', 0);
  assert.deepEqual(before.sides[0].rounds, []);
  assert.equal(before.sides[0].total, null);
  const last = buildOverlay(sampleData(), 'm1', 'ru', 3);
  assert.equal(last.sides[0].winner, true);
});

test('a shoot-off win is said under the plate', () => {
  const o = buildOverlay(sampleData(), 'm2', 'kk');
  assert.equal(o.shootoff, true);
  assert.match(renderOverlayPage({ overlay: o, lang: 'kk' }), /Қосымша атуда жеңді/);
});

test('names are escaped', () => {
  const data = sampleData();
  data.entries[0].display = { family_name: '<b>X</b>', given_name: '' };
  const html = renderOverlayPage({ overlay: buildOverlay(data, 'm1', 'ru'), lang: 'ru' });
  assert.doesNotMatch(html, /<b>X<\/b>/);
  assert.match(html, /&lt;b&gt;X/);
});

test('/o/<slug>/<match> serves the plate; a live match refreshes itself', async () => {
  const done = await handle(get('/o/altyn-orda-atyrau-2026/m1?lang=ru'), ENV, deps(sampleData()));
  assert.equal(done.status, 200);
  assert.equal(done.headers.get('Cache-Control'), `public, max-age=${CACHE_DONE}`);
  assert.match(await done.text(), /id="plate"/);

  const data = sampleData({ tournament: { status: 'running' } });
  data.matches[2] = { ...data.matches[2], status: 'in_progress', winner_entry: null, live: { round: 3 } };
  const live = await handle(get('/o/altyn-orda-atyrau-2026/m3?lang=ru'), ENV, deps(data));
  assert.equal(live.headers.get('Cache-Control'), `public, max-age=${OVERLAY_REFRESH_S}`);
  assert.match(live.headers.get('Content-Security-Policy'), /connect-src 'self'/);
  const body = await live.text();
  assert.match(body, /\/o\/overlay\.js/);
  assert.match(body, /Сейчас 3-й раунд|3/);

  const frozen = await handle(get('/o/altyn-orda-atyrau-2026/m3?round=1&bg=green'), ENV, deps(data));
  const fb = await frozen.text();
  assert.doesNotMatch(fb, /overlay\.js/);
  assert.match(fb, /class="green"/);
});

test('unknown match or bad ids → empty transparent 404 without reading the database', async () => {
  const d = deps(sampleData());
  const miss = await handle(get('/o/altyn-orda-atyrau-2026/nope'), ENV, d);
  assert.equal(miss.status, 404);
  assert.doesNotMatch(await miss.text(), /id="plate"/);
  const d2 = deps(sampleData());
  const bad = await handle(get('/o/altyn-orda-atyrau-2026/%3Cx%3E'), ENV, d2);
  assert.equal(bad.status, 404);
  assert.equal(d2.rest.seen.length, 0);
});

test('/o/overlay.js is served as a script', async () => {
  const res = await handle(get('/o/overlay.js'), ENV, deps(sampleData()));
  assert.match(res.headers.get('Content-Type'), /javascript/);
  assert.match(await res.text(), /DOMParser/);
});
