/// `atyrau compare <export> <expected> --db <url>`: the three sources of core
/// spec §7.6 — the core (the projections the real worker computed), the
/// Firestore export and the reconciled protocols (`expected`) — item by
/// item, each discrepancy classified by the §7.6 table and either described
/// in `known_corrections.yaml` or undescribed (exit 2).
///
/// Compared items (§7.6): the place and total of every qualification entry;
/// the bracket pairs round by round with their positions (the athlete of
/// every slot); the rounds, shoot-off, total and winner of every match; the
/// final and third-place match places; the bracket size (with the
/// protocol and `bracket_config`). Athletes are named by their target and
/// position (`12A`), else by document id — never by name; the report holds
/// ids, numbers and codes only.
///
/// Nothing passes by being skipped: a protocol row missing for an entry or a
/// match slot, a protocol row that matches nothing imported, and every row
/// of `unreconciled.csv` (the copies disagree: `expected` holds only agreed
/// rows) are discrepancies too. Unreconciled rows cannot be described: the
/// copies have to be checked against the PDF and reconciled again.
library;

import 'dart:io';

import 'package:postgres/postgres.dart';

import 'cli.dart';
import 'corrections.dart';
import 'firestore/model.dart';
import 'firestore/reader.dart';
import 'import/events.dart' show compareOld;
import 'import/session.dart';
import 'import/structure.dart';
import 'protocols.dart';
import 'stage_health.dart';
import 'verdict.dart';

export 'verdict.dart';

/// One compared value.
class CompareItem {
  const CompareItem(
    this.id,
    this.core,
    this.firestore,
    this.protocol,
    this.verdict,
  );

  /// Stable id, e.g. `qualification/Puta/Mens/12A/place` (the key of
  /// `known_corrections.yaml`).
  final String id;
  final String? core;
  final String? firestore;
  final String? protocol;
  final Verdict verdict;

  bool get agrees => verdict == Verdict.agree;
}

// ---------------------------------------------------------------------------
// The core's side (read from the projections)

/// One bracket match of the core.
class CoreMatch {
  const CoreMatch({
    required this.kind,
    required this.round,
    required this.position,
    this.entry1,
    this.entry2,
    this.rounds1 = const [],
    this.rounds2 = const [],
    this.total1,
    this.total2,
    this.winner,
    this.shootoff1,
    this.shootoff2,
  });

  final String kind;
  final int round;
  final int position;
  final String? entry1;
  final String? entry2;
  final List<int?> rounds1;
  final List<int?> rounds2;
  final int? total1;
  final int? total2;
  final String? winner;

  /// Sum of the side's shoot-off unit totals; null when none.
  final int? shootoff1;
  final int? shootoff2;
}

/// What the core computed for the imported tournament.
class CoreData {
  const CoreData({
    required this.standings,
    required this.matches,
    required this.places,
    this.stageProblems = const [],
  });

  /// Qualification stage id → entry id → (rank, total).
  final Map<String, Map<String, ({int? rank, int? total})>> standings;

  /// Bracket stage id → the stage's matches (empty: not started).
  final Map<String, List<CoreMatch>> matches;

  /// Competition id → entry id → final place.
  final Map<String, Map<String, int>> places;

  /// Stages whose projections cannot be trusted ([stageHealthProblems]):
  /// fold failed, another core version, behind the journal. Any → exit 2.
  final List<String> stageProblems;
}

