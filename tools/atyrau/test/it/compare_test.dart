@Tags(['it'])
library;

import 'dart:io';

import 'package:atyrau/src/cli.dart';
import 'package:atyrau/src/commands.dart';
import 'package:atyrau/src/corrections.dart';
import 'package:atyrau/src/firestore/reader.dart';
import 'package:atyrau/src/import/command.dart';
import 'package:atyrau/src/import/registry.dart';
import 'package:atyrau/src/import/session.dart';
import 'package:atyrau/src/import/structure.dart';
import 'package:atyrau/src/firestore/model.dart';
import 'package:atyrau/src/precheck.dart';
import 'package:atyrau/src/protocols.dart';
import 'package:atyrau/src/synth.dart';
import 'package:postgres/postgres.dart';
import 'package:test/test.dart';

import 'support.dart';

/// The whole chain on the synthetic export: import → recompute (the real
/// worker in process) → compare against Firestore and the reconciled
/// protocols, with the synthetic known_corrections.yaml. The IT database is
/// shared with other suites (their tournaments are not import ones), so
/// recompute runs with --force here.
void main() {
  late Connection admin;
  late SynthBundle bundle;
  late Directory dir;
  late FirestoreExport ex;
  late String slug;
  late String operator;

  Map<String, Object?> caseOf(String name) => [
    for (final c in bundle.manifest['cases']! as List<Object?>)
      if ((c! as Map<String, Object?>)['case'] == name)
        c as Map<String, Object?>,
  ].single;

  Future<(int, String, String)> cli(List<String> args) async {
    final out = StringBuffer();
    final err = StringBuffer();
    final code = await runCli(
      args,
      out: out,
      err: err,
      handlers: commandHandlers,
    );
    return (code, '$out', '$err');
  }

  Future<(int, String)> compare({
    String expected = 'expected',
    String? corrections,
    String report = 'compare_report.md',
  }) async {
    final (code, out, err) = await cli([
      'compare',
      '${dir.path}/export',
      '${dir.path}/$expected',
      '--db',
      itDbUrl,
      '--slug',
      slug,
      '--report',
      '${dir.path}/$report',
      if (corrections != null) ...['--corrections', corrections],
    ]);
    expect(code, isNot(ExitCodes.error), reason: '$out\n$err');
    return (code, File('${dir.path}/$report').readAsStringSync());
  }

  String without(String correctionId, String name) {
    final all = KnownCorrections.parse(
      File('${dir.path}/known_corrections.yaml').readAsStringSync(),
    );
    final path = '${dir.path}/$name';
    File(path).writeAsStringSync(
      correctionsYaml([
        for (final c in all.corrections)
          if (c.id != correctionId) c,
      ]),
    );
    return path;
  }

  setUpAll(() async {
    admin = await openAdmin();
    operator = await createOperator(admin);
    dir = tempDir('atyrau_it_compare_');
    bundle = synth(1)..writeTo(dir.path);
    ex = readExport('${dir.path}/export');
    final (rc, rout, rerr) = await cli([
      'reconcile',
      '${dir.path}/protocols/copy_a',
      '${dir.path}/protocols/copy_b_checked',
      '--out',
      '${dir.path}/expected',
      '--report',
      '${dir.path}/reconcile_report.md',
    ]);
    expect(rc, ExitCodes.ok, reason: '$rout\n$rerr');
    slug = uniqueSlug('compare');
    final result = await runImport(
      export: ex,
      dbUrl: itDbUrl,
      operator: operator,
      decisions: PrecheckDecisions.parse(
        File('${dir.path}/precheck_decisions.yaml').readAsStringSync(),
      ),
      registry: RegistryDecisions(),
      expected: readProtocolDir('${dir.path}/expected'),
      slug: slug,
    );
    expect(result.clean, isTrue, reason: renderImportReport(result));
    final (code, out, err) = await cli([
      'recompute',
      '--db',
      itDbUrl,
      '--force',
    ]);
    expect(code, ExitCodes.ok, reason: '$out\n$err');
    expect(out, contains('queue empty, every cursor at the horizon'));
  });

  test('recompute leaves no work: the queue is empty and every cursor is at '
      'its last admitted event', () async {
    final (code, out, err) = await cli([
      'recompute',
      '--db',
      itDbUrl,
      '--force',
    ]);
    expect(code, ExitCodes.ok, reason: '$out\n$err');
    expect(
      await count(
        admin,
        '''
select count(*)::int from public.tournament t
where exists (
  select 1 from public.event_log l
  left join public.worker_cursor c on c.tournament_id = t.id
  where l.tournament_id = t.id and l.ingest_status <> 'rejected'
    and (c.tournament_id is null or (l.tx_id, l.seq) > (c.cursor_tx, c.cursor_seq)))''',
      ),
      0,
    );
    expect(
      await count(
        admin,
        "select count(*)::int from public.recompute_job "
        "where status in ('queued', 'running')",
      ),
      0,
    );
  });

  test('recompute refuses a database with a tournament that is not an '
      'import one, unless --force', () async {
    final slugOther = uniqueSlug('not-import');
    await admin.execute(
      Sql.named('''
insert into public.tournament (org_id, slug, name, starts_on, ends_on, timezone)
select id, @s, '{"en": "x"}'::jsonb, '2026-01-01', '2026-01-01', 'UTC'
from public.organization limit 1'''),
      parameters: {'s': slugOther},
    );
    addTearDown(
      () => admin.execute(
        Sql.named('delete from public.tournament where slug = @s'),
        parameters: {'s': slugOther},
      ),
    );
    final (code, _, err) = await cli(['recompute', '--db', itDbUrl]);
    expect(code, ExitCodes.error);
    expect(err, contains('not import ones'));
    expect(err, contains('--force'));
    final (forced, out, err2) = await cli([
      'recompute',
      '--db',
      itDbUrl,
      '--force',
    ]);
    expect(forced, ExitCodes.ok, reason: '$out\n$err2');
  });

  test('the synthetic export with the synthetic known_corrections.yaml: '
      'exit 0', () async {
    final (code, report) = await compare(
      corrections: '${dir.path}/known_corrections.yaml',
    );
    expect(code, ExitCodes.ok, reason: report);
    expect(report, contains('**No undescribed discrepancy.**'));
    expect(report, contains('- unreconciled.csv: 0 row(s)'));
    expect(report, isNot(contains('## Correction items that match no')));
    // Every correction is used; the Jamby Womens bracket of 16 and its
    // unplayed final (5c) agree in all three sources: no line for them.
    for (final id in [
      'countback-below-the-cut',
      'jamby-mens-stored-total',
      'puta-womens-1-8-transcription',
    ]) {
      expect(report, contains('`$id`'));
    }
    expect(report, isNot(contains('`bracket/Jamby/Womens/')));
    for (final a in ex.athletes.values) {
      expect(report, isNot(contains(a.fullName)));
    }
  });

  test('review probe: a described protocol cell retyped is undescribed '
      '("described values changed"), exit 2', () async {
    final te = caseOf('protocol_transcription_error');
    final key = te['key']! as Map<String, Object?>;
    final col = te['column']! as String;
    final set = readProtocolDir('${dir.path}/expected');
    final b = set[ProtocolKind.bracket]!;
    final rows = [
      for (final r in b.rows)
        r.values['discipline'] == 'Puta' &&
                r.values['category'] == 'Womens' &&
                r.values['stage'] == '1_8' &&
                r.values['match'] == key['match'] &&
                r.values['slot'] == key['slot']
            ? ProtocolRow(r.line, {
                ...r.values,
                col: '14',
                // Keep the row valid: its total follows the retyped round.
                'total':
                    '${int.parse(r.values['total']!) + 14 - int.parse(r.values[col]!)}',
                'shootoff': r.values['shootoff'] == noValue
                    ? noValue
                    : '${r.values['shootoff']!.split('+').first}+'
                          '${int.parse(r.values['total']!) + 14 - int.parse(r.values[col]!)}',
              }, r.key)
            : r,
    ];
    final probe = Directory('${dir.path}/expected_probe')..createSync();
    for (final k in ProtocolKind.values) {
      File('${probe.path}/${k.fileName}').writeAsStringSync(
        protocolCsv(k, k == ProtocolKind.bracket ? rows : set[k]!.rows),
      );
    }
    File('${probe.path}/unreconciled.csv').writeAsStringSync(
      File('${dir.path}/expected/unreconciled.csv').readAsStringSync(),
    );
    final (code, report) = await compare(
      expected: 'expected_probe',
      corrections: '${dir.path}/known_corrections.yaml',
      report: 'compare_probe.md',
    );
    expect(code, ExitCodes.unresolved);
    expect(
      report,
      contains(
        '| `bracket/Puta/Womens/1_8/${key['match']}/slot${key['slot']}/$col` '
        '| ${te['firestore']} | ${te['firestore']} | 14 | protocol_edit | '
        'described values changed',
      ),
    );
  });

  test(
    'one correction removed: exit 2 and a report line for its item',
    () async {
      final (code, report) = await compare(
        corrections: without('jamby-mens-stored-total', 'kc_without_one.yaml'),
        report: 'compare_without_one.md',
      );
      expect(code, ExitCodes.unresolved);
      expect(report, contains('**1 undescribed discrepancy (exit 2).**'));
      final m40 = caseOf('qualification_total_mismatch');
      final undescribed = report
          .split('## Undescribed discrepancies')[1]
          .split('## Described')[0];
      expect(
        undescribed,
        matches(
          RegExp(
            r'\| `qualification/Jamby/Mens/[0-9]+[A-H]/total` \| '
            '${m40['ends_sum']} \\| ${m40['stored']} \\| ${m40['ends_sum']} '
            r'\| firestore_error \|',
          ),
        ),
      );
    },
  );

  test('the planted transcription error is classified "protocol edit or '
      'transcription error"', () async {
    final (code, report) = await compare(
      corrections: without('puta-womens-1-8-transcription', 'kc_no_te.yaml'),
      report: 'compare_no_te.md',
    );
    expect(code, ExitCodes.unresolved);
    final te = caseOf('protocol_transcription_error');
    final key = te['key']! as Map<String, Object?>;
    final base = 'bracket/Puta/Womens/1_8/${key['match']}/slot${key['slot']}';
    expect(
      report,
      contains(
        '| `$base/${te['column']}` | ${te['firestore']} | ${te['firestore']} '
        '| ${te['protocol']} | protocol_edit |',
      ),
    );
    expect(report, contains('| `$base/total` |'));
    expect(
      report,
      contains(
        '| protocol_edit | protocol edited by hand or transcription error '
        '(core = Firestore ≠ protocol) |',
      ),
    );
  });

  test('copies not reconciled: unreconciled.csv rows fail the comparison '
      '(coverage)', () async {
    final (rc, _, _) = await cli([
      'reconcile',
      '${dir.path}/protocols/copy_a',
      '${dir.path}/protocols/copy_b',
      '--out',
      '${dir.path}/expected_b',
      '--report',
      '${dir.path}/reconcile_b.md',
    ]);
    expect(rc, ExitCodes.unresolved);
    final (code, report) = await compare(
      expected: 'expected_b',
      corrections: '${dir.path}/known_corrections.yaml',
      report: 'compare_b.md',
    );
    expect(code, ExitCodes.unresolved);
    final d = caseOf('protocol_copy_discrepancy');
    final k = d['key']! as Map<String, Object?>;
    expect(report, contains('- unreconciled.csv: 1 row(s)'));
    expect(
      report,
      contains(
        '| `unreconciled/protocol_qualification.csv/Puta/Womens/'
        '${k['target']}/${k['position']}` |',
      ),
    );
    expect(
      report,
      contains(
        '| `qualification/Puta/Womens/${k['target']}${k['position']}/row` |',
      ),
    );
  });
  test('final review probe 2: a stage whose fold failed, was folded by '
      'another core version or lags the journal makes compare and import '
      'exit 2', () async {
    final st = StructureIds(ImportIds(slug));
    final failed = st.bracketStage(Discipline.puta, Category.mens);
    final stale = st.qualificationStage(Discipline.qalqan, Category.womens);
    final behind = st.qualificationStage(Discipline.jamby, Category.mens);
    final saved = await admin.execute(
      Sql.named('''
select stage_id::text, error, core_version, computed_at_seq
from public.proj_stage_status where stage_id = any(@s::uuid[])'''),
      parameters: {
        's': [failed, stale, behind],
      },
    );
    expect(saved, hasLength(3));
    addTearDown(() async {
      for (final r in saved) {
        await admin.execute(
          Sql.named('''
update public.proj_stage_status
set error = @e, core_version = @v, computed_at_seq = @q
where stage_id = @s::uuid'''),
          parameters: {'s': r[0], 'e': r[1], 'v': r[2], 'q': r[3]},
        );
      }
    });
    await admin.execute(
      Sql.named(
        "update public.proj_stage_status set error = 'probe' "
        'where stage_id = @s::uuid',
      ),
      parameters: {'s': failed},
    );
    await admin.execute(
      Sql.named(
        "update public.proj_stage_status set core_version = '0.0.1' "
        'where stage_id = @s::uuid',
      ),
      parameters: {'s': stale},
    );
    await admin.execute(
      Sql.named(
        'update public.proj_stage_status set computed_at_seq = 1 '
        'where stage_id = @s::uuid',
      ),
      parameters: {'s': behind},
    );
    const lines = [
      '`Puta/Mens bracket`: the core fold failed',
      '`Qalqan/Womens qualification`: folded by core 0.0.1, this tool runs '
          'core ',
      '`Jamby/Mens qualification`: projections behind the journal (computed '
          'at seq 1, last admitted event seq ',
    ];

    final (code, report) = await compare(
      corrections: '${dir.path}/known_corrections.yaml',
      report: 'compare_probe2.md',
    );
    expect(code, ExitCodes.unresolved, reason: report);
    for (final l in lines) {
      expect(report, contains(l));
    }
    expect(report, isNot(contains('probe')));

    final again = await runImport(
      export: ex,
      dbUrl: itDbUrl,
      operator: operator,
      decisions: PrecheckDecisions.parse(
        File('${dir.path}/precheck_decisions.yaml').readAsStringSync(),
      ),
      registry: RegistryDecisions(),
      expected: readProtocolDir('${dir.path}/expected'),
      slug: slug,
    );
    final importReport = renderImportReport(again);
    expect(again.notAccepted, isEmpty, reason: importReport);
    expect(again.clean, isFalse, reason: importReport);
    for (final l in lines) {
      expect(importReport, contains(l));
    }
  });
  test('final review probe 7: a missing corrections file is an empty set '
      '(first run): compare writes its report and exits 2, not 1', () async {
    final missing = '${dir.path}/nonexistent.yaml';
    final (code, report) = await compare(
      corrections: missing,
      report: 'compare_probe7.md',
    );
    expect(code, ExitCodes.unresolved, reason: report);
    expect(report, contains('undescribed discrepanc'));
    expect(
      report,
      contains('known_corrections.yaml was not found: no corrections yet'),
    );
  });
  test('final review probe 5: expected without unreconciled.csv — compare '
      'refuses (exit 1, clear message) instead of comparing', () async {
    final copy = Directory('${dir.path}/expected_no_unrec')..createSync();
    for (final f in Directory('${dir.path}/expected').listSync()) {
      if (f is File && !f.path.endsWith('/unreconciled.csv')) {
        f.copySync('${copy.path}/${f.uri.pathSegments.last}');
      }
    }
    final (code, out, err) = await cli([
      'compare',
      '${dir.path}/export',
      copy.path,
      '--db',
      itDbUrl,
      '--slug',
      slug,
      '--report',
      '${dir.path}/compare_probe5.md',
      '--corrections',
      '${dir.path}/known_corrections.yaml',
    ]);
    expect(code, ExitCodes.error, reason: '$out\n$err');
    expect(
      err,
      contains('unreconciled.csv not found: ${copy.path}/unreconciled.csv'),
    );
    expect(err, isNot(contains('Exception')));
    expect(File('${dir.path}/compare_probe5.md').existsSync(), isFalse);
  });
}
