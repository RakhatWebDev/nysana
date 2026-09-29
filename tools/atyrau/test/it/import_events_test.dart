@Tags(['it'])
library;

import 'dart:io';

import 'package:atyrau/src/cli.dart';
import 'package:atyrau/src/commands.dart';
import 'package:atyrau/src/firestore/reader.dart';
import 'package:atyrau/src/import/command.dart';
import 'package:atyrau/src/import/registry.dart';
import 'package:atyrau/src/precheck.dart';
import 'package:atyrau/src/protocols.dart';
import 'package:atyrau/src/synth.dart';
import 'package:postgres/postgres.dart';
import 'package:test/test.dart';

import 'support.dart';

/// Every decision item decided as proposed (else data_error); protest
/// outcomes alternate upheld / rejected by id order.
String decisionsYaml(FirestoreExport ex) {
  final items = precheckItems(ex);
  final b = StringBuffer('decisions:\n');
  for (final i in items.where((i) => i.level == ItemLevel.decision)) {
    b.writeln('  "${i.id}": ${(i.suggested ?? Resolution.dataError).wire}');
  }
  b.writeln('protest_outcomes:');
  final protests = [
    for (final i in items)
      if (i.level == ItemLevel.protest) i.protestId!,
  ]..sort();
  for (var k = 0; k < protests.length; k++) {
    b.writeln('  "${protests[k]}": ${k.isEven ? 'upheld' : 'rejected'}');
  }
  return b.toString();
}

List<Map<String, Object?>> casesOf(SynthBundle b, String name) => [
  for (final c in b.manifest['cases']! as List<Object?>)
    if ((c! as Map<String, Object?>)['case'] == name) c as Map<String, Object?>,
];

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
    File(
      '${dir.path}/precheck_decisions.yaml',
    ).writeAsStringSync(decisionsYaml(ex));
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
}