/// Reads [CoreData] of the programmes of [plan] (connection as
/// `nysana_worker`, read only).
Future<CoreData> readCore(
  Connection c,
  ImportPlan plan,
  StructureIds st,
) async {
  Future<List<Map<String, Object?>>> rows(
    String sql,
    Map<String, Object?> p,
  ) async => [
    for (final r in await c.execute(Sql.named(sql), parameters: p))
      r.toColumnMap(),
  ];

  final standings = <String, Map<String, ({int? rank, int? total})>>{};
  final matches = <String, List<CoreMatch>>{};
  final places = <String, Map<String, int>>{};
  for (final p in plan.programs) {
    final d = p.discipline;
    final cat = p.category;
    final qual = st.qualificationStage(d, cat);
    standings[qual] = {
      for (final r in await rows(
        'select entry_id::text as e, rank, total from public.proj_standing '
        'where stage_id = @s::uuid',
        {'s': qual},
      ))
        r['e']! as String: (rank: r['rank'] as int?, total: r['total'] as int?),
    };
    final bracket = st.bracketStage(d, cat);
    final shootoffs = <(String, int), int>{
      for (final r in await rows(
        '''
select u.match_id::text as m, s.side::int as side, sum(s.total)::int as total
from public.result_unit u join public.proj_unit_score s on s.unit_id = u.id
where u.stage_id = @s::uuid and u.kind = 'shootoff' and s.total is not null
group by 1, 2''',
        {'s': bracket},
      ))
        (r['m']! as String, r['side']! as int): r['total']! as int,
    };
    List<int?> ints(Object? v) => [
      for (final x in (v as List<Object?>? ?? const [])) x as int?,
    ];
    matches[bracket] = [
      for (final r in await rows(
        '''
select m.id::text as id, m.kind, m.round, m.position, pm.entry1::text as e1,
       pm.entry2::text as e2, pm.state, pm.winner_entry::text as w
from public.match m left join public.proj_match pm on pm.match_id = m.id
where m.stage_id = @s::uuid''',
        {'s': bracket},
      ))
        () {
          final state = r['state'] as Map<String, Object?>?;
          final id = r['id']! as String;
          return CoreMatch(
            kind: r['kind']! as String,
            round: r['round']! as int,
            position: r['position']! as int,
            entry1: r['e1'] as String?,
            entry2: r['e2'] as String?,
            rounds1: ints(state?['rounds1']),
            rounds2: ints(state?['rounds2']),
            total1: state?['total1'] as int?,
            total2: state?['total2'] as int?,
            winner: r['w'] as String?,
            shootoff1: shootoffs[(id, 1)],
            shootoff2: shootoffs[(id, 2)],
          );
        }(),
    ];
    final comp = st.competition(d, cat);
    places[comp] = {
      for (final r in await rows(
        'select entry_id::text as e, place from public.proj_final_ranking '
        'where competition_id = @c::uuid',
        {'c': comp},
      ))
        r['e']! as String: r['place']! as int,
    };
  }
  final labels = <String, String>{
    for (final p in plan.programs) ...{
      st.qualificationStage(p.discipline, p.category): '${p.key} qualification',
      st.bracketStage(p.discipline, p.category): '${p.key} bracket',
    },
  };
  return CoreData(
    standings: standings,
    matches: matches,
    places: places,
    stageProblems: await stageHealthProblems(c, st.tournament, labels: labels),
  );
}

// ---------------------------------------------------------------------------
// The comparison

/// A row of `unreconciled.csv` (file, key).
typedef UnreconciledRow = ({String file, String key});

/// Parses `unreconciled.csv` (as `reconcile` writes it).
List<UnreconciledRow> parseUnreconciled(String text) {
  final lines = text
      .split('\n')
      .map((l) => l.trimRight())
      .where((l) => l.isNotEmpty)
      .toList();
  if (lines.isEmpty) return const [];
  if (lines.first != 'file,key,line_a,line_b,columns') {
    throw const FormatException(
      'unreconciled.csv: unexpected header (write it with atyrau reconcile)',
    );
  }
  return [
    for (final l in lines.skip(1))
      (file: l.split(',').first, key: l.split(',')[1]),
  ];
}

/// The result of a comparison.
class CompareResult {
  CompareResult({
    required this.items,
    required this.corrections,
    required this.unreconciledFound,
    required this.protocolRows,
    this.stageProblems = const [],
  });

  /// [CoreData.stageProblems]: the core's values cannot be trusted (exit 2).
  final List<String> stageProblems;

  /// Every compared item (agreeing ones too).
  final List<CompareItem> items;
  final KnownCorrections corrections;

  /// Whether `unreconciled.csv` was found next to the expected protocols.
  final bool unreconciledFound;

  /// Rows per protocol file in `expected`.
  final Map<ProtocolKind, int> protocolRows;

  List<CompareItem> get discrepancies => [
    for (final i in items)
      if (!i.agrees) i,
  ];

