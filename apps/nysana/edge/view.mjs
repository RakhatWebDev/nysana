// What the public tournament page shows, built from the rows of the public
// views — the same rules as packages/competitions (models.dart,
// program_view.dart, labels.dart). Pure: no network, no HTML.

import { t } from './i18n.mjs';

/// A jsonb name ({kk, ru, en} or a plain string) in [lang]; else ru, en,
/// kk, else any; '' when empty.
export function localized(value, lang) {
  if (typeof value === 'string') return value.trim();
  if (!value || typeof value !== 'object') return '';
  const clean = (v) => (typeof v === 'string' ? v.trim() : '');
  for (const code of [lang, 'ru', 'en', 'kk']) {
    const v = clean(value[code]);
    if (v) return v;
  }
  for (const v of Object.values(value)) {
    if (clean(v)) return clean(v);
  }
  return '';
}

/// The athlete's (or team's) name as `entry_display` allows, or
/// «Участник № 12» when the name is not published. en prefers the Latin
/// form of a name.
export function entryName(entry, lang) {
  if (!entry) return t(lang, 'athleteUnknown');
  const d = entry.display && typeof entry.display === 'object' ? entry.display : {};
  if (d.placeholder !== true) {
    if ('family_name' in d || 'given_name' in d || 'latin_name' in d) {
      const latin = String(d.latin_name ?? '').trim();
      const local = [d.family_name, d.given_name]
        .map((s) => String(s ?? '').trim())
        .filter(Boolean)
        .join(' ');
      if (lang === 'en' && latin) return latin;
      if (local) return local;
      if (latin) return latin;
    } else {
      const team = localized(d, lang);
      if (team) return team;
    }
  }
  const bib = String(d.bib ?? entry.bib ?? '').trim();
  return bib ? t(lang, 'athleteHidden', { bib }) : t(lang, 'athleteUnknown');
}

/// Region or team the athlete represents, with the country code when the
/// delegation is from abroad ("Атырау", "Kyrgyzstan · KGZ").
export function entryTeam(entry, lang) {
  if (!entry) return '';
  const name = localized(entry.delegation_name, lang);
  const country = String(entry.country ?? '').trim().toUpperCase();
  if (!country || country === 'KAZ' || country === 'KZ') return name;
  return name && !name.toUpperCase().includes(country) ? `${name} · ${country}` : name || country;
}

/// "Puta · Men".
export function programLabel(p, lang) {
  return [localized(p.discipline_name, lang), localized(p.category_name, lang)]
    .filter(Boolean)
    .join(' · ');
}

/// The name of [round] of a bracket of [rounds] main rounds.
export function roundName(lang, kind, round, rounds) {
  if (kind === 'third') return t(lang, 'roundBronze');
  const fromEnd = rounds - round;
  if (fromEnd <= 0) return t(lang, 'roundFinal');
  if (fromEnd === 1) return t(lang, 'roundSemifinal');
  return t(lang, 'roundFraction', { denominator: 2 ** fromEnd });
}

const METHOD_KEYS = {
  score: 'methodScore',
  shootoff: 'methodShootoff',
  measured: 'methodMeasured',
  judged: 'methodJudged',
  bye: 'methodBye',
  walkover: 'methodWalkover',
  legacy: 'methodLegacy',
};

/// How a decided match was decided; null when there is nothing to say.
export function methodText(lang, method) {
  const key = METHOD_KEYS[method];
  return key ? t(lang, key) : null;
}

const bibKey = (bib) => {
  const n = Number.parseInt(bib ?? '', 10);
  return Number.isFinite(n) && String(n) === String(bib ?? '').trim()
    ? n.toString().padStart(8, '0')
    : `~${bib ?? ''}`;
};

/// A bracket match as the page needs it.
export function parseMatch(row) {
  const s = row.state && typeof row.state === 'object' ? row.state : {};
  const rounds = (raw) =>
    Array.isArray(raw) ? raw.map((v) => (typeof v === 'number' ? v : null)) : [];
  const live = row.live && typeof row.live === 'object' ? row.live : null;
  const statusRaw = row.status ?? s.status;
  return {
    id: row.match_id,
    stageId: row.stage_id,
    kind: row.kind === 'third' ? 'third' : 'main',
    round: Number(row.round),
    position: Number(row.position),
    entry1: row.entry1 ?? null,
    entry2: row.entry2 ?? null,
    status:
      statusRaw === 'in_progress'
        ? 'inProgress'
        : statusRaw === 'decided'
          ? 'decided'
          : statusRaw === 'void'
            ? 'voided'
            : 'pending',
    winner: row.winner_entry ?? null,
    method: typeof s.method === 'string' ? s.method : 'none',
    rounds1: rounds(s.rounds1),
    rounds2: rounds(s.rounds2),
    total1: typeof s.total1 === 'number' ? s.total1 : null,
    total2: typeof s.total2 === 'number' ? s.total2 : null,
    liveRound: live && typeof live.round === 'number' ? live.round : null,
  };
}

