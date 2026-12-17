// The match scoreboard plate for OBS and video editing (T53):
// /o/<slug>/<matchId> is a 1920×1080 page with a transparent background and
// a lower-third plate at the bottom — tournament, programme and round on top,
// then a row per archer: seed, name, team, score of each round, match total.
//
// ?round=N  freezes the plate after round N (for the next-day edit: a plate
//           for each round), no refreshing;
// ?bg=green a chroma-key green background for software without alpha;
// ?lang=kk|ru|en.
//
// Without ?round the page follows the match: /o/overlay.js reads the page
// again every few seconds and swaps the plate in place (a reload would blink
// in OBS). Pure: rows in, HTML out; every database value goes through esc().

import { t } from './i18n.mjs';
import { esc } from './render.mjs';
import { entryName, entryTeam, localized, parseMatch, programLabel, roundName } from './view.mjs';

export const MATCH_ID_RE = /^[A-Za-z0-9-]{1,64}$/;

/// Seconds between two reads of a live plate.
export const OVERLAY_REFRESH_S = 5;

/// Everything the plate shows for [matchId] of [data] (rows as
/// loadTournament returns them), or null when there is no such match.
/// [upTo]: show the match as it stood after that round.
export function buildOverlay(data, matchId, lang, upTo = null) {
  const row = data.matches.find((m) => m.match_id === matchId);
  if (!row) return null;
  const match = parseMatch(row);
  const stage = data.stages.find((s) => s.id === match.stageId) ?? null;
  const program = stage ? data.programs.find((p) => p.competition_id === stage.competition_id) : null;
  const stageIds = new Set(
    data.stages.filter((s) => stage && s.competition_id === stage.competition_id).map((s) => s.id),
  );
  const mainRounds = data.matches
    .filter((m) => m.stage_id === match.stageId && m.kind !== 'third')
    .reduce((max, m) => Math.max(max, Number(m.round) || 0), 0);
  const seeds = new Map(
    data.standings
      .filter((s) => stageIds.has(s.stage_id) && s.seed != null)
      .map((s) => [s.entry_id, Number(s.seed)]),
  );
  const entries = new Map(data.entries.map((e) => [e.entry_id, e]));

  const frozen = Number.isInteger(upTo) && upTo >= 0;
  const played = Math.max(match.rounds1.length, match.rounds2.length);
  const shown = frozen ? Math.min(upTo, played) : played;
  const sum = (rs) => rs.slice(0, shown).reduce((a, v) => a + (v ?? 0), 0);
  // A frozen plate before the last round is not decided yet; the totals of
  // match.cumulative are the sum of the rounds.
  const complete = !frozen || shown >= played;
  const decided = complete && match.status === 'decided';
  const side = (n) => {
    const id = n === 1 ? match.entry1 : match.entry2;
    const entry = id ? entries.get(id) ?? null : null;
    const rounds = (n === 1 ? match.rounds1 : match.rounds2).slice(0, shown);
    const total = complete ? (n === 1 ? match.total1 : match.total2) ?? sum(rounds) : sum(rounds);
    return {
      name: id ? entryName(entry, lang) : t(lang, 'tbd'),
      team: entryTeam(entry, lang),
      seed: id ? seeds.get(id) ?? null : null,
      rounds,
      total: shown > 0 || total ? total : null,
      winner: decided && match.winner != null && match.winner === id,
    };
  };

  return {
    tournament: localized(data.tournament.name, lang),
    program: program ? programLabel(program, lang) : '',
    round: roundName(lang, match.kind, match.round, mainRounds),
    sides: [side(1), side(2)],
    rounds: shown,
    live: !frozen && match.status === 'inProgress' && match.liveRound != null ? match.liveRound : null,
    shootoff: decided && match.method === 'shootoff',
    frozen,
  };
}

