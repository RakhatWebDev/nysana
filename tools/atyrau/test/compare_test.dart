import 'dart:io';

import 'package:atyrau/src/cli.dart' show ExitCodes;
import 'package:atyrau/src/compare.dart';
import 'package:atyrau/src/corrections.dart';
import 'package:atyrau/src/firestore/model.dart';
import 'package:atyrau/src/firestore/reader.dart';
import 'package:atyrau/src/import/events.dart' show compareOld;
import 'package:atyrau/src/import/session.dart';
import 'package:atyrau/src/import/structure.dart';
import 'package:atyrau/src/protocols.dart';
import 'package:atyrau/src/synth.dart';
import 'package:test/test.dart';

/// A core that agrees with Firestore everywhere the old app is right: the
/// old order as ranks, the sum of the ends as totals (the core never reads
/// the stored total), the old matches as they are, final places 1–4 from the
/// finished final and third-place match. No database.
CoreData coreLikeFirestore(ImportPlan plan, StructureIds st) {
  final ex = plan.export;
  final standings = <String, Map<String, ({int? rank, int? total})>>{};
  final matches = <String, List<CoreMatch>>{};
  final places = <String, Map<String, int>>{};
  for (final p in plan.programs) {
    final d = p.discipline;
    final c = p.category;
    // The old bracket as it was (bracket_config size, format_param decided).
    final size =
        ex.bracketConfigs['${presetKey(d)}_${c.wire.toLowerCase()}']!.size;
    final labels = ['1_16', '1_8', '1_4', '1_2', 'final'];
    final last = size.bitLength - 1; // 32 -> 5 rounds, 16 -> 4
    final rounds = {
      for (var r = 1; r <= last; r++) labels[labels.length - 1 - last + r]: r,
    };
    final order = [...p.athleteIds]
      ..sort((a, b) => compareOld(plan.athletes[a]!, plan.athletes[b]!, d));
    standings[st.qualificationStage(d, c)] = {
      for (var i = 0; i < order.length; i++)
        st.entry(d, order[i]): (
          rank: i + 1,
          total: endsOf(
            plan.athletes[order[i]]!,
            d,
          ).values.fold<int>(0, (a, b) => a + b),
        ),
    };
    String? e(String? id) => id == null ? null : st.entry(d, id);
    final list = <CoreMatch>[];
    final placed = <String, int>{};
    final unplayed = <String>[];
    for (final entry in ex.matches.entries) {
      final id = parseMatchId(entry.key);
      if (id == null || id.discipline != d || id.category != c) continue;
      final m = entry.value;
      final third = id.stage == MatchStage.third;
      List<int?> side(int k) => [
        for (var r = 1; r <= 3; r++)
          k == 1 ? m.roundScores[r]?.athlete1 : m.roundScores[r]?.athlete2,
      ];
      list.add(
        CoreMatch(
          kind: third ? 'third' : 'main',
          round: third ? last : rounds[id.stage.wire]!,
          position: id.number,
          entry1: e(m.athlete1Id),
          entry2: e(m.athlete2Id),
          rounds1: side(1),
          rounds2: side(2),
          total1: m.score1,
          total2: m.score2,
          winner: e(m.winnerId),
          shootoff1: m.shootOff1,
          shootoff2: m.shootOff2,
        ),
      );
      final end = id.stage == MatchStage.finalStage || third;
      if (end && m.status == MatchStatus.finished && m.winnerId != null) {
        final base = third ? 3 : 1;
        final loser = m.winnerId == m.athlete1Id ? m.athlete2Id : m.athlete1Id;
        placed[e(m.winnerId)!] = base;
        if (loser != null) placed[e(loser)!] = base + 1;
      }
      if (id.stage == MatchStage.finalStage && m.winnerId == null) {
        unplayed.addAll([?e(m.athlete1Id), ?e(m.athlete2Id)]);
      }
    }
    // 5c, as the core folds a void final: both finalists 2nd, the
    // third-place match 4th and 5th.
    if (unplayed.length == 2) {
      for (final f in unplayed) {
        placed[f] = 2;
      }
      for (final k in placed.keys.toList()) {
        if (placed[k] == 3 || placed[k] == 4) placed[k] = placed[k]! + 1;
      }
    }
    matches[st.bracketStage(d, c)] = list;
    places[st.competition(d, c)] = placed;
  }
  return CoreData(standings: standings, matches: matches, places: places);
}

