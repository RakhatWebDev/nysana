// The web host's request handler (Cloudflare Pages, advanced mode): the
// public tournament page /t/<slug> rendered on the server, link previews
// for the app's /tournaments/<slug>, everything else the Flutter web app's
// static files (env.ASSETS).

import defaults from './config.mjs';
import { SLUG_RE, UUID_RE, loadSummary, loadTournament } from './data.mjs';
import { pickLanguage } from './i18n.mjs';
import { MATCH_ID_RE, OVERLAY_JS, OVERLAY_REFRESH_S, buildOverlay, renderOverlayPage } from './overlay.mjs';
import {
  SHARE_JS,
  esc,
  pagePath,
  previewOf,
  previewTags,
  renderMessagePage,
  renderTournamentPage,
} from './render.mjs';

const CSP = [
  "default-src 'none'",
  "style-src 'unsafe-inline'",
  "script-src 'self'",
  "img-src 'self'",
  "base-uri 'none'",
  "form-action 'none'",
  "frame-ancestors 'none'",
].join('; ');

/// The scoreboard plate may be framed by nothing either, but its live
/// script reads the page again (connect-src).
const OVERLAY_CSP = CSP.replace("img-src 'self'", "img-src 'self'; connect-src 'self'");

/// Seconds a rendered page may be served from the edge cache: short while
/// the tournament runs, longer once it is over.
export const CACHE_LIVE = 30;
export const CACHE_DONE = 300;

export function configOf(env) {
  return {
    apiUrl: env?.NYSANA_API_URL || defaults.apiUrl || '',
    anonKey: env?.NYSANA_ANON_KEY || defaults.anonKey || '',
  };
}

function html(body, status, maxAge, csp = CSP) {
  return new Response(body, {
    status,
    headers: {
      'Content-Type': 'text/html; charset=utf-8',
      'Content-Security-Policy': csp,
      'X-Content-Type-Options': 'nosniff',
      'Referrer-Policy': 'strict-origin-when-cross-origin',
      'Cache-Control': maxAge > 0 ? `public, max-age=${maxAge}` : 'no-store',
      Vary: 'Accept-Language',
    },
  });
}

/// `<title>` and preview tags of [preview] put into the app's index.html.
export function withPreview(indexHtml, { title, description, url, image, lang }) {
  const tags = previewTags({ title, description, url, image, lang });
  let out = indexHtml.replace(/<title>[\s\S]*?<\/title>/i, `<title>${esc(title)}</title>`);
  out = out.replace(/<meta name="description"[^>]*>\s*/i, '');
  return out.replace(/<\/head>/i, `${tags}\n</head>`);
}

async function tournamentPage(request, url, slug, env, deps) {
  const lang = pickLanguage(url.searchParams.get('lang'), request.headers.get('Accept-Language'));
  const rawProgram = url.searchParams.get('p');
  const program = rawProgram && UUID_RE.test(rawProgram) ? rawProgram : null;
  const config = configOf(env);
  if (!config.apiUrl || !config.anonKey) {
    return html(renderMessagePage({ lang, kind: 'notConfigured' }), 503, 0);
  }

  const cache = deps.cache;
  const cacheKey = new Request(`${url.origin}${pagePath(slug, { program, lang })}`);
  if (cache) {
    const hit = await cache.match(cacheKey);
    if (hit) return hit;
  }

  let data;
  try {
    data = await loadTournament({ ...config, fetchImpl: deps.fetch }, slug);
  } catch (e) {
    deps.log?.(e);
    return html(renderMessagePage({ lang, kind: 'loadFailed' }), 502, 0);
  }
  if (!data) return html(renderMessagePage({ lang, kind: 'notFound' }), 404, 60);

  const live = data.tournament.status === 'running';
  const res = html(
    renderTournamentPage({ data, lang, program, origin: url.origin, now: deps.now() }),
    200,
    live ? CACHE_LIVE : CACHE_DONE,
  );
  if (cache) deps.waitUntil(cache.put(cacheKey, res.clone()));
  return res;
}

