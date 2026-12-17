// Reads one public tournament through Supabase's REST API (PostgREST)
// with the anon key — the same views and function the app reads
// (packages/competitions/lib/src/data/supabase_competitions_repository.dart).
// Only public tournaments are visible to anon; names come already filtered
// by entry_display() (organizer basis / personal consent / hidden).

export const SLUG_RE = /^[a-z0-9][a-z0-9-]{0,99}$/;
export const UUID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;

const PAGE = 1000;

export class LoadError extends Error {}

function client({ apiUrl, anonKey, fetchImpl = fetch }) {
  const base = `${apiUrl.replace(/\/+$/, '')}/rest/v1`;
  const headers = { apikey: anonKey, Authorization: `Bearer ${anonKey}`, Accept: 'application/json' };
  const call = async (path, init = {}) => {
    const res = await fetchImpl(`${base}/${path}`, {
      ...init,
      headers: { ...headers, ...(init.headers ?? {}) },
    });
    if (!res.ok) throw new LoadError(`${res.status} ${path.split('?')[0]}`);
    return res.json();
  };
  return {
    select: (view, query) => call(`${view}?${new URLSearchParams(query)}`),
    rpc: (fn, args) =>
      call(`rpc/${fn}`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify(args),
      }),
  };
}

const TOURNAMENT_COLUMNS = 'id,slug,name,starts_on,ends_on,venue,timezone,status';

/// The public tournament [slug] (a row of public_tournament), or null.
export async function loadSummary(config, slug) {
  if (!SLUG_RE.test(slug)) return null;
  const rows = await client(config).select('public_tournament', {
    select: TOURNAMENT_COLUMNS,
    slug: `eq.${slug}`,
    limit: '1',
  });
  return rows[0] ?? null;
}

/// Everything the page shows for [slug], or null when there is no such
/// public tournament.
export async function loadTournament(config, slug) {
  const api = client(config);
  const tournament = await loadSummary(config, slug);
  if (!tournament) return null;
  const all = async (view, select, order) => {
    const out = [];
    for (let offset = 0; ; offset += PAGE) {
      const page = await api.select(view, {
        select,
        tournament_id: `eq.${tournament.id}`,
        order,
        limit: String(PAGE),
        offset: String(offset),
      });
      out.push(...page);
      if (page.length < PAGE) return out;
    }
  };
  const [programs, stages, entries, standings, matches, finalPlaces, votes] = await Promise.all([
    api.rpc('tournament_programs', { p_tournament: tournament.id }),
    all('public_stage', 'id,competition_id,kind,seq,lifecycle,started_at', 'id.asc'),
    all(
      'public_entry',
      'entry_id,competition_id,bib,status,delegation_name,country,display',
      'entry_id.asc',
    ),
    all(
      'public_standing',
      'stage_id,entry_id,rank,total,tie_group,qualified,seed',
      'stage_id.asc,entry_id.asc',
    ),
    all(
      'public_bracket_match',
      'match_id,stage_id,kind,round,position,entry1,entry2,state,status,winner_entry,live',
      'match_id.asc',
    ),
    all('public_final_ranking', 'competition_id,entry_id,place', 'competition_id.asc,entry_id.asc'),
    // «Кто победит?» (schema 4.40): extra — an older server or a failure
    // shows the page without the shares.
    api.rpc('match_vote_tally', { p_tournament: tournament.id }).catch(() => []),
  ]);
  return { tournament, programs, stages, entries, standings, matches, finalPlaces, votes };
}