  /// The correction describing [i]: one that names its id with the same
  /// three values (so the same verdict) as compare found now; never for an
  /// unreconciled row.
  KnownCorrection? describedBy(CompareItem i) {
    if (i.verdict == Verdict.unreconciled) return null;
    final entry = corrections.byItem[i.id];
    if (entry == null) return null;
    final (c, pinned) = entry;
    final same =
        pinned.core == shown(i.core) &&
        pinned.firestore == shown(i.firestore) &&
        pinned.protocol == shown(i.protocol) &&
        pinned.verdict == i.verdict;
    return same ? c : null;
  }

  /// Why [i] is undescribed.
  String undescribedReason(CompareItem i) {
    if (i.verdict == Verdict.unreconciled) {
      return 'copies disagree: reconcile again';
    }
    final entry = corrections.byItem[i.id];
    if (entry == null) return 'not described';
    final (c, pinned) = entry;
    return 'described values changed: `${c.id}` approved ${pinned.values} '
        '(${pinned.verdict.code})';
  }

  List<CompareItem> get undescribed => [
    for (final i in discrepancies)
      if (describedBy(i) == null) i,
  ];

  /// Correction items that name no discrepancy (stale or mistyped).
  List<(KnownCorrection, PinnedItem)> get unusedCorrectionItems {
    final open = {for (final i in discrepancies) i.id};
    return [
      for (final c in corrections.corrections)
        for (final i in c.items)
          if (!open.contains(i.id)) (c, i),
    ];
  }

  int get exitCode => undescribed.isEmpty && stageProblems.isEmpty
      ? ExitCodes.ok
      : ExitCodes.unresolved;
}

String _num(int? v) => v == null ? noValue : '$v';

/// A value as the report prints it (and as `known_corrections.yaml` pins
/// it).
String shown(String? v) => v ?? noItem;