void main() {
  late SynthBundle bundle;
  late Directory dir;
  late ImportPlan plan;
  late StructureIds st;
  late ProtocolSet expected;
  late KnownCorrections corrections;
  late CoreData core;

  setUpAll(() {
    dir = Directory.systemTemp.createTempSync('atyrau_compare_');
    bundle = synth(1)..writeTo(dir.path);
    plan = planImport(readExport('${dir.path}/export'));
    st = StructureIds(ImportIds('compare-unit'));
    final r = reconcile(
      readProtocolDir('${dir.path}/protocols/copy_a'),
      readProtocolDir('${dir.path}/protocols/copy_b_checked'),
    );
    expect(r.discrepancies, isEmpty);
    expected = {
      for (final k in ProtocolKind.values)
        k: ProtocolFile(k, k.fileName, r.matched[k]!),
    };
    corrections = KnownCorrections.parse(
      File('${dir.path}/known_corrections.yaml').readAsStringSync(),
    );
    core = coreLikeFirestore(plan, st);
  });
  tearDownAll(() => dir.deleteSync(recursive: true));

  Map<String, Object?> caseOf(String name) => [
    for (final c in bundle.manifest['cases']! as List<Object?>)
      if ((c! as Map<String, Object?>)['case'] == name)
        c as Map<String, Object?>,
  ].single;

  CompareResult run({
    ProtocolSet? protocols,
    List<UnreconciledRow> unreconciled = const [],
    KnownCorrections? with_,
  }) => compareSources(
    plan: plan,
    st: st,
    core: core,
    protocols: protocols ?? expected,
    unreconciled: unreconciled,
    corrections: with_ ?? corrections,
  );

  test('core projection problems make compare exit 2 even with every '
      'discrepancy described; the report lists them', () {
    const line =
        '`Puta/Mens bracket`: the core fold failed '
        '(proj_stage_status.error is set)';
    final r = compareSources(
      plan: plan,
      st: st,
      core: CoreData(
        standings: core.standings,
        matches: core.matches,
        places: core.places,
        stageProblems: const [line],
      ),
      protocols: expected,
      unreconciled: const [],
      corrections: corrections,
    );
    expect(r.undescribed, isEmpty);
    expect(r.exitCode, ExitCodes.unresolved);
    final report = renderCompareReport(r, slug: 'compare-unit');
    expect(report, contains('## Core projections'));
    expect(report, contains('- $line'));
    expect(report, contains('cannot be trusted (exit 2)'));
    expect(run().exitCode, ExitCodes.ok);
  });

  group('the §7.6 table', () {
    test('every combination', () {
      expect(classify('1', '1', '1'), Verdict.agree);
      expect(classify('2', '1', '1'), Verdict.coreBug);
      expect(classify('1', '1', '2'), Verdict.protocolEdit);
      expect(classify('1', '2', '1'), Verdict.firestoreError);
      expect(classify('1', '2', '3'), Verdict.manual);
      expect(classify('-', '-', '-'), Verdict.agree);
      // No protocol row: only core against Firestore.
      expect(classify('1', '1', null), Verdict.agree);
      expect(classify('1', '2', null), Verdict.manual);
      // The core has no such item (e.g. a bracket never started).
      expect(classify(null, '1', '1'), Verdict.coreBug);
    });
  });

  group('three sources', () {
    test('the planted transcription error is "protocol edit or transcription '
        'error"; the synthetic corrections describe every discrepancy', () {
      final r = run();
      final te = caseOf('protocol_transcription_error');
      final key = te['key']! as Map<String, Object?>;
      final base = 'bracket/Puta/Womens/1_8/${key['match']}/slot${key['slot']}';
      final byId = {for (final i in r.discrepancies) i.id: i};
      final round = byId['$base/${te['column']}']!;
      expect(round.verdict, Verdict.protocolEdit);
      expect(round.core, te['firestore']);
      expect(round.firestore, te['firestore']);
      expect(round.protocol, te['protocol']);
      expect(byId['$base/total']!.verdict, Verdict.protocolEdit);

      final m40 = caseOf('qualification_total_mismatch');
      final total = r.discrepancies.singleWhere(
        (i) => i.id.startsWith('qualification/Jamby/Mens/'),
      );
      expect(total.verdict, Verdict.firestoreError);
      expect(total.firestore, '${m40['stored']}');
      expect(total.core, '${m40['ends_sum']}');

      expect(r.undescribed, isEmpty);
      expect(r.exitCode, ExitCodes.ok);
      // This core orders like the old app: the countback items agree here.
      expect(
        {for (final (c, _) in r.unusedCorrectionItems) c.id},
        {'countback-below-the-cut'},
      );
    });

    test('the smaller bracket (16, decided format_param) agrees in all '
        'three sources, from its first stage 1_8', () {
      final r = run();
      final ids = {for (final i in r.items) i.id: i};
      final size = ids['bracket/Jamby/Womens/size']!;
      expect([size.core, size.firestore, size.protocol], ['16', '16', '16']);
      expect(ids['bracket/Puta/Mens/size']!.core, '32');
      final first = ids['bracket/Jamby/Womens/1_8/1/slot1/athlete']!;
      expect(first.agrees, isTrue);
      expect(first.core, isNot(noValue));
      expect(
        ids.keys.where((k) => k.startsWith('bracket/Jamby/Womens/1_16/')),
        isEmpty,
      );
    });

    test('the unplayed final (5c) agrees with no correction: 1st empty, '
        'both finalists 2nd, the bronze match 4th and 5th', () {
      final r = run();
      final ids = {for (final i in r.items) i.id: i};
      const jw = 'bracket/Jamby/Womens';
      for (final (id, place) in [
        ('$jw/final/1/slot1/place', '2'),
        ('$jw/final/1/slot2/place', '2'),
      ]) {
        final i = ids[id]!;
        expect([i.core, i.firestore, i.protocol], [place, place, place]);
      }
      final third = [
        for (final k in [1, 2]) ids['$jw/third/1/slot$k/place']!,
      ];
      for (final i in third) {
        expect(i.agrees, isTrue, reason: i.id);
      }
      expect({for (final i in third) i.protocol}, {'4', '5'});
      expect(corrections.byItem.keys.where((k) => k.startsWith(jw)), isEmpty);
    });

    test('review probe: a described protocol cell changed (8 -> 14) is '
        'undescribed, "described values changed", exit 2', () {
      final te = caseOf('protocol_transcription_error');
      final key = te['key']! as Map<String, Object?>;
      final col = te['column']! as String;
      final b = expected[ProtocolKind.bracket]!;
      final changed = [
        for (final r in b.rows)
          r.values['discipline'] == 'Puta' &&
                  r.values['category'] == 'Womens' &&
                  r.values['stage'] == '1_8' &&
                  r.values['match'] == key['match'] &&
                  r.values['slot'] == key['slot']
              ? ProtocolRow(r.line, {...r.values, col: '14'}, r.key)
              : r,
      ];
      final r = run(
        protocols: {
          ...expected,
          ProtocolKind.bracket: ProtocolFile(
            ProtocolKind.bracket,
            b.source,
            changed,
          ),
        },
      );
      expect(r.exitCode, ExitCodes.unresolved);
      final id =
          'bracket/Puta/Womens/1_8/${key['match']}/slot${key['slot']}/$col';
      final u = r.undescribed.singleWhere((i) => i.id == id);
      expect(u.protocol, '14');
      expect(r.undescribedReason(u), contains('described values changed'));
      final report = renderCompareReport(r, slug: 'compare-unit');
      expect(report, contains('described values changed'));
    });

    test('a core value changed under a described item is undescribed', () {
      final m40 = caseOf('qualification_total_mismatch');
      final item = corrections.corrections
          .singleWhere((c) => c.id == 'jamby-mens-stored-total')
          .items
          .single;
      // The core total of that entry one higher than approved.
      final tp = item.id.split('/')[3];
      final athlete = plan.targets.entries
          .singleWhere(
            (e) =>
                e.key.$1 == Discipline.jamby &&
                '${e.value.$1}${e.value.$2}' == tp,
          )
          .key
          .$2;
      final entry = st.entry(Discipline.jamby, athlete);
      final stage = st.qualificationStage(Discipline.jamby, Category.mens);
      final changedCore = CoreData(
        standings: {
          ...core.standings,
          stage: {
            ...core.standings[stage]!,
            entry: (
              rank: core.standings[stage]![entry]!.rank,
              total: (m40['ends_sum']! as int) + 1,
            ),
          },
        },
        matches: core.matches,
        places: core.places,
      );
      final r = compareSources(
        plan: plan,
        st: st,
        core: changedCore,
        protocols: expected,
        unreconciled: const [],
        corrections: corrections,
      );
      expect(r.exitCode, ExitCodes.unresolved);
      final u = r.undescribed.singleWhere((i) => i.id == item.id);
      expect(r.undescribedReason(u), contains('described values changed'));
    });

    test('a hand-built bye agrees in all three sources: the pair, "-" '
        'scores and the winner', () {
      final ex = plan.export;
      final old = ex.matches['puta_mens_1_16_1']!;
      final bye = MatchDoc(
        matchId: old.matchId,
        discipline: old.discipline,
        category: old.category,
        stage: old.stage,
        status: MatchStatus.finished,
        athlete1Id: old.athlete1Id,
        athlete1Name: old.athlete1Name,
        athlete1Data: old.athlete1Data,
        winnerId: old.athlete1Id,
        createdAt: old.createdAt,
      );
      final byeEx = FirestoreExport(
        manifest: ex.manifest,
        athletes: ex.athletes,
        athleteSeries: ex.athleteSeries,
        matches: {...ex.matches, 'puta_mens_1_16_1': bye},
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
      final byePlan = planImport(byeEx);
      final b = expected[ProtocolKind.bracket]!;
      bool m1(ProtocolRow r) =>
          r.values['discipline'] == 'Puta' &&
          r.values['category'] == 'Mens' &&
          r.values['stage'] == '1_16' &&
          r.values['match'] == '1';
      final rows = [
        for (final r in b.rows)
          if (!m1(r))
            r
          else
            ProtocolRow(r.line, {
              ...r.values,
              if (r.values['slot'] == '2') ...{
                'target': byeTarget,
                'position': noValue,
              },
              'round_1': noValue,
              'round_2': noValue,
              'round_3': noValue,
              'shootoff': noValue,
              'total': noValue,
              'winner': r.values['slot'] == '1' ? '1' : '0',
            }, r.key),
      ];
      final r = compareSources(
        plan: byePlan,
        st: st,
        core: coreLikeFirestore(byePlan, st),
        protocols: {
          ...expected,
          ProtocolKind.bracket: ProtocolFile(
            ProtocolKind.bracket,
            b.source,
            rows,
          ),
        },
        unreconciled: const [],
        corrections: corrections,
      );
      final ids = {for (final i in r.items) i.id: i};
      const base = 'bracket/Puta/Mens/1_16/1';
      final athlete = ids['$base/slot2/athlete']!;
      expect(
        [athlete.core, athlete.firestore, athlete.protocol],
        ['bye', 'bye', 'bye'],
      );
      for (final k in ['athlete', 'round_1', 'total', 'shootoff', 'winner']) {
        for (final slot in [1, 2]) {
          expect(ids['$base/slot$slot/$k']!.agrees, isTrue, reason: '$slot $k');
        }
      }
      expect(ids['$base/slot1/winner']!.core, '1');
      expect(ids['$base/slot2/total']!.core, noValue);
    });

    test('a correction removed: its items are undescribed, exit 2, one '
        'report line each', () {
      final kept = [
        for (final c in corrections.corrections)
          if (c.id != 'puta-womens-1-8-transcription') c,
      ];
      final r = run(with_: KnownCorrections(kept));
      expect(r.exitCode, ExitCodes.unresolved);
      expect(r.undescribed, hasLength(2));
      final report = renderCompareReport(r, slug: 'compare-unit');
      expect(report, contains('**2 undescribed discrepancies (exit 2).**'));
      final te = caseOf('protocol_transcription_error');
      final key = te['key']! as Map<String, Object?>;
      expect(
        report,
        contains(
          '| `bracket/Puta/Womens/1_8/${key['match']}/slot${key['slot']}/'
          '${te['column']}` | ${te['firestore']} | ${te['firestore']} | '
          '${te['protocol']} | protocol_edit |',
        ),
      );
      for (final a in plan.export.athletes.values) {
        expect(report, isNot(contains(a.fullName)));
      }
    });

    test('coverage: a missing row and an unmatched row are discrepancies', () {
      final q = expected[ProtocolKind.qualification]!;
      final dropped = q.rows.first;
      final extra = ProtocolRow(999, {
        ...q.rows.first.values,
        'target': '99',
        'position': 'H',
      }, 'extra');
      final r = run(
        protocols: {
          ...expected,
          ProtocolKind.qualification: ProtocolFile(
            ProtocolKind.qualification,
            q.source,
            [...q.rows.skip(1), extra],
          ),
        },
      );
      final v = dropped.values;
      final base =
          'qualification/${v['discipline']}/${v['category']}/'
          '${v['target']}${v['position']}';
      final undescribed = {for (final i in r.undescribed) i.id: i.verdict};
      expect(undescribed, {
        '$base/row': Verdict.coverage,
        'qualification/${v['discipline']}/${v['category']}/99H/unmatched':
            Verdict.coverage,
      });
      // Without the row: core against Firestore only (they agree here).
      final place = r.items.singleWhere((i) => i.id == '$base/place');
      expect(place.protocol, isNull);
      expect(place.agrees, isTrue);
    });

    test('unreconciled rows are undescribed, even when a correction names '
        'them', () {
      const row = (file: 'protocol_qualification.csv', key: 'Puta/Womens/19/C');
      final named = KnownCorrections([
        ...corrections.corrections,
        const KnownCorrection(
          id: 'try-to-hide',
          category: CorrectionCategory.protocolEdit,
          what: 'x',
          why: 'x',
          approvedBy: 'x',
          items: [
            PinnedItem(
              'unreconciled/protocol_qualification.csv/Puta/Womens/19/C',
              core: '(none)',
              firestore: '(none)',
              protocol: 'copies disagree',
            ),
          ],
        ),
      ]);
      final r = run(unreconciled: [row], with_: named);
      expect(r.exitCode, ExitCodes.unresolved);
      expect(
        [for (final i in r.undescribed) i.verdict],
        [Verdict.unreconciled],
      );
      final report = renderCompareReport(r, slug: 'compare-unit');
      expect(report, contains('unreconciled.csv: 1 row(s)'));
    });

    test('unreconciled.csv as reconcile writes it', () {
      expect(parseUnreconciled('file,key,line_a,line_b,columns\n'), isEmpty);
      expect(
        parseUnreconciled(
          'file,key,line_a,line_b,columns\n'
          'protocol_qualification.csv,Puta/Womens/19/C,12,40,end_2;end_5\n',
        ),
        [(file: 'protocol_qualification.csv', key: 'Puta/Womens/19/C')],
      );
      expect(() => parseUnreconciled('a,b\n'), throwsA(isA<FormatException>()));
    });
  });

  group('known_corrections.yaml', () {
    const good = '''
corrections:
  - id: c-1
    category: legacy_rule
    what: w
    why: y
    approved_by: owner
    items:
      - {id: a/b, core: '2', firestore: '3', protocol: '3'}
''';
    test('data_error describes firestore_error and manual', () {
      for (final values in [
        "core: '2', firestore: '3', protocol: '2'",
        "core: '1', firestore: '2', protocol: '3'",
      ]) {
        final text = good
            .replaceAll('legacy_rule', 'data_error')
            .replaceAll("core: '2', firestore: '3', protocol: '3'", values);
        expect(
          KnownCorrections.parse(text).corrections.single.category.wire,
          'data_error',
        );
      }
    });

    test('pinned values in compare_report are masked unless they look like '
        'values compare prints', () {
      final item = run().discrepancies.first;
      String yaml(String protocol) =>
          '''
corrections:
  - id: c-1
    category: legacy_rule
    what: w
    why: y
    approved_by: owner
    items:
      - {id: ${item.id}, core: '17C', firestore: '(none)', protocol: '$protocol'}
''';
      for (final (protocol, shownAs) in [
        ('Synth Pseudonym Seven', null),
        ('bye', 'protocol bye'),
        ('-', 'protocol -'),
        ('12', 'protocol 12'),
      ]) {
        final r = run(with_: KnownCorrections.parse(yaml(protocol)));
        final report = renderCompareReport(r, slug: 'compare-unit');
        expect(report, contains('described values changed: `c-1` approved '));
        expect(report, contains('core 17C, Firestore (none), '));
        if (shownAs == null) {
          expect(report, isNot(contains(protocol)));
          expect(report, contains('protocol value #'));
        } else {
          expect(report, contains(shownAs));
        }
      }
    });

    test('the synthetic file round-trips', () {
      final text = File(
        '${dir.path}/known_corrections.yaml',
      ).readAsStringSync();
      final parsed = KnownCorrections.parse(text);
      expect(correctionsYaml(parsed.corrections), text);
      expect(KnownCorrections.parse(good).byItem['a/b']!.$1.id, 'c-1');
      expect(KnownCorrections.parse(good).byItem['a/b']!.$2.core, '2');
      expect(KnownCorrections.parse('').corrections, isEmpty);
    });

    for (final (name, text, needle) in [
      ('unknown top key', 'other: 1', 'unknown key "other"'),
      ('missing why', good.replaceAll('    why: y\n', ''), '"why" is required'),
      (
        'empty approval',
        good.replaceAll('approved_by: owner', 'approved_by: " "'),
        '"approved_by" is required',
      ),
      (
        'unknown category',
        good.replaceAll('legacy_rule', 'because'),
        'category "because" is not one of',
      ),
      (
        'no items',
        good.replaceAll(
          "\n      - {id: a/b, core: '2', firestore: '3', protocol: '3'}",
          ' []',
        ),
        'items must be',
      ),
      (
        'unknown field',
        good.replaceAll('items:', 'note: x\n    items:'),
        'unknown key "note"',
      ),
      (
        'an item twice',
        '$good  - id: c-2\n    category: legacy_rule\n    what: w\n'
            '    why: y\n    approved_by: o\n    items:\n'
            "      - {id: a/b, core: '2', firestore: '3', protocol: '3'}\n",
        'already described by "c-1"',
      ),
      (
        'an id twice',
        '$good  - id: c-1\n    category: legacy_rule\n    what: w\n'
            '    why: y\n    approved_by: o\n    items:\n'
            "      - {id: c/d, core: '2', firestore: '3', protocol: '3'}\n",
        'used twice',
      ),
      ('a bad id', good.replaceAll('id: c-1', 'id: C 1'), 'id must match'),
      (
        'category does not fit the verdict (data_error on core_bug)',
        good.replaceAll('legacy_rule', 'data_error'),
        'category data_error does not fit verdict core_bug',
      ),
      (
        'an item without pinned values',
        good.replaceAll(
          "- {id: a/b, core: '2', firestore: '3', protocol: '3'}",
          '- a/b',
        ),
        'every item is a map',
      ),
      (
        'unreconciled rows cannot be described',
        good.replaceAll(
          "{id: a/b, core: '2', firestore: '3', protocol: '3'}",
          "{id: unreconciled/f/k, core: '(none)', firestore: '(none)', "
              "protocol: copies disagree}",
        ),
        'does not fit verdict unreconciled',
      ),
    ]) {
      test('rejects: $name', () {
        expect(
          () => KnownCorrections.parse(text),
          throwsA(
            isA<CorrectionsFormatException>().having(
              (e) => '$e',
              'message',
              contains(needle),
            ),
          ),
        );
      });
    }
  });
}
