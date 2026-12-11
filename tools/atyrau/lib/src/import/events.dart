/// `atyrau import`, part 3: the results as events (core spec §7.5).
///
/// Every event goes through `submit_events` as `nysana_import` with
/// `source: legacy_import`, no lease and no device — the same ingest trigger
/// as live events. `client_recorded_at` is the old system's audit time
/// (`lastEnteredAt` / `openedAt`), else the time of the nearest related
/// document, marked `time_inferred` in the report; the trigger sets
/// `effective_at` from it, so the protest windows of imported units closed
/// long ago.
///
/// Order: qualification (`stage.started`, per end `score.entered` with
/// `input: end_total` → `score.submitted` → `confirmation.recorded`) →
/// the worker folds → `tie.resolved` for the tie groups the core reports
/// (`protocol` inside the top N, order from the transcribed protocol;
/// `shootoff` at the boundary, order from the legacy priorities; legacy
/// priorities never become shoot-off scores) → qualification protests →
/// `stage.legacy_certified` → bracket `stage.started` with the seeds the core
/// computed (the trigger reconciles them, subproject 2 §6.5) → per round:
/// the worker folds, then `roundScores` and `shootOff1/2` as round and
/// shoot-off units plus `match.completed`, or `match.legacy_result` for a
/// winner without a score → match protests → `stage.legacy_certified`.
///
/// `event_id` is a UUID v5 of the source key, so a repeat import gets
/// `duplicate` for every event. Every status other than `accepted` and
/// `duplicate` goes to the report.
library;

import 'package:nysana_core/nysana_core.dart'
    show
        ParamsOk,
        ShootoffPhase,
        boundaryShootoffScoreError,
        parseDisciplineParams;
import 'package:postgres/postgres.dart';

import '../firestore/model.dart';
import '../firestore/reader.dart' show FirestoreExport;
import '../precheck.dart' show PrecheckDecisions, ProtestOutcome;
import '../protocols.dart';
import '../recompute.dart';
import '../stage_health.dart';
import 'session.dart';
import 'structure.dart';

/// One submitted event and the trigger's answer.
class EventOutcome {
  const EventOutcome(this.key, this.type, this.result);

  /// Source key (document ids only), e.g. `end/Puta/<athlete id>/3/entered`.
  final String key;
  final String type;
  final SubmitResult result;
}

/// What the event import did, for the report.
class EventLog {
  final List<EventOutcome> outcomes = [];
  final List<ImportNote> notes = [];

  /// Stage id → flags after the last fold.
  final Map<String, List<String>> flags = {};

  /// Stage id → programme label.
  final Map<String, String> stageLabels = {};

  /// After the last fold: stages whose projections cannot be trusted
  /// ([stageHealthProblems]; fold failed, another core version, behind the
  /// journal).
  final List<String> stageProblems = [];

  void note(String section, String path, String message) =>
      notes.add(ImportNote(section, path, message));
}

/// One event to send.
class _Pending {
  _Pending(this.key, this.type, this.envelope);

  final String key;
  final String type;
  final Map<String, Object?> envelope;
}

/// An old match with exactly one athlete and no round scores: a bye. The
/// import sends nothing for it (the core decides it from the seeds).
bool isLegacyBye(MatchDoc doc) =>
    (doc.athlete1Id == null) != (doc.athlete2Id == null) &&
    doc.roundScores.isEmpty;

/// The payload of an imported `entry.status_changed`. The import records
/// one thing with it only: an unplayed final (owner answer 5c), both
/// finalists `dns` on the bracket stage. Any other status throws — it would
/// be a bug of this tool (the import role's rights allow the type, not the
/// use).
Map<String, Object?> legacyStatusPayload(String entry, String status) {
  if (status != 'dns') {
    throw ImportException(
      'internal: the import sends entry.status_changed only with status dns '
      '(an unplayed final), not $status',
    );
  }
  return {
    'entry_id': entry,
    'status': status,
    'reason_code': 'legacy_final_not_played',
  };
}

class _Ctx {
  _Ctx(this.s, this.worker, this.plan, this.st, this.decisions, this.expected);

  final ImportSession s;
  final InProcessWorker worker;
  final ImportPlan plan;
  final StructureIds st;
  final PrecheckDecisions decisions;
  final ProtocolSet? expected;
  final EventLog log = EventLog();

  /// The envelopes sent in this run, by event id.
  final Map<String, Map<String, Object?>> sent = {};

  Map<String, Object?> payloadOf(String eventId) =>
      sent[eventId]!['payload']! as Map<String, Object?>;

  /// Old matches without a result: (path, core match id).
  final List<(String, String)> unplayed = [];

  /// A stage is certified only when every protest event sent on it went in
  /// and the core reports no flag on it; otherwise a `not_certified` note
  /// with the reasons ([consequence] appended).
  bool certifiable(
    String stage,
    String label,
    List<String> flags,
    String? consequence,
  ) {
    final badProtests = [
      for (final o in log.outcomes)
        if (o.type.startsWith('protest.') &&
            !o.result.ok &&
            sent[o.result.eventId]?['stage_id'] == stage)
          '${o.key} ${o.result.status} ${o.result.detail ?? ''}'.trim(),
    ];
    final changed = [
      for (final o in log.outcomes)
        if (o.result.status == 'duplicate_mismatch' &&
            sent[o.result.eventId]?['stage_id'] == stage)
          o.key,
    ];
    final reasons = [
      if (badProtests.isNotEmpty)
        'protest events not accepted: ${badProtests.join(', ')}',
      if (changed.isNotEmpty)
        'results changed in ALTYN ORDA after they were carried over: '
            '${changed.join(', ')}',
      if (flags.isNotEmpty) 'core flags ${flags.join(', ')}',
    ];
    if (reasons.isEmpty) return true;
    log.note(
      'not_certified',
      label,
      '${reasons.join('; ')}; not certified'
          '${consequence == null ? '' : ', $consequence'}',
    );
    return false;
  }

