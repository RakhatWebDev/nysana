import assert from 'node:assert/strict';
import { test } from 'node:test';

import { CACHE_DONE, CACHE_LIVE, handle, withPreview } from '../app.mjs';
import { fakeRest, sampleData } from './fixture.mjs';

const ENV_CONFIG = { NYSANA_API_URL: 'https://db.example.co', NYSANA_ANON_KEY: 'anon-key' };
const INDEX = `<!DOCTYPE html><html><head><meta charset="UTF-8"><meta name="description" content="Nysana Live"><title>Nysana Live</title></head><body></body></html>`;

function env(extra = {}) {
  const assets = [];
  return {
    ...ENV_CONFIG,
    ASSETS: {
      seen: assets,
      fetch: async (req) => {
        assets.push(new URL(req.url).pathname);
        return new Response(INDEX, { headers: { 'Content-Type': 'text/html; charset=utf-8', ETag: 'x' } });
      },
    },
    ...extra,
  };
}

function deps(data, opts = {}) {
  const rest = fakeRest(data, opts);
  const store = new Map();
  const cache = opts.cache
    ? {
        match: async (req) => store.get(req.url)?.clone(),
        put: async (req, res) => void store.set(req.url, res),
      }
    : null;
  const pending = [];
  return {
    rest,
    store,
    pending,
    fetch: rest.impl,
    now: () => new Date('2026-10-10T07:30:00Z'),
    cache,
    waitUntil: (p) => pending.push(p),
    log: () => {},
  };
}

const get = (path, headers = {}) => new Request(`https://nysana-live.pages.dev${path}`, { headers });

test('/t/<slug> is rendered on the server with the anon key', async () => {
  const d = deps(sampleData());
  const res = await handle(get('/t/altyn-orda-atyrau-2026', { 'Accept-Language': 'en' }), env(), d);
  assert.equal(res.status, 200);
  assert.match(res.headers.get('Content-Type'), /text\/html/);
  assert.match(res.headers.get('Content-Security-Policy'), /script-src 'self'/);
  assert.equal(res.headers.get('Cache-Control'), `public, max-age=${CACHE_DONE}`);
  const body = await res.text();
  assert.match(body, /<html lang="en">/);
  assert.match(body, /Akhmetov Yerlan/);
  const first = d.rest.seen[0];
  assert.match(first.url, /^https:\/\/db\.example\.co\/rest\/v1\/public_tournament\?/);
  assert.equal(first.init.headers.apikey, 'anon-key');
  assert.equal(first.init.headers.Authorization, 'Bearer anon-key');
});

test('a running tournament is cached only briefly', async () => {
  const res = await handle(get('/t/altyn-orda-atyrau-2026'), env(), deps(sampleData({ tournament: { status: 'running' } })));
  assert.equal(res.headers.get('Cache-Control'), `public, max-age=${CACHE_LIVE}`);
});

test('the edge cache serves a second request without reading the database', async () => {
  const d = deps(sampleData(), { cache: true });
  await handle(get('/t/altyn-orda-atyrau-2026?lang=ru'), env(), d);
  await Promise.all(d.pending);
  const calls = d.rest.seen.length;
  const again = await handle(get('/t/altyn-orda-atyrau-2026?lang=ru'), env(), d);
  assert.equal(again.status, 200);
  assert.equal(d.rest.seen.length, calls);
});

test('unknown slug → 404 page; an invalid one does not reach the database', async () => {
  const d = deps(sampleData());
  const res = await handle(get('/t/no-such-tournament'), env(), d);
  assert.equal(res.status, 404);
  assert.match(await res.text(), /Турнир не найден/);

  const d2 = deps(sampleData());
  const bad = await handle(get('/t/%3Cscript%3E'), env(), d2);
  assert.equal(bad.status, 404);
  assert.equal(d2.rest.seen.length, 0);
});

test('a database failure shows a calm error page, not a stack', async () => {
  const res = await handle(get('/t/altyn-orda-atyrau-2026'), env(), deps(sampleData(), { fail: true }));
  assert.equal(res.status, 502);
  const body = await res.text();
  assert.match(body, /Не удалось загрузить/);
  assert.doesNotMatch(body, /boom/);
});

test('without configuration the page says so', async () => {
  const e = env({ NYSANA_API_URL: '', NYSANA_ANON_KEY: '' });
  const res = await handle(get('/t/altyn-orda-atyrau-2026'), e, deps(sampleData()));
  assert.equal(res.status, 503);
});

test('a bad ?p is ignored, not sent to the database', async () => {
  const d = deps(sampleData());
  const res = await handle(get("/t/altyn-orda-atyrau-2026?p=1'or'1"), env(), d);
  assert.equal(res.status, 200);
  assert.ok(d.rest.seen.every((s) => !decodeURIComponent(s.url).includes("'or'")));
});

test('/t/share.js, /t → /tournaments, other paths → the app', async () => {
  const js = await handle(get('/t/share.js'), env(), deps(sampleData()));
  assert.match(js.headers.get('Content-Type'), /javascript/);
  assert.match(await js.text(), /navigator\.share/);

  const redirect = await handle(get('/t/'), env(), deps(sampleData()));
  assert.equal(redirect.status, 302);
  assert.equal(redirect.headers.get('Location'), 'https://nysana-live.pages.dev/tournaments');

  const e = env();
  await handle(get('/main.dart.js'), e, deps(sampleData()));
  await handle(get('/p/KZ-10001'), e, deps(sampleData()));
  assert.deepEqual(e.ASSETS.seen, ['/main.dart.js', '/p/KZ-10001']);
});

test("the app's /tournaments/<slug> gets a preview pointing to the public page", async () => {
  const e = env();
  const res = await handle(get('/tournaments/altyn-orda-atyrau-2026', { 'Accept-Language': 'ru' }), e, deps(sampleData()));
  assert.equal(res.status, 200);
  assert.equal(res.headers.get('ETag'), null);
  const body = await res.text();
  assert.match(body, /<title>ALTYN ORDA Атырау 2026 — Nysana Live<\/title>/);
  assert.match(body, /<meta property="og:url" content="https:\/\/nysana-live\.pages\.dev\/t\/altyn-orda-atyrau-2026">/);
  assert.match(body, /og:description" content="9–12 октября 2026 · Атырау · Завершён"/);
  assert.equal((body.match(/name="description"/g) ?? []).length, 1);

  // Unknown tournament: the app page as it is.
  const plain = await handle(get('/tournaments/nope'), env(), deps(sampleData()));
  assert.equal(await plain.text(), INDEX);
});

test('withPreview escapes the title', () => {
  const out = withPreview(INDEX, { title: '</title><script>', description: 'd', url: 'u', image: null, lang: 'ru' });
  assert.match(out, /<title>&lt;\/title&gt;&lt;script&gt;<\/title>/);
});
