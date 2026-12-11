/// `atyrau import <export> --db <url> --operator <app_user id>`: structure,
/// registry and events (core spec §7.3–7.5) → `import_report.md`.
///
/// Refuses to write anything when a document in the import scope has an
/// unknown value (an `ExportIssue`) without a decision in
/// `precheck_decisions.yaml`, or when a resolved protest in scope has no
/// outcome there (rulings after Tasks 2–3); issues outside the scope do not
/// block. The report holds ids, numbers and codes only: no names, no raw
/// values.
library;

import 'dart:io';

import '../announce.dart' show RegistrationRow, parseRegistration;
import '../cli.dart';
import '../firestore/model.dart';
import '../firestore/reader.dart';
import '../precheck.dart';
import '../protocols.dart';
import '../recompute.dart';
import 'events.dart';
import 'live.dart';
import 'registry.dart';
import 'session.dart';
import 'structure.dart';

/// Everything one import run did.
class ImportResult {
  ImportResult({
    required this.plan,
    required this.structure,
    required this.persons,
    required this.decisions,
    required this.notes,
    required this.events,
    this.decidedIssues = const [],
    this.finalRun = false,
  });

  /// `import --live --final`.
  final bool finalRun;

  /// In-scope unknown values the owner decided in precheck: (item id,
  /// decision).
  final List<(String, Resolution)> decidedIssues;

  final ImportPlan plan;
  final StructureIds structure;

  /// Athlete id → person id.
  final Map<String, String> persons;

  /// The registry decisions after the run (to write back).
  final RegistryDecisions decisions;

  /// Notes of the plan and the structure.
  final List<ImportNote> notes;
  final EventLog events;

  /// Every event accepted (or a duplicate of an accepted one), no stage
  /// flagged by the core and every started stage's projections folded
  /// without error by this core version up to its last admitted event.
  ///
  /// Live (a tournament still running): flags of stages still in play are
  /// expected, so a run is clean when every event went in, the projections
  /// are sound and no finished stage was left uncertified.
  bool get clean => plan.live
      ? notAccepted.isEmpty &&
            events.stageProblems.isEmpty &&
            !events.notes.any((n) => n.section == 'not_certified')
      : notAccepted.isEmpty &&
            events.flags.isEmpty &&
            events.stageProblems.isEmpty;

  /// Events not in the journal as admitted ([SubmitResult.ok]): anything but
  /// `accepted` or a `duplicate` of an accepted (or admitted) event.
  List<EventOutcome> get notAccepted => [
    for (final o in events.outcomes)
      if (!o.result.ok) o,
  ];
}

/// Why the import must not start (empty: it may).
List<String> refusals(ImportPlan plan, PrecheckDecisions decisions) => [
  for (final i in plan.export.issues)
    if (plan.inScope(i.path) &&
        !decisions.decisions.containsKey(issueItemId(i)))
      'undecided unknown value in scope: ${issueItemId(i)}',
  for (final id in plan.export.protests.keys.toList()..sort())
    if (plan.export.protests[id]!.status == ProtestStatus.resolved &&
        plan.inScope('protests/$id') &&
        !decisions.protestOutcomes.containsKey(id))
      'resolved protest without an outcome: protests/$id '
          '(protest_outcomes.$id)',
  // Live: the bracket size is the announced tournament's.
  for (final p in plan.live ? const <ProgramPlan>[] : plan.programs)
    if (!plan.export.bracketConfigs.values.any(
          (b) => b.discipline == p.discipline && b.category == p.category,
        ) &&
        decisions
                .decisions['bracket_config_missing/bracket_config/'
                    '${p.discipline.wire}/${p.category.wire}']
                ?.bracketSize ==
            null)
      'no bracket_config for ${p.key}: decide '
          '"bracket_config_missing/bracket_config/${p.key}": '
          '{decision: format_param, bracket_size: N}',
];