  /// The latest `client_recorded_at` sent on [stage] (units and protests):
  /// the time of the stage's legacy certification.
  DateTime latestOn(String stage) => [
    for (final e in sent.values)
      if (e['stage_id'] == stage)
        DateTime.parse(e['client_recorded_at']! as String),
  ].reduce((a, b) => b.isAfter(a) ? b : a);

  FirestoreExport get ex => plan.export;
  String get t => st.tournament;

  Map<String, Object?> envelope(
    String key,
    String type,
    String stage,
    Map<String, Object?> payload,
    DateTime at,
  ) => {
    'event_id': st.ids.of('event/$key'),
    'tournament_id': t,
    'stage_id': stage,
    'type': type,
    'source': 'legacy_import',
    'client_recorded_at': at.toIso8601String(),
    'payload': payload,
  };

  _Pending ev(
    String key,
    String type,
    String stage,
    Map<String, Object?> payload,
    DateTime at,
  ) => _Pending(key, type, envelope(key, type, stage, payload, at));

  Future<List<EventOutcome>> send(List<_Pending> events) async {
    if (events.isEmpty) return const [];
    if (plan.live) await _journalTimes(events);
    for (final e in events) {
      sent[e.envelope['event_id']! as String] = e.envelope;
    }
    final results = await s.submit([for (final e in events) e.envelope]);
    final out = [
      for (var i = 0; i < events.length; i++)
        EventOutcome(events[i].key, events[i].type, results[i]),
    ];
    log.outcomes.addAll(out);
    return out;
  }

  /// `import --live`: an event already in the journal is resent with the
  /// journal's `client_recorded_at`. The time is part of the event hash and
  /// the old app's `lastEnteredAt` moves with every end, so without this an
  /// unchanged result would be a `duplicate_mismatch`; with it, a mismatch
  /// means the result itself changed in ALTYN ORDA after it was carried
  /// over. Read through the worker's (login) connection: `nysana_import`
  /// does not read the journal.
  Future<void> _journalTimes(List<_Pending> events) async {
    final ids = [for (final e in events) e.envelope['event_id']! as String];
    final r = await worker.reader.execute(
      Sql.named(
        'select event_id::text, client_recorded_at from public.event_log '
        'where event_id = any(@ids::uuid[])',
      ),
      parameters: {'ids': ids},
    );
    final at = {
      for (final row in r) row[0]! as String: (row[1]! as DateTime).toUtc(),
    };
    for (final e in events) {
      final t = at[e.envelope['event_id']];
      if (t != null) e.envelope['client_recorded_at'] = t.toIso8601String();
    }
  }

  Future<List<Map<String, Object?>>> rows(
    String sql,
    Map<String, Object?> params,
  ) async => [
    for (final r in await worker.reader.execute(
      Sql.named(sql),
      parameters: params,
    ))
      r.toColumnMap(),
  ];

  Future<List<String>> flagsOf(String stage) async {
    final r = await rows(
      'select flags from public.proj_stage_status where stage_id = @s::uuid',
      {'s': stage},
    );
    if (r.isEmpty) return const [];
    return [for (final f in r.single['flags']! as List<Object?>) '$f'];
  }
}

