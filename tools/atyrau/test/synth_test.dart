import 'dart:convert';
import 'dart:io';

import 'package:atyrau/src/cli.dart';
import 'package:atyrau/src/commands.dart';
import 'package:atyrau/src/corrections.dart';
import 'package:atyrau/src/firestore/model.dart';
import 'package:atyrau/src/firestore/reader.dart';
import 'package:atyrau/src/protocols.dart';
import 'package:atyrau/src/synth.dart';
import 'package:test/test.dart';

Directory tempDir() {
  final d = Directory.systemTemp.createTempSync('atyrau_synth_');
  addTearDown(() => d.deleteSync(recursive: true));
  return d;
}

/// All files under [dir] as relative path -> bytes.
Map<String, List<int>> snapshot(Directory dir) => {
  for (final e in dir.listSync(recursive: true).whereType<File>())
    e.path.substring(dir.path.length + 1): e.readAsBytesSync(),
};

List<Map<String, Object?>> casesOf(SynthBundle b, String name) => [
  for (final c in b.manifest['cases']! as List<Object?>)
    if ((c! as Map<String, Object?>)['case'] == name) c as Map<String, Object?>,
];

Map<String, Object?> caseOf(SynthBundle b, String name) {
  final all = casesOf(b, name);
  expect(all, hasLength(1), reason: 'case $name');
  return all.single;
}

