@Tags(['it'])
library;

import 'dart:convert';

import 'package:atyrau/src/firestore/model.dart';
import 'package:atyrau/src/firestore/reader.dart';
import 'package:atyrau/src/import/registry.dart';
import 'package:atyrau/src/import/session.dart';
import 'package:atyrau/src/import/structure.dart';
import 'package:atyrau/src/synth.dart';
import 'package:postgres/postgres.dart';
import 'package:test/test.dart';

import 'support.dart';

/// Structure, registry and entries of one run (Task 7 part of `import`).
Future<(StructureIds, Map<String, String>, List<ImportNote>)> runStructure(
  String operator,
  ImportPlan plan,
  ImportIds ids,
  RegistryDecisions decisions,
) async {
  final s = await ImportSession.open(itDbUrl, operatorUserId: operator);
  try {
    final notes = <ImportNote>[];
    final st = await createStructure(s, plan, ids);
    final persons = await importRegistry(s, plan, st, decisions);
    await createEntries(s, plan, st, persons, notes);
    return (st, persons, notes);
  } finally {
    await s.close();
  }
}

/// Every structure row of tournament [t] (ids and the columns the import
/// writes), for comparing two runs.
Future<Map<String, List<String>>> structureRows(
  Connection admin,
  String t,
) async {
  Future<List<String>> rows(String sql) async => [
    for (final r in await admin.execute(Sql.named(sql), parameters: {'t': t}))
      jsonEncode(r.toColumnMap().map((k, v) => MapEntry(k, '$v'))),
  ];
  return {
    'tournament': await rows(
      'select id, slug, status, settings from public.tournament '
      'where id = @t::uuid',
    ),
    'category': await rows(
      'select id, key, sex from public.category where tournament_id = @t::uuid '
      'order by id',
    ),
    'tournament_discipline': await rows(
      'select id, discipline_id, params from public.tournament_discipline '
      'where tournament_id = @t::uuid order by id',
    ),
    'competition': await rows(
      'select id, tournament_discipline_id, category_id from public.competition '
      'where tournament_id = @t::uuid order by id',
    ),
    'stage': await rows(
      'select id, competition_id, kind, seq, protest_window from public.stage '
      'where tournament_id = @t::uuid order by id',
    ),
    'delegation': await rows(
      'select id, country from public.delegation where tournament_id = @t::uuid '
      'order by id',
    ),
    'entry': await rows(
      'select id, competition_id, delegation_id, kind, status from public.entry '
      'where tournament_id = @t::uuid order by id',
    ),
    'entry_member': await rows(
      'select entry_id, person_id from public.entry_member '
      'where tournament_id = @t::uuid order by entry_id',
    ),
    'target_assignment': await rows(
      'select entry_id, stage_id, target_no, position from public.target_assignment '
      'where tournament_id = @t::uuid order by entry_id, stage_id',
    ),
    'person_claim': await rows(
      'select id, status, resolved_person_id from public.person_claim '
      'where tournament_id = @t::uuid order by id',
    ),
  };
}