/// Imports the results of [plan] into the structure [st]. The in-process
/// [worker] folds between the steps that need the core's answer.
Future<EventLog> importEvents({
  required ImportSession session,
  required InProcessWorker worker,
  required ImportPlan plan,
  required StructureIds st,
  required PrecheckDecisions decisions,
  ProtocolSet? expected,
  bool finalRun = false,
}) async {
  final x = _Ctx(session, worker, plan, st, decisions, expected);
  final live = plan.live;
  for (final p in plan.programs) {
    x.log.stageLabels[st.qualificationStage(p.discipline, p.category)] =
        '${p.key} qualification';
    x.log.stageLabels[st.bracketStage(p.discipline, p.category)] =
        '${p.key} bracket';
  }
  final protests = _Protests(x);

  // Live: a programme whose qualification has no end yet is not started.
  final programs = [
    for (final p in plan.programs)
      if (!live ||
          p.athleteIds.any(
            (id) => endsOf(plan.athletes[id]!, p.discipline).isNotEmpty,
          ))
        p
      else
        ?_skip(x, p),
  ];

  // 1. Qualification scores.
  final qualification = <_Pending>[];
  final lastEnd = <(Discipline, String), (int, DateTime)>{};
  for (final p in programs) {
    qualification.addAll(_qualificationEvents(x, p, protests, lastEnd));
  }
  await x.send(qualification);
  await worker.catchUp(x.t);

  // Live: only a finished qualification goes on to ties, certification and
  // the bracket.
  final finished = [
    for (final p in programs)
      if (!live || _qualificationOver(x, p, finalRun: finalRun)) p,
  ];

  // 2. Ties the core reports, then the fold again.
  final ties = <_Pending>[];
  for (final p in finished) {
    ties.addAll(await _tieEvents(x, p));
  }
  if (ties.isNotEmpty) {
    await x.send(ties);
    await worker.catchUp(x.t);
  }

  // 3. Qualification protests; the fold sees them before the flags and the
  // seeds are read; certification only of clean stages.
  // Live: a protest on a qualification still in play waits for its end (the
  // old app files it on the athlete, the import on the athlete's last end).
  final over = {for (final p in finished) (p.discipline, p.category)};
  await x.send(
    protests.qualification({
      for (final MapEntry(:key, :value) in lastEnd.entries)
        if (over.contains((key.$1, plan.athletes[key.$2]!.category)))
          key: value,
    }),
  );
  await worker.catchUp(x.t);
  final certify = <_Pending>[];
  final started = <ProgramPlan>[];
  for (final p in finished) {
    final stage = st.qualificationStage(p.discipline, p.category);
    final flags = await x.flagsOf(stage);
    _reportBoundaryScores(x, p, flags);
    if (!x.certifiable(
      stage,
      '${p.key} qualification',
      flags,
      'bracket not started',
    )) {
      continue;
    }
    certify.add(
      x.ev(
        'stage/${p.key}/qualification/certified',
        'stage.legacy_certified',
        stage,
        const {},
        x.latestOn(stage),
      ),
    );
    started.add(p);
  }
  await x.send(certify);

  // 4. Brackets.
  final brackets = <_Bracket>[];
  final starts = <_Pending>[];
  for (final p in started) {
    final b = await _Bracket.of(x, p);
    if (b == null) continue;
    brackets.add(b);
    starts.add(b.startEvent());
  }
  await x.send(starts);
  final okBrackets = [
    for (final b in brackets)
      if (_accepted(x, b.startKey)) b,
  ];
  final rounds = okBrackets.fold<int>(0, (n, b) => b.rounds > n ? b.rounds : n);
  for (var r = 1; r <= rounds; r++) {
    await worker.catchUp(x.t);
    final events = <_Pending>[];
    for (final b in okBrackets) {
      events.addAll(
        await b.roundEvents(r, protests, finalNotPlayed: !live || finalRun),
      );
    }
    await x.send(events);
  }
  await x.send(protests.matches(okBrackets));
  await worker.catchUp(x.t);
  final certifyBrackets = <_Pending>[];
  for (final b in okBrackets) {
    if (live && !finalRun && !b.over) {
      x.log.note(
        'in_progress',
        '${b.p.key} bracket',
        'not every match is finished yet: not certified',
      );
      continue;
    }
    final flags = await x.flagsOf(b.stage);
    if (!x.certifiable(b.stage, '${b.p.key} bracket', flags, null)) continue;
    certifyBrackets.add(
      x.ev(
        'stage/${b.p.key}/bracket/certified',
        'stage.legacy_certified',
        b.stage,
        const {},
        x.latestOn(b.stage),
      ),
    );
  }
  await x.send(certifyBrackets);
  protests.reportLeftovers();

  // 5. Close the tournament (live: running until --final); the flags after
  // the last fold.
  if (!live || finalRun) {
    await session.query(
      "update public.tournament set status = 'closed' "
      "where id = @t::uuid and status <> 'closed'",
      {'t': x.t},
    );
  } else {
    await session.query(
      "update public.tournament set status = 'running' "
      "where id = @t::uuid and status in ('draft', 'entries_open')",
      {'t': x.t},
    );
  }
  await worker.catchUp(x.t);
  for (final stage in x.log.stageLabels.keys) {
    final f = await x.flagsOf(stage);
    if (f.isNotEmpty) x.log.flags[stage] = f;
  }
  x.log.stageProblems.addAll(
    await stageHealthProblems(worker.reader, x.t, labels: x.log.stageLabels),
  );
  // What the core made of the matches the old system never finished (5c:
  // an unplayed final).
  for (final (path, match) in x.unplayed) {
    final r = await x.rows(
      'select status, winner_entry from public.proj_match where match_id = @m::uuid',
      {'m': match},
    );
    x.log.note(
      'not_played',
      path,
      r.isEmpty
          ? 'the core has no state for it'
          : 'the core leaves it ${r.single['status']}'
                '${r.single['winner_entry'] == null ? ' without a winner' : ''}',
    );
  }
  return x.log;
}

bool _accepted(_Ctx x, String key) =>
    x.log.outcomes.any((o) => o.key == key && o.result.ok);

/// Live: a programme not started yet (no end in ALTYN ORDA).
ProgramPlan? _skip(_Ctx x, ProgramPlan p) {
  x.log.note(
    'in_progress',
    '${p.key} qualification',
    'no end entered yet: not started',
  );
  return null;
}

/// The number of qualification ends of [d] (the preset's).
int qualificationEnds(Discipline d) {
  final stage = (importedParams(d)['stages']! as List).first as Map;
  return (stage['params']! as Map)['ends']! as int;
}

/// Live: whether the qualification of [p] is over. Over: every athlete has
/// all ends, or ALTYN ORDA already has bracket matches of the programme (the
/// old app builds the bracket after the qualification), or [finalRun].
/// Still going: noted. An athlete of a finished qualification without a
/// single end stays in the field without a result (the core ranks it below
/// everyone; it sends no `dns`: the legacy status is for brackets only).
bool _qualificationOver(_Ctx x, ProgramPlan p, {required bool finalRun}) {
  final d = p.discipline;
  final all = qualificationEnds(d);
  final ends = {
    for (final id in p.athleteIds) id: endsOf(x.plan.athletes[id]!, d).length,
  };
  final done = ends.values.where((n) => n >= all).length;
  final bracket = x.ex.matches.keys.any((id) {
    final m = parseMatchId(id);
    return m != null && m.discipline == d && m.category == p.category;
  });
  if (done < ends.length && !bracket && !finalRun) {
    x.log.note(
      'in_progress',
      '${p.key} qualification',
      '$done of ${ends.length} athletes have all $all ends: ties, '
          'certification and the bracket wait',
    );
    return false;
  }
  for (final MapEntry(key: id, value: n) in ends.entries) {
    if (n >= all) continue;
    x.log.note(
      'not_played',
      'athletes/$id',
      n == 0
          ? '${p.key}: no end in a finished qualification (did not start)'
          : '${p.key}: $n of $all ends when the qualification ended',
    );
  }
  return true;
}

// ---------------------------------------------------------------------------
// Qualification