/// Compares the three sources.
CompareResult compareSources({
  required ImportPlan plan,
  required StructureIds st,
  required CoreData core,
  required ProtocolSet protocols,
  List<UnreconciledRow>? unreconciled,
  KnownCorrections? corrections,
}) {
  final items = <CompareItem>[];
  void add(String id, String? c, String? f, String? p) =>
      items.add(CompareItem(id, c, f, p, classify(c, f, p)));
  void coverage(String id, String c, String f, String p) =>
      items.add(CompareItem(id, c, f, p, Verdict.coverage));

  final ex = plan.export;
  final qualRows = protocols[ProtocolKind.qualification]!.rows;
  final bracketRows = protocols[ProtocolKind.bracket]!.rows;
  final usedQual = <ProtocolRow>{};
  final usedBracket = <ProtocolRow>{};

  for (final p in plan.programs) {
    final d = p.discipline;
    final cat = p.category;
    final prefix = '${d.wire}/${cat.wire}';
    String keyOf(String? athleteId) {
      if (athleteId == null) return noValue;
      final t = plan.targets[(d, athleteId)];
      return t == null ? 'athletes/$athleteId' : '${t.$1}${t.$2}';
    }

    final athleteOfEntry = {for (final id in p.athleteIds) st.entry(d, id): id};
    String entryKey(String? entry) {
      if (entry == null) return noValue;
      final a = athleteOfEntry[entry];
      return a == null ? 'entry/$entry' : keyOf(a);
    }

    // --- qualification: place and total of every entry ------------------
    final byOld = [...p.athleteIds]
      ..sort((a, b) => compareOld(plan.athletes[a]!, plan.athletes[b]!, d));
    final oldPlace = {for (var i = 0; i < byOld.length; i++) byOld[i]: i + 1};
    final standing = core.standings[st.qualificationStage(d, cat)] ?? const {};
    final qRows = {
      for (final r in qualRows)
        if (r.values['discipline'] == d.wire &&
            r.values['category'] == cat.wire)
          '${r.values['target']}${r.values['position']}': r,
    };
    for (final id in [
      ...p.athleteIds,
    ]..sort((a, b) => oldPlace[a]!.compareTo(oldPlace[b]!))) {
      final k = keyOf(id);
      final s = standing[st.entry(d, id)];
      final row = qRows[k];
      if (row != null) usedQual.add(row);
      final base = 'qualification/$prefix/$k';
      if (row == null) {
        coverage('$base/row', 'entry', 'athlete', 'no row');
      }
      add(
        '$base/place',
        _num(s?.rank),
        '${oldPlace[id]}',
        row?.values['place'],
      );
      add(
        '$base/total',
        _num(s?.total),
        '${storedTotalOf(plan.athletes[id]!, d)}',
        row?.values['total'],
      );
    }

    // --- bracket ----------------------------------------------------------
    // The size the core's bracket was built with (its first-round matches;
    // the preset's 32, or the size decided format_param in precheck).
    final coreList =
        core.matches[st.bracketStage(d, cat)] ?? const <CoreMatch>[];
    final coreRound1 = coreList
        .where((m) => m.kind == 'main' && m.round == 1)
        .length;
    final size = coreRound1 == 0 ? presetBracketSize : coreRound1 * 2;
    var rounds = 0;
    while ((1 << rounds) < size) {
      rounds++;
    }
    String labelOf(String kind, int round) => kind == 'third'
        ? 'third'
        : round == rounds
        ? 'final'
        : '1_${size >> round}';
    final firstLabel = labelOf('main', 1);
    final coreMatches = {
      for (final m in coreList) (labelOf(m.kind, m.round), m.position): m,
    };
    final fsMatches = <(String, int), MatchDoc>{};
    for (final e in ex.matches.entries) {
      final id = parseMatchId(e.key);
      if (id == null || id.discipline != d || id.category != cat) continue;
      fsMatches[(id.stage.wire, id.number)] = e.value;
    }
    final bRows = <(String, int, int), ProtocolRow>{};
    for (final r in bracketRows) {
      final v = r.values;
      if (v['discipline'] != d.wire || v['category'] != cat.wire) continue;
      bRows[(v['stage']!, int.parse(v['match']!), int.parse(v['slot']!))] = r;
    }

    // Bracket size: the core's structure, bracket_config, the protocol's
    // first printed stage.
    final coreFirst = coreMatches.keys.where((k) => k.$1 == firstLabel).length;
    const order = ['1_32', '1_16', '1_8', '1_4', '1_2', 'final'];
    String? protocolSize;
    for (final s in order) {
      final n = {
        for (final k in bRows.keys)
          if (k.$1 == s) k.$2,
      }.length;
      if (n > 0) {
        protocolSize = '${n * 2}';
        break;
      }
    }
    final config =
        ex.bracketConfigs['${presetKey(d)}_${cat.wire.toLowerCase()}'];
    add(
      'bracket/$prefix/size',
      coreFirst == 0 ? noValue : '${coreFirst * 2}',
      config == null ? noValue : '${config.size}',
      protocolSize ?? noValue,
    );

    int stageOrder(String s) {
      final i = [...order.sublist(0, 5), 'third', 'final'].indexOf(s);
      return i < 0 ? 99 : i;
    }

    final keys =
        {
          ...coreMatches.keys,
          ...fsMatches.keys,
          for (final k in bRows.keys) (k.$1, k.$2),
        }.toList()..sort((a, b) {
          final s = stageOrder(a.$1) - stageOrder(b.$1);
          return s != 0 ? s : a.$2 - b.$2;
        });
    final comp = st.competition(d, cat);
    final finalPlaces = core.places[comp] ?? const {};
    // 5c: the old final not played — no result, both finalists known.
    final oldFinal = fsMatches[('final', 1)];
    final finalNotPlayed =
        oldFinal != null &&
        oldFinal.winnerId == null &&
        oldFinal.roundScores.isEmpty &&
        oldFinal.athlete1Id != null &&
        oldFinal.athlete2Id != null;
    for (final (stage, number) in keys) {
      final cm = coreMatches[(stage, number)];
      final fm = fsMatches[(stage, number)];
      final first = stage == firstLabel;
      final isEnd = stage == 'final' || stage == 'third';
      for (final slot in [1, 2]) {
        final row = bRows[(stage, number, slot)];
        if (row != null) usedBracket.add(row);
        final base = 'bracket/$prefix/$stage/$number/slot$slot';
        final pv = row?.values;
        if (row == null) {
          coverage(
            '$base/row',
            cm == null ? 'no match' : 'match',
            fm == null ? 'no match' : 'match',
            'no row',
          );
        }

        // The athlete of the slot.
        final ce = cm == null ? null : (slot == 1 ? cm.entry1 : cm.entry2);
        final fa = fm == null
            ? null
            : (slot == 1 ? fm.athlete1Id : fm.athlete2Id);
        String empty() => first ? 'bye' : noValue;
        add(
          '$base/athlete',
          cm == null ? null : (ce == null ? empty() : entryKey(ce)),
          fm == null ? null : (fa == null ? empty() : keyOf(fa)),
          pv == null
              ? null
              : pv['target'] == byeTarget
              ? 'bye'
              : '${pv['target']}${pv['position']}',
        );

        // Rounds, shoot-off, total, winner.
        final cRounds = cm == null
            ? null
            : (slot == 1 ? cm.rounds1 : cm.rounds2);
        final cHasScore = cRounds != null && cRounds.any((v) => v != null);
        for (var r = 1; r <= 3; r++) {
          final fr = fm?.roundScores[r];
          add(
            '$base/round_$r',
            cm == null
                ? null
                : _num(r <= cRounds!.length ? cRounds[r - 1] : null),
            fm == null ? null : _num(slot == 1 ? fr?.athlete1 : fr?.athlete2),
            pv?['round_$r'],
          );
        }
        add(
          '$base/shootoff',
          cm == null ? null : _num(slot == 1 ? cm.shootoff1 : cm.shootoff2),
          fm == null ? null : _num(slot == 1 ? fm.shootOff1 : fm.shootOff2),
          row == null ? null : _num(printedShootoffScore(row)),
        );
        add(
          '$base/total',
          cm == null
              ? null
              : cHasScore
              ? '${slot == 1 ? cm.total1 : cm.total2}'
              : noValue,
          fm == null
              ? null
              : fm.roundScores.isEmpty
              ? noValue
              : '${slot == 1 ? fm.score1 : fm.score2}',
          pv?['total'],
        );
        add(
          '$base/winner',
          cm == null
              ? null
              : cm.winner == null
              ? noValue
              : (cm.winner == ce ? '1' : '0'),
          fm == null
              ? null
              : fm.winnerId == null
              ? noValue
              : (fm.winnerId == fa ? '1' : '0'),
          pv?['winner'],
        );
        if (isEnd) {
          // Final places: the core's ranking; Firestore read from its
          // final and third-place match — 1-2 and 3-4, or, when the final
          // did not take place (owner answer 5c): no 1st place, both
          // finalists 2nd, the third-place match 4th and 5th.
          final String? fsPlace;
          if (fm == null) {
            fsPlace = null;
          } else if (stage == 'final' && finalNotPlayed) {
            fsPlace = fa == null ? noValue : '2';
          } else if (fm.status != MatchStatus.finished || fm.winnerId == null) {
            fsPlace = noValue;
          } else {
            final base = stage == 'final'
                ? 1
                : finalNotPlayed
                ? 4
                : 3;
            fsPlace = '${base + (fm.winnerId == fa ? 0 : 1)}';
          }
          add(
            '$base/place',
            cm == null ? null : _num(ce == null ? null : finalPlaces[ce]),
            fsPlace,
            pv?['place'],
          );
        }
      }
    }
  }

  // Protocol rows that match nothing imported.
  for (final r in qualRows) {
    if (usedQual.contains(r)) continue;
    final v = r.values;
    coverage(
      'qualification/${v['discipline']}/${v['category']}/'
          '${v['target']}${v['position']}/unmatched',
      'no entry',
      'no imported athlete',
      'row',
    );
  }
  for (final r in bracketRows) {
    if (usedBracket.contains(r)) continue;
    final v = r.values;
    coverage(
      'bracket/${v['discipline']}/${v['category']}/${v['stage']}/'
          '${v['match']}/slot${v['slot']}/unmatched',
      'no programme',
      'no programme',
      'row',
    );
  }

  for (final u in unreconciled ?? const <UnreconciledRow>[]) {
    items.add(
      CompareItem(
        'unreconciled/${u.file}/${u.key}',
        null,
        null,
        'copies disagree',
        Verdict.unreconciled,
      ),
    );
  }

  return CompareResult(
    items: items,
    corrections: corrections ?? KnownCorrections.empty,
    unreconciledFound: unreconciled != null,
    stageProblems: core.stageProblems,
    protocolRows: {
      for (final k in ProtocolKind.values) k: protocols[k]!.rows.length,
    },
  );
}

