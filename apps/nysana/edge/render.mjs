// HTML of the public tournament page. Pure: takes the rows and the
// request's choices, returns a string. Every value from the database goes
// through esc().

import { LANGUAGES, dateRange, participants, t } from './i18n.mjs';
import {
  buildProgramView,
  defaultSection,
  entryName,
  entryTeam,
  isLive,
  localized,
  methodText,
  programLabel,
  roundName,
  statusText,
} from './view.mjs';

export function esc(value) {
  return String(value ?? '')
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;')
    .replace(/'/g, '&#39;');
}

/// The public address of a tournament page.
export function pagePath(slug, { program, lang } = {}) {
  const q = new URLSearchParams();
  if (program) q.set('p', program);
  if (lang) q.set('lang', lang);
  const qs = q.toString();
  return `/t/${encodeURIComponent(slug)}${qs ? `?${qs}` : ''}`;
}

/// «12:30» in the tournament's time zone (UTC when it has none or the
/// runtime does not know it).
export function clock(date, timeZone) {
  const opts = { hour: '2-digit', minute: '2-digit', hourCycle: 'h23' };
  try {
    return new Intl.DateTimeFormat('en-GB', { ...opts, timeZone: timeZone || 'UTC' }).format(date);
  } catch {
    return new Intl.DateTimeFormat('en-GB', { ...opts, timeZone: 'UTC' }).format(date);
  }
}

/// Title, description and the rest for link previews (WhatsApp, Telegram,
/// Facebook, X).
export function previewOf(tournament, lang, programCount) {
  const title = localized(tournament.name, lang) || 'Nysana Live';
  const parts = [
    dateRange(lang, tournament.starts_on, tournament.ends_on),
    tournament.venue,
    statusText(lang, tournament),
  ].filter((s) => String(s ?? '').trim());
  const summary = parts.join(' · ');
  const description = programCount > 0 ? `${summary}. ${t(lang, 'ogDescription')}` : summary;
  return { title, summary, description };
}

/// The `<meta>` tags of a link preview.
export function previewTags({ title, description, url, image, lang }) {
  const locale = { kk: 'kk_KZ', ru: 'ru_RU', en: 'en_US' }[lang] ?? 'ru_RU';
  return [
    `<meta name="description" content="${esc(description)}">`,
    `<meta property="og:type" content="website">`,
    `<meta property="og:site_name" content="Nysana Live">`,
    `<meta property="og:title" content="${esc(title)}">`,
    `<meta property="og:description" content="${esc(description)}">`,
    `<meta property="og:url" content="${esc(url)}">`,
    `<meta property="og:locale" content="${locale}">`,
    image ? `<meta property="og:image" content="${esc(image)}">` : '',
    `<meta name="twitter:card" content="summary">`,
    `<meta name="twitter:title" content="${esc(title)}">`,
    `<meta name="twitter:description" content="${esc(description)}">`,
  ]
    .filter(Boolean)
    .join('\n');
}

const STYLE = `
:root{--bg:#f6f5f2;--card:#fff;--text:#16181d;--muted:#5e6470;--line:#e3e1dc;--accent:#b8860b;--live:#c62828;--ok:#2e7d32;--own:#fff6d8}
@media (prefers-color-scheme:dark){:root{--bg:#0e0f12;--card:#17191e;--text:#eceef2;--muted:#9aa1ad;--line:#2a2d34;--accent:#e0b44c;--live:#ef5350;--ok:#66bb6a}}
*{box-sizing:border-box}
body{margin:0;background:var(--bg);color:var(--text);font:16px/1.45 system-ui,-apple-system,"Segoe UI",Roboto,"Noto Sans",sans-serif}
a{color:inherit}
.wrap{max-width:860px;margin:0 auto;padding:16px}
header h1{font-size:1.5rem;line-height:1.25;margin:4px 0 6px}
.meta{color:var(--muted);font-size:.95rem}
.chip{display:inline-block;padding:2px 10px;border-radius:999px;border:1px solid var(--line);font-size:.8rem;font-weight:600;vertical-align:middle}
.chip.live{border-color:var(--live);color:var(--live)}
.chip.live::before{content:"● "}
.bar{display:flex;flex-wrap:wrap;gap:8px;align-items:center;margin:12px 0}
.bar a,.bar button{font:inherit;font-size:.9rem;padding:6px 12px;border-radius:999px;border:1px solid var(--line);background:var(--card);color:var(--text);text-decoration:none;cursor:pointer}
.bar a.on{background:var(--text);color:var(--bg);border-color:var(--text)}
.bar .sp{flex:1}
h2{font-size:1.15rem;margin:28px 0 8px}
h3{font-size:.95rem;margin:18px 0 8px;color:var(--muted);text-transform:uppercase;letter-spacing:.03em}
.note{color:var(--muted);font-size:.9rem}
.empty{color:var(--muted);padding:16px;background:var(--card);border:1px solid var(--line);border-radius:12px}
table{width:100%;border-collapse:collapse;background:var(--card);border:1px solid var(--line);border-radius:12px;overflow:hidden}
th,td{padding:8px 10px;text-align:left;border-bottom:1px solid var(--line);vertical-align:top}
th{font-size:.8rem;color:var(--muted);font-weight:600}
tr:last-child td{border-bottom:0}
td.n,th.n{text-align:right;font-variant-numeric:tabular-nums;white-space:nowrap}
td.pl{width:3.2em;font-weight:700;font-variant-numeric:tabular-nums}
.medal{display:inline-block;min-width:1.9em;text-align:center;border-radius:999px;background:var(--accent);color:#fff}
.sub{display:block;color:var(--muted);font-size:.85rem}
.q{color:var(--ok);font-weight:700}
.matches{display:grid;grid-template-columns:repeat(auto-fill,minmax(260px,1fr));gap:10px}
.match{background:var(--card);border:1px solid var(--line);border-radius:12px;padding:10px 12px}
.side{display:flex;gap:8px;align-items:baseline;padding:2px 0}
.side .nm{flex:1;min-width:0}
.side .rs{color:var(--muted);font-size:.8rem;font-variant-numeric:tabular-nums;white-space:nowrap}
.side .tt{font-weight:700;font-variant-numeric:tabular-nums;min-width:1.6em;text-align:right}
.side.win .nm{font-weight:700}
.side .sub{font-weight:400}
.side.tbd .nm{color:var(--muted)}
.how{color:var(--muted);font-size:.8rem;margin-top:4px}
.livebadge{color:var(--live);font-size:.8rem;font-weight:600;margin-bottom:4px}
footer{margin:36px 0 12px;color:var(--muted);font-size:.9rem;display:flex;flex-wrap:wrap;gap:12px;align-items:center}
footer .sp{flex:1}
footer button{font:inherit;padding:6px 14px;border-radius:999px;border:1px solid var(--text);background:var(--text);color:var(--bg);cursor:pointer}
.lang a{text-decoration:none;padding:4px 8px;border-radius:6px}
.lang a.on{background:var(--line);color:var(--text);font-weight:700}
@media (max-width:520px){.wrap{padding:12px}header h1{font-size:1.3rem}th,td{padding:7px 8px}}
`;

function document({ lang, title, head, body, refresh }) {
  return `<!DOCTYPE html>
<html lang="${esc(lang)}">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
${refresh ? `<meta http-equiv="refresh" content="${refresh}">` : ''}
<title>${esc(title)}</title>
<link rel="icon" type="image/png" href="/favicon.png">
${head}
<style>${STYLE}</style>
</head>
<body>
<div class="wrap">
${body}
</div>
<script src="/t/share.js" defer></script>
</body>
</html>`;
}

function languageLinks(slug, program, lang) {
  return `<span class="lang" aria-label="${esc(t(lang, 'language'))}">${LANGUAGES.map((l) =>
    l === lang
      ? `<a class="on" href="${esc(pagePath(slug, { program, lang: l }))}" aria-current="true">${l.toUpperCase()}</a>`
      : `<a href="${esc(pagePath(slug, { program, lang: l }))}" hreflang="${l}">${l.toUpperCase()}</a>`,
  ).join(' ')}</span>`;
}

function placeCell(place, shared) {
  if (place == null) return '<td class="pl">—</td>';
  const text = `${place}${shared ? '=' : ''}`;
  return place <= 3
    ? `<td class="pl"><span class="medal">${esc(text)}</span></td>`
    : `<td class="pl">${esc(text)}</td>`;
}

function nameCell(entry, lang) {
  const team = entryTeam(entry, lang);
  return `<td>${esc(entryName(entry, lang))}${team ? `<span class="sub">${esc(team)}</span>` : ''}</td>`;
}

function resultsSection(view, lang) {
  if (view.places.length === 0) return `<p class="empty">${esc(t(lang, 'resultsEmpty'))}</p>`;
  const rows = view.places
    .map((p) => `<tr>${placeCell(p.place, false)}${nameCell(p.entry, lang)}</tr>`)
    .join('\n');
  return `<table><thead><tr><th>${esc(t(lang, 'columnPlace'))}</th><th>${esc(t(lang, 'columnAthlete'))}</th></tr></thead><tbody>
${rows}
</tbody></table>`;
}

function qualificationSection(view, lang) {
  if (view.qualification.length === 0) {
    return `<p class="empty">${esc(t(lang, 'qualificationEmpty'))}</p>`;
  }
  const rows = view.qualification
    .map(({ standing: s, entry }) => {
      const notes = [
        s.seed != null ? t(lang, 'seed', { seed: s.seed }) : '',
      ].filter(Boolean);
      const team = entryTeam(entry, lang);
      const sub = [team, ...notes].filter(Boolean).join(' · ');
      const q = s.qualified
        ? ` <span class="q" title="${esc(t(lang, 'qualified'))}" aria-label="${esc(t(lang, 'qualified'))}">✓</span>`
        : '';
      return `<tr>${placeCell(s.rank ?? null, s.tie_group != null)}<td>${esc(entryName(entry, lang))}${q}${sub ? `<span class="sub">${esc(sub)}</span>` : ''}</td><td class="n">${esc(s.total ?? '—')}</td></tr>`;
    })
    .join('\n');
  return `<table><thead><tr><th>${esc(t(lang, 'columnPlace'))}</th><th>${esc(t(lang, 'columnAthlete'))}</th><th class="n">${esc(t(lang, 'columnTotal'))}</th></tr></thead><tbody>
${rows}
</tbody></table>
<p class="note"><span class="q">✓</span> ${esc(t(lang, 'qualified'))} · = ${esc(t(lang, 'tie'))}</p>`;
}

function sideHtml(m, side, view, lang) {
  const id = side === 1 ? m.entry1 : m.entry2;
  const rounds = side === 1 ? m.rounds1 : m.rounds2;
  const total = side === 1 ? m.total1 : m.total2;
  const decided = m.status === 'decided';
  const win = id != null && m.winner === id;
  const name =
    id == null
      ? decided && m.method === 'bye'
        ? t(lang, 'bye')
        : t(lang, 'tbd')
      : entryName(view.entries.get(id), lang);
  const team = id == null ? '' : entryTeam(view.entries.get(id), lang);
  const shot = rounds.filter((r) => r != null);
  const cls = ['side', win ? 'win' : '', id == null ? 'tbd' : ''].filter(Boolean).join(' ');
  return `<div class="${cls}"><span class="nm">${esc(name)}${team ? `<span class="sub">${esc(team)}</span>` : ''}</span>${
    shot.length > 0 ? `<span class="rs">${esc(shot.join(' '))}</span>` : ''
  }<span class="tt">${total == null ? '' : esc(total)}</span></div>`;
}

function matchHtml(m, view, lang) {
  const how = m.status === 'decided' ? methodText(lang, m.method) : null;
  const live =
    m.status === 'inProgress'
      ? `<div class="livebadge">● ${esc(m.liveRound == null ? t(lang, 'live') : t(lang, 'matchLive', { round: m.liveRound }))}</div>`
      : '';
  const v = view.votes?.get(m.id);
  const votes = v ? `<div class="how vote">${esc(t(lang, 'votes', { p1: v.p1, p2: v.p2, n: v.total }))}</div>` : '';
  return `<div class="match">${live}${sideHtml(m, 1, view, lang)}${sideHtml(m, 2, view, lang)}${
    how ? `<div class="how">${esc(how)}</div>` : ''
  }${votes}</div>`;
}

function bracketSection(view, lang) {
  if (view.bracket.length === 0) return `<p class="empty">${esc(t(lang, 'bracketEmpty'))}</p>`;
  return view.bracket
    .map(
      (r) =>
        `<h3>${esc(roundName(lang, r.kind, r.round, view.mainRounds))}</h3>
<div class="matches">${r.matches.map((m) => matchHtml(m, view, lang)).join('\n')}</div>`,
    )
    .join('\n');
}

/// The tournament page. [data] are the rows of one tournament
/// (`loadTournament`); [program] is the chosen competition id (or null:
/// the first one); [now] is when the rows were read.
export function renderTournamentPage({ data, lang, program, origin, now }) {
  const tour = data.tournament;
  const slug = tour.slug;
  const programs = data.programs;
  const chosen = programs.find((p) => p.competition_id === program) ?? programs[0] ?? null;
  const live = isLive(tour);
  const name = localized(tour.name, lang) || slug;
  const preview = previewOf(tour, lang, programs.length);
  const canonical = `${origin}${pagePath(slug, { program: chosen && chosen !== programs[0] ? chosen.competition_id : null, lang })}`;

  const head = [
    previewTags({
      ...preview,
      url: canonical,
      image: `${origin}/icons/Icon-512.png`,
      lang,
    }),
    `<link rel="canonical" href="${esc(canonical)}">`,
    ...LANGUAGES.map(
      (l) =>
        `<link rel="alternate" hreflang="${l}" href="${esc(`${origin}${pagePath(slug, { program: chosen && chosen !== programs[0] ? chosen.competition_id : null, lang: l })}`)}">`,
    ),
    `<script type="application/ld+json">${JSON.stringify({
      '@context': 'https://schema.org',
      '@type': 'SportsEvent',
      name,
      startDate: tour.starts_on,
      endDate: tour.ends_on,
      sport: 'Archery',
      ...(tour.venue ? { location: { '@type': 'Place', name: tour.venue } } : {}),
      url: canonical,
    }).replace(/</g, '\\u003c')}</script>`,
  ].join('\n');

  const meta = [dateRange(lang, tour.starts_on, tour.ends_on), tour.venue]
    .filter((s) => String(s ?? '').trim())
    .map(esc)
    .join(' · ');

  let body = `<header>
<span class="chip${live ? ' live' : ''}">${esc(statusText(lang, tour))}</span>
<h1>${esc(name)}</h1>
<div class="meta">${meta}</div>
${live ? `<div class="note">${esc(t(lang, 'updatedAt', { time: clock(now, tour.timezone) }))} · ${esc(t(lang, 'autoRefresh'))}</div>` : ''}
</header>`;

  if (programs.length > 1) {
    body += `\n<nav class="bar" aria-label="${esc(t(lang, 'programs'))}">${programs
      .map((p) => {
        const on = p === chosen;
        const href = pagePath(slug, { program: p === programs[0] ? null : p.competition_id, lang });
        return `<a href="${esc(href)}"${on ? ' class="on" aria-current="page"' : ''}>${esc(programLabel(p, lang))}</a>`;
      })
      .join('')}</nav>`;
  }

  if (chosen) {
    const view = buildProgramView(data, chosen.competition_id);
    const facts = [
      participants(lang, view.entryCount),
      chosen.distance ? t(lang, 'distance', { distance: chosen.distance }) : '',
    ].filter(Boolean);
    const sections = {
      results: { title: t(lang, 'tabResults'), html: () => resultsSection(view, lang) },
      bracket: { title: t(lang, 'tabBracket'), html: () => bracketSection(view, lang) },
      qualification: {
        title: t(lang, 'tabQualification'),
        html: () => qualificationSection(view, lang),
      },
    };
    const first = defaultSection(view);
    const order = [first, ...['results', 'bracket', 'qualification'].filter((k) => k !== first)];
    body += `\n<h2>${esc(programLabel(chosen, lang))}</h2>
<div class="meta">${facts.map(esc).join(' · ')}</div>
<nav class="bar">${order.map((k) => `<a href="#${k}">${esc(sections[k].title)}</a>`).join('')}</nav>`;
    for (const k of order) {
      body += `\n<section id="${k}"><h2>${esc(sections[k].title)}</h2>\n${sections[k].html()}\n</section>`;
    }
  } else {
    body += `\n<p class="empty">${esc(t(lang, 'qualificationEmpty'))}</p>`;
  }

  body += `\n<footer>
<button type="button" class="share" data-share data-copied="${esc(t(lang, 'copied'))}" hidden>${esc(t(lang, 'share'))}</button>
<a href="/tournaments/${encodeURIComponent(slug)}">${esc(t(lang, 'openApp'))}</a>
<span class="sp"></span>
${languageLinks(slug, chosen && chosen !== programs[0] ? chosen.competition_id : null, lang)}
</footer>`;

  return document({ lang, title: `${name} — Nysana Live`, head, body, refresh: live ? 60 : 0 });
}

/// A short page for a missing tournament, a page not yet connected to the
/// server or a failed read ([kind]: notFound, notConfigured, loadFailed).
export function renderMessagePage({ lang, kind }) {
  const title = kind === 'notFound' ? t(lang, 'notFound') : 'Nysana Live';
  const text = kind === 'notFound' ? t(lang, 'notFoundHint') : t(lang, kind);
  const body = `<header><h1>${esc(title)}</h1></header>
<p>${esc(text)}</p>
<p><a href="/tournaments">${esc(t(lang, 'allTournaments'))}</a></p>`;
  return document({
    lang,
    title: `${title} — Nysana Live`,
    head: '<meta name="robots" content="noindex">',
    body,
    refresh: 0,
  });
}

/// The share button's script (served as /t/share.js, so the page's CSP
/// needs no inline script): the phone's share sheet, else copy the link.
export const SHARE_JS = `(function(){
var b=document.querySelector('[data-share]');if(!b)return;
b.hidden=false;
b.addEventListener('click',function(){
var url=location.href.split('#')[0];
if(navigator.share){navigator.share({title:document.title,url:url}).catch(function(){});return;}
if(navigator.clipboard){navigator.clipboard.writeText(url).then(function(){b.textContent=b.getAttribute('data-copied');});}
});
})();
`;