/// When the ends of [id] were entered: its `lastEnteredAt`, else the latest
/// audit time of its programme (inferred, noted).
DateTime _qualificationTime(_Ctx x, ProgramPlan p, String id) {
  final own = x.plan.athletes[id]!.lastEnteredAt;
  if (own != null) return own.utc;
  DateTime? best;
  for (final other in p.athleteIds) {
    final t = x.plan.athletes[other]!.lastEnteredAt?.utc;
    if (t != null && (best == null || t.isAfter(best))) best = t;
  }
  best ??= x.plan.athletes[id]!.createdAt?.utc;
  if (best == null) {
    throw ImportException(
      'athletes/$id: no audit time and no related time in ${p.key}',
    );
  }
  x.log.note(
    'time_inferred',
    'athletes/$id',
    '${p.key} qualification: no lastEnteredAt, the latest audit time of the '
        'programme is used',
  );
  return best;
}

List<_Pending> _qualificationEvents(
  _Ctx x,
  ProgramPlan p,
  _Protests protests,
  Map<(Discipline, String), (int, DateTime)> lastEnd,
) {
  final d = p.discipline;
  final stage = x.st.qualificationStage(d, p.category);
  final out = <_Pending>[];
  final entries = <Map<String, Object?>>[];
  final perAthlete = <_Pending>[];
  DateTime? first;
  for (final id in p.athleteIds) {
    final entry = x.st.entry(d, id);
    final target = x.plan.targets[(d, id)];
    entries.add({
      'entry_id': entry,
      if (target != null) 'target_no': target.$1,
      if (target != null) 'position': target.$2,
    });
    final at = _qualificationTime(x, p, id);
    if (first == null || at.isBefore(first)) first = at;
    final ends = endsOf(x.plan.athletes[id]!, d);
    final numbers = ends.keys.toList()..sort();
    if (numbers.isEmpty) continue; // live: in the field, not shot yet
    lastEnd[(d, id)] = (numbers.last, at);
    for (final n in numbers) {
      final subject = {'subject': 'end', 'entry_id': entry, 'end': n};
      final key = 'end/${d.wire}/$id/$n';
      perAthlete
        ..add(
          x.ev('$key/entered', 'score.entered', stage, {
            'subject': subject,
            'value': {'kind': 'total', 'total': ends[n]},
          }, at),
        )
        ..add(
          x.ev('$key/submitted', 'score.submitted', stage, {
            'subject': subject,
          }, at),
        );
      // A protested unit is confirmed by its legacy decision instead.
      if (!protests.onEnd(d, id, n, numbers.last)) {
        perAthlete.add(
          x.ev('$key/confirmed', 'confirmation.recorded', stage, {
            'subject': subject,
            'outcome': 'accepted',
          }, at),
        );
      }
    }
  }
  out.add(
    x.ev('stage/${p.key}/qualification/started', 'stage.started', stage, {
      'entries': entries,
    }, first!),
  );
  return out..addAll(perAthlete);
}

/// The old app's order (utils/qualification_ranking.dart
/// compareByQualification): total, shoot-off priority, count of full ends,
/// name. Used only in memory (to order a tie the protocol does not order,
/// and as the Firestore places in `compare`); the name never leaves it.
int compareOld(AthleteDoc a, AthleteDoc b, Discipline d) {
  final ta = storedTotalOf(a, d);
  final tb = storedTotalOf(b, d);
  if (ta != tb) return tb - ta;
  final pa = shootOffPriorityOf(a, d) ?? 0;
  final pb = shootOffPriorityOf(b, d) ?? 0;
  if (pa != pb) return pb - pa;
  final max = d == Discipline.jamby ? 5 : 9;
  int full(AthleteDoc x) => endsOf(x, d).values.where((v) => v == max).length;
  final fa = full(a);
  final fb = full(b);
  if (fa != fb) return fb - fa;
  return a.fullName.toUpperCase().compareTo(b.fullName.toUpperCase());
}

Future<List<_Pending>> _tieEvents(_Ctx x, ProgramPlan p) async {
  final d = p.discipline;
  final stage = x.st.qualificationStage(d, p.category);
  final rows = await x.rows(
    '''
select entry_id::text as entry_id, rank, tie_group from public.proj_standing
where stage_id = @s::uuid and tie_group is not null order by tie_group, entry_id''',
    {'s': stage},
  );
  final groups = <String, List<Map<String, Object?>>>{};
  for (final r in rows) {
    groups.putIfAbsent(r['tie_group']! as String, () => []).add(r);
  }
  final athleteOf = {for (final id in p.athleteIds) x.st.entry(d, id): id};
  final placeOf = _protocolPlaces(x, p);
  final out = <_Pending>[];
  final keys = groups.keys.toList()..sort();
  for (final key in keys) {
    final members = [for (final r in groups[key]!) r['entry_id']! as String];
    final start = groups[key]!
        .map((r) => r['rank']! as int)
        .reduce((a, b) => a < b ? a : b);
    final cut = x.plan.bracketSize(d, p.category);
    if (members.length < 2 || start > cut) continue;
    final boundary = start + members.length - 1 > cut;
    final athletes = [for (final e in members) athleteOf[e]];
    if (athletes.contains(null)) {
      x.log.note(
        'tie',
        '${p.key} qualification',
        'group $key has an entry the import does not know; not resolved',
      );
      continue;
    }
    final byOld = [...athletes.cast<String>()]
      ..sort((a, b) => compareOld(x.plan.athletes[a]!, x.plan.athletes[b]!, d));
    final Map<String, Object?> group;
    if (boundary) {
      group = {
        'group_key': key,
        'members': members,
        'order': [for (final a in byOld) x.st.entry(d, a)],
        'method': 'shootoff',
        'reason_code': 'legacy_shootoff',
        ...?_shootoffScores(x, p, byOld, key),
      };
    } else {
      final places = [for (final a in byOld) placeOf[a]];
      if (places.contains(null)) {
        x.log.note(
          'tie',
          '${p.key} qualification',
          'group $key: no protocol place for every member, order from '
              'Firestore (method other)',
        );
        group = {
          'group_key': key,
          'members': members,
          'order': [for (final a in byOld) x.st.entry(d, a)],
          'method': 'other',
          'reason_code': 'legacy_firestore_order',
        };
      } else {
        final byPlace = [...byOld]
          ..sort((a, b) => placeOf[a]!.compareTo(placeOf[b]!));
        group = {
          'group_key': key,
          'members': members,
          'order': [for (final a in byPlace) x.st.entry(d, a)],
          'method': 'protocol',
          'reason_code': 'legacy_protocol',
        };
      }
    }
    final times = [
      for (final a in athletes.cast<String>())
        x.plan.athletes[a]!.lastEnteredAt?.utc,
    ].whereType<DateTime>().toList()..sort();
    out.add(
      x.ev(
        'tie/${p.key}/$key',
        'tie.resolved',
        stage,
        {
          'groups': [group],
        },
        times.isEmpty ? _qualificationTime(x, p, athletes.first!) : times.last,
      ),
    );
  }
  return out;
}

