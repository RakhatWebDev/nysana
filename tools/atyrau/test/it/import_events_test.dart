@Tags(['it'])
library;

import 'dart:io';

import 'package:atyrau/src/cli.dart';
import 'package:atyrau/src/commands.dart';
import 'package:atyrau/src/firestore/model.dart';
import 'package:atyrau/src/firestore/reader.dart';
import 'package:atyrau/src/import/session.dart';
import 'package:atyrau/src/import/command.dart';
import 'package:atyrau/src/import/registry.dart';
import 'package:atyrau/src/precheck.dart';
import 'package:atyrau/src/protocols.dart';
import 'package:atyrau/src/synth.dart';
import 'package:postgres/postgres.dart';
import 'package:test/test.dart';

import 'support.dart';

List<Map<String, Object?>> casesOf(SynthBundle b, String name) => [
  for (final c in b.manifest['cases']! as List<Object?>)
    if ((c! as Map<String, Object?>)['case'] == name) c as Map<String, Object?>,
];

/// [ex] with match [id] playing [athlete1] in slot 1 (an athlete of another
/// match of the same bracket): the core then sees a bracket conflict.
FirestoreExport withSlot1(FirestoreExport ex, String id, String athlete1) {
  final m = ex.matches[id]!;
  final changed = MatchDoc(
    matchId: m.matchId,
    discipline: m.discipline,
    category: m.category,
    stage: m.stage,
    status: m.status,
    athlete1Id: athlete1,
    athlete2Id: m.athlete2Id,
    athlete1Name: m.athlete1Name,
    athlete2Name: m.athlete2Name,
    athlete1Data: m.athlete1Data,
    athlete2Data: m.athlete2Data,
    score1: m.score1,
    score2: m.score2,
    winnerId: m.winnerId,
    createdAt: m.createdAt,
    roundScores: m.roundScores,
    shootOff1: m.shootOff1,
    shootOff2: m.shootOff2,
    openedBy: m.openedBy,
    openedAt: m.openedAt,
    liveRound: m.liveRound,
    arrowsByRound: m.arrowsByRound,
    timer: m.timer,
    lastEnteredBy: m.lastEnteredBy,
    lastEnteredAt: m.lastEnteredAt,
    reopenedBy: m.reopenedBy,
    reopenedAt: m.reopenedAt,
  );
  return FirestoreExport(
    manifest: ex.manifest,
    athletes: ex.athletes,
    athleteSeries: ex.athleteSeries,
    matches: {...ex.matches, id: changed},
    judges: ex.judges,
    bracketConfigs: ex.bracketConfigs,
    protests: ex.protests,
    targets: ex.targets,
    archives: ex.archives,
    archiveResults: ex.archiveResults,
    broadcastCount: ex.broadcastCount,
    judgeFeedbackCount: ex.judgeFeedbackCount,
    warnings: ex.warnings,
    issues: ex.issues,
  );
}

/// A small export of its own for a fixture tournament: three athletes of
/// Puta Mens and three of Puta Womens, no matches, protests or archives.
/// Imported, it has two started qualification stages and their units.
FirestoreExport fixtureExport(FirestoreExport ex) {
  final ids = <String>[];
  for (final c in [Category.mens, Category.womens]) {
    ids.addAll(
      (ex.athletes.entries
              .where(
                (e) =>
                    e.value.category == c &&
                    e.value.isTestData != true &&
                    e.value.disciplines.contains(Discipline.puta) &&
                    e.value.putaRounds.isNotEmpty &&
                    !ex.issues.any((i) => i.path == 'athletes/${e.key}'),
              )
              .map((e) => e.key)
              .toList()
            ..sort())
          .take(3),
    );
  }
  return FirestoreExport(
    manifest: ex.manifest,
    athletes: {for (final id in ids) id: ex.athletes[id]!},
    athleteSeries: const {},
    matches: const {},
    judges: ex.judges,
    bracketConfigs: ex.bracketConfigs,
    protests: const {},
    targets: ex.targets,
    archives: const {},
    archiveResults: const {},
    broadcastCount: 0,
    judgeFeedbackCount: 0,
    warnings: const [],
    issues: const [],
  );
}