const STYLE = `
*{box-sizing:border-box;margin:0;padding:0}
html,body{width:1920px;height:1080px;overflow:hidden;background:transparent}
body.green{background:#00b140}
body{font-family:Inter,"Segoe UI",Roboto,Arial,sans-serif;color:#fff;-webkit-font-smoothing:antialiased}
#plate{position:absolute;left:96px;bottom:72px;min-width:980px;max-width:1728px}
.head{display:inline-flex;gap:14px;align-items:center;background:#e7be5a;color:#111;font-weight:800;font-size:24px;padding:8px 20px;border-radius:10px 10px 0 0;letter-spacing:.02em}
.head .dot{width:6px;height:6px;border-radius:50%;background:#111;opacity:.5}
.rows{background:rgba(12,14,18,.92);border-radius:0 12px 12px 12px;overflow:hidden;box-shadow:0 8px 32px rgba(0,0,0,.35)}
.row{display:flex;align-items:center;height:92px;padding:0 0 0 24px;border-top:1px solid rgba(255,255,255,.08)}
.row:first-child{border-top:0}
.seed{width:44px;font-size:22px;font-weight:700;color:rgba(255,255,255,.55);font-variant-numeric:tabular-nums}
.who{flex:1;min-width:360px;padding-right:24px}
.name{font-size:36px;font-weight:800;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}
.team{font-size:20px;color:rgba(255,255,255,.6);margin-top:2px;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}
.r{width:68px;text-align:center;font-size:30px;font-weight:700;color:rgba(255,255,255,.8);font-variant-numeric:tabular-nums}
.r.won{color:#fff}
.tot{width:112px;height:92px;display:flex;align-items:center;justify-content:center;font-size:48px;font-weight:800;background:rgba(255,255,255,.1);font-variant-numeric:tabular-nums}
.row.win .tot{background:#e7be5a;color:#111}
.row.win .name::after{content:" ✓";color:#e7be5a}
.foot{display:inline-block;margin-top:8px;background:rgba(12,14,18,.92);color:#e7be5a;font-size:20px;font-weight:700;padding:6px 16px;border-radius:8px}
.live{display:inline-block;width:10px;height:10px;border-radius:50%;background:#e5484d;margin-right:8px}
`;

function rowHtml(s, other) {
  const cells = s.rounds
    .map((v, i) => {
      const o = other.rounds[i];
      const won = v != null && o != null && v > o;
      return `<div class="r${won ? ' won' : ''}">${v == null ? '–' : esc(v)}</div>`;
    })
    .join('');
  return `<div class="row${s.winner ? ' win' : ''}">
<div class="seed">${s.seed == null ? '' : esc(s.seed)}</div>
<div class="who"><div class="name">${esc(s.name)}</div>${s.team ? `<div class="team">${esc(s.team)}</div>` : ''}</div>
${cells}<div class="tot">${s.total == null ? '' : esc(s.total)}</div>
</div>`;
}

/// The plate's HTML (the part the live script swaps).
export function plateHtml(o, lang) {
  const head = [o.program, o.round].filter(Boolean).map(esc).join('<span class="dot"></span>');
  const foot = o.live != null
    ? `<div class="foot"><span class="live"></span>${esc(t(lang, 'matchLive', { round: o.live }))}</div>`
    : o.shootoff
      ? `<div class="foot">${esc(t(lang, 'overlayShootoff'))}</div>`
      : '';
  return `<div id="plate">
<div class="head">${head || esc(o.tournament)}</div>
<div class="rows">${rowHtml(o.sides[0], o.sides[1])}${rowHtml(o.sides[1], o.sides[0])}</div>
${foot}
</div>`;
}

/// The whole page. [overlay] null → an empty transparent page (OBS shows
/// nothing rather than an error). [refresh]: the tournament is running and
/// the plate is not frozen — the page follows the match.
export function renderOverlayPage({ overlay, lang, green = false, refresh = false }) {
  const live = Boolean(overlay && refresh && !overlay.frozen);
  return `<!DOCTYPE html>
<html lang="${esc(lang)}">
<head>
<meta charset="utf-8">
<meta name="robots" content="noindex">
<title>${esc(overlay ? `${overlay.sides[0].name} – ${overlay.sides[1].name}` : 'Nysana Live')}</title>
<style>${STYLE}</style>
</head>
<body${green ? ' class="green"' : ''}${live ? ` data-refresh="${OVERLAY_REFRESH_S}"` : ''}>
${overlay ? plateHtml(overlay, lang) : ''}
${live ? '<script src="/o/overlay.js" defer></script>' : ''}
</body>
</html>`;
}

/// Reads the page again every data-refresh seconds and swaps #plate; a
/// failed read keeps the plate as it is.
export const OVERLAY_JS = `(function(){
var s=Number(document.body.getAttribute('data-refresh'))||5;
function tick(){
fetch(location.href,{cache:'no-store'}).then(function(r){return r.ok?r.text():null;}).then(function(h){
if(!h)return;var d=new DOMParser().parseFromString(h,'text/html');
var n=d.getElementById('plate'),o=document.getElementById('plate');
if(n&&o&&n.outerHTML!==o.outerHTML)o.replaceWith(document.importNode(n,true));
}).catch(function(){}).then(function(){setTimeout(tick,s*1000);});
}
setTimeout(tick,s*1000);
})();
`;