/// /o/<slug>/<matchId>: the scoreboard plate for OBS and editing (T53).
async function overlayPage(request, url, slug, matchId, env, deps) {
  const lang = pickLanguage(url.searchParams.get('lang'), request.headers.get('Accept-Language'));
  const rawRound = url.searchParams.get('round');
  const upTo = rawRound != null && /^\d{1,2}$/.test(rawRound) ? Number(rawRound) : null;
  const green = url.searchParams.get('bg') === 'green';
  const page = (overlay, status, maxAge, refresh = false) =>
    html(renderOverlayPage({ overlay, lang, green, refresh }), status, maxAge, OVERLAY_CSP);
  const config = configOf(env);
  if (!config.apiUrl || !config.anonKey) return page(null, 503, 0);

  const q = new URLSearchParams({ lang });
  if (upTo != null) q.set('round', String(upTo));
  if (green) q.set('bg', 'green');
  const cache = deps.cache;
  const cacheKey = new Request(`${url.origin}/o/${encodeURIComponent(slug)}/${matchId}?${q}`);
  if (cache) {
    const hit = await cache.match(cacheKey);
    if (hit) return hit;
  }
  let data;
  try {
    data = await loadTournament({ ...config, fetchImpl: deps.fetch }, slug);
  } catch (e) {
    deps.log?.(e);
    return page(null, 502, 0);
  }
  const overlay = data ? buildOverlay(data, matchId, lang, upTo) : null;
  if (!overlay) return page(null, 404, 60);
  const live = data.tournament.status === 'running' && upTo == null;
  const res = page(overlay, 200, live ? OVERLAY_REFRESH_S : CACHE_DONE, live);
  if (cache) deps.waitUntil(cache.put(cacheKey, res.clone()));
  return res;
}

async function appPageWithPreview(request, url, slug, env, deps) {
  const page = await env.ASSETS.fetch(request);
  const type = page.headers.get('Content-Type') ?? '';
  if (!page.ok || !type.includes('text/html')) return page;
  const config = configOf(env);
  if (!config.apiUrl || !config.anonKey) return page;
  let summary = null;
  try {
    summary = await loadSummary({ ...config, fetchImpl: deps.fetch }, slug);
  } catch (e) {
    deps.log?.(e);
  }
  if (!summary) return page;
  const lang = pickLanguage(null, request.headers.get('Accept-Language'));
  const preview = previewOf(summary, lang, 0);
  const body = withPreview(await page.text(), {
    title: `${preview.title} — Nysana Live`,
    description: preview.summary,
    // The preview points to the light public page, which opens anywhere.
    url: `${url.origin}${pagePath(slug)}`,
    image: `${url.origin}/icons/Icon-512.png`,
    lang,
  });
  const headers = new Headers(page.headers);
  headers.delete('Content-Length');
  headers.delete('ETag');
  headers.set('Cache-Control', 'no-cache');
  return new Response(body, { status: page.status, headers });
}

/// Handles one request. [deps]: fetch, now, cache (or null), waitUntil,
/// log — the Worker's own in production, fakes in tests.
export async function handle(request, env, deps) {
  const url = new URL(request.url);
  const path = url.pathname;
  const isRead = request.method === 'GET' || request.method === 'HEAD';

  if (isRead && path === '/t/share.js') {
    return new Response(SHARE_JS, {
      headers: {
        'Content-Type': 'text/javascript; charset=utf-8',
        'Cache-Control': 'public, max-age=3600',
        'X-Content-Type-Options': 'nosniff',
      },
    });
  }
  if (isRead && path === '/o/overlay.js') {
    return new Response(OVERLAY_JS, {
      headers: {
        'Content-Type': 'text/javascript; charset=utf-8',
        'Cache-Control': 'public, max-age=3600',
        'X-Content-Type-Options': 'nosniff',
      },
    });
  }
  const o = /^\/o\/([^/]+)\/([^/]+)\/?$/.exec(path);
  if (isRead && o) {
    let slug;
    try {
      slug = decodeURIComponent(o[1]).toLowerCase();
    } catch {
      slug = '';
    }
    if (!SLUG_RE.test(slug) || !MATCH_ID_RE.test(o[2])) {
      const lang = pickLanguage(url.searchParams.get('lang'), null);
      return html(renderOverlayPage({ overlay: null, lang }), 404, 60, OVERLAY_CSP);
    }
    return overlayPage(request, url, slug, o[2], env, deps);
  }
  if (isRead && (path === '/t' || path === '/t/')) {
    return Response.redirect(`${url.origin}/tournaments`, 302);
  }
  const t = /^\/t\/([^/]+)\/?$/.exec(path);
  if (isRead && t) {
    let slug;
    try {
      slug = decodeURIComponent(t[1]).toLowerCase();
    } catch {
      slug = '';
    }
    if (!SLUG_RE.test(slug)) {
      const lang = pickLanguage(url.searchParams.get('lang'), request.headers.get('Accept-Language'));
      return html(renderMessagePage({ lang, kind: 'notFound' }), 404, 60);
    }
    return tournamentPage(request, url, slug, env, deps);
  }
  const app = /^\/tournaments\/([a-z0-9][a-z0-9-]{0,99})\/?$/.exec(path);
  if (request.method === 'GET' && app) {
    return appPageWithPreview(request, url, app[1], env, deps);
  }
  return env.ASSETS.fetch(request);
}
