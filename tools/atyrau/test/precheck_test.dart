import 'dart:convert';
import 'dart:io';

import 'package:atyrau/src/cli.dart';
import 'package:atyrau/src/commands.dart';
import 'package:atyrau/src/firestore/model.dart';
import 'package:atyrau/src/firestore/reader.dart';
import 'package:atyrau/src/precheck.dart';
import 'package:atyrau/src/synth.dart';
import 'package:crypto/crypto.dart';
import 'package:test/test.dart';

Directory tempDir() {
  final d = Directory.systemTemp.createTempSync('atyrau_precheck_');
  addTearDown(() => d.deleteSync(recursive: true));
  return d;
}

List<Map<String, Object?>> cases(SynthBundle b, String name) => [
  for (final c in b.manifest['cases']! as List<Object?>)
    if ((c! as Map<String, Object?>)['case'] == name) c as Map<String, Object?>,
];

Map<String, Object?> caseOf(SynthBundle b, String name) =>
    cases(b, name).single;

String last(Object? path) => (path! as String).split('/').last;

/// Rewrites JSON files of the export in [dir] and fixes their manifest hash.
void edit(String dir, String file, void Function(Map<String, Object?>) f) {
  final data =
      jsonDecode(File('$dir/$file').readAsStringSync()) as Map<String, Object?>;
  f(data);
  final text = jsStringify(data);
  File('$dir/$file').writeAsStringSync(text);
  final manifest =
      jsonDecode(File('$dir/manifest.json').readAsStringSync())
          as Map<String, Object?>;
  (manifest['files']! as Map<String, Object?>)[file] = sha256
      .convert(utf8.encode(text))
      .toString();
  File('$dir/manifest.json').writeAsStringSync(jsStringify(manifest));
}

Future<({int code, String out, String err})> cli(List<String> args) async {
  final out = StringBuffer();
  final err = StringBuffer();
  final code = await runCli(
    args,
    out: out,
    err: err,
    handlers: commandHandlers,
  );
  return (code: code, out: '$out', err: '$err');
}

MatchDoc duel({
  Map<int, DuelRound> rounds = const {
    1: DuelRound(5, 4),
    2: DuelRound(6, 6),
    3: DuelRound(7, 5),
  },
  Map<int, ({List<int> athlete1, List<int> athlete2})> arrows = const {},
  int score1 = 18,
  int score2 = 15,
  String? winner = 'a1',
  int? so1,
  int? so2,
  MatchStatus status = MatchStatus.finished,
  FsTimestamp? reopenedAt,
}) => MatchDoc(
  status: status,
  athlete1Id: 'a1',
  athlete2Id: 'a2',
  roundScores: rounds,
  arrowsByRound: arrows,
  score1: score1,
  score2: score2,
  winnerId: winner,
  shootOff1: so1,
  shootOff2: so2,
  reopenedAt: reopenedAt,
);

List<int> shots(int hits, int n) => [
  for (var i = 0; i < n; i++) i < hits ? 1 : 0,
];

AthleteDoc athlete({
  Map<int, int> puta = const {1: 5, 2: 5, 3: 5, 4: 5, 5: 5, 6: 5, 7: 5},
  int totalPuta = 35,
  Map<int, int> jamby = const {},
  int totalJamby = 0,
  int? shootOffPuta,
  bool? isTestData,
  Category category = Category.mens,
}) => AthleteDoc(
  fullName: 'Synth X',
  country: 'Aurelia',
  category: category,
  disciplines: [Discipline.puta, if (jamby.isNotEmpty) Discipline.jamby],
  targetAssignment: '',
  putaRounds: puta,
  totalPuta: totalPuta,
  jambyRounds: jamby,
  totalJamby: totalJamby,
  shootOffScorePuta: shootOffPuta,
  isTestData: isTestData,
);

Set<String> ids(Iterable<PrecheckItem> items) => {for (final i in items) i.id};

