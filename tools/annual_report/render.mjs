// Страница ежегодного отчёта из агрегатов (report.sql) и контекста года
// (context/<год>.json: мир, пробелы в данных, источники — пишется руками).
//   node tools/annual_report/render.mjs report.json context/2026.json index.html
// Без контекста страница строится только из данных базы.
import { readFileSync, writeFileSync, existsSync } from 'node:fs';
import { model } from './model.mjs';

const [, , reportPath, contextPath, outPath = 'index.html'] = process.argv;
if (!reportPath) {
  console.error('usage: render.mjs report.json [context.json] [out.html]');
  process.exit(1);
}

function esc(v) {
  return String(v ?? '').replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' })[c]);
}
const nf = (n) => Number(n).toLocaleString('ru-RU').replace(/\u00a0/g, ' ');
const pct = (a, b) => (b ? Math.round((100 * a) / b) : 0);
const plural = (n, one, few, many) => {
  const m10 = n % 10, m100 = n % 100;
  return m10 === 1 && m100 !== 11 ? one : m10 >= 2 && m10 <= 4 && (m100 < 12 || m100 > 14) ? few : many;
};
const src = (ctx, i) => [].concat(i ?? []).filter((k) => ctx.sources?.[k]).map((k) => ` <a class="ref" href="${esc(ctx.sources[k].url)}">[${k + 1}]</a>`).join('');

function target() {
  // Қалқан: красный диск, жёлто-оранжевое кольцо, серый купол; стрелы в диске.
  const arrows = [[-38, -62, 0.4], [52, -30, -0.3], [-70, 28, 0.6], [18, 64, -0.2], [74, 46, -0.5], [-22, -14, 0.2], [96, -82, -0.6]];
  return `<svg class="tg" viewBox="-200 -200 400 400" role="img" aria-label="Мишень Қалқан со стрелами">
  <defs><radialGradient id="dome" cx="40%" cy="38%" r="70%"><stop offset="0" stop-color="#e9e7e2"/><stop offset="1" stop-color="#6d6a66"/></radialGradient>
  <linearGradient id="ring" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#ffd54a"/><stop offset="1" stop-color="#ef8a17"/></linearGradient>
  <linearGradient id="disc" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#d8342b"/><stop offset="1" stop-color="#9c1a17"/></linearGradient></defs>
  <ellipse cx="14" cy="186" rx="150" ry="10" fill="#000" opacity=".18"/>
  <circle r="172" fill="url(#ring)"/><circle r="140" fill="url(#disc)"/>
  <circle r="140" fill="none" stroke="#fff" stroke-opacity=".18" stroke-width="3"/>
  <circle r="46" fill="url(#dome)"/>
  ${arrows.map(([x, y, a]) => `<g transform="translate(${x} ${y}) rotate(${-35 + a * 20})"><line x1="0" y1="0" x2="-170" y2="0" stroke="#3a2a1a" stroke-width="5" stroke-linecap="round"/><path d="M-138 0 l-30 -13 l-8 0 l22 13 z M-138 0 l-30 13 l-8 0 l22 -13 z" fill="#f4efe4" stroke="#3a2a1a" stroke-width="1.2"/><circle r="5" fill="#1d140c"/></g>`).join('')}
</svg>`;
}

function hist(q) {
  const max = q.max_possible;
  const counts = new Array(max + 1).fill(0);
  for (const t of q.totals) counts[Math.min(t, max)]++;
  const top = Math.max(...counts);
  return `<div class="hist" style="--n:${max + 1}" aria-label="Распределение итогов квалификации">${counts.map((c, v) =>
    `<i class="${q.cut != null && v >= q.cut ? 'q' : ''}${v === 0 ? ' z' : ''}" style="height:${c ? Math.max(4, (100 * c) / top) : 0}%" title="${v} из ${max}: ${c}"></i>`).join('')}</div>
  <div class="axis"><span>0</span><span>${max}</span></div>`;
}