/// Both protest ids of the import under [ids] already exist in a fixture
/// tournament of this test: that import's `protest.filed` is rejected
/// (`protest_exists`). Returns (qualification protest id, match protest id).
Future<(String, String)> plantProtestCollisions(
  Connection admin,
  String operator,
  FirestoreExport ex,
  ImportIds ids,
  String tag,
) async {
  final fixture = await runImport(
    export: fixtureExport(ex),
    dbUrl: itDbUrl,
    operator: operator,
    decisions: PrecheckDecisions.empty,
    registry: RegistryDecisions(),
    slug: uniqueSlug('$tag-fixture'),
  );
  expect(fixture.notAccepted, isEmpty);
  final earlier = (await admin.execute(
    Sql.named('''
select u.tournament_id::text, u.stage_id::text, u.id::text, 1
from public.result_unit u where u.tournament_id = @t::uuid
order by u.id limit 1'''),
    parameters: {'t': fixture.structure.tournament},
  )).single;
  final spare = await admin.execute(
    Sql.named('''
select l.event_id::text from public.event_log l
where l.tournament_id = @t::uuid and l.type = 'stage.started'
order by l.event_id limit 2'''),
    parameters: {'t': earlier[0]},
  );
  expect(spare, hasLength(2));
  String protestOf(ProtestRecordType type) =>
      ex.protests.entries.singleWhere((e) => e.value.recordType == type).key;
  final qualProtest = protestOf(ProtestRecordType.qualification);
  final matchProtest = protestOf(ProtestRecordType.match);
  for (final (k, id) in [(0, qualProtest), (1, matchProtest)]) {
    await admin.execute(
      Sql.named('''
insert into public.protest_case (id, tournament_id, stage_id, unit_id, side, filed_event_id)
values (@id::uuid, @t::uuid, @s::uuid, @u::uuid, @side, @e::uuid)'''),
      parameters: {
        'id': ids.of('protest/$id'),
        't': earlier[0],
        's': earlier[1],
        'u': earlier[2],
        'side': earlier[3],
        'e': spare[k][0],
      },
    );
  }
  return (qualProtest, matchProtest);
}

