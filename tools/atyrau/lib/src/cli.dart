import 'package:args/args.dart';

/// Process exit codes of the tool.
abstract final class ExitCodes {
  /// Success.
  static const ok = 0;

  /// Error: bad usage, unreadable input, failed step.
  static const error = 1;

  /// Undescribed discrepancies (compare), unresolved precheck items or
  /// disagreeing protocol copies (reconcile).
  static const unresolved = 2;
}

/// Default database URL of the local Supabase stack.
const defaultDbUrl = 'postgres://postgres:postgres@127.0.0.1:54322/postgres';

/// Parsed arguments of one command.
sealed class CommandArgs {
  const CommandArgs();
}

class PrecheckArgs extends CommandArgs {
  const PrecheckArgs({
    required this.exportDir,
    required this.report,
    required this.decisions,
    this.revealValues = false,
  });

  final String exportDir;
  final String report;

  /// Print the raw unknown values to stderr (never to a file).
  final bool revealValues;

  /// `precheck_decisions.yaml`; a missing file means no decisions yet.
  final String decisions;
}

class ImportArgs extends CommandArgs {
  const ImportArgs({
    required this.exportDir,
    required this.dbUrl,
    required this.report,
    required this.operator,
    this.decisions = 'precheck_decisions.yaml',
    this.registry = 'registry_decisions.yaml',
    this.expectedDir,
    this.slug = 'altyn-orda-atyrau-2026',
    this.live = false,
    this.registration,
    this.finalRun = false,
  });

  /// `--live`: the tournament is still running (T03): only finished stages
  /// are certified, nothing is closed, athletes are linked to announced
  /// entries.
  final bool live;

  /// `registration.csv` of `announce` (`--live`): links old athletes to
  /// announced people by name, country and category.
  final String? registration;

  /// `--final` (with `--live`): the tournament day is over: certify what is
  /// left, apply the unplayed-final rule, close the tournament.
  final bool finalRun;

  final String exportDir;
  final String dbUrl;
  final String report;

  /// `app_user` id of the operator running the import (the author of the
  /// imported events and registry claims; it needs a linked person).
  final String operator;

  /// `precheck_decisions.yaml` (protest outcomes, decided issues).
  final String decisions;

  /// `registry_decisions.yaml` (read and written back).
  final String registry;

  /// Reconciled protocols (`acceptance/atyrau/expected`): the order of ties
  /// within the top N and the printed shoot-offs. Null: none.
  final String? expectedDir;

  /// Slug of the imported tournament (all ids derive from it).
  final String slug;
}

class AnnounceArgs extends CommandArgs {
  const AnnounceArgs({
    required this.tournament,
    required this.registration,
    required this.dbUrl,
    required this.operator,
    this.report = 'announce_report.md',
  });

  /// `tournament.yaml`.
  final String tournament;

  /// `registration.csv` (ALTYN ORDA CSV + NysanaId).
  final String registration;
  final String dbUrl;
  final String operator;
  final String report;
}

class RecomputeArgs extends CommandArgs {
  const RecomputeArgs({required this.dbUrl, this.force = false});

  final String dbUrl;

  /// Run even when the database holds tournaments that are not import ones
  /// (the worker folds them too). A local database is required regardless.
  final bool force;
}

class CompareArgs extends CommandArgs {
  const CompareArgs({
    required this.exportDir,
    required this.expectedDir,
    required this.corrections,
    required this.report,
    required this.dbUrl,
    this.slug = 'altyn-orda-atyrau-2026',
  });

  final String exportDir;

  /// Reconciled protocols (and `unreconciled.csv`, as reconcile writes it).
  final String expectedDir;

  /// Path of `known_corrections.yaml`, null when not given.
  final String? corrections;
  final String report;
  final String dbUrl;

  /// Slug of the imported tournament (as given to import).
  final String slug;
}

class RunArgs extends CommandArgs {
  const RunArgs({
    required this.exportDir,
    required this.expectedDir,
    required this.corrections,
    required this.dbUrl,
    required this.outDir,
    this.decisions = 'precheck_decisions.yaml',
    this.registry,
    this.operator,
    this.slug = 'altyn-orda-atyrau-2026',
    this.reset = false,
    this.supabaseDir,
  });

  final String exportDir;
  final String expectedDir;
  final String? corrections;
  final String dbUrl;

  /// Directory that receives the four reports (and, by default, the
  /// registry decisions).
  final String outDir;

  /// `precheck_decisions.yaml` (precheck and import).
  final String decisions;

  /// `registry_decisions.yaml`; null: `<out>/registry_decisions.yaml`.
  final String? registry;

  /// `app_user` id of the operator; null: the local run operator (created
  /// when missing).
  final String? operator;
  final String slug;