void main() {
  group('js-compatible JSON', () {
    test('integer-like keys come first, ascending, like JSON.stringify', () {
      expect(
        jsStringify({
          'b': 1,
          '10': 2,
          '2': {'x': <Object?>[], 'a': <String, Object?>{}},
          'a': null,
        }),
        '{\n'
        '  "2": {\n'
        '    "x": [],\n'
        '    "a": {}\n'
        '  },\n'
        '  "10": 2,\n'
        '  "b": 1,\n'
        '  "a": null\n'
        '}',
      );
    });

    test('a key with a leading zero is not an index', () {
      expect(jsStringify({'b': 1, '01': 2}), '{\n  "b": 1,\n  "01": 2\n}');
    });
  });

  group('determinism', () {
    test('the same seed writes byte-identical files', () {
      final a = tempDir();
      final b = tempDir();
      synth(7).writeTo(a.path);
      synth(7).writeTo(b.path);
      final sa = snapshot(a);
      final sb = snapshot(b);
      expect(sa.keys.toSet(), sb.keys.toSet());
      for (final k in sa.keys) {
        expect(sa[k], sb[k], reason: k);
      }
      expect(
        sa.keys.toSet(),
        containsAll([
          'export/manifest.json',
          'export/athletes.json',
          'export/archives__results.json',
          'protocols/copy_a/protocol_qualification.csv',
          'protocols/copy_b/protocol_bracket.csv',
          'protocols/copy_b_checked/protocol_qualification.csv',
          'precheck_decisions.yaml',
          'known_corrections.yaml',
          'synth_manifest.json',
        ]),
      );
    });

    test('every seed builds and reads (planted cases hold)', () {
      for (var seed = 0; seed < 12; seed++) {
        final dir = tempDir();
        final b = synth(seed)..writeTo(dir.path);
        final ex = readExport('${dir.path}/export');
        expect(ex.issues, hasLength(1), reason: 'seed $seed');
        final boundary = caseOf(b, 'boundary_shootoff');
        expect(boundary['ranks'], [32, 33], reason: 'seed $seed');
        expect(
          casesOf(b, 'tie_within_top_n').where((t) => t['planted'] == true),
          hasLength(1),
          reason: 'seed $seed',
        );
      }
    });

    test('atyrau synth --seed N --out DIR writes the bundle', () async {
      final dir = tempDir();
      final out = StringBuffer();
      final code = await runCli(
        ['synth', '--seed', '4', '--out', dir.path],
        out: out,
        err: StringBuffer(),
        handlers: commandHandlers,
      );
      expect(code, ExitCodes.ok);
      expect(
        File('${dir.path}/export/manifest.json').readAsStringSync(),
        synth(4).exportFiles['manifest.json'],
      );
      expect('$out', contains('seed 4'));
    });

    test('a different seed gives a different export', () {
      expect(
        synth(7).exportFiles['athletes.json'],
        isNot(synth(8).exportFiles['athletes.json']),
      );
    });
  });

  group('the export reads like a genuine one', () {
    late FirestoreExport ex;
    late SynthBundle bundle;

    setUpAll(() {
      bundle = synth(1);
      final dir = Directory.systemTemp.createTempSync('atyrau_synth_');
      bundle.writeTo(dir.path);
      ex = readExport('${dir.path}/export');
      dir.deleteSync(recursive: true);
    });

    test('the manifest has the backup_firestore.mjs --full shape', () {
      final m =
          jsonDecode(bundle.exportFiles['manifest.json']!)
              as Map<String, Object?>;
      expect(m.keys.toList(), [
        'project',
        'created_at',
        'mode',
        'collections',
        'subcollections',
        'files',
      ]);
      expect((m['collections']! as Map).keys.toList(), [
        'athletes',
        'matches',
        'judges',
        'bracket_config',
        'protests',
        'settings',
        'broadcast',
        'judge_feedback',
        'archives',
      ]);
      final subs = m['subcollections']! as Map<String, Object?>;
      expect(subs.keys.toList(), ['archives/*/results', 'athletes/*/results']);
      expect((subs['archives/*/results']! as Map).keys.toList(), [
        'documents',
        'parents_scanned',
        'parents_with_documents',
        'errors',
        'error_kinds',
      ]);
      expect(ex.manifest.mode, 'read-only full export');
    });

    test('no issue but the planted one; warnings are the expected info', () {
      final planted = caseOf(bundle, 'unknown_value_current_athlete');
      expect(ex.issues, hasLength(1));
      expect(ex.issues.single.path, planted['path']);
      expect(ex.issues.single.field, planted['field']);
      expect(ex.issues.single.rawValue, planted['value']);
      final notInfo = [
        for (final w in ex.warnings)
          if (w.level != WarningLevel.info) w,
      ];
      // The archive's unknown value is reported by the reader as a plain
      // warning on the archived document (archives are only listed).
      final archived = caseOf(bundle, 'unknown_value_archive');
      expect(notInfo, hasLength(1));
      expect(notInfo.single.path, archived['path']);
      expect(notInfo.single.message, contains(maskValue('Juniors')));
      expect(notInfo.single.message, isNot(contains('Juniors')));
    });

    test('3 disciplines x 2 categories, a bracket of 32 each', () {
      expect(ex.bracketConfigs.keys.toSet(), {
        'puta_mens',
        'puta_womens',
        'jamby_mens',
        'jamby_womens',
        'qalqan_mens',
        'qalqan_womens',
      });
      for (final c in ex.bracketConfigs.values) {
        expect(c.size, 32);
        expect(c.startStage, MatchStage.r16);
      }
      expect(ex.matches, hasLength(6 * (16 + 8 + 4 + 2 + 1 + 1)));
      for (final prefix in ex.bracketConfigs.keys) {
        final ids = ex.matches.keys.where((k) => k.startsWith('${prefix}_'));
        expect(ids, hasLength(32), reason: prefix);
      }
    });

    test('qualification is one integer per end, no arrows', () {
      final a = ex.athletes.values.firstWhere(
        (a) => a.disciplines.contains(Discipline.puta) && a.totalPuta > 0,
      );
      expect(a.putaRounds.keys.toList(), [1, 2, 3, 4, 5, 6, 7]);
      for (final v in a.putaRounds.values) {
        expect(v, inInclusiveRange(0, 9));
      }
      final j = ex.athletes.values.firstWhere(
        (a) => a.disciplines.contains(Discipline.jamby),
      );
      expect(j.jambyRounds.keys.toList(), [1, 2, 3, 4, 5]);
      expect(j.isFinishedJamby, isTrue);
      expect(caseOf(bundle, 'end_total_input')['disciplines'], [
        'Puta',
        'Jamby',
        'Qalqan',
      ]);
    });

    test('names are pseudonyms; delegations by country', () {
      final names = ex.athletes.values.map((a) => a.fullName).toSet();
      expect(names, hasLength(ex.athletes.length));
      for (final n in names) {
        expect(n, startsWith('Synth '));
      }
      expect(ex.athletes.values.map((a) => a.country).toSet().length, 6);
      for (final j in ex.judges.values) {
        expect(j.id, endsWith('@example.test'));
      }
    });

    test('1/16 pairs follow the old seeding (pairSeeds32)', () {
      final m = ex.matches['puta_mens_1_16_2']!;
      expect(m.athlete1Data!.rank, 17);
      expect(m.athlete2Data!.rank, 16);
      expect(m.matchId, 'puta_mens_1_16_2');
      // Later stages are created by promotion, without generator fields.
      final later = ex.matches['puta_mens_1_8_1']!;
      expect(later.matchId, isNull);
      expect(later.stage, isNull);
      final first = ex.matches['puta_mens_1_16_1']!;
      final second = ex.matches['puta_mens_1_16_2']!;
      expect(later.athlete1Id, first.winnerId);
      expect(later.athlete2Id, second.winnerId);
    });

    test('every finished duel has a consistent winner', () {
      for (final e in ex.matches.entries) {
        final m = e.value;
        if (m.status != MatchStatus.finished) continue;
        expect([m.athlete1Id, m.athlete2Id], contains(m.winnerId));
        if (m.roundScores.isEmpty) continue;
        if (m.score1 != m.score2) {
          expect(
            m.winnerId,
            m.score1 > m.score2 ? m.athlete1Id : m.athlete2Id,
            reason: e.key,
          );
        } else {
          expect(m.shootOff1, isNot(m.shootOff2), reason: e.key);
          expect(
            m.winnerId,
            m.shootOff1! > m.shootOff2! ? m.athlete1Id : m.athlete2Id,
            reason: e.key,
          );
        }
      }
    });

    test('planted: tie within the top N', () {
      final ties = casesOf(bundle, 'tie_within_top_n');
      final planted = ties.where((t) => t['planted'] == true).single;
      expect(planted['discipline'], 'Puta');
      expect(planted['category'], 'Mens');
      final ids = (planted['athletes']! as List).cast<String>();
      expect(ids.length, greaterThanOrEqualTo(2));
      final totals = ids.map((id) => ex.athletes[id]!.totalPuta).toSet();
      expect(totals, hasLength(1));
      for (final r in (planted['ranks']! as List).cast<int>()) {
        expect(r, lessThanOrEqualTo(32));
      }
    });

    test('planted: shoot-off on the qualification boundary', () {
      final c = caseOf(bundle, 'boundary_shootoff');
      expect(c['discipline'], 'Qalqan');
      expect(c['category'], 'Womens');
      final ids = (c['athletes']! as List).cast<String>();
      final athletes = ids.map((id) => ex.athletes[id]!).toList();
      expect(athletes.map((a) => a.totalQalqan).toSet(), hasLength(1));
      final values = athletes.map((a) => a.shootOffScoreQalqan!).toList();
      expect(values.toSet(), hasLength(values.length));
      // The first one (higher priority) is seeded 32nd, the next is out.
      expect(values.first, greaterThan(values[1]));
      final seeded = ex.matches.values
          .where(
            (m) => m.athlete1Data?.rank == 32 || m.athlete2Data?.rank == 32,
          )
          .where((m) => m.stage == MatchStage.r16)
          .map((m) => m.athlete1Data!.rank == 32 ? m.athlete1Id : m.athlete2Id)
          .toSet();
      expect(seeded, contains(ids.first));
      expect(seeded, isNot(contains(ids[1])));
    });

    test('planted: winner without a score, with no audit time', () {
      final c = caseOf(bundle, 'winner_without_score');
      final m = ex.matches[(c['path']! as String).split('/').last]!;
      expect(m.status, MatchStatus.finished);
      expect(m.winnerId, isNotNull);
      expect(m.roundScores, isEmpty);
      expect(m.score1 + m.score2, 0);
      expect(caseOf(bundle, 'time_inferred')['path'], c['path']);
      expect(m.lastEnteredAt, isNull);
      expect(m.openedAt, isNull);
    });

    test('planted: resolved protests without an outcome', () {
      final cs = casesOf(bundle, 'protest_resolved');
      expect(cs, hasLength(2));
      final kinds = <ProtestRecordType?>{};
      for (final c in cs) {
        final p = ex.protests[(c['path']! as String).split('/').last]!;
        expect(p.status, ProtestStatus.resolved);
        expect(p.resolutionNote, isNotNull);
        kinds.add(p.recordType);
      }
      expect(kinds, {ProtestRecordType.match, ProtestRecordType.qualification});
      final match = cs.firstWhere((c) => c['record_type'] == 'match');
      // The duel screens store the lowercase segment of the match id.
      expect(match['stored_category'], 'womens');
    });

    test('planted: a shot outside 0/1 in a final', () {
      final c = caseOf(bundle, 'shot_invalid_value');
      final m = ex.matches[(c['path']! as String).split('/').last]!;
      expect(m.stage, isNull); // promoted, no generator fields
      final arrows = m.arrowsByRound[c['round']]!;
      final shots = c['athlete'] == 1 ? arrows.athlete1 : arrows.athlete2;
      expect(shots.any((s) => s != 0 && s != 1), isTrue);
      final score = c['athlete'] == 1
          ? m.roundScores[c['round']]!.athlete1
          : m.roundScores[c['round']]!.athlete2;
      // Only the value is wrong: the sum still equals the stored round.
      expect(shots.fold<int>(0, (a, b) => a + b), score);
    });

    test('planted: shots sum differs from the stored round total', () {
      final c = caseOf(bundle, 'shots_sum_mismatch');
      final m = ex.matches[(c['path']! as String).split('/').last]!;
      final r = c['round']! as int;
      final shots = c['athlete'] == 1
          ? m.arrowsByRound[r]!.athlete1
          : m.arrowsByRound[r]!.athlete2;
      final score = c['athlete'] == 1
          ? m.roundScores[r]!.athlete1
          : m.roundScores[r]!.athlete2;
      expect(shots.every((s) => s == 0 || s == 1), isTrue);
      expect(shots.fold<int>(0, (a, b) => a + b), isNot(score));
      expect(m.reopenedAt, isNull);
    });

    test('planted: a reopened final with stale arrows', () {
      final c = caseOf(bundle, 'reopened_stale_arrows');
      final m = ex.matches[(c['path']! as String).split('/').last]!;
      expect(m.reopenedAt, isNotNull);
      final r = c['round']! as int;
      expect(m.roundScores[r], isNotNull);
      final a = m.arrowsByRound[r]!;
      final s = m.roundScores[r]!;
      expect(
        a.athlete1.fold<int>(0, (x, y) => x + y) != s.athlete1 ||
            a.athlete2.fold<int>(0, (x, y) => x + y) != s.athlete2,
        isTrue,
      );
    });

    test('planted: a final that did not take place', () {
      final c = caseOf(bundle, 'final_not_played');
      final m = ex.matches[(c['path']! as String).split('/').last]!;
      expect(m.status, MatchStatus.pending);
      expect(m.athlete1Id, isNotNull);
      expect(m.athlete2Id, isNotNull);
      expect(m.winnerId, isNull);
      final third = ex.matches[(c['third']! as String).split('/').last]!;
      expect(third.status, MatchStatus.finished);
    });

    test('planted: a test archive with an unknown value', () {
      final c = caseOf(bundle, 'test_archive');
      final id = (c['path']! as String).split('/').last;
      expect(ex.archives[id]!.tournamentName, isNotNull);
      final results = ex.archiveResults[id]!;
      expect(results, hasLength(c['results']));
      for (final r in results.values) {
        expect((r.raw! as Map)['isTestData'], isTrue);
      }
      final bad = caseOf(bundle, 'unknown_value_archive');
      expect(
        (results[(bad['path']! as String).split('/').last]!.raw!
            as Map)[bad['field']],
        bad['value'],
      );
    });

    test('planted: the denied athletes/*/results subcollection', () {
      final c = caseOf(bundle, 'denied_subcollection');
      final sub = ex.manifest.subcollections['athletes/*/results']!;
      expect(sub.errors, ex.athletes.length);
      expect(sub.errorKinds, ['permission-denied']);
      expect(c['path'], 'athletes/*/results');
      expect(ex.athleteSeries, isEmpty);
      expect(
        ex.warnings.where((w) => w.path == 'athletes__results.json'),
        hasLength(1),
      );
    });

    test('planted: stored qualification total differs from its ends', () {
      final c = caseOf(bundle, 'qualification_total_mismatch');
      final a = ex.athletes[(c['path']! as String).split('/').last]!;
      expect(c['discipline'], 'Jamby');
      final sum = a.jambyRounds.values.fold<int>(0, (x, y) => x + y);
      expect(a.totalJamby, isNot(sum));
      expect(a.totalJamby, c['stored']);
      expect(sum, c['ends_sum']);
    });

    test('planted: an under-filled bracket, seeds 1 and 2 have a bye', () {
      final byes = casesOf(bundle, 'bracket_bye');
      expect(
        [for (final c in byes) c['path']],
        ['matches/jamby_womens_1_16_1', 'matches/jamby_womens_1_16_16'],
      );
      expect([for (final c in byes) c['seed']], [1, 2]);
      final first = ex.matches['jamby_womens_1_16_1']!;
      expect(first.athlete2Id, isNull);
      expect(first.athlete2Name, isNull);
      expect(first.winnerId, first.athlete1Id);
      expect(first.status, MatchStatus.finished);
      expect(first.roundScores, isEmpty);
      final last = ex.matches['jamby_womens_1_16_16']!;
      expect(last.athlete1Id, isNull);
      expect(last.winnerId, last.athlete2Id);
      // The bye winners go on to the next round.
      expect(ex.matches['jamby_womens_1_8_1']!.athlete1Id, first.winnerId);
      expect(ex.matches['jamby_womens_1_8_8']!.athlete2Id, last.winnerId);
      // The protocols print BYE in the empty slot.
      final rows = const LineSplitter()
          .convert(bundle.protocolsA['protocol_bracket.csv']!)
          .where((l) => l.startsWith('Jamby,Womens,1_16,'))
          .toList();
      expect(rows, contains('Jamby,Womens,1_16,1,2,BYE,-,-,-,-,-,-,0,-'));
      expect(rows, contains('Jamby,Womens,1_16,16,1,BYE,-,-,-,-,-,-,0,-'));
    });

    test('printed shoot-offs follow the rule: shoot-off + total', () {
      for (final f in ['protocol_qualification.csv', 'protocol_bracket.csv']) {
        final lines = const LineSplitter().convert(bundle.protocolsA[f]!);
        final header = lines.first.split(',');
        final so = header.indexOf('shootoff');
        final total = header.indexOf('total');
        var n = 0;
        for (final l in lines.skip(1)) {
          final c = l.split(',');
          if (c[so] == '-') continue;
          n++;
          expect(c[so].split('+').last, c[total], reason: l);
        }
        expect(n, greaterThan(0), reason: f);
      }
    });

    test('planted: a target from the legacy targetAssignment only', () {
      final c = caseOf(bundle, 'legacy_target_assignment');
      final a = ex.athletes[(c['path']! as String).split('/').last]!;
      expect(a.targetQalqan, isNull);
      expect(a.targetAssignment, c['target']);
      expect(a.disciplines, contains(Discipline.qalqan));
    });
  });

  group('protocols', () {
    test('two copies: same rows in another order, one planted difference', () {
      final b = synth(3);
      for (final f in ['protocol_qualification.csv', 'protocol_bracket.csv']) {
        final a = const LineSplitter().convert(b.protocolsA[f]!);
        final c = const LineSplitter().convert(b.protocolsB[f]!);
        expect(a.first, c.first, reason: '$f header');
        expect(a.length, c.length, reason: f);
        expect(a.skip(1).toList(), isNot(c.skip(1).toList()), reason: f);
        final onlyA = a.toSet().difference(c.toSet());
        final onlyB = c.toSet().difference(a.toSet());
        if (f == 'protocol_qualification.csv') {
          expect(onlyA, hasLength(1));
          expect(onlyB, hasLength(1));
        } else {
          expect(onlyA, isEmpty);
          expect(onlyB, isEmpty);
        }
      }
      final d = caseOf(b, 'protocol_copy_discrepancy');
      expect(d['file'], 'protocol_qualification.csv');
      expect(d['values_a'], isNot(d['values_b']));
      expect(d['columns'], hasLength(2));
      final t = caseOf(b, 'protocol_transcription_error');
      expect(t['file'], 'protocol_bracket.csv');
    });

    test('copy B after the second look at the PDF agrees with copy A; the '
        'synthetic corrections parse, for every seed', () {
      for (var seed = 0; seed < 6; seed++) {
        final dir = tempDir();
        synth(seed).writeTo(dir.path);
        final r = reconcile(
          readProtocolDir('${dir.path}/protocols/copy_a'),
          readProtocolDir('${dir.path}/protocols/copy_b_checked'),
        );
        expect(r.discrepancies, isEmpty, reason: 'seed $seed');
        final kc = KnownCorrections.parse(
          File('${dir.path}/known_corrections.yaml').readAsStringSync(),
        );
        expect(
          {for (final c in kc.corrections) c.category},
          containsAll([
            CorrectionCategory.dataError,
            CorrectionCategory.protocolEdit,
          ]),
          reason: 'seed $seed',
        );
        expect(
          File('${dir.path}/known_corrections.yaml').readAsStringSync(),
          isNot(contains('Synth ')),
        );
      }
    });

    test('keys only: no names in the protocols', () {
      final b = synth(3);
      final text = b.protocolsA.values.join() + b.protocolsB.values.join();
      expect(text, isNot(contains('Synth')));
      expect(
        const LineSplitter()
            .convert(b.protocolsA['protocol_qualification.csv']!)
            .first,
        'discipline,category,target,position,end_1,end_2,end_3,end_4,end_5,'
        'end_6,end_7,total,shootoff,place',
      );
    });
  });
}