void main() {
  late Connection admin;
  late String operator;
  late FirestoreExport ex;
  late ImportPlan plan;

  setUpAll(() async {
    admin = await openAdmin();
    operator = await createOperator(admin);
    final dir = tempDir('atyrau_it_structure_');
    synth(1).writeTo(dir.path);
    ex = readExport('${dir.path}/export');
    plan = planImport(ex);
  });

  test('the structure is created on the presets, and a repeat run changes '
      'nothing', () async {
    final ids = ImportIds(uniqueSlug('structure'));
    final decisions = RegistryDecisions();
    final (st, persons, notes) = await runStructure(
      operator,
      plan,
      ids,
      decisions,
    );
    final t = st.tournament;
    final p = {'t': t};

    final tour = (await admin.execute(
      Sql.named(
        'select org_id::text, import_owned, status::text, timezone, settings '
        'from public.tournament where id = @t::uuid',
      ),
      parameters: p,
    )).single.toColumnMap();
    expect(tour['org_id'], ImportIds.organization);
    expect(tour['import_owned'], isTrue, reason: 'created by nysana_import');
    expect(tour['status'], 'draft', reason: 'closed only at the end');
    expect(tour['timezone'], 'Asia/Atyrau');
    final settings = tour['settings']! as Map<String, Object?>;
    expect(settings['import_mode'], isTrue);
    expect(
      (settings['protest_board']! as Map<String, Object?>)['quorum'],
      'majority',
    );

    expect(await count(admin, _c('category'), p), 2);
    expect(await count(admin, _c('tournament_discipline'), p), 3);
    expect(await count(admin, _c('competition'), p), 6);
    expect(await count(admin, _c('stage'), p), 12);
    expect(
      await count(
        admin,
        "${_c('stage')} and kind = 'qualification' and "
        "protest_window = '{\"duration_s\": 1800, \"anchor\": \"unit_submitted\"}'",
        p,
      ),
      6,
      reason: 'owner answer 5a',
    );
    expect(await count(admin, _c('delegation'), p), plan.countries.length);

    // The presets of Task 1, with input end_total (ruling after Tasks 2-3).
    for (final r in await admin.execute(
      Sql.named(
        'select params from public.tournament_discipline '
        'where tournament_id = @t::uuid',
      ),
      parameters: p,
    )) {
      final stages =
          ((r.first! as Map<String, Object?>)['stages']! as List<Object?>)
              .cast<Map<String, Object?>>();
      final q = stages[0]['params']! as Map<String, Object?>;
      final m =
          ((stages[1]['params']! as Map<String, Object?>)['match']!
                  as Map<String, Object?>)['params']!
              as Map<String, Object?>;
      expect(q['input'], 'end_total');
      expect(m['input'], 'end_total');
      expect(q['protest_window'], {
        'duration_s': 1800,
        'anchor': 'unit_submitted',
      });
    }

    final entries = plan.programs.fold<int>(
      0,
      (n, p) => n + p.athleteIds.length,
    );
    expect(await count(admin, _c('entry'), p), entries);
    expect(await count(admin, _c('entry_member'), p), entries);
    expect(await count(admin, _c('target_assignment'), p), plan.targets.length);
    // The planted legacy targetAssignment place is used.
    final legacy = plan.targets.entries.where(
      (e) =>
          e.key.$1 == Discipline.qalqan &&
          plan.athletes[e.key.$2]!.targetQalqan == null,
    );
    expect(legacy, hasLength(1));
    expect(
      await count(
        admin,
        'select count(*)::int from public.target_assignment '
        'where entry_id = @e::uuid and target_no = @n and position = @pos',
        {
          'e': st.entry(Discipline.qalqan, legacy.single.key.$2),
          'n': legacy.single.value.$1,
          'pos': legacy.single.value.$2,
        },
      ),
      1,
    );

    // People: one per athlete, through a purged claim, consent unknown.
    expect(persons.length, plan.athletes.length);
    expect(
      await count(
        admin,
        'select count(distinct person_id)::int from public.entry_member '
        'where tournament_id = @t::uuid',
        p,
      ),
      plan.athletes.length,
    );
    expect(
      await count(admin, '''
select count(*)::int from public.person pe
where pe.id in (select person_id from public.entry_member where tournament_id = @t::uuid)
  and pe.consent_status = 'unknown' ''', p),
      plan.athletes.length,
    );
    expect(
      await count(admin, '''
select count(*)::int from public.person_claim
where tournament_id = @t::uuid and status = 'created' and purged_at is not null
  and family_name is null and given_name is null''', p),
      plan.athletes.length,
    );
    expect(notes, isEmpty, reason: 'nothing skipped while writing entries');

    // Repeat: nothing new, the same ids.
    final before = await structureRows(admin, t);
    final persons2 = await runStructure(operator, plan, ids, decisions);
    expect(await structureRows(admin, t), before);
    expect(persons2.$2, persons);
  });

  test('saved registry decisions are applied and written back without '
      'names', () async {
    final ids = ImportIds(uniqueSlug('registry'));
    final existing =
        (await admin.execute(
              "insert into public.person (family_name, given_name) "
              "values ('EXISTING-CODE', '') returning id::text",
            )).first.first!
            as String;
    final linked = plan.athletes.keys.toList()..sort();
    final athlete = linked.first;
    final file = RegistryDecisions.parse(
      'athletes:\n'
      '  "$athlete": {decision: link, person_id: "$existing"}\n',
    );

    final (st, persons, _) = await runStructure(operator, plan, ids, file);
    expect(persons[athlete], existing);
    for (final pr in plan.programs.where(
      (pr) => pr.athleteIds.contains(athlete),
    )) {
      expect(
        await count(
          admin,
          'select count(*)::int from public.entry_member '
          'where entry_id = @e::uuid and person_id = @p::uuid',
          {'e': st.entry(pr.discipline, athlete), 'p': existing},
        ),
        1,
      );
    }
    expect(
      await count(
        admin,
        'select count(*)::int from public.person where id = @p::uuid',
        {'p': ids.of('person/$athlete')},
      ),
      0,
      reason: 'link creates no person',
    );
    expect(
      await count(
        admin,
        "select count(*)::int from public.person_claim "
        "where id = @c::uuid and status = 'linked'",
        {'c': ids.of('claim/$athlete')},
      ),
      1,
    );

    // Written back: every athlete, the link kept, no names.
    final text = file.toYaml();
    final reread = RegistryDecisions.parse(text);
    expect(reread.athletes.keys.toSet(), plan.athletes.keys.toSet());
    expect(reread.athletes[athlete]!.action, RegistryAction.link);
    expect(reread.athletes[athlete]!.personId, existing);
    for (final a in ex.athletes.values) {
      expect(text, isNot(contains(a.fullName)));
    }

    // A different decision for an already resolved claim is refused.
    final changed = RegistryDecisions.parse(
      'athletes:\n'
      '  "$athlete": {decision: create, person_id: "${ids.of('person/$athlete')}"}\n',
    );
    await expectLater(
      runStructure(operator, plan, ids, changed),
      throwsA(
        isA<ImportException>().having(
          (e) => e.message,
          'message',
          allOf(contains('claim_already_resolved'), contains(athlete)),
        ),
      ),
    );
  });
}

String _c(String table) =>
    'select count(*)::int from public.$table where tournament_id = @t::uuid';