  /// Run `npx supabase db reset` first (a clean local stack).
  final bool reset;

  /// The project directory with `supabase/config.toml`; null: the nearest
  /// one above the current directory.
  final String? supabaseDir;
}

class ReconcileArgs extends CommandArgs {
  const ReconcileArgs({
    required this.copyA,
    required this.copyB,
    required this.outDir,
    required this.report,
  });

  /// Directories with protocol_qualification.csv and protocol_bracket.csv.
  final String copyA;
  final String copyB;

  /// Receives the rows both copies agree on.
  final String outDir;
  final String report;
}

class SynthArgs extends CommandArgs {
  const SynthArgs({required this.seed, required this.outDir});

  final int seed;
  final String outDir;
}

/// Thrown for a usage error; the message is shown with the command usage.
class UsageError implements Exception {
  UsageError(this.message);

  final String message;

  @override
  String toString() => message;
}

/// One CLI command: its parser and how to turn parsed results into typed args.
class CommandSpec {
  CommandSpec({
    required this.name,
    required this.summary,
    required this.parser,
    required this.build,
    this.positionals = const [],
  });

  final String name;
  final String summary;
  final ArgParser parser;

  /// Names of the required positional arguments, in order.
  final List<String> positionals;
  final CommandArgs Function(ArgResults results) build;

  String get usage {
    final pos = positionals.map((p) => ' <$p>').join();
    final opts = parser.usage;
    return 'atyrau $name$pos [options]\n  $summary'
        '${opts.isEmpty ? '' : '\n$opts'}';
  }

  CommandArgs parse(List<String> args) {
    final ArgResults results;
    try {
      results = parser.parse(args);
    } on FormatException catch (e) {
      throw UsageError(e.message);
    }
    if (results.rest.length < positionals.length) {
      throw UsageError(
        'missing argument <${positionals[results.rest.length]}>',
      );
    }
    if (results.rest.length > positionals.length) {
      throw UsageError(
        'unexpected argument "${results.rest[positionals.length]}"',
      );
    }
    return build(results);
  }
}

String _required(ArgResults r, String name) {
  final v = r.option(name);
  if (v == null || v.isEmpty) {
    throw UsageError('missing required option --$name');
  }
  return v;
}

final _uuidPattern = RegExp(
  r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
);

String _uuidOption(ArgResults r, String name) {
  final v = _required(r, name);
  if (!_uuidPattern.hasMatch(v)) {
    throw UsageError('--$name must be a lowercase uuid, got "$v"');
  }
  return v;
}

String _slugOption(ArgResults r) {
  final v = r.option('slug')!;
  if (!RegExp(r'^[a-z0-9-]{1,64}$').hasMatch(v)) {
    throw UsageError('--slug must match [a-z0-9-]{1,64}, got "$v"');
  }
  return v;
}

int _seed(ArgResults r) {
  final raw = _required(r, 'seed');
  final v = int.tryParse(raw);
  if (v == null) {
    throw UsageError('--seed must be an integer, got "$raw"');
  }
  return v;
}