/// athlete id → printed place, from the transcribed qualification protocol.
Map<String, int> _protocolPlaces(_Ctx x, ProgramPlan p) {
  final rows = _protocolRows(x, p);
  return {
    for (final e in rows.entries)
      if (e.value.values['place'] != noValue)
        e.key: int.parse(e.value.values['place']!),
  };
}

Map<String, ProtocolRow> _protocolRows(_Ctx x, ProgramPlan p) {
  final file = x.expected?[ProtocolKind.qualification];
  if (file == null) return const {};
  final byPlace = <String, String>{
    for (final id in p.athleteIds)
      if (x.plan.targets[(p.discipline, id)] case (final n, final pos))
        '$n|$pos': id,
  };
  return {
    for (final r in file.rows)
      if (r.values['discipline'] == p.discipline.wire &&
          r.values['category'] == p.category.wire &&
          byPlace.containsKey('${r.values['target']}|${r.values['position']}'))
        byPlace['${r.values['target']}|${r.values['position']}']!: r,
  };
}

/// `shootoff_scores` only from the protocol's `shootoff` column (the
/// shoot-off rule of `protocols.dart`: `1+33` → 1), as a total without
/// arrows, and only when every member has one (legacy
/// `shootOffScore_*` are priorities: they order, they are not scores).
Map<String, Object?>? _shootoffScores(
  _Ctx x,
  ProgramPlan p,
  List<String> members,
  String key,
) {
  final rows = _protocolRows(x, p);
  final totals = <String, int>{};
  for (final a in members) {
    final r = rows[a];
    final t = r == null ? null : printedShootoffScore(r);
    if (t == null) {
      x.log.note(
        'tie',
        '${p.key} qualification',
        'boundary group $key: no printed shoot-off for every member, order '
            'from the legacy priorities without shoot-off scores',
      );
      return null;
    }
    totals[a] = t;
  }
  return {
    'shootoff_scores': [
      for (final a in members)
        {'entry_id': x.st.entry(p.discipline, a), 'total': totals[a]},
    ],
  };
}

/// A boundary `tie.resolved` the core refused (`invalid_value:<event id>`):
/// the reason codes of `boundaryShootoffScoreError` into the report.
void _reportBoundaryScores(_Ctx x, ProgramPlan p, List<String> flags) {
  final phases = _qualificationShootoff(p.discipline);
  for (final o in x.log.outcomes) {
    if (o.type != 'tie.resolved' || !o.key.startsWith('tie/${p.key}/')) {
      continue;
    }
    if (!flags.contains('invalid_value:${o.result.eventId}')) continue;
    final groups = (x.payloadOf(o.result.eventId)['groups']! as List<Object?>)
        .cast<Map<String, Object?>>();
    final reasons = <String>{
      for (final g in groups)
        for (final s
            in (g['shootoff_scores'] as List<Object?>? ?? const [])
                .cast<Map<String, Object?>>())
          ?boundaryShootoffScoreError(
            phases,
            total: s['total']! as int,
            arrows: (s['arrows'] as List<Object?>?)?.cast<int>(),
          ),
    };
    x.log.note(
      'boundary_shootoff',
      '${p.key} qualification',
      'tie.resolved ${o.key} (event ${o.result.eventId}) refused by the core '
          '(invalid_value): '
          '${reasons.isEmpty ? 'order, members or method' : reasons.join(', ')}',
    );
  }
}

List<ShootoffPhase> _qualificationShootoff(Discipline d) =>
    switch (parseDisciplineParams(importedParams(d))) {
      ParamsOk(:final value) => value.qualification.shootoff ?? const [],
      _ => const [],
    };

// ---------------------------------------------------------------------------
// Brackets

class _OldMatch {
  _OldMatch(this.id, this.doc, this.kind, this.round, this.position);

  final String id;
  final MatchDoc doc;
  final String kind;
  final int round;
  final int position;
}

class _Bracket {
  _Bracket(this.x, this.p, this.stage, this.seeds, this.old, this.rounds);

  final _Ctx x;
  final ProgramPlan p;
  final String stage;
  final List<String?> seeds;
  final List<_OldMatch> old;
  final int rounds;

  String get startKey => 'stage/${p.key}/bracket/started';

  /// Every match of the bracket is in the export and finished (byes count):
  /// the main final, and the third-place match when there is one.
  bool get over {
    bool played(_OldMatch m) =>
        isLegacyBye(m.doc) ||
        (m.doc.status == MatchStatus.finished && m.doc.winnerId != null);
    final finalMatch = old.where((m) => m.kind == 'main' && m.round == rounds);
    if (finalMatch.isEmpty || !finalMatch.every(played)) return false;
    if (rounds >= 2 && !old.any((m) => m.kind == 'third')) return false;
    return old.every(played);
  }