void main() {
  group('on the synthetic export', () {
    late SynthBundle bundle;
    late Directory dir;
    late FirestoreExport ex;
    late List<PrecheckItem> items;

    setUpAll(() {
      bundle = synth(1);
      dir = Directory.systemTemp.createTempSync('atyrau_precheck_');
      bundle.writeTo(dir.path);
      ex = readExport('${dir.path}/export');
      items = precheckItems(ex);
    });
    tearDownAll(() => dir.deleteSync(recursive: true));

    test('finds exactly the planted items that need a decision', () {
      final mismatch = caseOf(bundle, 'qualification_total_mismatch');
      final invalid = caseOf(bundle, 'shot_invalid_value');
      final sum = caseOf(bundle, 'shots_sum_mismatch');
      final unknown = caseOf(bundle, 'unknown_value_current_athlete');
      final decision = items.where((i) => i.level == ItemLevel.decision);
      expect(ids(decision), {
        'format_param/qualification_input/Puta',
        'format_param/qualification_input/Jamby',
        'format_param/qualification_input/Qalqan',
        // The planted bracket_size case (Jamby Womens, 16).
        if (cases(bundle, 'bracket_size').isNotEmpty)
          'format_param/bracket_size/Jamby/Womens',
        '${'shots_value/${invalid['path']}'}'
            '/round_${invalid['round']}/athlete_${invalid['athlete']}',
        'shots_sum/${sum['path']}/round_${sum['round']}/athlete_${sum['athlete']}',
        'total_mismatch/${mismatch['path']}/Jamby',
        issueItemId(ex.issues.single),
      });
      expect(
        issueItemId(ex.issues.single),
        startsWith('unknown_value/${unknown['path']}/disciplines/'),
      );
      final format = decision.firstWhere(
        (i) => i.id == 'format_param/qualification_input/Puta',
      );
      expect(format.suggested, Resolution.formatParam);
      expect(format.message, contains('end total'));
    });

    test('every resolved protest waits for an outcome', () {
      final protests = items.where((i) => i.level == ItemLevel.protest);
      final planted = [
        for (final c
            in (bundle.manifest['cases']! as List<Object?>)
                .cast<Map<String, Object?>>())
          if (c['case'] == 'protest_resolved') last(c['path']),
      ];
      expect({for (final p in protests) p.protestId}, planted.toSet());
      expect(ids(protests), {
        for (final p in planted) 'protest_outcome/protests/$p',
      });
    });

    test('expected findings are info and do not block', () {
      final info = items.where((i) => i.level == ItemLevel.info).toList();
      final byKind = {for (final i in info) i.id: i.kind};
      final noScore = caseOf(bundle, 'winner_without_score');
      final notPlayed = caseOf(bundle, 'final_not_played');
      final stale = caseOf(bundle, 'reopened_stale_arrows');
      final archive = caseOf(bundle, 'test_archive');
      final archived = caseOf(bundle, 'unknown_value_archive');
      expect(
        byKind.keys,
        containsAll([
          'winner_without_score/${noScore['path']}',
          'match_not_played/${notPlayed['path']}',
          'stale_arrows/${stale['path']}/round_${stale['round']}'
              '/athlete_${stale['athlete']}',
          'archive/${archive['path']}',
        ]),
      );
      expect(
        info.where((i) => i.kind == 'warning').map((i) => i.path).toSet(),
        {'athletes__results.json', archived['path']},
      );
      expect(info, hasLength(6));
    });

    test('the report names no one', () {
      final result = evaluate(items, PrecheckDecisions.empty);
      final report = renderReport(
        result,
        ex,
        decisionsSource: 'precheck_decisions.yaml (not found)',
      );
      for (final a in ex.athletes.values) {
        expect(report, isNot(contains(a.fullName)));
      }
      for (final j in ex.judges.keys) {
        expect(report, isNot(contains(j)));
      }
      for (final p in ex.protests.values) {
        expect(report, isNot(contains(p.disputedByAthleteName!)));
        expect(report, isNot(contains(p.resolutionNote!)));
      }
      expect(report, isNot(contains('Synth ')));
      expect(report, isNot(contains('@example.test')));
      for (final i in items) {
        expect(report, contains(i.id));
      }
    });

    test('item ids are stable between runs', () {
      final again = tempDir();
      synth(1).writeTo(again.path);
      final second = precheckItems(readExport('${again.path}/export'));
      expect([for (final i in second) i.id], [for (final i in items) i.id]);
    });
  });

  group('the command', () {
    late Directory dir;

    setUp(() {
      dir = tempDir();
      synth(2).writeTo(dir.path);
    });

    test('unresolved items: exit 2, report and a decisions template', () async {
      final report = '${dir.path}/precheck_report.md';
      final r = await cli([
        'precheck',
        '${dir.path}/export',
        '--report',
        report,
        '--decisions',
        // Not the synthetic owner's file synth writes: no decisions yet.
        '${dir.path}/no_decisions_yet.yaml',
      ]);
      expect(r.code, ExitCodes.unresolved, reason: r.err);
      final text = File(report).readAsStringSync();
      expect(text, contains('UNRESOLVED'));
      expect(text, contains('protest_outcomes:'));
      // The template decides nothing by itself: pasted as is, it is empty.
      final template = text.substring(text.indexOf('```yaml') + 7);
      final yaml = template.substring(0, template.indexOf('```'));
      final pasted = PrecheckDecisions.parse(yaml);
      expect(pasted.decisions, isEmpty);
      expect(pasted.protestOutcomes, isEmpty);
      expect(text, contains('SHA-256'));
      expect(r.out, contains('unresolved'));
    });

    test('with every item decided: exit 0', () async {
      final ex = readExport('${dir.path}/export');
      final items = precheckItems(ex);
      final b = StringBuffer('decisions:\n');
      for (final i in items.where((i) => i.level == ItemLevel.decision)) {
        b.writeln('  "${i.id}": ${(i.suggested ?? Resolution.dataError).wire}');
      }
      b.writeln('protest_outcomes:');
      for (final i in items.where((i) => i.level == ItemLevel.protest)) {
        b.writeln('  ${i.protestId}: rejected');
      }
      File('${dir.path}/d.yaml').writeAsStringSync('$b');
      final report = '${dir.path}/r.md';
      final r = await cli([
        'precheck',
        '${dir.path}/export',
        '--report',
        report,
        '--decisions',
        '${dir.path}/d.yaml',
      ]);
      expect(r.code, ExitCodes.ok, reason: r.err);
      expect(File(report).readAsStringSync(), contains('all items decided'));
    });

    test(
      'the synthetic owner decisions synth writes decide everything',
      () async {
        final r = await cli([
          'precheck',
          '${dir.path}/export',
          '--report',
          '${dir.path}/r2.md',
          '--decisions',
          '${dir.path}/precheck_decisions.yaml',
        ]);
        expect(r.code, ExitCodes.ok, reason: r.err);
      },
    );

    test('a resolved protest without an outcome still blocks', () async {
      final ex = readExport('${dir.path}/export');
      final items = precheckItems(ex);
      final decisions = PrecheckDecisions(
        decisions: {
          for (final i in items.where((i) => i.level == ItemLevel.decision))
            i.id: const Decision(Resolution.dataError),
        },
        protestOutcomes: {
          items.firstWhere((i) => i.level == ItemLevel.protest).protestId!:
              ProtestOutcome.upheld,
        },
      );
      final result = evaluate(items, decisions);
      expect(result.exitCode, ExitCodes.unresolved);
      expect(result.unresolved.single.level, ItemLevel.protest);
    });

    test('a name-like unknown value never reaches the report', () async {
      const planted = 'Surname, Name';
      final export = '${dir.path}/export';
      edit(export, 'athletes.json', (docs) {
        final first = docs.keys.first;
        (docs[first]! as Map<String, Object?>)['category'] = planted;
      });
      edit(export, 'archives__results.json', (archives) {
        final results = archives.values.first! as Map<String, Object?>;
        (results.values.first! as Map<String, Object?>)['category'] = planted;
      });
      final report = '${dir.path}/r.md';
      final plain = await cli(['precheck', export, '--report', report]);
      expect(plain.code, ExitCodes.unresolved, reason: plain.err);
      final text = File(report).readAsStringSync();
      expect(text, isNot(contains('Surname')));
      expect(text, contains(maskValue(planted)));
      expect(plain.out + plain.err, isNot(contains('Surname')));

      final revealed = await cli([
        'precheck',
        export,
        '--report',
        report,
        '--reveal-values',
      ]);
      expect(revealed.code, ExitCodes.unresolved);
      expect(revealed.err, contains(planted));
      expect(revealed.err, contains(maskValue(planted)));
      expect(revealed.out, isNot(contains('Surname')));
      expect(File(report).readAsStringSync(), isNot(contains('Surname')));
    });

    test(
      'format_param only on format_param items; stale count on stdout',
      () async {
        final ex = readExport('${dir.path}/export');
        final shots = precheckItems(ex).firstWhere(
          (i) => i.level == ItemLevel.decision && i.kind != 'format_param',
        );
        File(
          '${dir.path}/bad.yaml',
        ).writeAsStringSync('decisions:\n  "${shots.id}": format_param\n');
        final bad = await cli([
          'precheck',
          '${dir.path}/export',
          '--report',
          '${dir.path}/r.md',
          '--decisions',
          '${dir.path}/bad.yaml',
        ]);
        expect(bad.code, ExitCodes.error);
        expect(bad.err, contains('format_param'));
        expect(bad.err, contains(shots.id));

        File('${dir.path}/stale.yaml').writeAsStringSync(
          'decisions:\n  "gone/x": fix\nprotest_outcomes:\n  nope: upheld\n',
        );
        final stale = await cli([
          'precheck',
          '${dir.path}/export',
          '--report',
          '${dir.path}/r.md',
          '--decisions',
          '${dir.path}/stale.yaml',
        ]);
        expect(stale.code, ExitCodes.unresolved);
        expect(stale.out, contains('2 decision(s) match no item'));
        expect(
          File('${dir.path}/r.md').readAsStringSync(),
          contains('warning ids'),
        );
      },
    );

    test('a broken export is an error (exit 1)', () async {
      File('${dir.path}/export/athletes.json').writeAsStringSync('{}');
      final r = await cli(['precheck', '${dir.path}/export']);
      expect(r.code, ExitCodes.error);
      expect(r.err, contains('athletes.json'));
    });
  });

  group('decisions file', () {
    test('both forms, protest outcomes', () {
      final d = PrecheckDecisions.parse('''
decisions:
  "shots_sum/matches/m/round_2/athlete_2": fix
  total_mismatch/athletes/a/Jamby:
    decision: data_error
    note: stored total was stale
protest_outcomes:
  p1: upheld
  p2: rejected
''');
      expect(
        d.decisions['shots_sum/matches/m/round_2/athlete_2']!.resolution,
        Resolution.fix,
      );
      final t = d.decisions['total_mismatch/athletes/a/Jamby']!;
      expect(t.resolution, Resolution.dataError);
      expect(t.note, 'stored total was stale');
      expect(d.protestOutcomes, {
        'p1': ProtestOutcome.upheld,
        'p2': ProtestOutcome.rejected,
      });
    });

    test('an empty file is no decisions', () {
      expect(PrecheckDecisions.parse('').decisions, isEmpty);
    });

    for (final (name, text, needle) in [
      ('unknown value', 'decisions:\n  x: maybe\n', 'x'),
      ('unknown top-level key', 'decision:\n  x: fix\n', 'decision'),
      ('unknown outcome', 'protest_outcomes:\n  p1: accepted\n', 'p1'),
      (
        'unknown key in the long form',
        'decisions:\n  x: {decision: fix, by: me}\n',
        'by',
      ),
      ('not a map', '- a\n', 'map'),
      ('invalid yaml', 'decisions: [\n', 'YAML'),
      (
        'bracket_size on a format_param/bracket_size id (the size is the '
            "bracket_config's)",
        'decisions:\n  "format_param/bracket_size/Jamby/Womens": '
            '{decision: format_param, bracket_size: 8}\n',
        'bracket_size is only for bracket_config_missing',
      ),
      (
        'bracket_size on any other id',
        'decisions:\n  total_mismatch/athletes/a/Jamby: '
            '{decision: data_error, bracket_size: 16}\n',
        'bracket_size is only for bracket_config_missing',
      ),
      (
        'bracket_config_missing decided data_error',
        'decisions:\n  "bracket_config_missing/bracket_config/Jamby/Womens": '
            '{decision: data_error, bracket_size: 16}\n',
        'must be {decision: format_param, bracket_size: N}',
      ),
      (
        'bracket_config_missing decided fix',
        'decisions:\n  "bracket_config_missing/bracket_config/Jamby/Womens": '
            '{decision: fix, bracket_size: 16}\n',
        'must be {decision: format_param, bracket_size: N}',
      ),
      (
        'bracket_config_missing without a size',
        'decisions:\n  "bracket_config_missing/bracket_config/Jamby/Womens": '
            'format_param\n',
        'must be {decision: format_param, bracket_size: N}',
      ),
    ]) {
      test('rejects: $name', () {
        expect(
          () => PrecheckDecisions.parse(text),
          throwsA(
            isA<DecisionsFormatException>().having(
              (e) => e.toString(),
              'message',
              contains(needle),
            ),
          ),
        );
      });
    }

    test('bracket_config_missing decided format_param with a size resolves '
        'its item', () {
      final items = [
        PrecheckItem(
          kind: 'bracket_config_missing',
          path: 'bracket_config',
          detail: 'Jamby/Womens',
          level: ItemLevel.decision,
          message: 'm',
        ),
      ];
      final result = evaluate(
        items,
        PrecheckDecisions.parse(
          'decisions:\n  "bracket_config_missing/bracket_config/Jamby/Womens": '
          '{decision: format_param, bracket_size: 16}\n',
        ),
      );
      expect(result.exitCode, ExitCodes.ok);
      expect(result.unresolved, isEmpty);
    });

    test('decisions for no item are listed, not blocking', () {
      final items = [
        PrecheckItem(
          kind: 'total_mismatch',
          path: 'athletes/a',
          detail: 'Puta',
          level: ItemLevel.decision,
          message: 'm',
        ),
      ];
      final result = evaluate(
        items,
        PrecheckDecisions(
          decisions: {
            'total_mismatch/athletes/a/Puta': const Decision(Resolution.fix),
            'gone/x': const Decision(Resolution.fix),
          },
          protestOutcomes: {'nope': ProtestOutcome.upheld},
        ),
      );
      expect(result.exitCode, ExitCodes.ok);
      expect(result.staleDecisions, ['gone/x']);
      expect(result.staleProtestOutcomes, ['nope']);
    });
  });

  group('duel checks', () {
    test('a consistent duel has no findings', () {
      expect(duelItems('puta_mens_1_16_1', duel()), isEmpty);
    });

    test('bracket size: format_param for a bracket_config that is not 32', () {
      final d = tempDir();
      synth(1).writeTo(d.path);
      final items = bracketSizeItems(readExport('${d.path}/export'));
      expect(
        [for (final i in items) i.id],
        ['format_param/bracket_size/Jamby/Womens'],
      );
      expect(items.single.suggested, Resolution.formatParam);
      expect(items.single.message, contains('size 16'));
    });

    test('a bye: info when the slot is empty and nothing is scored', () {
      final bye = duelItems(
        'jamby_womens_1_16_1',
        const MatchDoc(
          status: MatchStatus.finished,
          athlete1Id: 'a1',
          winnerId: 'a1',
        ),
      );
      expect([for (final i in bye) '${i.kind} ${i.level.name}'], ['bye info']);
      final scored = duelItems(
        'jamby_womens_1_16_1',
        const MatchDoc(
          status: MatchStatus.finished,
          athlete2Id: 'a2',
          winnerId: 'a2',
          score2: 3,
        ),
      );
      expect([for (final i in scored) i.kind], ['winner']);
    });

    test('arrows: value, length, sum', () {
      final items = duelItems(
        'puta_mens_final_1',
        duel(
          arrows: {
            1: (athlete1: [...shots(4, 8), 1], athlete2: shots(4, 9)),
            2: (athlete1: shots(6, 8), athlete2: shots(6, 9)),
            3: (athlete1: shots(7, 9), athlete2: shots(4, 9)),
          },
        ),
      );
      expect(ids(items), {
        'shots_length/matches/puta_mens_final_1/round_2/athlete_1',
        'shots_sum/matches/puta_mens_final_1/round_3/athlete_2',
      });
      final bad = duelItems(
        'jamby_mens_final_1',
        duel(
          rounds: const {
            1: DuelRound(3, 2),
            2: DuelRound(2, 2),
            3: DuelRound(2, 2),
          },
          score1: 7,
          score2: 6,
          arrows: {
            1: (athlete1: [1, 2, 0, 0, 0], athlete2: shots(2, 5)),
          },
        ),
      );
      expect(ids(bad), {
        'shots_value/matches/jamby_mens_final_1/round_1/athlete_1',
      });
    });

    test('stale arrows are info: no current round, or after a reopen', () {
      final noRound = duelItems(
        'puta_mens_final_1',
        duel(
          rounds: const {1: DuelRound(5, 4)},
          score1: 5,
          score2: 4,
          arrows: {2: (athlete1: shots(3, 9), athlete2: shots(3, 9))},
        ),
      );
      final stale = noRound.where((i) => i.kind == 'stale_arrows');
      expect(stale.map((i) => i.level).toSet(), {ItemLevel.info});
      expect(ids(noRound.where((i) => i.kind != 'stale_arrows')), {
        'rounds_missing/matches/puta_mens_final_1',
      });
      expect(ids(stale), {
        'stale_arrows/matches/puta_mens_final_1/round_2/athlete_1',
        'stale_arrows/matches/puta_mens_final_1/round_2/athlete_2',
      });
      final reopened = duelItems(
        'puta_mens_final_1',
        duel(
          reopenedAt: const FsTimestamp(1, 0),
          arrows: {1: (athlete1: shots(3, 9), athlete2: shots(4, 9))},
        ),
      );
      expect(ids(reopened), {
        'stale_arrows/matches/puta_mens_final_1/round_1/athlete_1',
      });
      expect(reopened.single.level, ItemLevel.info);
    });

    test('round range and count, score sums', () {
      final items = duelItems(
        'jamby_womens_1_8_1',
        duel(
          rounds: const {
            1: DuelRound(6, 4),
            2: DuelRound(2, 2),
            4: DuelRound(1, 0),
          },
          score1: 9,
          score2: 6,
        ),
      );
      expect(ids(items), {
        'round_range/matches/jamby_womens_1_8_1/round_1/athlete_1',
        'round_count/matches/jamby_womens_1_8_1/round_4',
        'rounds_missing/matches/jamby_womens_1_8_1',
      });
      final sums = duelItems('puta_mens_1_16_1', duel(score1: 17));
      expect(ids(sums), {'score_sum/matches/puta_mens_1_16_1/athlete_1'});
    });

    test('winner consistency and shoot-offs', () {
      String only(MatchDoc m) =>
          duelItems('puta_mens_1_16_1', m).map((i) => i.id).single;
      expect(only(duel(winner: 'a2')), 'winner/matches/puta_mens_1_16_1');
      expect(only(duel(winner: null)), 'winner/matches/puta_mens_1_16_1');
      expect(only(duel(winner: 'zz')), 'winner/matches/puta_mens_1_16_1');
      expect(only(duel(so1: 1, so2: 0)), 'winner/matches/puta_mens_1_16_1');
      const tie = {1: DuelRound(5, 5), 2: DuelRound(6, 6), 3: DuelRound(7, 7)};
      expect(
        duelItems(
          'puta_mens_1_16_1',
          duel(rounds: tie, score1: 18, score2: 18, so1: 1, so2: 0),
        ),
        isEmpty,
      );
      expect(
        only(duel(rounds: tie, score1: 18, score2: 18, so1: 1, so2: 1)),
        'winner/matches/puta_mens_1_16_1',
      );
      expect(
        only(duel(rounds: tie, score1: 18, score2: 18, so1: 0, so2: 1)),
        'winner/matches/puta_mens_1_16_1',
      );
    });

    test('unfinished matches', () {
      final pending = duel(
        rounds: const {},
        score1: 0,
        score2: 0,
        winner: null,
        status: MatchStatus.pending,
      );
      expect(
        duelItems('puta_mens_final_1', pending).single.level,
        ItemLevel.info,
      );
      final open = duelItems('puta_mens_1_8_2', pending).single;
      expect(open.id, 'match_unfinished/matches/puta_mens_1_8_2');
      expect(open.level, ItemLevel.decision);
    });
  });

  group('the qualification cut', () {
    AthleteDoc at(int total, {int? so}) => athlete(
      puta: {1: total, 2: 0, 3: 0, 4: 0, 5: 0, 6: 0, 7: 0},
      totalPuta: total,
      shootOffPuta: so,
    );

    test('a tie across the cut without shoot-off values is info', () {
      final items = cutItems(
        {'a': at(9), 'b': at(8), 'c': at(7), 'd': at(7), 'e': at(1)},
        sizes: {(Discipline.puta, Category.mens): 3},
      );
      final i = items.single;
      expect(i.id, 'cut_tie/qualification_cut/Puta/Mens');
      expect(i.level, ItemLevel.info);
      expect(i.message, contains('countback'));
    });

    test('no item with shoot-offs, without a tie, or without a cut', () {
      final sizes = {(Discipline.puta, Category.mens): 3};
      expect(
        cutItems({
          'a': at(9),
          'b': at(8),
          'c': at(7, so: 2),
          'd': at(7, so: 1),
        }, sizes: sizes),
        isEmpty,
      );
      expect(
        cutItems({
          'a': at(9),
          'b': at(8),
          'c': at(7),
          'd': at(6),
        }, sizes: sizes),
        isEmpty,
      );
      expect(cutItems({'a': at(9), 'b': at(9)}, sizes: sizes), isEmpty);
    });
  });

  group('qualification checks', () {
    test('ends, totals, test data', () {
      final items = qualificationItems({
        'ok': athlete(),
        'range': athlete(
          jamby: const {1: 6, 2: 5, 3: 5, 4: 5, 5: 5},
          totalJamby: 26,
        ),
        'count': athlete(puta: const {1: 5, 2: 5}, totalPuta: 10),
        'sum': athlete(totalPuta: 36),
        'test': athlete(isTestData: true),
      });
      expect(ids(items), {
        'end_range/athletes/range/Jamby/end_1',
        'end_count/athletes/count/Puta',
        'total_mismatch/athletes/sum/Puta',
        'test_athlete/athletes/test',
      });
    });

    test('shoot-off values must separate a tie', () {
      final lone = qualificationItems({
        'a': athlete(shootOffPuta: 2),
        'b': athlete(
          puta: const {1: 6, 2: 5, 3: 5, 4: 5, 5: 5, 6: 5, 7: 5},
          totalPuta: 36,
        ),
      });
      expect(ids(lone), {'qual_shootoff/athletes/a/Puta'});
      final dup = qualificationItems({
        'a': athlete(shootOffPuta: 1),
        'b': athlete(shootOffPuta: 1),
        'c': athlete(shootOffPuta: 1, category: Category.womens),
      });
      expect(ids(dup), {
        'qual_shootoff/athletes/a/Puta',
        'qual_shootoff/athletes/b/Puta',
        'qual_shootoff/athletes/c/Puta',
      });
      expect(
        qualificationItems({
          'a': athlete(shootOffPuta: 2),
          'b': athlete(shootOffPuta: 1),
        }),
        isEmpty,
      );
    });
  });
}