/// Everything about the programme [competitionId] of [data] (the rows of
/// one tournament, as `loadTournament` returns them).
/// Spectators' «Кто победит?» shares of a match: whole percent that sum to
/// 100 and the number of votes; null without votes.
export function voteShares(row) {
  const v1 = Number(row?.votes1 ?? 0);
  const v2 = Number(row?.votes2 ?? 0);
  const total = v1 + v2;
  if (!(total > 0)) return null;
  const p1 = Math.round((v1 * 100) / total);
  return { p1, p2: 100 - p1, total };
}

export function buildProgramView(data, competitionId) {
  const entries = new Map(data.entries.map((e) => [e.entry_id, e]));
  const votes = new Map(
    (Array.isArray(data.votes) ? data.votes : [])
      .map((v) => [v.match_id, voteShares(v)])
      .filter(([, s]) => s != null),
  );
  const stages = data.stages
    .filter((s) => s.competition_id === competitionId)
    .sort((a, b) => a.seq - b.seq);
  const qualStage = stages.find((s) => s.kind === 'qualification') ?? null;
  const elimStage = stages.find((s) => s.kind === 'elimination') ?? null;

  const qualification = qualStage
    ? data.standings
        .filter((s) => s.stage_id === qualStage.id)
        .map((s) => ({ standing: s, entry: entries.get(s.entry_id) ?? null }))
        .sort((a, b) => {
          const ra = a.standing.rank;
          const rb = b.standing.rank;
          if (ra !== rb) {
            if (ra == null) return 1;
            if (rb == null) return -1;
            return ra - rb;
          }
          const ka = bibKey(a.entry?.bib);
          const kb = bibKey(b.entry?.bib);
          return ka < kb ? -1 : ka > kb ? 1 : 0;
        })
    : [];

  const matches = elimStage
    ? data.matches.filter((m) => m.stage_id === elimStage.id).map(parseMatch)
    : [];
  const mainRounds = matches
    .filter((m) => m.kind === 'main')
    .reduce((max, m) => Math.max(max, m.round), 0);
  const byPosition = (ms) => ms.sort((a, b) => a.position - b.position);
  const bracket = [];
  for (let r = 1; r <= mainRounds; r++) {
    bracket.push({
      kind: 'main',
      round: r,
      matches: byPosition(matches.filter((m) => m.kind === 'main' && m.round === r)),
    });
  }
  const third = matches.filter((m) => m.kind === 'third');
  if (third.length > 0) {
    bracket.push({ kind: 'third', round: mainRounds, matches: byPosition(third) });
  }

  const places = data.finalPlaces
    .filter((f) => f.competition_id === competitionId)
    .map((f) => ({ place: Number(f.place), entry: entries.get(f.entry_id) ?? null }))
    .sort((a, b) => a.place - b.place);

  return {
    competitionId,
    qualification,
    bracket,
    mainRounds,
    places,
    entries,
    votes,
    entryCount: data.entries.filter((e) => e.competition_id === competitionId).length,
  };
}

/// The section a visitor most likely came for: results when there are
/// places, the bracket once it has started, else qualification — as the
/// app opens its tabs.
export function defaultSection(view) {
  if (view.places.length > 0) return 'results';
  const started = view.bracket.some((r) =>
    r.matches.some((m) => m.status !== 'pending' || (m.entry1 && m.entry2)),
  );
  return started ? 'bracket' : 'qualification';
}

/// Is the tournament under way (results may still change)?
export function isLive(tournament) {
  return tournament?.status === 'running';
}

/// "Live" / "Upcoming" / "Finished" for the status chip.
export function statusText(lang, tournament) {
  const s = tournament?.status;
  if (s === 'running') return t(lang, 'statusLive');
  if (s === 'closed' || s === 'archived') return t(lang, 'statusFinished');
  return t(lang, 'statusUpcoming');
}