List<CommandSpec> buildCommands() => [
  CommandSpec(
    name: 'precheck',
    summary: 'Check the export (manifest, shots, sums) and write the report.',
    positionals: ['export'],
    parser: ArgParser()
      ..addOption(
        'report',
        defaultsTo: 'precheck_report.md',
        help: 'Report file.',
      )
      ..addOption(
        'decisions',
        defaultsTo: 'precheck_decisions.yaml',
        help: "The owner's decisions (missing file: none yet).",
      )
      ..addFlag(
        'reveal-values',
        negatable: false,
        help:
            'Print the masked unknown values in clear to stderr (never to '
            'the report).',
      ),
    build: (r) => PrecheckArgs(
      exportDir: r.rest[0],
      report: r.option('report')!,
      decisions: r.option('decisions')!,
      revealValues: r.flag('reveal-values'),
    ),
  ),
  CommandSpec(
    name: 'import',
    summary: 'Import the export through submit_events as nysana_import.',
    positionals: ['export'],
    parser: ArgParser()
      ..addOption('db', help: 'Database URL (required).')
      ..addOption(
        'operator',
        help:
            'app_user id of the operator running the import (required; '
            'needs a linked person).',
      )
      ..addOption(
        'report',
        defaultsTo: 'import_report.md',
        help: 'Report file.',
      )
      ..addOption(
        'decisions',
        defaultsTo: 'precheck_decisions.yaml',
        help: "The owner's precheck decisions and protest outcomes.",
      )
      ..addOption(
        'registry',
        defaultsTo: 'registry_decisions.yaml',
        help: 'Registry decisions (link/create), read and written back.',
      )
      ..addOption(
        'expected',
        help: 'Reconciled protocols (order of ties, printed shoot-offs).',
      )
      ..addOption(
        'slug',
        defaultsTo: 'altyn-orda-atyrau-2026',
        help: 'Slug of the imported tournament (ids derive from it).',
      )
      ..addFlag(
        'live',
        negatable: false,
        help:
            'The tournament is still running (announced with `announce`): '
            'certify only finished stages, keep it open, link athletes to '
            'announced entries.',
      )
      ..addOption(
        'registration',
        help:
            'With --live: registration.csv of announce (links athletes to '
            'Nysana IDs by name, country and category).',
      )
      ..addFlag(
        'final',
        negatable: false,
        help:
            'With --live: the day is over — certify what is left, apply the '
            'unplayed-final rule, close the tournament.',
      ),
    build: (r) {
      if (!r.flag('live') &&
          (r.flag('final') || r.option('registration') != null)) {
        throw UsageError('--final and --registration need --live');
      }
      return ImportArgs(
        exportDir: r.rest[0],
        dbUrl: _required(r, 'db'),
        operator: _uuidOption(r, 'operator'),
        report: r.option('report')!,
        decisions: r.option('decisions')!,
        registry: r.option('registry')!,
        expectedDir: r.option('expected'),
        slug: _slugOption(r),
        live: r.flag('live'),
        registration: r.option('registration'),
        finalRun: r.flag('final'),
      );
    },
  ),
  CommandSpec(
    name: 'announce',
    summary:
        'Create a tournament that will run on ALTYN ORDA ahead of time, with '
        'its programmes and announced participants (by Nysana ID).',
    parser: ArgParser()
      ..addOption('tournament', help: 'tournament.yaml (required).')
      ..addOption(
        'registration',
        help:
            'registration.csv: FullName,Country,Category,Disciplines,NysanaId '
            '(required).',
      )
      ..addOption('db', help: 'Database URL (required).')
      ..addOption(
        'operator',
        help: 'app_user id of the operator (required; needs a linked person).',
      )
      ..addOption(
        'report',
        defaultsTo: 'announce_report.md',
        help: 'Report file.',
      ),
    build: (r) => AnnounceArgs(
      tournament: _required(r, 'tournament'),
      registration: _required(r, 'registration'),
      dbUrl: _required(r, 'db'),
      operator: _uuidOption(r, 'operator'),
      report: r.option('report')!,
    ),
  ),
  CommandSpec(
    name: 'recompute',
    summary: 'Run the real worker until the queue and cursor are empty.',
    parser: ArgParser()
      ..addOption('db', help: 'Database URL (required; a local stack only).')
      ..addFlag(
        'force',
        negatable: false,
        help:
            'Fold even when the database holds tournaments that are not '
            'import ones (the worker folds every tournament).',
      ),
    build: (r) =>
        RecomputeArgs(dbUrl: _required(r, 'db'), force: r.flag('force')),
  ),
  CommandSpec(
    name: 'compare',
    summary:
        'Compare core, Firestore and protocols; exit 2 on undescribed '
        'discrepancies.',
    positionals: ['export', 'expected'],
    parser: ArgParser()
      ..addOption('db', defaultsTo: defaultDbUrl, help: 'Database URL.')
      ..addOption('corrections', help: 'known_corrections.yaml.')
      ..addOption(
        'report',
        defaultsTo: 'compare_report.md',
        help: 'Report file.',
      )
      ..addOption(
        'slug',
        defaultsTo: 'altyn-orda-atyrau-2026',
        help: 'Slug of the imported tournament.',
      ),
    build: (r) => CompareArgs(
      exportDir: r.rest[0],
      expectedDir: r.rest[1],
      corrections: r.option('corrections'),
      report: r.option('report')!,
      dbUrl: r.option('db')!,
      slug: _slugOption(r),
    ),
  ),
  CommandSpec(
    name: 'run',
    summary: 'precheck, import, recompute and compare on a clean local stack.',
    parser: ArgParser()
      ..addOption('export', help: 'Export directory (required).')
      ..addOption('expected', help: 'Expected protocols directory (required).')
      ..addOption('corrections', help: 'known_corrections.yaml.')
      ..addOption(
        'decisions',
        defaultsTo: 'precheck_decisions.yaml',
        help: "The owner's precheck decisions and protest outcomes.",
      )
      ..addOption(
        'registry',
        help:
            'Registry decisions, read and written back '
            '(default: <out>/registry_decisions.yaml).',
      )
      ..addOption(
        'operator',
        help:
            'app_user id of the operator (default: the local run operator, '
            'created when missing).',
      )
      ..addOption(
        'slug',
        defaultsTo: 'altyn-orda-atyrau-2026',
        help: 'Slug of the imported tournament.',
      )
      ..addOption(
        'db',
        defaultsTo: defaultDbUrl,
        help: 'Database URL (a local stack only).',
      )
      ..addOption('out', defaultsTo: '.', help: 'Directory for the reports.')
      ..addFlag(
        'reset',
        negatable: false,
        help: 'Run npx supabase db reset first (a clean local stack).',
      )
      ..addOption(
        'supabase-dir',
        help:
            'Project directory with supabase/config.toml (default: the '
            'nearest above the current directory).',
      ),
    build: (r) => RunArgs(
      exportDir: _required(r, 'export'),
      expectedDir: _required(r, 'expected'),
      corrections: r.option('corrections'),
      dbUrl: r.option('db')!,
      outDir: r.option('out')!,
      decisions: r.option('decisions')!,
      registry: r.option('registry'),
      operator: r.option('operator') == null
          ? null
          : _uuidOption(r, 'operator'),
      slug: _slugOption(r),
      reset: r.flag('reset'),
      supabaseDir: r.option('supabase-dir'),
    ),
  ),
  CommandSpec(
    name: 'reconcile',
    summary:
        'Reconcile two protocol copies; matching rows go to expected, exit 2 '
        'on discrepancies.',
    positionals: ['copyA', 'copyB'],
    parser: ArgParser()
      ..addOption(
        'out',
        defaultsTo: 'acceptance/atyrau/expected',
        help: 'Directory for the matching rows.',
      )
      ..addOption(
        'report',
        defaultsTo: 'reconcile_report.md',
        help: 'Report file.',
      ),
    build: (r) => ReconcileArgs(
      copyA: r.rest[0],
      copyB: r.rest[1],
      outDir: r.option('out')!,
      report: r.option('report')!,
    ),
  ),
  CommandSpec(
    name: 'synth',
    summary: 'Write a synthetic export of the same shape (for CI and tests).',
    parser: ArgParser()
      ..addOption('seed', help: 'Integer seed (required).')
      ..addOption('out', defaultsTo: 'synthetic_export', help: 'Directory.'),
    build: (r) => SynthArgs(seed: _seed(r), outDir: r.option('out')!),
  ),
];