  String matchId(String kind, int round, int position) =>
      x.st.match(p.discipline, p.category, kind, round, position);

  static Future<_Bracket?> of(_Ctx x, ProgramPlan p) async {
    final d = p.discipline;
    final size = x.plan.bracketSize(d, p.category);
    final rows = await x.rows(
      'select entry_id::text as entry_id, seed from public.proj_standing '
      'where stage_id = @s::uuid and seed is not null',
      {'s': x.st.qualificationStage(d, p.category)},
    );
    if (rows.isEmpty) {
      x.log.note(
        'not_started',
        '${p.key} bracket',
        'the core has no seeds for the qualification: bracket not started',
      );
      return null;
    }
    final bySeed = {for (final r in rows) r['seed']! as int: r['entry_id']};
    final seeds = [for (var i = 1; i <= size; i++) bySeed[i] as String?];
    var rounds = 0;
    while ((1 << rounds) < size) {
      rounds++;
    }
    final old = <_OldMatch>[];
    final ids = x.ex.matches.keys.toList()..sort();
    for (final id in ids) {
      final parsed = parseMatchId(id);
      if (parsed == null ||
          parsed.discipline != d ||
          parsed.category != p.category) {
        continue;
      }
      final (String kind, int round) = switch (parsed.stage) {
        MatchStage.third => ('third', rounds),
        MatchStage.finalStage => ('main', rounds),
        final s => ('main', _roundOf(s, size)),
      };
      final inRange =
          round >= 1 &&
          round <= rounds &&
          parsed.number <= (kind == 'third' ? 1 : size >> round);
      if (!inRange) {
        x.log.note(
          'skipped',
          'matches/$id',
          'not in a bracket of $size (stage ${parsed.stage.wire}), not '
              'imported',
        );
        continue;
      }
      old.add(_OldMatch(id, x.ex.matches[id]!, kind, round, parsed.number));
    }
    if (old.isEmpty) {
      x.log.note(
        'not_started',
        '${p.key} bracket',
        'no match of this programme in the export: bracket not started',
      );
      return null;
    }
    final b = _Bracket(
      x,
      p,
      x.st.bracketStage(d, p.category),
      seeds,
      old,
      rounds,
    );
    return b;
  }

  static int _roundOf(MatchStage s, int size) {
    final k = int.parse(s.wire.substring(2)); // 1_16 → 16 matches
    var r = 0;
    while ((size >> r) > k) {
      r++;
    }
    return (size >> r) == k ? r : -1;
  }

  List<DateTime> _times() => [for (final m in old) timeOf(m, note: false)];

  /// The audit time of [m] (`lastEnteredAt`, else `openedAt`), else the
  /// nearest audited match of this bracket in play order (preceding first),
  /// noted as inferred.
  DateTime timeOf(_OldMatch m, {bool note = true}) {
    final own = m.doc.lastEnteredAt ?? m.doc.openedAt;
    if (own != null) return own.utc;
    final order = [...old]
      ..sort((a, b) {
        final ra = a.kind == 'third' ? a.round + 1 : a.round;
        final rb = b.kind == 'third' ? b.round + 1 : b.round;
        return ra != rb ? ra - rb : a.position - b.position;
      });
    final i = order.indexOf(m);
    FsTimestamp? audited(_OldMatch o) => o.doc.lastEnteredAt ?? o.doc.openedAt;
    _OldMatch? from;
    for (var k = i - 1; k >= 0 && from == null; k--) {
      if (audited(order[k]) != null) from = order[k];
    }
    for (var k = i + 1; k < order.length && from == null; k++) {
      if (audited(order[k]) != null) from = order[k];
    }
    final t = from == null ? null : audited(from);
    final fallback =
        t ??
        x
            .ex
            .bracketConfigs['${presetKey(p.discipline)}_${p.category.wire.toLowerCase()}']
            ?.updatedAt ??
        m.doc.createdAt;
    if (fallback == null) {
      throw ImportException('matches/${m.id}: no time and no related time');
    }
    if (note) {
      x.log.note(
        'time_inferred',
        'matches/${m.id}',
        'no lastEnteredAt/openedAt; time of '
            '${from == null ? 'the bracket configuration' : 'matches/${from.id}'}'
            ' used',
      );
    }
    return fallback.utc;
  }

  _Pending startEvent() {
    final entries = [
      for (final e in seeds)
        if (e != null) {'entry_id': e},
    ];
    final matches = [
      for (var r = 1; r <= rounds; r++)
        for (var pos = 1; pos <= seeds.length >> r; pos++)
          {
            'match_id': matchId('main', r, pos),
            'kind': 'main',
            'round': r,
            'position': pos,
          },
      if (rounds >= 2)
        {
          'match_id': matchId('third', rounds, 1),
          'kind': 'third',
          'round': rounds,
          'position': 1,
        },
    ];
    final first = _times().fold<DateTime>(
      _times().first,
      (a, t) => t.isBefore(a) ? t : a,
    );
    return x.ev(startKey, 'stage.started', stage, {
      'entries': entries,
      'seeds': seeds,
      'matches': matches,
    }, first);
  }