/// The whole import against [dbUrl]. Throws [ImportException] when refused
/// (see [refusals]) or when a step cannot go on.
Future<ImportResult> runImport({
  required FirestoreExport export,
  required String dbUrl,
  required String operator,
  required PrecheckDecisions decisions,
  required RegistryDecisions registry,
  ProtocolSet? expected,
  String slug = defaultTournamentSlug,
  bool live = false,
  List<RegistrationRow> registration = const [],
  bool finalRun = false,
}) async {
  var plan = planImport(export, decisions: decisions, live: live);
  final refused = refusals(plan, decisions);
  if (refused.isNotEmpty) {
    throw ImportException(
      'import refused (nothing written):\n  ${refused.join('\n  ')}',
    );
  }
  final ids = ImportIds(slug);
  final session = await ImportSession.open(dbUrl, operatorUserId: operator);
  try {
    final notes = <ImportNote>[];
    LiveLinks? links;
    if (live) {
      final announced = await session.query(
        'select 1 from public.tournament where id = @t::uuid',
        {'t': ids.tournament},
      );
      if (announced.isEmpty) {
        throw ImportException(
          'import --live: tournament $slug is not in the database; create it '
          'first with `atyrau announce`',
        );
      }
      plan = plan.withBracketSizes(await announcedBracketSizes(session, ids));
      links = await linkAthletes(plan, registration, dbUrl, registry);
    }
    notes.addAll(plan.notes);
    final st = await createStructure(session, plan, ids);
    final persons = await importRegistry(session, plan, st, registry);
    if (links != null) {
      await useAnnouncedEntries(session, plan, st, persons, links);
      notes.addAll(links.notes);
    }
    await createEntries(session, plan, st, persons, notes);
    final worker = await InProcessWorker.open(dbUrl, holder: 'atyrau-import');
    try {
      final events = await importEvents(
        session: session,
        worker: worker,
        plan: plan,
        st: st,
        decisions: decisions,
        expected: expected,
        finalRun: finalRun,
      );
      return ImportResult(
        plan: plan,
        structure: st,
        persons: persons,
        decisions: registry,
        notes: notes,
        events: events,
        finalRun: finalRun,
        decidedIssues: [
          for (final i in export.issues)
            if (plan.inScope(i.path))
              (issueItemId(i), decisions.decisions[issueItemId(i)]!.resolution),
        ],
      );
    } finally {
      await worker.close();
    }
  } finally {
    await session.close();
  }
}

String _cell(String s) => s.replaceAll('|', r'\|').replaceAll('\n', ' ');

/// `import_report.md`.
String renderImportReport(ImportResult r) {
  final b = StringBuffer();
  final ex = r.plan.export;
  final st = r.structure;
  b
    ..writeln(
      r.plan.live
          ? '# Import report (live): ALTYN ORDA'
          : '# Import report: ALTYN ORDA Atyrau',
    )
    ..writeln()
    ..writeln(
      r.plan.live
          ? '- Tournament: `${st.ids.slug}` (`${st.tournament}`), announced; '
                'live run (${r.finalRun ? 'final: closed' : 'still running'})'
          : '- Tournament: `${st.ids.slug}` (`${st.tournament}`), '
                '${r.plan.startsOn} – ${r.plan.endsOn}, status closed, import '
                'mode on',
    )
    ..writeln(
      '- Export: ${ex.athletes.length} athletes, ${ex.matches.length} '
      'matches, ${ex.protests.length} protests, ${ex.archives.length} '
      'archive(s)',
    )
    ..writeln(
      '- Programmes: ${[for (final p in r.plan.programs) '${p.key} (${p.athleteIds.length})'].join(', ')}',
    );
  final creates = r.decisions.athletes.values
      .where((d) => d.action == RegistryAction.create)
      .length;
  b
    ..writeln(
      '- Registry: ${r.persons.length} athlete(s) — $creates create, '
      '${r.persons.length - creates} link (registry_decisions.yaml)',
    )
    ..writeln();

  final counts = <String, int>{};
  for (final o in r.events.outcomes) {
    counts[o.result.status] = (counts[o.result.status] ?? 0) + 1;
  }
  b
    ..writeln('## Events (submit_events, source legacy_import)')
    ..writeln()
    ..writeln('| status | events |')
    ..writeln('|---|---|');
  for (final s in counts.keys.toList()..sort()) {
    b.writeln('| $s | ${counts[s]} |');
  }
  b.writeln();

  final bad = r.notAccepted;
  b
    ..writeln('## Not accepted')
    ..writeln();
  if (bad.isEmpty) {
    b.writeln(
      'Every event was accepted (or is a duplicate of an event accepted in an '
      'earlier run).',
    );
  } else {
    b
      ..writeln('| event (source key) | type | status | reason |')
      ..writeln('|---|---|---|---|');
    for (final o in bad) {
      b.writeln(
        '| `${_cell(o.key)}` | ${o.type} | ${o.result.status} | '
        '${o.result.detail ?? ''} |',
      );
    }
  }
  b.writeln();

  b
    ..writeln('## Core projections after the import')
    ..writeln();
  if (r.events.stageProblems.isEmpty) {
    b.writeln(
      'Every started stage is folded without error by the running core '
      'version, up to its last admitted event.',
    );
  } else {
    for (final l in r.events.stageProblems) {
      b.writeln('- $l');
    }
  }
  b.writeln();

  b
    ..writeln('## Core flags after the import')
    ..writeln();
  if (r.events.flags.isEmpty) {
    b.writeln('No stage has flags.');
  } else {
    for (final e in r.events.flags.entries) {
      b.writeln(
        '- ${r.events.stageLabels[e.key] ?? e.key}: ${e.value.join(', ')}',
      );
    }
  }
  b.writeln();

  const sections = {
    'changed_after_transfer':
        'Changed in ALTYN ORDA after the transfer (not sent again)',
    'in_progress': 'Still in play (live)',
    'link': 'Links to announced participants (live)',
    'legacy_no_score': 'Winners without a score (match.legacy_result)',
    'time_inferred': 'Inferred times (time_inferred)',
    'boundary_shootoff': 'Boundary shoot-off refused by the core',
    'tie': 'Ties',
    'bye': 'Byes (decided by the core, nothing imported)',
    'bracket_divergence': 'Bracket divergence (old slot vs core side)',
    'not_played': 'Matches not played or unfinished',
    'not_certified': 'Stages not certified',
    'not_started': 'Brackets not started',
    'protest': 'Protests not imported',
    'target': 'Places (targets)',
    'bracket': 'Bracket configuration',
    'skipped': 'Not imported',
  };
  final all = <String>{};
  final notes = [
    for (final n in [...r.notes, ...r.events.notes])
      if (all.add('${n.section}|${n.path}|${n.message}')) n,
  ];
  for (final e in sections.entries) {
    final lines = [
      for (final n in notes)
        if (n.section == e.key) n,
    ];
    if (lines.isEmpty) continue;
    b
      ..writeln('## ${e.value}')
      ..writeln();
    for (final n in lines) {
      b.writeln('- `${_cell(n.path)}`: ${_cell(n.message)}');
    }
    b.writeln();
  }

  b
    ..writeln('## Unknown values decided in precheck')
    ..writeln();
  if (r.decidedIssues.isEmpty) {
    b.writeln('None in the import scope.');
  } else {
    for (final (id, d) in r.decidedIssues) {
      b.writeln(
        '- `${_cell(id)}`: ${d.wire} — ${switch (d) {
          Resolution.dataError => 'imported with a mark: the document is imported without the '
              'unknown value, marked here as a data error of the old system',
          Resolution.fix => 'fixed before the import (the export was corrected)',
          Resolution.formatParam => 'a format parameter of the tournament',
        }}',
      );
    }
  }
  b
    ..writeln()
    ..writeln('## How the results were carried over')
    ..writeln()
    ..writeln(
      '- Times are approximate for `stage.started` (the first time of its '
      'units), `stage.legacy_certified` (the last), `tie.resolved` (the last '
      'audit time of its members) and the qualification ends: the old app '
      'keeps one `lastEnteredAt` per athlete document (the last write over '
      'all disciplines), so every end of an athlete carries that one time.',
    )
    ..writeln(
      '- Duels are imported from the round totals (`roundScores`, input '
      'end_total). `arrowsByRound` (finals judged shot by shot) is not '
      'imported; precheck cross-checks it against `roundScores` '
      '(`shots_value`, `shots_length`, `shots_sum`, `stale_arrows`).',
    )
    ..writeln()
    ..writeln('## Archives (not imported)')
    ..writeln();
  if (ex.archives.isEmpty) {
    b.writeln('None.');
  } else {
    for (final id in ex.archives.keys.toList()..sort()) {
      b.writeln(
        '- `archives/$id`: ${ex.archiveResults[id]?.length ?? 0} result(s)',
      );
    }
  }
  return b.toString();
}

