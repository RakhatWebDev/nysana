// SupabaseCompetitionsRepository on the local Supabase stack: the real
// views and functions, as a guest and as the athlete. Synthetic data only;
// a fresh slug and email per run, so it can be re-run.
//
//   npx supabase start            (repository root)
//   flutter test -t it --run-skipped
@Tags(['it'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nysana_competitions/nysana_competitions.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Address, anon key and database URL of the local stack: from the
/// environment (`NYSANA_API_URL`, `NYSANA_ANON_KEY`, `NYSANA_DB_URL`) or
/// `npx supabase status -o env` at the repository root.
Future<Map<String, String>> _env() async {
  final env = Platform.environment;
  if (env['NYSANA_API_URL'] != null) return env;
  final r = await Process.run('npx', [
    'supabase',
    'status',
    '-o',
    'env',
  ], workingDirectory: '../..');
  return {
    for (final line in LineSplitter.split(r.stdout as String))
      if (line.contains('='))
        'NYSANA_${line.substring(0, line.indexOf('='))}': line
            .substring(line.indexOf('=') + 1)
            .replaceAll('"', ''),
  };
}

Future<void> _psql(String dbUrl, String sql) async {
  final r = await Process.run('psql', [
    dbUrl,
    '-v',
    'ON_ERROR_STOP=1',
    '-q',
    '-c',
    sql,
  ]);
  if (r.exitCode != 0) throw StateError('psql: ${r.stderr}');
}

/// A public tournament: one programme (qualification + a bracket of 2),
/// two athletes; the first is [userId]'s own person (name published), the
/// second has no consent. The final is decided 6:5 for the athlete.
String _seed(String slug, String userId) =>
    '''
do \$\$
declare
  v_org uuid; v_t uuid; v_cat uuid; v_disc uuid; v_td uuid; v_comp uuid;
  v_s1 uuid; v_s2 uuid; v_d uuid; v_p1 uuid; v_p2 uuid; v_e1 uuid; v_e2 uuid;
  v_m uuid;
begin
  insert into public.organization (kind, name, country)
  values ('organizer', '{"en": "Org"}', 'KZ') returning id into v_org;
  insert into public.tournament (org_id, slug, name, starts_on, ends_on, venue,
    timezone, visibility, status)
  values (v_org, '$slug', '{"ru": "Тестовый кубок", "en": "Test cup"}',
    current_date, current_date + 1, 'Atyrau', 'Asia/Almaty', 'public', 'running')
  returning id into v_t;
  insert into public.category (tournament_id, key, name, sex)
  values (v_t, 'men', '{"ru": "Мужчины"}', 'm') returning id into v_cat;
  insert into public.discipline (org_id, key, name, format_key, format_version, params)
  values (v_org, 'puta', '{"ru": "Пута"}', 'altyn_orda.puta', 1, '{}')
  returning id into v_disc;
  insert into public.tournament_discipline (tournament_id, discipline_id, params, format_version)
  values (v_t, v_disc, '{"distance": "30 м"}', 1) returning id into v_td;
  insert into public.competition (tournament_id, tournament_discipline_id, category_id, kind)
  values (v_t, v_td, v_cat, 'individual') returning id into v_comp;
  insert into public.stage (competition_id, tournament_id, kind, seq)
  values (v_comp, v_t, 'qualification', 1) returning id into v_s1;
  insert into public.stage (competition_id, tournament_id, kind, seq)
  values (v_comp, v_t, 'elimination', 2) returning id into v_s2;
  insert into public.delegation (tournament_id, name, country)
  values (v_t, '{"ru": "Атырау"}', 'KZ') returning id into v_d;
  insert into public.person (family_name, given_name, consent_status, consent_scope)
  values ('Сапаров', 'Арман', 'granted', '{results_publication}') returning id into v_p1;
  insert into public.person (family_name, given_name)
  values ('Скрытый', 'Икс') returning id into v_p2;
  insert into public.app_user (id, person_id) values ('$userId', v_p1)
  on conflict (id) do update set person_id = excluded.person_id;
  insert into public.entry (tournament_id, competition_id, delegation_id, kind, bib)
  values (v_t, v_comp, v_d, 'individual', '7') returning id into v_e1;
  insert into public.entry (tournament_id, competition_id, delegation_id, kind, bib)
  values (v_t, v_comp, v_d, 'individual', '8') returning id into v_e2;
  insert into public.entry_member (entry_id, tournament_id, person_id)
  values (v_e1, v_t, v_p1), (v_e2, v_t, v_p2);
  update public.stage set started_at = now() where id in (v_s1, v_s2);
  insert into public.proj_standing (stage_id, entry_id, tournament_id, rank, total,
    qualified, seed, computed_at_seq, core_version)
  values (v_s1, v_e1, v_t, 1, 290, true, 1, 1, 'it'),
         (v_s1, v_e2, v_t, 2, 280, true, 2, 1, 'it');
  insert into public.match (stage_id, tournament_id, kind, round, position)
  values (v_s2, v_t, 'main', 1, 1) returning id into v_m;
  insert into public.proj_match (match_id, tournament_id, entry1, entry2, state,
    status, winner_entry, computed_at_seq, core_version)
  values (v_m, v_t, v_e1, v_e2,
    '{"status": "decided", "winner_side": 1, "method": "score",
      "rounds1": [2, 2, 2], "rounds2": [2, 1, 2], "total1": 6, "total2": 5}',
    'decided', v_e1, 1, 'it');
  insert into public.proj_final_ranking (competition_id, entry_id, tournament_id,
    place, computed_at_seq, core_version)
  values (v_comp, v_e1, v_t, 1, 1, 'it'), (v_comp, v_e2, v_t, 2, 1, 'it');
end \$\$;
''';

void main() {
  late Map<String, String> env;
  late String slug;
  late SupabaseClient client;

  setUpAll(() async {
    expect(HttpOverrides.current, isNull);
    env = await _env();
    final run = DateTime.now().microsecondsSinceEpoch;
    slug = 'it-$run';
    client = SupabaseClient(
      env['NYSANA_API_URL']!,
      env['NYSANA_ANON_KEY']!,
      authOptions: const AuthClientOptions(
        autoRefreshToken: false,
        authFlowType: AuthFlowType.implicit,
      ),
    );
    final signUp = await client.auth.signUp(
      email: 'competitions-it-$run@it.test',
      password: 'it-password-$run',
    );
    final userId = signUp.user!.id;
    await client.auth.signOut();
    await _psql(env['NYSANA_DB_URL']!, _seed(slug, userId));
    // Sign in again later; keep the credentials.
    env = {
      ...env,
      'email': 'competitions-it-$run@it.test',
      'password': 'it-password-$run',
    };
  });

  tearDownAll(() => client.dispose());

  test('a guest reads the tournament; own entries are empty', () async {
    final repo = SupabaseCompetitionsRepository(
      client,
      onError: (e, _) => printOnFailure('raw error: $e'),
      pageSize: 1, // pages through every view
    );
    final list = await repo.tournaments();
    expect(list.map((t) => t.slug), contains(slug));

    final data = (await repo.tournament(slug))!;
    expect(data.tournament.name.resolve('ru'), 'Тестовый кубок');
    expect(data.tournament.isLive, isTrue);
    expect(data.programs.single.label('ru'), 'Пута · Мужчины');
    expect(data.programs.single.distance, '30 м');
    expect(data.stages, hasLength(2));
    expect(data.entries, hasLength(2));
    expect(data.standings, hasLength(2));
    expect(data.matches.single.total1, 6);
    expect(data.matches.single.rounds2, [2, 1, 2]);
    expect(data.finalPlaces, hasLength(2));

    final names = {
      for (final e in data.entries.values) e.bib: e.display.name('ru'),
    };
    expect(names['7'], 'Сапаров Арман');
    expect(names['8'], isNull); // no consent: bib only

    expect(await repo.ownEntries(), isEmpty);
    expect(await repo.tournament('$slug-missing'), isNull);
  });

  test('the athlete sees themselves in the tournament', () async {
    await client.auth.signInWithPassword(
      email: env['email']!,
      password: env['password']!,
    );
    final repo = SupabaseCompetitionsRepository(
      client,
      onError: (e, _) => printOnFailure('raw error: $e'),
    );
    final data = (await repo.tournament(slug))!;
    final own = await repo.ownEntries();
    final mine = {
      for (final e in own)
        if (e.tournamentId == data.tournament.id) e.entryId,
    };
    expect(mine, hasLength(1));
    final my = buildMyTournament(data, mine).single;
    expect(my.place, 1);
    expect(my.qualification?.rank, 1);
    expect(my.matches.single.outcome, MatchOutcome.won);
    expect(my.matches.single.label, const FinalRound());
    expect(my.stats.roundPoints, 6);
    await client.auth.signOut();
  });
}
