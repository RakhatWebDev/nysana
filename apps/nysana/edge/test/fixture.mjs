// A small public tournament as the REST API returns it: two programmes,
// the first finished (qualification, a 4-athlete bracket with a bronze
// match, final places), the second only qualified, with hidden names.

export const T = '00000000-0000-7000-8000-000000000001';
export const C1 = '00000000-0000-7000-8000-0000000000c1';
export const C2 = '00000000-0000-7000-8000-0000000000c2';

const person = (family, given, latin) => ({ family_name: family, given_name: given, latin_name: latin });

export function sampleData(overrides = {}) {
  return {
    tournament: {
      id: T,
      slug: 'altyn-orda-atyrau-2026',
      name: { kk: 'ALTYN ORDA Атырау 2026', ru: 'ALTYN ORDA Атырау 2026', en: 'ALTYN ORDA Atyrau 2026' },
      starts_on: '2026-10-09',
      ends_on: '2026-10-12',
      venue: 'Атырау',
      timezone: 'Asia/Atyrau',
      status: 'closed',
      ...(overrides.tournament ?? {}),
    },
    programs: [
      {
        competition_id: C1,
        kind: 'individual',
        discipline_key: 'puta',
        discipline_name: { ru: 'Пута', en: 'Puta', kk: 'Пута' },
        category_key: 'men',
        category_name: { ru: 'Мужчины', en: 'Men', kk: 'Ерлер' },
        sex: 'm',
        age_class: null,
        distance: '30 m',
      },
      {
        competition_id: C2,
        kind: 'individual',
        discipline_key: 'puta',
        discipline_name: { ru: 'Пута', en: 'Puta', kk: 'Пута' },
        category_key: 'women',
        category_name: { ru: 'Женщины', en: 'Women', kk: 'Әйелдер' },
        sex: 'f',
        age_class: null,
        distance: null,
      },
    ],
    stages: [
      { id: 's1q', competition_id: C1, kind: 'qualification', seq: 1, lifecycle: 'published', started_at: '2026-10-09T05:00:00Z' },
      { id: 's1e', competition_id: C1, kind: 'elimination', seq: 2, lifecycle: 'published', started_at: '2026-10-10T05:00:00Z' },
      { id: 's2q', competition_id: C2, kind: 'qualification', seq: 1, lifecycle: 'open', started_at: '2026-10-09T05:00:00Z' },
    ],
    entries: [
      { entry_id: 'e1', competition_id: C1, bib: '1', status: 'active', delegation_name: { ru: 'Атырау' }, country: 'KAZ', display: person('Ахметов', 'Ерлан', 'Akhmetov Yerlan') },
      { entry_id: 'e2', competition_id: C1, bib: '2', status: 'active', delegation_name: { ru: 'Кыргызстан', en: 'Kyrgyzstan' }, country: 'KGZ', display: person('Асанов', 'Бакыт', 'Asanov Bakyt') },
      { entry_id: 'e3', competition_id: C1, bib: '3', status: 'active', delegation_name: { ru: 'Алматы' }, country: 'KAZ', display: person('<b>Хакер</b>', 'Тест', null) },
      { entry_id: 'e4', competition_id: C1, bib: '10', status: 'active', delegation_name: { ru: 'Астана' }, country: 'KAZ', display: { placeholder: true, bib: '10' } },
      { entry_id: 'e5', competition_id: C2, bib: '7', status: 'active', delegation_name: { ru: 'Атырау' }, country: 'KAZ', display: { placeholder: true, bib: '7' } },
      { entry_id: 'e6', competition_id: C2, bib: null, status: 'active', delegation_name: { ru: 'Атырау' }, country: 'KAZ', display: { placeholder: true, bib: null } },
    ],
    standings: [
      { stage_id: 's1q', entry_id: 'e2', rank: 2, total: 280, tie_group: null, qualified: true, seed: 2 },
      { stage_id: 's1q', entry_id: 'e1', rank: 1, total: 291, tie_group: null, qualified: true, seed: 1 },
      { stage_id: 's1q', entry_id: 'e4', rank: 3, total: 250, tie_group: 'g1', qualified: true, seed: 3 },
      { stage_id: 's1q', entry_id: 'e3', rank: 3, total: 250, tie_group: 'g1', qualified: true, seed: 4 },
      { stage_id: 's2q', entry_id: 'e6', rank: null, total: null, tie_group: null, qualified: false, seed: null },
      { stage_id: 's2q', entry_id: 'e5', rank: 1, total: 120, tie_group: null, qualified: false, seed: null },
    ],
    matches: [
      { match_id: 'm1', stage_id: 's1e', kind: 'main', round: 1, position: 1, entry1: 'e1', entry2: 'e3', state: { method: 'score', rounds1: [28, 29, 27], rounds2: [25, 26, 24], total1: 6, total2: 0 }, status: 'decided', winner_entry: 'e1', live: null },
      { match_id: 'm2', stage_id: 's1e', kind: 'main', round: 1, position: 2, entry1: 'e4', entry2: 'e2', state: { method: 'shootoff', rounds1: [27, 27], rounds2: [27, 27], total1: 5, total2: 6 }, status: 'decided', winner_entry: 'e2', live: null },
      { match_id: 'm3', stage_id: 's1e', kind: 'main', round: 2, position: 1, entry1: 'e1', entry2: 'e2', state: { method: 'score', rounds1: [29, 30], rounds2: [28, 27], total1: 6, total2: 2 }, status: 'decided', winner_entry: 'e1', live: null },
      { match_id: 'm4', stage_id: 's1e', kind: 'third', round: 2, position: 1, entry1: 'e3', entry2: 'e4', state: { method: 'walkover', total1: null, total2: null }, status: 'decided', winner_entry: 'e3', live: null },
    ],
    finalPlaces: [
      { competition_id: C1, entry_id: 'e2', place: 2 },
      { competition_id: C1, entry_id: 'e1', place: 1 },
      { competition_id: C1, entry_id: 'e3', place: 3 },
      { competition_id: C1, entry_id: 'e4', place: 4 },
    ],
    ...Object.fromEntries(Object.entries(overrides).filter(([k]) => k !== 'tournament')),
  };
}

/// A fetch that answers PostgREST requests from [data] (null: no such
/// tournament) and records the URLs it saw.
export function fakeRest(data, { fail = false } = {}) {
  const seen = [];
  const json = (body) => new Response(JSON.stringify(body), { headers: { 'Content-Type': 'application/json' } });
  const impl = async (url, init = {}) => {
    seen.push({ url: String(url), init });
    if (fail) return new Response('boom', { status: 500 });
    const u = new URL(url);
    const view = u.pathname.split('/rest/v1/')[1];
    const offset = Number(u.searchParams.get('offset') ?? 0);
    const page = (rows) => json(offset > 0 ? [] : rows);
    switch (view) {
      case 'public_tournament':
        return json(data && u.searchParams.get('slug') === `eq.${data.tournament.slug}` ? [data.tournament] : []);
      case 'rpc/tournament_programs':
        return json(data.programs);
      case 'public_stage':
        return page(data.stages);
      case 'public_entry':
        return page(data.entries);
      case 'public_standing':
        return page(data.standings);
      case 'public_bracket_match':
        return page(data.matches);
      case 'public_final_ranking':
        return page(data.finalPlaces);
      case 'rpc/match_vote_tally':
        return data.votes ? json(data.votes) : new Response('not found', { status: 404 });
      default:
        return new Response('not found', { status: 404 });
    }
  };
  return { impl, seen };
}