/// `atyrau import`.
Future<int> importCommand(
  CommandArgs args,
  StringSink out,
  StringSink err,
) async {
  final a = args as ImportArgs;
  final ex = readExport(a.exportDir);
  final decisionsFile = File(a.decisions);
  final decisions = decisionsFile.existsSync()
      ? PrecheckDecisions.parse(decisionsFile.readAsStringSync())
      : PrecheckDecisions.empty;
  final registryFile = File(a.registry);
  final registry = registryFile.existsSync()
      ? RegistryDecisions.parse(registryFile.readAsStringSync())
      : RegistryDecisions();
  final expected = a.expectedDir == null
      ? null
      : readProtocolDir(a.expectedDir!);
  final plan = planImport(ex, decisions: decisions, live: a.live);
  final refused = refusals(plan, decisions);
  if (refused.isNotEmpty) {
    err.writeln('atyrau import: refused, nothing written:');
    for (final l in refused) {
      err.writeln('  $l');
    }
    err.writeln('Decide them in ${a.decisions} (see precheck_report.md).');
    return ExitCodes.unresolved;
  }
  final result = await runImport(
    export: ex,
    dbUrl: a.dbUrl,
    operator: a.operator,
    decisions: decisions,
    registry: registry,
    expected: expected,
    slug: a.slug,
    live: a.live,
    registration: a.registration == null
        ? const []
        : parseRegistration(File(a.registration!).readAsStringSync()),
    finalRun: a.finalRun,
  );
  registryFile.writeAsStringSync(result.decisions.toYaml());
  File(a.report).writeAsStringSync(renderImportReport(result));
  final bad = result.notAccepted.length;
  out.writeln(
    'import: ${result.events.outcomes.length} event(s), $bad not accepted, '
    '${result.events.flags.length} stage(s) with core flags, '
    '${result.events.stageProblems.length} core projection problem(s); '
    'report '
    '${a.report}, registry ${a.registry}',
  );
  return result.clean ? ExitCodes.ok : ExitCodes.unresolved;
}
