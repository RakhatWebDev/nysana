import 'dart:io';

import 'package:atyrau/src/cli.dart';
import 'package:atyrau/src/commands.dart';
import 'package:atyrau/src/run.dart';
import 'package:test/test.dart';

/// Fake steps: record the calls, answer with the given exit codes.
class Fake {
  Fake({this.codes = const {}, this.others = const []});

  final Map<String, int> codes;
  final List<String> others;
  final List<String> calls = [];
  final List<CommandArgs> args = [];

  CommandHandler handler(String name) => (a, out, err) async {
    calls.add(name);
    args.add(a);
    return codes[name] ?? ExitCodes.ok;
  };

  RunSteps get steps => RunSteps(
    reset: (dir, out, err) async {
      calls.add('reset');
      return codes['reset'] ?? 0;
    },
    otherTournaments: (db, slug) async {
      calls.add('others');
      return others;
    },
    ensureOperator: (db) async {
      calls.add('operator');
      return localOperatorId;
    },
    precheck: handler('precheck'),
    import: handler('import'),
    recompute: handler('recompute'),
    compare: handler('compare'),
  );
}

void main() {
  late Directory dir;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('atyrau_run_');
    addTearDown(() => dir.deleteSync(recursive: true));
    // The inputs the pre-flight check looks for (contents are the steps'
    // business; the steps are fakes here).
    Directory('${dir.path}/export').createSync();
    File('${dir.path}/export/manifest.json').writeAsStringSync('{}');
    Directory('${dir.path}/expected').createSync();
    for (final f in [
      'protocol_qualification.csv',
      'protocol_bracket.csv',
      'unreconciled.csv',
    ]) {
      File('${dir.path}/expected/$f').writeAsStringSync('');
    }
    File('${dir.path}/kc.yaml').writeAsStringSync('corrections: []\n');
  });

  RunArgs args({
    String db = defaultDbUrl,
    bool reset = false,
    String? operator,
    String? exportDir,
    String? expectedDir,
    String? corrections,
    String? registry,
  }) => RunArgs(
    exportDir: exportDir ?? '${dir.path}/export',
    expectedDir: expectedDir ?? '${dir.path}/expected',
    corrections: corrections ?? '${dir.path}/kc.yaml',
    registry: registry,
    dbUrl: db,
    outDir: '${dir.path}/reports',
    reset: reset,
    operator: operator,
    supabaseDir: dir.path,
  );

  Future<(int, String, String)> go(Fake f, RunArgs a) async {
    final out = StringBuffer();
    final err = StringBuffer();
    final code = await runPipeline(a, out, err, steps: f.steps);
    return (code, '$out', '$err');
  }

  test(
    'precheck, import, recompute, compare in order; reports in --out',
    () async {
      final f = Fake();
      final (code, out, _) = await go(f, args(reset: true));
      expect(code, ExitCodes.ok);
      expect(f.calls, [
        'reset',
        'others',
        'precheck',
        'operator',
        'import',
        'recompute',
        'compare',
      ]);
      final imp = f.args[1] as ImportArgs;
      expect(imp.operator, localOperatorId);
      expect(imp.expectedDir, '${dir.path}/expected');
      expect(imp.registry, '${dir.path}/reports/registry_decisions.yaml');
      expect(imp.report, '${dir.path}/reports/import_report.md');
      final cmp = f.args[3] as CompareArgs;
      expect(cmp.corrections, '${dir.path}/kc.yaml');
      expect(cmp.report, '${dir.path}/reports/compare_report.md');
      expect(out, contains('run: done'));
      expect(Directory('${dir.path}/reports').existsSync(), isTrue);
    },
  );

  for (final (failing, code, ran) in [
    ('precheck', ExitCodes.unresolved, ['precheck']),
    ('import', ExitCodes.unresolved, ['precheck', 'import']),
    ('recompute', ExitCodes.error, ['precheck', 'import', 'recompute']),
    (
      'compare',
      ExitCodes.unresolved,
      ['precheck', 'import', 'recompute', 'compare'],
    ),
  ]) {
    test('stops at the first failing step: $failing', () async {
      final f = Fake(codes: {failing: code});
      final (got, out, _) = await go(f, args(operator: localOperatorId));
      expect(got, code);
      expect([
        for (final c in f.calls)
          if (c != 'others') c,
      ], ran);
      expect(out, contains('run: stopped at $failing (exit $code)'));
    });
  }

  test('a failed db reset stops the run', () async {
    final f = Fake(codes: {'reset': 1});
    final (code, _, _) = await go(f, args(reset: true));
    expect(code, ExitCodes.error);
    expect(f.calls, ['reset']);
  });

  test('a local stack only', () async {
    final f = Fake();
    final (code, _, err) = await go(
      f,
      args(db: 'postgres://u:p@db.example.com:5432/postgres'),
    );
    expect(code, ExitCodes.error);
    expect(err, contains('is not a local database'));
    expect(f.calls, isEmpty);
  });

  test('refuses a database with other tournaments (not clean)', () async {
    final f = Fake(others: ['it-events-1234', 'x']);
    final (code, _, err) = await go(f, args());
    expect(code, ExitCodes.error);
    expect(err, contains('2 other tournament(s)'));
    expect(err, contains('add --reset'));
    expect(f.calls, ['others']);
  });

  test('--operator is used as given', () async {
    const op = '0190aaaa-bbbb-7ccc-8ddd-eeeeeeeeeeee';
    final f = Fake();
    await go(f, args(operator: op));
    expect(f.calls, isNot(contains('operator')));
    expect((f.args[1] as ImportArgs).operator, op);
  });

  test('finds the project with supabase/config.toml above a directory', () {
    Directory('${dir.path}/supabase').createSync();
    File('${dir.path}/supabase/config.toml').writeAsStringSync('');
    final deep = Directory('${dir.path}/tools/atyrau')
      ..createSync(recursive: true);
    expect(findSupabaseProject(deep.path), Directory(dir.path).absolute.path);
  });

  test('pre-flight: missing inputs stop the run before anything is touched, '
      'one clear line per path (no raw exception)', () async {
    final f = Fake();
    final (code, _, err) = await go(
      f,
      args(
        reset: true,
        exportDir: '${dir.path}/no-export',
        expectedDir: '${dir.path}/no-expected',
        registry: '${dir.path}/no-dir/registry_decisions.yaml',
      ),
    );
    expect(code, ExitCodes.error);
    expect(f.calls, isEmpty);
    expect(err, contains('export folder not found: ${dir.path}/no-export'));
    expect(err, contains('expected folder not found: ${dir.path}/no-expected'));
    expect(err, contains('folder of --registry not found: ${dir.path}/no-dir'));
    expect(err, isNot(contains('Exception')));

    File('${dir.path}/expected/protocol_bracket.csv').deleteSync();
    File('${dir.path}/expected/unreconciled.csv').deleteSync();
    File('${dir.path}/export/manifest.json').deleteSync();
    final (code2, _, err2) = await go(f, args());
    expect(code2, ExitCodes.error);
    expect(f.calls, isEmpty);
    expect(err2, contains('${dir.path}/export/manifest.json'));
    expect(err2, contains('${dir.path}/expected/protocol_bracket.csv'));
    expect(
      err2,
      contains(
        'unreconciled.csv not found: ${dir.path}/expected/unreconciled.csv',
      ),
    );
  });

  test(
    'final review probe 7: a missing corrections (and decisions) file is '
    'no error on the first run — the run says so and every step runs',
    () async {
      final f = Fake();
      final (code, out, err) = await go(
        f,
        args(corrections: '${dir.path}/nonexistent.yaml'),
      );
      expect(code, ExitCodes.ok, reason: err);
      expect(f.calls, [
        'others',
        'precheck',
        'operator',
        'import',
        'recompute',
        'compare',
      ]);
      expect(
        out,
        contains(
          'corrections file not found: ${dir.path}/nonexistent.yaml — no '
          'corrections yet',
        ),
      );
      expect(
        (f.args[3] as CompareArgs).corrections,
        '${dir.path}/nonexistent.yaml',
      );
    },
  );

  test('the binary knows the command', () {
    expect(commandHandlers.keys, contains('run'));
  });
}