/// A command implementation. Returns the process exit code.
typedef CommandHandler =
    Future<int> Function(CommandArgs args, StringSink out, StringSink err);

/// Runs the tool. [handlers] maps a command name to its implementation; a
/// command without one reports that it is not implemented yet (exit 1).
Future<int> runCli(
  List<String> args, {
  required StringSink out,
  required StringSink err,
  Map<String, CommandHandler> handlers = const {},
}) async {
  final commands = {for (final c in buildCommands()) c.name: c};
  String help() {
    final b = StringBuffer(
      'Usage: atyrau <command> [arguments]\n\nCommands:\n',
    );
    for (final c in commands.values) {
      b.writeln('  ${c.name.padRight(10)}${c.summary}');
    }
    b.write(
      '\nRun "atyrau <command> --help" for the options of a command.\n'
      'Exit codes: 0 success, 1 error, '
      '2 undescribed discrepancies or unresolved precheck items.',
    );
    return b.toString();
  }

  if (args.isEmpty) {
    err.writeln(help());
    return ExitCodes.error;
  }
  final name = args.first;
  if (name == 'help' || name == '--help' || name == '-h') {
    out.writeln(help());
    return ExitCodes.ok;
  }
  final command = commands[name];
  if (command == null) {
    err
      ..writeln('Unknown command "$name".')
      ..writeln()
      ..writeln(help());
    return ExitCodes.error;
  }
  final rest = args.sublist(1);
  if (rest.contains('--help') || rest.contains('-h')) {
    out.writeln(command.usage);
    return ExitCodes.ok;
  }
  final CommandArgs parsed;
  try {
    parsed = command.parse(rest);
  } on UsageError catch (e) {
    err
      ..writeln('atyrau ${command.name}: ${e.message}')
      ..writeln()
      ..writeln(command.usage);
    return ExitCodes.error;
  }
  final handler = handlers[name];
  if (handler == null) {
    err.writeln('atyrau ${command.name}: not implemented yet.');
    return ExitCodes.error;
  }
  try {
    return await handler(parsed, out, err);
  } on Exception catch (e) {
    err.writeln('atyrau ${command.name}: $e');
    return ExitCodes.error;
  } on Error catch (e) {
    // A bug, not bad input: keep the exit-code contract, no stack trace.
    err.writeln('atyrau ${command.name}: internal error: $e');
    return ExitCodes.error;
  }
}