// ---------------------------------------------------------------------------
// Report

String _cell(String? s) =>
    s == null ? '(none)' : s.replaceAll('|', r'\|').replaceAll('\n', ' ');

/// `compare_report.md`: ids, numbers and codes only.
///
/// [correctionsMissing]: the `--corrections` file was given but does not
/// exist yet (the first run) — compared with no corrections, said so.
String renderCompareReport(
  CompareResult r, {
  required String slug,
  bool correctionsMissing = false,
}) {
  final b = StringBuffer();
  final d = r.discrepancies;
  final u = r.undescribed;
  b
    ..writeln('# Compare report: ALTYN ORDA Atyrau')
    ..writeln()
    ..writeln(
      '- Tournament `$slug`; sources: the core (projections after '
      '`recompute`), the Firestore export, the reconciled protocols',
    )
    ..writeln(
      '- Items compared: ${r.items.length}; agree: '
      '${r.items.length - d.length}; discrepancies: ${d.length} '
      '(described: ${d.length - u.length}, undescribed: ${u.length})',
    );
  if (correctionsMissing) {
    b.writeln(
      '- known_corrections.yaml was not found: no corrections yet (the '
      'first run); every discrepancy below is undescribed until it is '
      'described there',
    );
  }
  b
    ..writeln()
    ..writeln(
      u.isEmpty && r.stageProblems.isNotEmpty
          ? '**The core\'s projections cannot be trusted (exit 2)** — see '
                '"Core projections" below; run recompute (or fix the fold) '
                'and compare again.'
          : u.isEmpty
          ? '**No undescribed discrepancy.** Every discrepancy is described in '
                'known_corrections.yaml; the file still needs the owner\'s '
                'approval (core spec §7.6).'
          : '**${u.length} undescribed discrepanc${u.length == 1 ? 'y' : 'ies'}'
                ' (exit 2).** Describe each in known_corrections.yaml (what, '
                'why, who approved, category) or fix its cause, then run again.',
    )
    ..writeln();

  final coverage = [
    for (final i in r.items)
      if (i.verdict == Verdict.coverage) i,
  ];
  final unrec = [
    for (final i in r.items)
      if (i.verdict == Verdict.unreconciled) i,
  ];
  b
    ..writeln('## Core projections')
    ..writeln();
  if (r.stageProblems.isEmpty) {
    b.writeln(
      'Every started stage is folded without error by the running core '
      'version, up to its last admitted event.',
    );
  } else {
    for (final l in r.stageProblems) {
      b.writeln('- $l');
    }
  }
  b.writeln();
  b
    ..writeln('## Coverage of the protocols')
    ..writeln();
  for (final k in ProtocolKind.values) {
    b.writeln(
      '- ${k.fileName}: ${r.protocolRows[k]} agreed row(s) in expected',
    );
  }
  b
    ..writeln(
      '- Entries and match slots without a protocol row: '
      '${coverage.where((i) => i.id.endsWith('/row')).length}; protocol rows '
      'that match nothing imported: '
      '${coverage.where((i) => i.id.endsWith('/unmatched')).length}',
    )
    ..writeln(
      r.unreconciledFound
          ? '- unreconciled.csv: ${unrec.length} row(s)'
                '${unrec.isEmpty ? '' : ' — expected lacks them; each is an undescribed discrepancy until the copies agree'}'
          : '- unreconciled.csv: not found next to the expected protocols; '
                'coverage is only what the rows above show',
    )
    ..writeln();

  void table(List<CompareItem> rows, {required bool described}) {
    b
      ..writeln(
        '| item | core | Firestore | protocol | verdict | '
        '${described ? 'correction (category)' : 'why undescribed'} |',
      )
      ..writeln('|---|---|---|---|---|---|');
    for (final i in rows) {
      final c = r.describedBy(i);
      b.writeln(
        '| `${_cell(i.id)}` | ${_cell(i.core)} | ${_cell(i.firestore)} | '
        '${_cell(i.protocol)} | ${i.verdict.code} | '
        '${described ? '`${c!.id}` (${c.category.wire})' : _cell(r.undescribedReason(i))} |',
      );
    }
    b.writeln();
  }

  b
    ..writeln('## Undescribed discrepancies')
    ..writeln();
  if (u.isEmpty) {
    b
      ..writeln('None.')
      ..writeln();
  } else {
    table(u, described: false);
  }
  final described = [
    for (final i in d)
      if (r.describedBy(i) != null) i,
  ];
  b
    ..writeln('## Described discrepancies (known_corrections.yaml)')
    ..writeln();
  if (described.isEmpty) {
    b
      ..writeln('None.')
      ..writeln();
  } else {
    table(described, described: true);
  }
  final unused = r.unusedCorrectionItems;
  if (unused.isNotEmpty) {
    b
      ..writeln('## Correction items that match no discrepancy')
      ..writeln()
      ..writeln(
        'These items of known_corrections.yaml agree now or do not exist '
        '(a typo?). They describe nothing; remove or fix them.',
      )
      ..writeln();
    for (final (c, i) in unused) {
      b.writeln('- `${_cell(i.id)}` in `${c.id}`');
    }
    b.writeln();
  }
  b
    ..writeln('## Verdicts (core spec §7.6)')
    ..writeln()
    ..writeln('| verdict | meaning |')
    ..writeln('|---|---|');
  for (final v in Verdict.values) {
    b.writeln('| ${v.code} | ${v.meaning} |');
  }
  b
    ..writeln()
    ..writeln(
      'Values: `-` = the source has the item without a value (not printed, '
      'not played, a bye); `(none)` = the source has no such item. Athletes '
      'are named by target and position (`12A`), else by document id.',
    );
  return b.toString();
}

