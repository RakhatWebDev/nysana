/// `atyrau run --export <dir> --expected <dir>`: `precheck → import →
/// recompute → compare` in one command on a clean local Supabase stack
/// (subproject 5 spec §7, core spec §7.7), stopping at the first step that
/// exits non-zero (its exit code is the run's).
///
/// A local stack only: the in-process worker folds every tournament with
/// pending work in the database, and the run creates the local operator
/// account when none is given. `--reset` runs `npx supabase db reset` first;
/// without it, the run refuses a database that holds a tournament other than
/// the imported one.
library;

import 'dart:io';

import 'package:postgres/postgres.dart';

import 'cli.dart';
import 'compare.dart';
import 'import/command.dart';
import 'import/session.dart';
import 'precheck.dart';
import 'recompute.dart';

/// The `app_user` (and its person, a code without a name) of the local run
/// operator, when `--operator` is not given.
final localOperatorId = ImportIds.global('operator/local-run');
final _localOperatorPerson = ImportIds.global('operator/local-run/person');

/// Hosts a run may write to.
const _localHosts = {'127.0.0.1', 'localhost', '::1', '[::1]'};

/// The steps of a run; tests replace them.
class RunSteps {
  const RunSteps({
    this.reset = _reset,
    this.otherTournaments = _otherTournaments,
    this.ensureOperator = _ensureOperator,
    this.precheck = precheckCommand,
    this.import = importCommand,
    this.recompute = recomputeCommand,
    this.compare = compareCommand,
  });

  /// `npx supabase db reset` in the project directory; returns the exit code.
  final Future<int> Function(String projectDir, StringSink out, StringSink err)
  reset;

  /// Slugs of the tournaments in the database other than [slug].
  final Future<List<String>> Function(String dbUrl, String slug)
  otherTournaments;

  /// Creates the local operator when missing; returns its `app_user` id.
  final Future<String> Function(String dbUrl) ensureOperator;
  final CommandHandler precheck;
  final CommandHandler import;
  final CommandHandler recompute;
  final CommandHandler compare;
}

/// The nearest directory at or above [from] with `supabase/config.toml`.
String? findSupabaseProject(String from) {
  var dir = Directory(from).absolute;
  while (true) {
    if (File('${dir.path}/supabase/config.toml').existsSync()) return dir.path;
    final parent = dir.parent;
    if (parent.path == dir.path) return null;
    dir = parent;
  }
}

Future<int> _reset(String projectDir, StringSink out, StringSink err) async {
  final r = await Process.run('npx', [
    'supabase',
    'db',
    'reset',
  ], workingDirectory: projectDir);
  if (r.exitCode != 0) {
    err
      ..writeln('npx supabase db reset failed (exit ${r.exitCode}):')
      ..writeln('${r.stdout}'.trim())
      ..writeln('${r.stderr}'.trim());
  }
  return r.exitCode;
}

Future<List<String>> _otherTournaments(String dbUrl, String slug) async {
  final c = await openDb(dbUrl);
  try {
    final r = await c.execute(
      Sql.named(
        'select slug from public.tournament where slug <> @s order by slug',
      ),
      parameters: {'s': slug},
    );
    return [for (final row in r) row.first! as String];
  } finally {
    await c.close();
  }
}

Future<String> _ensureOperator(String dbUrl) async {
  final c = await openDb(dbUrl);
  try {
    await c.runTx((tx) async {
      await tx.execute(
        Sql.named('''
insert into auth.users (id, email, aud, role)
values (@u::uuid, 'atyrau-run-operator@local.invalid', 'authenticated', 'authenticated')
on conflict (id) do nothing'''),
        parameters: {'u': localOperatorId},
      );
      await tx.execute(
        Sql.named('''
insert into public.person (id, family_name, given_name)
values (@p::uuid, 'OPERATOR', 'atyrau run')
on conflict (id) do nothing'''),
        parameters: {'p': _localOperatorPerson},
      );
      await tx.execute(
        Sql.named('''
insert into public.app_user (id, person_id) values (@u::uuid, @p::uuid)
on conflict (id) do nothing'''),
        parameters: {'u': localOperatorId, 'p': _localOperatorPerson},
      );
    });
  } finally {
    await c.close();
  }
  return localOperatorId;
}

/// `atyrau run`.
Future<int> runCommand(CommandArgs args, StringSink out, StringSink err) =>
    runPipeline(args as RunArgs, out, err);

/// The run with replaceable [steps].
Future<int> runPipeline(
  RunArgs a,
  StringSink out,
  StringSink err, {
  RunSteps steps = const RunSteps(),
}) async {
  final host = Uri.parse(a.dbUrl).host;
  if (!_localHosts.contains(host)) {
    err.writeln(
      'atyrau run: $host is not a local database. run is for a clean local '
      'Supabase stack only: its worker folds every tournament in the '
      'database and it creates a local operator. Never point it at a shared '
      'or production database.',
    );
    return ExitCodes.error;
  }
  Directory(a.outDir).createSync(recursive: true);
  String outFile(String name) => '${a.outDir}/$name';

  if (a.reset) {
    final project =
        a.supabaseDir ?? findSupabaseProject(Directory.current.path);
    if (project == null) {
      err.writeln(
        'atyrau run: no supabase/config.toml above ${Directory.current.path}; '
        'give --supabase-dir',
      );
      return ExitCodes.error;
    }
    out.writeln('run: npx supabase db reset in $project');
    final code = await steps.reset(project, out, err);
    if (code != 0) return ExitCodes.error;
  }
  final others = await steps.otherTournaments(a.dbUrl, a.slug);
  if (others.isNotEmpty) {
    err.writeln(
      'atyrau run: the database holds ${others.length} other tournament(s) '
      '(${others.take(3).join(', ')}${others.length > 3 ? ', …' : ''}); run on '
      'a clean local stack: add --reset',
    );
    return ExitCodes.error;
  }

  Future<int> step(
    int n,
    String name,
    CommandHandler handler,
    CommandArgs args,
  ) async {
    out.writeln('run: step $n/4 $name');
    final code = await handler(args, out, err);
    if (code != ExitCodes.ok) {
      out.writeln('run: stopped at $name (exit $code)');
    }
    return code;
  }

  var code = await step(
    1,
    'precheck',
    steps.precheck,
    PrecheckArgs(
      exportDir: a.exportDir,
      report: outFile('precheck_report.md'),
      decisions: a.decisions,
    ),
  );
  if (code != ExitCodes.ok) return code;

  final operator = a.operator ?? await steps.ensureOperator(a.dbUrl);
  code = await step(
    2,
    'import',
    steps.import,
    ImportArgs(
      exportDir: a.exportDir,
      dbUrl: a.dbUrl,
      report: outFile('import_report.md'),
      operator: operator,
      decisions: a.decisions,
      registry: a.registry ?? outFile('registry_decisions.yaml'),
      expectedDir: a.expectedDir,
      slug: a.slug,
    ),
  );
  if (code != ExitCodes.ok) return code;

  code = await step(
    3,
    'recompute',
    steps.recompute,
    RecomputeArgs(dbUrl: a.dbUrl),
  );
  if (code != ExitCodes.ok) return code;

  code = await step(
    4,
    'compare',
    steps.compare,
    CompareArgs(
      exportDir: a.exportDir,
      expectedDir: a.expectedDir,
      corrections: a.corrections,
      report: outFile('compare_report.md'),
      dbUrl: a.dbUrl,
      slug: a.slug,
    ),
  );
  if (code == ExitCodes.ok) {
    out.writeln(
      'run: done — no undescribed discrepancy; reports in ${a.outDir}',
    );
  }
  return code;
}