  /// The events of every old match of round [round] (the final and the
  /// third-place match are the last round). The sides come from the core's
  /// `proj_match` after the previous rounds were folded.
  /// [finalNotPlayed]: apply the unplayed-final rule (5c); live runs keep
  /// an unplayed final open until `--final`.
  Future<List<_Pending>> roundEvents(
    int round,
    _Protests protests, {
    bool finalNotPlayed = true,
  }) async {
    final out = <_Pending>[];
    final d = p.discipline;
    for (final m in old.where((m) => m.round == round)) {
      final core = matchId(m.kind, m.round, m.position);
      final pm = await x.rows(
        'select entry1::text as e1, entry2::text as e2 from public.proj_match '
        'where match_id = @m::uuid',
        {'m': core},
      );
      final e1 = pm.isEmpty ? null : pm.single['e1'] as String?;
      final e2 = pm.isEmpty ? null : pm.single['e2'] as String?;
      final doc = m.doc;
      final path = 'matches/${m.id}';
      String? entryOf(String? athleteId) =>
          athleteId == null ? null : x.st.entry(d, athleteId);
      if (isLegacyBye(doc)) {
        // A bye: the core decides it from the seeds (its match has one side
        // only); there is nothing to send. compare checks the pair and the
        // winner.
        x.log.note(
          'bye',
          path,
          'slot ${doc.athlete1Id == null ? 1 : 2} empty (a bye): nothing '
              'imported, the core decides it (core sides: '
              '${e1 == null ? '-' : 'entry'} / ${e2 == null ? '-' : 'entry'})',
        );
        continue;
      }
      final slots = [entryOf(doc.athlete1Id), entryOf(doc.athlete2Id)];
      final sides = <int>[];
      for (var j = 0; j < 2; j++) {
        final e = slots[j];
        final side = e == null
            ? null
            : e == e1
            ? 1
            : e == e2
            ? 2
            : null;
        if (side == null) {
          x.log.note(
            'bracket_divergence',
            path,
            'athlete ${j + 1} is not in the core\'s match ${m.kind} '
                'r${m.round} p${m.position}; sent on side ${j + 1}',
          );
        }
        sides.add(side ?? j + 1);
      }
      final finished =
          doc.status == MatchStatus.finished && doc.winnerId != null;
      if (!finished) {
        final notPlayed =
            finalNotPlayed &&
            m.kind == 'main' &&
            m.round == this.rounds &&
            doc.winnerId == null &&
            doc.roundScores.isEmpty &&
            e1 != null &&
            e2 != null;
        if (notPlayed) {
          // Owner answer 5c: both finalists dns on the bracket stage; the
          // core makes the final void (no 1st place, both 2nd, the bronze
          // match 4th and 5th). Their qualification is untouched.
          x.log.note(
            'not_played',
            path,
            'the final did not take place (5c): both finalists dns on the '
                'bracket stage',
          );
          final at = timeOf(m);
          for (final (side, entry) in [(1, e1), (2, e2)]) {
            out.add(
              _statusChanged(
                'match/${m.id}/final_not_played/$side',
                entry,
                'dns',
                at,
              ),
            );
          }
        } else {
          x.log.note(
            'not_played',
            path,
            'status ${doc.status?.wire ?? '?'} without a winner: nothing '
                'imported',
          );
        }
        x.unplayed.add((path, core));
        continue;
      }
      final at = timeOf(m);
      final winnerEntry = entryOf(doc.winnerId);
      if (doc.roundScores.isEmpty) {
        x.log.note(
          'legacy_no_score',
          path,
          'winner without a score: match.legacy_result',
        );
        out.add(
          x.ev('match/${m.id}/legacy_result', 'match.legacy_result', stage, {
            'match_id': core,
            'winner_entry_id': winnerEntry,
          }, at),
        );
        continue;
      }
      final rounds = doc.roundScores.keys.toList()..sort();
      for (final k in rounds) {
        final r = doc.roundScores[k]!;
        for (var j = 0; j < 2; j++) {
          final value = j == 0 ? r.athlete1 : r.athlete2;
          if (value == null || slots[j] == null) continue;
          out.addAll(
            _unit(
              'match/${m.id}/round/$k/${j + 1}',
              {
                'subject': 'round',
                'match_id': core,
                'round': k,
                'side': sides[j],
                'entry_id': slots[j],
              },
              value,
              confirm: !protests.onRound(m.id, doc, k, j + 1, rounds.last),
              at: at,
            ),
          );
        }
      }
      int sum(int j) => [
        for (final k in rounds)
          (j == 0
                  ? doc.roundScores[k]!.athlete1
                  : doc.roundScores[k]!.athlete2) ??
              0,
      ].fold(0, (a, b) => a + b);
      final complete =
          rounds.length == 3 &&
          rounds.every(
            (k) =>
                doc.roundScores[k]!.athlete1 != null &&
                doc.roundScores[k]!.athlete2 != null,
          );
      final so = [doc.shootOff1, doc.shootOff2];
      final tied = sum(0) == sum(1);
      if (tied && so[0] != null && so[1] != null) {
        for (var j = 0; j < 2; j++) {
          if (slots[j] == null) continue;
          out.addAll(
            _unit(
              'match/${m.id}/shootoff/1/${j + 1}',
              {
                'subject': 'shootoff',
                'match_id': core,
                'side': sides[j],
                'entry_id': slots[j],
                'phase': 1,
              },
              so[j]!,
              confirm: true,
              at: at,
            ),
          );
        }
      }
      final decides =
          complete &&
          (!tied || (so[0] != null && so[1] != null && so[0] != so[1]));
      if (!decides) {
        x.log.note(
          'legacy_no_score',
          path,
          'the stored scores do not decide the match: winner by '
              'match.legacy_result',
        );
        out.add(
          x.ev('match/${m.id}/legacy_result', 'match.legacy_result', stage, {
            'match_id': core,
            'winner_entry_id': winnerEntry,
          }, at),
        );
      }
      out.add(
        x.ev('match/${m.id}/completed', 'match.completed', stage, {
          'match_id': core,
        }, at),
      );
    }
    return out;
  }

  _Pending _statusChanged(
    String key,
    String entry,
    String status,
    DateTime at,
  ) => x.ev(
    key,
    'entry.status_changed',
    stage,
    legacyStatusPayload(entry, status),
    at,
  );