// ---------------------------------------------------------------------------
// Command

/// `atyrau compare`.
Future<int> compareCommand(
  CommandArgs args,
  StringSink out,
  StringSink err,
) async {
  final a = args as CompareArgs;
  final ex = readExport(a.exportDir);
  final plan = planImport(ex);
  final protocols = readProtocolDir(a.expectedDir);
  final unrecFile = File('${a.expectedDir}/unreconciled.csv');
  // Without it, rows the copies disagree on would look like lost pages
  // (coverage) that a correction could describe (final review, probe 5).
  if (!unrecFile.existsSync()) {
    err.writeln(
      'atyrau compare: unreconciled.csv not found: ${unrecFile.path} — '
      'every expected folder is written by atyrau reconcile together with '
      'it; reconcile the two copies again (--out ${a.expectedDir})',
    );
    return ExitCodes.error;
  }
  final unreconciled = parseUnreconciled(unrecFile.readAsStringSync());
  final correctionsFile = a.corrections == null ? null : File(a.corrections!);
  final correctionsMissing =
      correctionsFile != null && !correctionsFile.existsSync();
  if (correctionsMissing) {
    out.writeln(
      'compare: corrections file not found: ${a.corrections} — no '
      'corrections yet (the first run): every discrepancy is undescribed',
    );
  }
  final corrections = correctionsFile == null || correctionsMissing
      ? KnownCorrections.empty
      : KnownCorrections.parse(correctionsFile.readAsStringSync());
  final st = StructureIds(ImportIds(a.slug));
  final c = await openDb(a.dbUrl);
  final CoreData core;
  try {
    await c.execute('set role nysana_worker');
    await c.execute('set default_transaction_read_only = on');
    final t = await c.execute(
      Sql.named('select 1 from public.tournament where id = @t::uuid'),
      parameters: {'t': st.tournament},
    );
    if (t.isEmpty) {
      err.writeln(
        'atyrau compare: tournament ${a.slug} is not in the database; run '
        'import (and recompute) first',
      );
      return ExitCodes.error;
    }
    core = await readCore(c, plan, st);
  } finally {
    await c.close();
  }
  final result = compareSources(
    plan: plan,
    st: st,
    core: core,
    protocols: protocols,
    unreconciled: unreconciled,
    corrections: corrections,
  );
  File(a.report).writeAsStringSync(
    renderCompareReport(
      result,
      slug: a.slug,
      correctionsMissing: correctionsMissing,
    ),
  );
  final d = result.discrepancies.length;
  final u = result.undescribed.length;
  out.writeln(
    'compare: ${result.items.length} item(s), $d discrepanc'
    '${d == 1 ? 'y' : 'ies'}, $u undescribed'
    '${result.stageProblems.isEmpty ? '' : ', ${result.stageProblems.length} core projection problem(s)'}'
    '; report ${a.report}',
  );
  return result.exitCode;
}