void main() {
  late Connection admin;
  late String operator;
  late SynthBundle bundle;
  late Directory dir;
  late FirestoreExport ex;
  late PrecheckDecisions decisions;
  late ProtocolSet expected;

  setUpAll(() async {
    admin = await openAdmin();
    operator = await createOperator(admin);
    dir = tempDir('atyrau_it_events_');
    bundle = synth(1)..writeTo(dir.path);
    ex = readExport('${dir.path}/export');
    decisions = PrecheckDecisions.parse(
      File('${dir.path}/precheck_decisions.yaml').readAsStringSync(),
    );
    final reconciled = reconcile(
      readProtocolDir('${dir.path}/protocols/copy_a'),
      readProtocolDir('${dir.path}/protocols/copy_b'),
    );
    expected = {
      for (final k in ProtocolKind.values)
        k: ProtocolFile(k, 'expected/${k.fileName}', reconciled.matched[k]!),
    };
  });

  test('import refuses to start with an undecided issue in scope or a '
      'protest without an outcome', () async {
    final slug = uniqueSlug('refused');
    await expectLater(
      runImport(
        export: ex,
        dbUrl: itDbUrl,
        operator: operator,
        decisions: PrecheckDecisions.empty,
        registry: RegistryDecisions(),
        slug: slug,
      ),
      throwsA(
        isA<Exception>().having(
          (e) => '$e',
          'message',
          allOf(
            contains('undecided unknown value in scope'),
            contains('resolved protest without an outcome'),
            isNot(contains('archives/')),
          ),
        ),
      ),
    );
    expect(
      await count(
        admin,
        'select count(*)::int from public.tournament where slug = @s',
        {'s': slug},
      ),
      0,
      reason: 'nothing written',
    );
  });

  test('a boundary shoot-off the core refuses is in the report with its '
      'reason code', () async {
    // The printed shoot-off of the Qalqan Womens boundary above what the
    // preset's phases allow (9 + 1 hits, then the judge).
    final rows = [
      for (final r in expected[ProtocolKind.qualification]!.rows)
        r.values['discipline'] == 'Qalqan' &&
                r.values['category'] == 'Womens' &&
                r.values['shootoff'] != noValue
            ? ProtocolRow(r.line, {
                ...r.values,
                'shootoff': '1${r.values['shootoff']}',
              }, r.key)
            : r,
    ];
    final result = await runImport(
      export: ex,
      dbUrl: itDbUrl,
      operator: operator,
      decisions: decisions,
      registry: RegistryDecisions(),
      expected: {
        ...expected,
        ProtocolKind.qualification: ProtocolFile(
          ProtocolKind.qualification,
          'expected/protocol_qualification.csv',
          rows,
        ),
      },
      slug: uniqueSlug('boundary'),
    );
    final report = renderImportReport(result);
    expect(result.notAccepted, isEmpty, reason: 'the trigger accepts it');
    expect(result.clean, isFalse);
    expect(report, contains('## Boundary shoot-off refused by the core'));
    expect(report, contains('shootoff_total_exceeds_phases'));
    expect(report, contains('Qalqan/Womens qualification: invalid_value:'));
    expect(
      report,
      contains('- `Qalqan/Womens qualification`: core flags invalid_value:'),
    );
  });

  test('the synthetic export is imported through the ingest trigger; a '
      'repeat import is only duplicates', () async {
    final slug = uniqueSlug('events');
    final result = await runImport(
      export: ex,
      dbUrl: itDbUrl,
      operator: operator,
      decisions: decisions,
      registry: RegistryDecisions(),
      expected: expected,
      slug: slug,
    );
    final t = result.structure.tournament;
    final p = {'t': t};
    final report = renderImportReport(result);

    // Every event accepted, as nysana_import / legacy_import.
    expect([
      for (final o in result.notAccepted)
        '${o.key} ${o.result.status} ${o.result.reason}',
    ], isEmpty);
    expect(report, contains('Every event was accepted'));
    final logged = await count(
      admin,
      'select count(*)::int from public.event_log where tournament_id = @t::uuid',
      p,
    );
    expect(logged, result.events.outcomes.length);
    expect(
      await count(admin, '''
select count(*)::int from public.event_log
where tournament_id = @t::uuid and (source <> 'legacy_import' or device_id is not null
  or lease_id is not null or ingest_status <> 'accepted'
  or effective_at <> client_recorded_at)''', p),
      0,
    );
    final types = {for (final o in result.events.outcomes) o.type};
    expect(
      types,
      containsAll([
        'stage.started',
        'score.entered',
        'score.submitted',
        'confirmation.recorded',
        'tie.resolved',
        'match.completed',
        'match.legacy_result',
        'entry.status_changed',
        'protest.filed',
        'protest.legacy_decided',
        'stage.legacy_certified',
      ]),
    );

    // The planted winner without a score and its inferred time are reported.
    final noScore = casesOf(bundle, 'winner_without_score').single['path'];
    final inferred = casesOf(bundle, 'time_inferred').single['path'];
    expect(
      report,
      contains('## Winners without a score (match.legacy_result)'),
    );
    expect(report, contains('- `$noScore`: winner without a score'));
    expect(report, contains('## Inferred times (time_inferred)'));
    expect(report, contains('- `$inferred`: no lastEnteredAt/openedAt'));
    expect(report, contains('`archives/Tournament_28_8_1530`: 4 result(s)'));
    // The decided in-scope unknown value (the unregistered discipline).
    final issue = ex.issues.singleWhere((i) => i.path.startsWith('athletes/'));
    expect(
      report,
      contains('- `${issueItemId(issue)}`: data_error — imported with a mark'),
    );
    expect(report, contains('Times are approximate'));
    expect(
      report,
      contains('`arrowsByRound` (finals judged shot by shot) is not imported'),
    );

    // Protest windows of the imported units closed long ago.
    expect(
      await count(admin, '''
select count(*)::int from public.result_unit_side s
join public.result_unit u on u.id = s.unit_id
where u.tournament_id = @t::uuid''', p),
      greaterThan(0),
    );
    expect(
      await count(admin, '''
select count(*)::int from public.result_unit_side s
join public.result_unit u on u.id = s.unit_id
where u.tournament_id = @t::uuid
  and (s.protest_deadline is null or s.protest_deadline > now())''', p),
      0,
    );

    // Structure closed and certified; the core seeded the brackets itself;
    // no stage has flags.
    expect(
      await count(
        admin,
        "select count(*)::int from public.tournament "
        "where id = @t::uuid and status = 'closed'",
        p,
      ),
      1,
    );
    expect(
      await count(
        admin,
        "select count(*)::int from public.stage "
        "where tournament_id = @t::uuid and lifecycle = 'certified'",
        p,
      ),
      12,
    );
    expect(result.events.flags, isEmpty, reason: report);
    // 5c: the final never played — both finalists dns on the bracket
    // stage; the core makes it void, without a flag, so its bracket is
    // certified with the others (12 above): no 1st place, both finalists
    // 2nd, the bronze match 4th and 5th. Their qualification is untouched.
    final unplayed = casesOf(bundle, 'final_not_played').single['path'];
    expect(
      report,
      contains('- `$unplayed`: the core leaves it void without a winner'),
    );
    final jw = result.structure;
    final dns = await admin.execute(
      Sql.named('''
select l.payload ->> 'entry_id', l.payload ->> 'status', l.stage_id::text
from public.event_log l
where l.tournament_id = @t::uuid and l.type = 'entry.status_changed'
order by 1'''),
      parameters: p,
    );
    expect(dns, hasLength(2));
    for (final r in dns) {
      expect(r[1], 'dns');
      expect(r[2], jw.bracketStage(Discipline.jamby, Category.womens));
    }
    final places = await admin.execute(
      Sql.named('''
select place, count(*)::int from public.proj_final_ranking
where competition_id = @c::uuid and place <= 5 group by 1 order by 1'''),
      parameters: {'c': jw.competition(Discipline.jamby, Category.womens)},
    );
    expect([for (final r in places) '${r[0]}x${r[1]}'], ['2x2', '4x1', '5x1']);
    final qual = await admin.execute(
      Sql.named('''
select s.total, s.qualified from public.proj_standing s
where s.stage_id = @s::uuid and s.entry_id = any(@e::uuid[])'''),
      parameters: {
        's': jw.qualificationStage(Discipline.jamby, Category.womens),
        'e': [for (final r in dns) r[0]],
      },
    );
    expect(qual, hasLength(2));
    for (final r in qual) {
      expect(r[1], isTrue, reason: 'still qualified');
      expect(r[0], greaterThan(0));
    }
    expect(report, isNot(contains('## Stages not certified')));
    expect(
      await count(
        admin,
        "select count(*)::int from public.protest_case "
        "where tournament_id = @t::uuid and status = 'decided'",
        p,
      ),
      2,
    );

    // The core agrees with every old slot (sides mapped by the core's own
    // proj_match), and every tie the core reported was resolved: by the
    // protocol inside the top 32, by shoot-off at the boundary with the
    // printed shoot-off as scores.
    expect(report, isNot(contains('Bracket divergence')));
    final ties = await admin.execute(
      Sql.named('''
select g ->> 'method' as method, count(*)::int as n,
       bool_and(g ? 'shootoff_scores') as scores
from public.event_log l, jsonb_array_elements(l.payload -> 'groups') g
where l.tournament_id = @t::uuid and l.type = 'tie.resolved'
group by 1 order by 1'''),
      parameters: p,
    );
    final byMethod = {
      for (final r in ties) r[0]! as String: (r[1]! as int, r[2]! as bool),
    };
    expect(byMethod.keys, unorderedEquals(['protocol', 'shootoff']));
    expect(byMethod['shootoff'], (1, true));

    // No names in the report.
    for (final a in ex.athletes.values) {
      expect(report, isNot(contains(a.fullName)));
    }

    // A repeat import through the command: only duplicates.
    final reportFile = '${dir.path}/import_report_2.md';
    final registryFile = '${dir.path}/registry_decisions.yaml';
    File(registryFile).writeAsStringSync(result.decisions.toYaml());
    Directory('${dir.path}/expected').createSync();
    for (final k in ProtocolKind.values) {
      File(
        '${dir.path}/expected/${k.fileName}',
      ).writeAsStringSync(protocolCsv(k, expected[k]!.rows));
    }
    final out = StringBuffer();
    final err = StringBuffer();
    final code2 = await runCli(
      [
        'import',
        '${dir.path}/export',
        '--db',
        itDbUrl,
        '--operator',
        operator,
        '--decisions',
        '${dir.path}/precheck_decisions.yaml',
        '--registry',
        registryFile,
        '--expected',
        '${dir.path}/expected',
        '--slug',
        slug,
        '--report',
        reportFile,
      ],
      out: out,
      err: err,
      handlers: commandHandlers,
    );
    expect(code2, ExitCodes.ok, reason: '$out\n$err');
    final report2 = File(reportFile).readAsStringSync();
    expect(
      report2,
      contains('| duplicate | ${result.events.outcomes.length} |'),
    );
    expect(report2, isNot(contains('| accepted |')));
    expect(
      await count(
        admin,
        'select count(*)::int from public.event_log '
        'where tournament_id = @t::uuid',
        p,
      ),
      logged,
      reason: 'the repeat wrote nothing',
    );
    expect(File(registryFile).readAsStringSync(), result.decisions.toYaml());
  });

  test('final review probe 1: a re-run without --reset answers duplicate '
      'for events rejected in the first run; they stay not accepted with '
      'the original status and reason', () async {
    final slug = uniqueSlug('dup-rejected');
    final ids = ImportIds(slug);
    final (qualProtest, matchProtest) = await plantProtestCollisions(
      admin,
      operator,
      ex,
      ids,
      'dup-rejected',
    );
    Future<ImportResult> run() => runImport(
      export: ex,
      dbUrl: itDbUrl,
      operator: operator,
      decisions: decisions,
      registry: RegistryDecisions(),
      expected: expected,
      slug: slug,
    );
    final first = await run();
    final filed = {'protest/$qualProtest/filed', 'protest/$matchProtest/filed'};
    expect({
      for (final o in first.notAccepted)
        if (filed.contains(o.key)) o.key,
    }, filed);

    final second = await run();
    final report = renderImportReport(second);
    expect(second.clean, isFalse, reason: report);
    for (final key in filed) {
      final o = second.events.outcomes.singleWhere((o) => o.key == key);
      expect(o.result.status, 'duplicate');
      expect(o.result.originalStatus, 'rejected');
      expect(o.result.ok, isFalse);
      expect(second.notAccepted, contains(o));
      expect(
        report,
        contains(
          '| `$key` | protest.filed | duplicate | original rejected '
          'protest_exists |',
        ),
      );
    }
    expect(
      report,
      isNot(contains('Every event was accepted (or is a duplicate')),
    );
    // Duplicates of accepted events stay ok.
    expect(
      second.events.outcomes.where(
        (o) => o.result.status == 'duplicate' && o.result.ok,
      ),
      isNotEmpty,
    );
  });

  test('a stage is certified only when its protests went in and the core '
      'reports no flag on it', () async {
    final slug = uniqueSlug('certify');
    final ids = ImportIds(slug);
    final (qualProtest, matchProtest) = await plantProtestCollisions(
      admin,
      operator,
      ex,
      ids,
      'certify',
    );
    // Puta Mens, first-round match 2 played by an athlete of match 1.
    final changed = withSlot1(
      ex,
      'puta_mens_1_16_2',
      ex.matches['puta_mens_1_16_1']!.athlete1Id!,
    );

    final result = await runImport(
      export: changed,
      dbUrl: itDbUrl,
      operator: operator,
      decisions: decisions,
      registry: RegistryDecisions(),
      expected: expected,
      slug: slug,
    );
    final st = result.structure;
    final report = renderImportReport(result);
    Future<String> lifecycle(String stage) async {
      final r = await admin.execute(
        Sql.named(
          'select lifecycle::text, started_at is not null from public.stage '
          'where id = @s::uuid',
        ),
        parameters: {'s': stage},
      );
      return r.single[1] == true ? r.single[0]! as String : 'not started';
    }

    expect(
      await lifecycle(st.qualificationStage(Discipline.qalqan, Category.mens)),
      'open',
      reason: 'the qualification protest was not imported\n$report',
    );
    expect(
      await lifecycle(st.bracketStage(Discipline.qalqan, Category.mens)),
      'not started',
    );
    expect(
      await lifecycle(st.bracketStage(Discipline.puta, Category.womens)),
      'open',
      reason: 'the match protest was not imported',
    );
    expect(
      await lifecycle(st.bracketStage(Discipline.puta, Category.mens)),
      'open',
      reason: 'the core flags the bracket',
    );
    expect(
      await count(
        admin,
        "select count(*)::int from public.stage "
        "where tournament_id = @t::uuid and lifecycle = 'certified'",
        {'t': st.tournament},
      ),
      8,
    );
    expect(result.clean, isFalse);
    expect(report, contains('## Stages not certified'));
    expect(
      report,
      contains(
        '- `Qalqan/Mens qualification`: protest events not accepted: '
        'protest/$qualProtest/filed rejected protest_exists',
      ),
    );
    expect(
      report,
      contains(
        '- `Puta/Womens bracket`: protest events not accepted: '
        'protest/$matchProtest/filed rejected protest_exists',
      ),
    );
    expect(report, contains('- `Puta/Mens bracket`: core flags '));
    expect(report, contains('bracket_conflict'));
  });
}