function render(m, ctx) {
  const y = m.year;
  const q = m.qual;
  const totals = m.people;
  const figures = [
    ...(totals.total ? [{ value: nf(totals.total), unit: plural(totals.total, 'лучник', 'лучника', 'лучников'),
      label: `прошли через Nysana в ${y} году: ${nf(totals.entries)} результатов квалификации${m.tournaments.total ? `, ${m.tournaments.total} ${plural(m.tournaments.total, 'турнир', 'турнира', 'турниров')}` : ''}` }] : []),
    ...(ctx.world_figures || []).map((f) => ({ ...f, ref: src(ctx, f.source) })),
  ];
  const disc = [...new Set(q.map((x) => x.discipline))];
  const best = [...q].sort((a, b) => b.max / b.max_possible - a.max / a.max_possible)[0];
  const hardest = [...q].sort((a, b) => a.median_nz / a.max_possible - b.median_nz / b.max_possible)[0];

  return `<!DOCTYPE html>
<html lang="ru"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>Стрельба Казахстана в цифрах ${y}</title>
<meta name="claude:search" content="Ежегодный отчёт о традиционной стрельбе из лука в Казахстане за ${y} год: медали на мировых турнирах, цифры квалификации по Жамбы, Қалқан и Пута, пробелы в данных и что нужно, чтобы их закрыть. Длинная страница с мишенью Қалқан в шапке, гистограммами результатов и списком источников. Похож на ежегодный отчёт о росте вида спорта.">
<link rel="preconnect" href="https://fonts.googleapis.com"><link rel="preconnect" href="https://fonts.gstatic.com" crossorigin>
<link href="https://fonts.googleapis.com/css2?family=Unbounded:wght@600;800&family=Manrope:wght@400;600;800&display=swap" rel="stylesheet">
<style>
:root{color-scheme:light dark;--bg:light-dark(#fffdf9,#15110e);--ink:light-dark(#1b1411,#f3ece3);--mute:light-dark(#6b5f57,#b5a89c);--red:#a8211b;--red2:light-dark(#a8211b,#c3352b);--gold:#f2b632;--rule:light-dark(#e8ddd2,#3a302a);--soft:light-dark(#f7efe4,#221b16)}
:root[data-theme=light]{color-scheme:light}:root[data-theme=dark]{color-scheme:dark}
*{box-sizing:border-box;min-width:0}
html{scroll-padding-top:72px}
body{margin:0;background:var(--bg);color:var(--ink);font:16.5px/1.6 Manrope,system-ui,sans-serif;overflow-x:clip}
.band{padding-block:clamp(32px,5vw,72px);padding-left:max(5vw,16px);padding-right:max(5vw,16px)}
.in{max-width:1240px;margin:0 auto}
h1,h2,h3{font-family:Unbounded,Manrope,sans-serif;line-height:1.08;margin:0 0 .5em;font-weight:800}
h1{font-size:clamp(30px,4.6vw,52px)}h2{font-size:clamp(24px,3vw,36px)}h3{font-size:19px;font-weight:600}
p{max-width:68ch;margin:0 0 1em}
a{color:inherit}.ref{color:var(--mute);text-decoration:none;font-size:13px;white-space:nowrap}
.hero{background:var(--red);color:#fff6ec}
.hero .in{display:grid;grid-template-columns:minmax(0,1.25fr) minmax(0,1fr);gap:clamp(20px,4vw,56px);align-items:center}
.hero p{font-size:18px;color:#ffe9d6}.kick{font-weight:800;color:var(--gold);margin-bottom:.8em}
.tg{width:100%;max-width:460px;display:block;margin:auto}
@media(max-width:760px){.hero .in{grid-template-columns:1fr}.tg{max-width:300px}}
.figs{background:var(--ink);color:var(--bg)}
.figs .in{display:grid;grid-template-columns:repeat(auto-fit,minmax(220px,1fr));gap:28px}
.fig b{display:block;font:800 clamp(34px,4vw,52px)/1 Unbounded,sans-serif;color:var(--gold)}
.fig b small{font-size:.42em;margin-left:.3em;color:inherit}
.fig span{display:block;margin-top:10px;font-size:15px;opacity:.86}.figs .ref{color:inherit;opacity:.6}
nav.scroll{display:flex;gap:18px;overflow-x:auto;padding:14px max(5vw,16px);border-bottom:1px solid var(--rule);background:var(--bg);font-weight:600;font-size:15px}
nav.scroll a{flex:none;text-decoration:none;color:var(--mute)}nav.scroll a:hover{color:var(--red2)}
@media(min-width:900px){nav.scroll{position:sticky;top:0;z-index:2}}
.tl{display:grid;gap:0;margin-top:24px}
.tl div{display:grid;grid-template-columns:170px minmax(0,1fr);gap:20px;padding:18px 0;border-top:1px solid var(--rule)}
.tl em{font-style:normal;font-weight:800;color:var(--red2)}
@media(max-width:600px){.tl div{grid-template-columns:1fr;gap:4px}}
.grid{display:grid;grid-template-columns:repeat(auto-fit,minmax(300px,1fr));gap:28px 36px;margin-top:28px}
.d h3{display:flex;justify-content:space-between;gap:12px;flex-wrap:wrap}
.d h3 span{font-family:Manrope,sans-serif;font-size:15px;color:var(--mute);font-weight:600}
.hist{display:grid;grid-template-columns:repeat(var(--n),minmax(0,1fr));align-items:end;gap:1px;height:120px;border-bottom:2px solid var(--ink)}
.hist i{display:block;background:light-dark(#d9c8b8,#5a4a3e)}.hist i.q{background:var(--gold)}.hist i.z{background:var(--mute)}
.axis{display:flex;justify-content:space-between;font-size:13px;color:var(--mute)}
.stats{display:grid;grid-template-columns:repeat(4,minmax(0,1fr));gap:8px;margin-top:12px;font-size:13px;color:var(--mute)}
.stats b{display:block;font-size:20px;color:var(--ink)}
.note{font-size:14px;color:var(--mute);max-width:80ch}
.key{background:var(--soft)}
.callout{display:grid;grid-template-columns:repeat(auto-fit,minmax(260px,1fr));gap:24px;margin-top:20px}
.callout div{border-left:4px solid var(--gold);padding-left:16px}
.callout b{font:800 30px/1.1 Unbounded,sans-serif;display:block;margin-bottom:6px}
.bars{display:grid;gap:10px;margin-top:18px;max-width:760px}
.bar{display:grid;grid-template-columns:150px minmax(0,1fr);gap:12px;align-items:center;font-size:15px}
.bar i{display:block;height:30px;background:var(--red2);color:#fff;font-style:normal;font-weight:800;padding:4px 10px;white-space:nowrap}
.bar i.none{background:none;border:2px dashed var(--mute);color:var(--mute)}
.gaps{display:grid;grid-template-columns:repeat(auto-fit,minmax(210px,1fr));gap:22px;margin-top:24px}
.gaps div{padding-top:14px;border-top:3px solid var(--red2)}
.asks{display:grid;gap:0;margin-top:20px}
.asks div{display:grid;grid-template-columns:minmax(0,260px) minmax(0,1fr);gap:20px;padding:16px 0;border-top:1px solid var(--rule)}
.asks b{color:var(--gold)}
@media(max-width:600px){.asks div{grid-template-columns:1fr;gap:4px}}
.dark{background:#1b1411;color:#f3ece3}.dark .note{color:#b5a89c}
ol.src{font-size:14px;color:var(--mute);padding-left:1.4em}ol.src li{margin-bottom:6px;overflow-wrap:anywhere}
.mini{display:grid;grid-template-columns:repeat(auto-fit,minmax(150px,1fr));gap:18px;margin-top:18px}
.mini b{display:block;font:800 28px/1.1 Unbounded,sans-serif;color:var(--red2)}
.rows{display:grid;gap:6px;margin-top:12px;max-width:640px}
.row{display:grid;grid-template-columns:120px minmax(0,1fr) 48px;gap:10px;align-items:center;font-size:15px}
.row i{display:block;height:14px;background:var(--gold)}.row span:last-child{text-align:right;font-weight:800}
</style></head><body>

<header class="band hero"><div class="in">
  <div>
    <div class="kick">Традиционная стрельба Казахстана в цифрах · ${y}</div>
    <h1>${esc(ctx.title || `Традиционная стрельба Казахстана в ${y} году`)}</h1>
    ${ctx.lede ? `<p>${esc(ctx.lede)}</p>` : ''}
  </div>
  ${target()}
</div></header>

${figures.length ? `<section class="band figs"><div class="in">${figures.map((f) => `<div class="fig"><b>${esc(f.value)}${f.unit ? `<small>${esc(f.unit)}</small>` : ''}</b><span>${esc(f.label)}${f.ref || ''}</span></div>`).join('')}</div></section>` : ''}

<nav class="scroll" aria-label="Разделы">
  ${ctx.timeline ? '<a href="#year">Год в событиях</a>' : ''}${q.length ? '<a href="#qual">Квалификация</a>' : ''}${totals.total ? '<a href="#people">Кто стреляет</a>' : ''}${m.matches.total ? '<a href="#matches">Матчи</a>' : ''}${ctx.gaps ? '<a href="#gaps">Чего мы не знаем</a>' : ''}${ctx.compare ? '<a href="#compare">Турция</a>' : ''}${ctx.asks ? '<a href="#next">Что сделать в 2027</a>' : ''}<a href="#method">Методика</a>
</nav>

${ctx.timeline ? `<section class="band" id="year"><div class="in">
  <h2>${esc(ctx.timeline_title || 'Год в событиях')}</h2>
  <div class="tl">${ctx.timeline.map((t) => `<div><em>${esc(t.when)}</em><span><b>${esc(t.what)}.</b> ${esc(t.fact)}${src(ctx, t.source)}</span></div>`).join('')}</div>
</div></section>` : ''}

${q.length ? `<section class="band key" id="qual"><div class="in">
  <h2>${esc(m.qualHeadline)}</h2>
  <p>Квалификация ${esc(m.tournamentLabel)}: ${nf(q.reduce((s, x) => s + x.n, 0))} результатов в ${disc.length} ${plural(disc.length, 'дисциплине', 'дисциплинах', 'дисциплинах')}. Золотым отмечены итоги, с которыми лучник проходил в сетку 1/16 (32 лучших), серым — ноль: протокол не отличает промах всех стрел от неявки.</p>
  <div class="callout">
    ${best ? `<div><b>${best.max} из ${best.max_possible}</b>лучший результат года — ${esc(best.name)}, ${esc(best.sexName)}: ${pct(best.max, best.max_possible)}% попаданий</div>` : ''}
    ${hardest ? `<div><b>${pct(hardest.median_nz, hardest.max_possible)}%</b>медиана попаданий в ${esc(hardest.name)} (${esc(hardest.sexName)}) — самая трудная мишень года</div>` : ''}
    ${m.cutStory ? `<div><b>${esc(m.cutStory.big)}</b>${esc(m.cutStory.text)}</div>` : ''}
  </div>
  <div class="grid">${q.map((x) => `<div class="d">
    <h3>${esc(x.name)} · ${esc(x.sexName)} <span>${x.ends}×${x.arrows}${x.max_zone > 1 ? `, до ${x.max_zone} за стрелу` : ''} · ${x.n} ${plural(x.n, 'лучник', 'лучника', 'лучников')}</span></h3>
    ${hist(x)}
    <div class="stats"><span><b>${x.max}</b>лучший</span><span><b>${x.cut ?? '—'}</b>проход в 1/16</span><span><b>${x.median_nz}</b>медиана*</span><span><b>${x.zeros}</b>нулей</span></div>
  </div>`).join('')}</div>
  <p class="note">* Медиана без нулевых итогов. Максимум: ${q.map((x) => `${x.name} ${x.max_possible}`).filter((v, i, a) => a.indexOf(v) === i).join(', ')}.${ctx.qual_note ? ' ' + esc(ctx.qual_note) : ''}</p>
</div></section>` : ''}

${totals.total ? `<section class="band" id="people"><div class="in">
  <h2>${esc(m.peopleHeadline)}</h2>
  <div class="mini">
    ${Object.entries(totals.by_sex || {}).map(([k, v]) => `<div><b>${nf(v)}</b>${k === 'm' ? 'мужчин' : k === 'f' ? 'женщин' : 'пол не указан'} · ${pct(v, totals.total)}%</div>`).join('')}
    ${totals.multi ? `<div><b>${pct(totals.multi, totals.total)}%</b>стреляли больше чем в одной дисциплине</div>` : ''}
    ${totals.countries > 1 ? `<div><b>${totals.countries}</b>${plural(totals.countries, 'страна', 'страны', 'стран')}${totals.home ? `, ${pct(totals.total - totals.home, totals.total)}% лучников — гости из-за рубежа` : ''}</div>` : ''}
  </div>
  ${m.ages.length ? `<h3 style="margin-top:28px">Возраст${totals.birth_known < totals.total ? ` (известен у ${pct(totals.birth_known, totals.total)}%)` : ''}</h3>
  <div class="rows">${m.ages.map((a) => `<div class="row"><span>${esc(a.label)}</span><i style="width:${a.w}%"></i><span>${a.n}</span></div>`).join('')}</div>` : ''}
  ${m.countries.length > 1 ? `<h3 style="margin-top:28px">Лучники по странам</h3>
  <div class="rows">${m.countries.map((a) => `<div class="row"><span>${esc(a.label)}</span><i style="width:${a.w}%"></i><span>${a.n}</span></div>`).join('')}</div>` : ''}
</div></section>` : ''}

${m.matches.total ? `<section class="band key" id="matches"><div class="in">
  <h2>${esc(m.matchHeadline)}</h2>
  <div class="mini">
    <div><b>${nf(m.matches.total)}</b>${plural(m.matches.total, 'матч', 'матча', 'матчей')} плей-офф в базе</div>
    ${m.matches.seeded_decided ? `<div><b>${pct(m.matches.upsets, m.matches.seeded_decided)}%</b>матчей выиграл лучник с худшим посевом</div>` : ''}
    ${m.close ? `<div><b>${pct(m.close.n, m.close.of)}%</b>матчей решились в одно попадание или перестрелкой</div>` : ''}
  </div>
</div></section>` : ''}

${ctx.gaps ? `<section class="band" id="gaps"><div class="in">
  <h2>Чего мы не знаем — и почему это главное в отчёте</h2>
  <div class="gaps">${ctx.gaps.map((g) => `<div><h3>${esc(g.title)}</h3><p>${esc(g.text)}${src(ctx, g.source)}</p></div>`).join('')}</div>
</div></section>` : ''}

${ctx.compare ? `<section class="band key" id="compare"><div class="in">
  <h2>${esc(ctx.compare.title)}</h2>
  <p>${esc(ctx.compare.text)}</p>
  <div class="bars">${(() => { const mx = Math.max(...ctx.compare.bars.map((b) => b.value || 0)); return ctx.compare.bars.map((b) => `<div class="bar"><span>${esc(b.label)}</span>${b.value ? `<i style="width:${Math.max(20, (100 * b.value) / mx)}%">${nf(b.value)}</i>` : `<i class="none" style="width:40%">?</i>`}</div><div class="bar"><span></span><span class="note">${esc(b.note)}${src(ctx, b.source)}</span></div>`).join(''); })()}</div>
</div></section>` : ''}

${ctx.asks ? `<section class="band dark" id="next"><div class="in">
  <h2>Что нужно, чтобы отчёт ${y + 1} года был полным</h2>
  <div class="asks">${ctx.asks.map((a) => `<div><b>${esc(a.who)}</b><span>${esc(a.what)}</span></div>`).join('')}</div>
</div></section>` : ''}

<section class="band" id="method"><div class="in">
  <h2>Методика</h2>
  <p>Цифры турниров, участников и матчей посчитаны запросом к базе Nysana (tools/annual_report в репозитории): только опубликованные турниры ${y} года, индивидуальные участия, итоги квалификации и сетки. Имена и идентификаторы людей в отчёт не попадают. Мировые события и госфинансирование — из открытых публикаций, у каждой цифры номер источника. Данные выгружены ${esc(m.generated)}.</p>
  ${ctx.sources ? `<ol class="src">${ctx.sources.map((s) => `<li><a href="${esc(s.url)}">${esc(s.title)}</a>${s.url2 ? ` · <a href="${esc(s.url2)}">вторая публикация</a>` : ''}</li>`).join('')}</ol>` : ''}
</div></section>
</body></html>
`;
}

const report = JSON.parse(readFileSync(reportPath, 'utf8'));
const ctx = contextPath && existsSync(contextPath) ? JSON.parse(readFileSync(contextPath, 'utf8')) : {};
writeFileSync(outPath, render(model(report), ctx));
console.error(`written ${outPath}`);