  List<_Pending> _unit(
    String key,
    Map<String, Object?> subject,
    int value, {
    required bool confirm,
    required DateTime at,
  }) => [
    x.ev('$key/entered', 'score.entered', stage, {
      'subject': subject,
      'value': {'kind': 'total', 'total': value},
    }, at),
    x.ev('$key/submitted', 'score.submitted', stage, {'subject': subject}, at),
    if (confirm)
      x.ev('$key/confirmed', 'confirmation.recorded', stage, {
        'subject': subject,
        'outcome': 'accepted',
      }, at),
  ];
}

// ---------------------------------------------------------------------------
// Protests

/// The old protests: `protest.filed` + `protest.legacy_decided` with the
/// owner's outcome from `precheck_decisions.yaml` (the old note is never
/// carried over: it may hold names).
class _Protests {
  _Protests(this.x) {
    final ids = x.ex.protests.keys.toList()..sort();
    for (final id in ids) {
      final p = x.ex.protests[id]!;
      final path = 'protests/$id';
      if (p.discipline == null ||
          !importedDisciplines.contains(p.discipline) ||
          p.category == null ||
          p.recordType == null) {
        _skip(path, 'discipline, category or record type unknown');
        continue;
      }
      if (p.status != ProtestStatus.resolved) {
        _skip(path, 'pending, never resolved: not imported');
        continue;
      }
      if (p.recordType == ProtestRecordType.qualification) {
        _onEnd[(p.discipline!, p.recordId)] = id;
      } else {
        _onMatch[p.recordId] = id;
      }
    }
  }

  final _Ctx x;
  final Map<(Discipline, String), String> _onEnd = {};
  final Map<String, String> _onMatch = {};
  final Set<String> _done = {};

  void _skip(String path, String why) => x.log.note('protest', path, why);

  /// The end unit a qualification protest is filed on: the athlete's last
  /// end (the old protest names no end).
  bool onEnd(Discipline d, String athleteId, int end, int lastEnd) =>
      end == lastEnd && _onEnd.containsKey((d, athleteId));

  /// The round unit a match protest is filed on: the last round, the side
  /// of the disputing athlete (else athlete 1).
  bool onRound(String matchId, MatchDoc doc, int round, int slot, int last) {
    final id = _onMatch[matchId];
    if (id == null || round != last) return false;
    return slot == _slotOf(x.ex.protests[id]!, doc);
  }

  int _slotOf(ProtestDoc p, MatchDoc doc) =>
      p.disputedByAthleteId == doc.athlete2Id ? 2 : 1;

  List<_Pending> _pair(
    String id,
    String stage,
    Map<String, Object?> subject,
    DateTime unitTime,
  ) {
    final p = x.ex.protests[id]!;
    final outcome = x.decisions.protestOutcomes[id]!;
    final filed = p.createdAt?.utc ?? unitTime;
    final decided = p.resolvedAt?.utc ?? filed;
    if (p.createdAt == null || p.resolvedAt == null) {
      x.log.note(
        'time_inferred',
        'protests/$id',
        'no createdAt/resolvedAt; the time of the protested unit is used',
      );
    }
    _done.add(id);
    final protestId = x.st.ids.of('protest/$id');
    return [
      x.ev('protest/$id/filed', 'protest.filed', stage, {
        'protest_id': protestId,
        'subject': subject,
      }, filed),
      x.ev('protest/$id/decided', 'protest.legacy_decided', stage, {
        'protest_id': protestId,
        'outcome': outcome == ProtestOutcome.upheld ? 'upheld' : 'rejected',
      }, decided),
    ];
  }

  List<_Pending> qualification(
    Map<(Discipline, String), (int, DateTime)> lastEnd,
  ) {
    final out = <_Pending>[];
    final keys = _onEnd.keys.toList()
      ..sort((a, b) => _onEnd[a]!.compareTo(_onEnd[b]!));
    for (final k in keys) {
      final (d, athlete) = k;
      final id = _onEnd[k]!;
      final p = x.ex.protests[id]!;
      final end = lastEnd[k];
      if (end == null) {
        _skip('protests/$id', 'the athlete has no imported ends in ${d.wire}');
        continue;
      }
      out.addAll(
        _pair(id, x.st.qualificationStage(d, p.category!), {
          'subject': 'end',
          'entry_id': x.st.entry(d, athlete),
          'end': end.$1,
        }, end.$2),
      );
    }
    return out;
  }

  List<_Pending> matches(List<_Bracket> brackets) {
    final out = <_Pending>[];
    final ids = _onMatch.keys.toList()..sort();
    for (final matchId in ids) {
      final id = _onMatch[matchId]!;
      _Bracket? b;
      _OldMatch? m;
      for (final bb in brackets) {
        for (final mm in bb.old) {
          if (mm.id == matchId) {
            b = bb;
            m = mm;
          }
        }
      }
      if (b == null || m == null || m.doc.roundScores.isEmpty) {
        _skip('protests/$id', 'the protested match has no imported rounds');
        continue;
      }
      final slot = _slotOf(x.ex.protests[id]!, m.doc);
      final rounds = m.doc.roundScores.keys.toList()..sort();
      final key = 'match/${m.id}/round/${rounds.last}/$slot';
      final sent = x.log.outcomes.where(
        (o) => o.key == '$key/entered' && o.result.ok,
      );
      if (sent.isEmpty) {
        _skip('protests/$id', 'the protested round was not imported');
        continue;
      }
      final subject =
          x.payloadOf(sent.first.result.eventId)['subject']!
              as Map<String, Object?>;
      out.addAll(_pair(id, b.stage, subject, b.timeOf(m, note: false)));
    }
    return out;
  }

  void reportLeftovers() {
    for (final id in [..._onEnd.values, ..._onMatch.values]..sort()) {
      if (!_done.contains(id)) {
        _skip('protests/$id', 'resolved protest not imported (see above)');
      }
    }
  }
}
