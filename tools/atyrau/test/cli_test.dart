import 'package:atyrau/src/cli.dart';
import 'package:test/test.dart';

Future<({int code, String out, String err, List<CommandArgs> seen})> run(
  List<String> args,
) async {
  final out = StringBuffer();
  final err = StringBuffer();
  final seen = <CommandArgs>[];
  Future<int> capture(CommandArgs a, StringSink _, StringSink _) async {
    seen.add(a);
    return ExitCodes.ok;
  }

  final code = await runCli(
    args,
    out: out,
    err: err,
    handlers: {for (final c in buildCommands()) c.name: capture},
  );
  return (code: code, out: '$out', err: '$err', seen: seen);
}

void main() {
  group('unknown command and help', () {
    test('unknown command exits 1 with the help', () async {
      final r = await run(['frobnicate']);
      expect(r.code, ExitCodes.error);
      expect(r.err, contains('Unknown command "frobnicate"'));
      expect(r.err, contains('Usage: atyrau <command>'));
      for (final c in ['precheck', 'import', 'recompute', 'compare', 'run']) {
        expect(r.err, contains(c));
      }
      expect(r.seen, isEmpty);
    });

    test('no arguments exits 1 with the help', () async {
      final r = await run([]);
      expect(r.code, ExitCodes.error);
      expect(r.err, contains('Usage: atyrau <command>'));
    });

    test('help and --help exit 0', () async {
      for (final a in ['help', '--help']) {
        final r = await run([a]);
        expect(r.code, ExitCodes.ok);
        expect(r.out, contains('synth'));
      }
    });

    test('command --help prints its usage and exits 0', () async {
      final r = await run(['import', '--help']);
      expect(r.code, ExitCodes.ok);
      expect(r.out, contains('atyrau import <export>'));
      expect(r.seen, isEmpty);
    });
  });

  group('precheck', () {
    test('parses the export and the default report', () async {
      final r = await run(['precheck', 'exp']);
      expect(r.code, ExitCodes.ok);
      final a = r.seen.single as PrecheckArgs;
      expect(a.exportDir, 'exp');
      expect(a.report, 'precheck_report.md');
      expect(a.decisions, 'precheck_decisions.yaml');
    });

    test('--decisions names the decisions file', () async {
      final r = await run(['precheck', 'exp', '--decisions', 'd.yaml']);
      expect((r.seen.single as PrecheckArgs).decisions, 'd.yaml');
    });

    test('missing export is an error with usage', () async {
      final r = await run(['precheck']);
      expect(r.code, ExitCodes.error);
      expect(r.err, contains('missing argument <export>'));
      expect(r.err, contains('atyrau precheck <export>'));
    });

    test('extra positional is an error', () async {
      final r = await run(['precheck', 'a', 'b']);
      expect(r.code, ExitCodes.error);
      expect(r.err, contains('unexpected argument "b"'));
    });
  });

  group('import', () {
    const op = '11111111-2222-3333-4444-555555555555';
    test('parses export, db, operator and report', () async {
      final r = await run([
        'import',
        'exp',
        '--db',
        'postgres://x',
        '--operator',
        op,
        '--report',
        'r.md',
      ]);
      final a = r.seen.single as ImportArgs;
      expect(a.exportDir, 'exp');
      expect(a.dbUrl, 'postgres://x');
      expect(a.operator, op);
      expect(a.report, 'r.md');
      expect(a.decisions, 'precheck_decisions.yaml');
      expect(a.registry, 'registry_decisions.yaml');
      expect(a.expectedDir, isNull);
      expect(a.slug, 'altyn-orda-atyrau-2026');
    });

    test('parses decisions, registry, expected and slug', () async {
      final r = await run([
        'import',
        'exp',
        '--db',
        'postgres://x',
        '--operator',
        op,
        '--decisions',
        'd.yaml',
        '--registry',
        'reg.yaml',
        '--expected',
        'expected',
        '--slug',
        'another-slug',
      ]);
      final a = r.seen.single as ImportArgs;
      expect(a.decisions, 'd.yaml');
      expect(a.registry, 'reg.yaml');
      expect(a.expectedDir, 'expected');
      expect(a.slug, 'another-slug');
    });

    test('--db is required', () async {
      final r = await run(['import', 'exp', '--operator', op]);
      expect(r.code, ExitCodes.error);
      expect(r.err, contains('missing required option --db'));
    });

    test('--operator is required and is a uuid', () async {
      final r = await run(['import', 'exp', '--db', 'postgres://x']);
      expect(r.code, ExitCodes.error);
      expect(r.err, contains('missing required option --operator'));
      final bad = await run([
        'import',
        'exp',
        '--db',
        'postgres://x',
        '--operator',
        'someone',
      ]);
      expect(bad.code, ExitCodes.error);
      expect(bad.err, contains('--operator must be'));
    });

    test('--slug must be a tournament slug', () async {
      final r = await run([
        'import',
        'exp',
        '--db',
        'postgres://x',
        '--operator',
        op,
        '--slug',
        'Bad Slug',
      ]);
      expect(r.code, ExitCodes.error);
      expect(r.err, contains('--slug'));
    });
  });

  group('recompute', () {
    test('parses --db', () async {
      final r = await run(['recompute', '--db', 'postgres://x']);
      expect((r.seen.single as RecomputeArgs).dbUrl, 'postgres://x');
    });

    test('--db is required', () async {
      final r = await run(['recompute']);
      expect(r.code, ExitCodes.error);
    });
  });

  group('compare', () {
    test('parses both directories, corrections and defaults', () async {
      final r = await run([
        'compare',
        'exp',
        'expd',
        '--corrections',
        'kc.yaml',
      ]);
      final a = r.seen.single as CompareArgs;
      expect(a.exportDir, 'exp');
      expect(a.expectedDir, 'expd');
      expect(a.corrections, 'kc.yaml');
      expect(a.report, 'compare_report.md');
      expect(a.dbUrl, defaultDbUrl);
      expect(a.slug, 'altyn-orda-atyrau-2026');
    });

    test('--slug is validated', () async {
      final r = await run(['compare', 'e', 'x', '--slug', 'it-a1']);
      expect((r.seen.single as CompareArgs).slug, 'it-a1');
      expect(
        (await run(['compare', 'e', 'x', '--slug', 'Bad Slug'])).code,
        ExitCodes.error,
      );
    });

    test('needs both positionals', () async {
      final r = await run(['compare', 'exp']);
      expect(r.code, ExitCodes.error);
      expect(r.err, contains('missing argument <expected>'));
    });
  });

  group('run', () {
    test('parses export and expected', () async {
      final r = await run(['run', '--export', 'e', '--expected', 'x']);
      final a = r.seen.single as RunArgs;
      expect(a.exportDir, 'e');
      expect(a.expectedDir, 'x');
      expect(a.corrections, isNull);
      expect(a.outDir, '.');
      expect(a.decisions, 'precheck_decisions.yaml');
      expect(a.registry, isNull);
      expect(a.operator, isNull);
      expect(a.reset, isFalse);
      expect(a.slug, 'altyn-orda-atyrau-2026');
    });

    test('--reset, --operator (a uuid), --supabase-dir', () async {
      final r = await run([
        'run',
        '--export',
        'e',
        '--expected',
        'x',
        '--reset',
        '--operator',
        '0190aaaa-bbbb-7ccc-8ddd-eeeeeeeeeeee',
        '--supabase-dir',
        '/repo',
      ]);
      final a = r.seen.single as RunArgs;
      expect(a.reset, isTrue);
      expect(a.operator, '0190aaaa-bbbb-7ccc-8ddd-eeeeeeeeeeee');
      expect(a.supabaseDir, '/repo');
      final bad = await run([
        'run',
        '--export',
        'e',
        '--expected',
        'x',
        '--operator',
        'me',
      ]);
      expect(bad.code, ExitCodes.error);
    });

    test('--export and --expected are required', () async {
      expect((await run(['run', '--expected', 'x'])).code, ExitCodes.error);
      expect((await run(['run', '--export', 'e'])).code, ExitCodes.error);
    });
  });

  group('reconcile', () {
    test('two copies and the defaults', () async {
      final r = await run(['reconcile', 'a', 'b']);
      expect(r.code, ExitCodes.ok);
      final a = r.seen.single as ReconcileArgs;
      expect(a.copyA, 'a');
      expect(a.copyB, 'b');
      expect(a.outDir, 'acceptance/atyrau/expected');
      expect(a.report, 'reconcile_report.md');
    });

    test('options', () async {
      final r = await run([
        'reconcile',
        'a',
        'b',
        '--out',
        'o',
        '--report',
        'r.md',
      ]);
      final a = r.seen.single as ReconcileArgs;
      expect(a.outDir, 'o');
      expect(a.report, 'r.md');
    });

    test('a missing copy is an error', () async {
      final r = await run(['reconcile', 'a']);
      expect(r.code, ExitCodes.error);
      expect(r.err, contains('missing argument <copyB>'));
    });
  });

  group('synth', () {
    test('parses an integer seed', () async {
      final r = await run(['synth', '--seed', '42', '--out', 'o']);
      final a = r.seen.single as SynthArgs;
      expect(a.seed, 42);
      expect(a.outDir, 'o');
    });

    test('rejects a non-integer or missing seed', () async {
      final bad = await run(['synth', '--seed', 'abc']);
      expect(bad.code, ExitCodes.error);
      expect(bad.err, contains('--seed must be an integer'));
      expect((await run(['synth'])).code, ExitCodes.error);
    });
  });

  group('errors and handlers', () {
    test('unknown option is an error with usage', () async {
      final r = await run(['recompute', '--db', 'x', '--nope']);
      expect(r.code, ExitCodes.error);
      expect(r.err, contains('atyrau recompute'));
    });

    test('a command without a handler reports not implemented', () async {
      final err = StringBuffer();
      final code = await runCli(
        ['recompute', '--db', 'x'],
        out: StringBuffer(),
        err: err,
      );
      expect(code, ExitCodes.error);
      expect(err.toString(), contains('not implemented yet'));
    });

    test('the handler exit code is passed through', () async {
      final code = await runCli(
        ['compare', 'a', 'b'],
        out: StringBuffer(),
        err: StringBuffer(),
        handlers: {'compare': (a, o, e) async => ExitCodes.unresolved},
      );
      expect(code, ExitCodes.unresolved);
    });

    test('a handler exception becomes exit 1', () async {
      final err = StringBuffer();
      final code = await runCli(
        ['compare', 'a', 'b'],
        out: StringBuffer(),
        err: err,
        handlers: {
          'compare': (a, o, e) async => throw const FormatException('x'),
        },
      );
      expect(code, ExitCodes.error);
      expect(err.toString(), contains('atyrau compare'));
    });

    test('a handler Error (a TypeError) becomes exit 1 without a stack '
        'trace', () async {
      final err = StringBuffer();
      final Object v = 5;
      final code = await runCli(
        ['compare', 'a', 'b'],
        out: StringBuffer(),
        err: err,
        handlers: {'compare': (a, o, e) async => (v as String).length},
      );
      expect(code, ExitCodes.error);
      expect(err.toString(), contains('atyrau compare'));
      expect(err.toString(), isNot(contains('#0')));
    });
  });
}
