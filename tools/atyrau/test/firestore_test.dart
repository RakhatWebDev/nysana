import 'dart:convert';
import 'dart:io';

import 'package:atyrau/src/firestore/model.dart';
import 'package:atyrau/src/firestore/reader.dart';
import 'package:crypto/crypto.dart';
import 'package:test/test.dart';

// All examples are synthetic and hand-written to the shape the old app writes.

const _ts = {
  'seconds': 1789000000,
  'nanoseconds': 500000000,
  'type': 'firestore/timestamp/1.0',
};

Map<String, Object?> athleteJson({Map<String, Object?> extra = const {}}) => {
  'fullName': 'Athlete A1',
  'country': 'Testland',
  'category': 'Mens',
  'disciplines': ['Puta', 'Jamby'],
  'targetAssignment': '',
  'target_puta': '12A',
  'createdAt': _ts,
  'total_puta': 40,
  'total_jamby': 20,
  'total_qalqan': 0,
  'total_orta_azia': 0,
  'last_completed_round': 7,
  'last_completed_round_jamby': 5,
  'isFinished': true,
  'isFinishedJamby': true,
  'puta_rounds': {
    'r1': 6,
    'r2': 5,
    'r3': 9,
    'r4': 5,
    'r5': 5,
    'r6': 5,
    'r7': 5,
  },
  'jamby_rounds': {
    'round_1': 4,
    'round_2': 4,
    'round_3': 4,
    'round_4': 4,
    'round_5': 4,
  },
  'shootOffScore_puta': 2,
  'lastEnteredBy': 'judge@example.test',
  'lastEnteredAt': _ts,
  ...extra,
};

Map<String, Object?> matchJson({Map<String, Object?> extra = const {}}) => {
  'matchId': 'puta_mens_1_16_1',
  'discipline': 'Puta',
  'category': 'Mens',
  'stage': '1_16',
  'status': 'finished',
  'athlete1Id': 'a1',
  'athlete1Name': 'Athlete A1',
  'athlete1Data': {...athleteJson(), 'rank': 1},
  'athlete2Id': 'a2',
  'athlete2Name': 'Athlete A2',
  'athlete2Data': {...athleteJson(), 'fullName': 'Athlete A2', 'rank': 32},
  'score1': 20,
  'score2': 20,
  'winnerId': 'a1',
  'createdAt': _ts,
  'roundScores': {
    '1': {'1': 7, '2': 6},
    '2': {'1': 7, '2': 7},
    '3': {'1': 6, '2': 7},
  },
  'shootOff1': 1,
  'shootOff2': null,
  'openedBy': 'judge@example.test',
  'openedAt': _ts,
  'arrowsByRound': {
    '1': {
      '1': [1, 0, 1],
      '2': [1, 1, 1],
    },
  },
  'liveRound': {
    'round': 2,
    'shots1': [1, 1],
    'shots2': [0],
    'maxArrows': 9,
  },
  'timer': {
    'running': false,
    'startedAt': null,
    'durationSeconds': 0,
    'phase': 'complete',
    'shots1': 1,
    'shots2': 0,
    'maxShots': 9,
    'roundComplete': true,
    'roundNum': 1,
    'isShootOff': false,
  },
  'lastEnteredBy': 'judge@example.test',
  'lastEnteredAt': _ts,
  'reopenedBy': 'admin@example.test',
  'reopenedAt': _ts,
  ...extra,
};

Map<String, Object?> pendingMatch() => {
  'matchId': 'puta_mens_1_8_1',
  'discipline': 'Puta',
  'category': 'Mens',
  'stage': '1_8',
  'status': 'pending',
  'score1': 0,
  'score2': 0,
  'winnerId': '',
};

final protestJson = <String, Object?>{
  'discipline': 'Puta',
  'category': 'Womens',
  'recordId': 'a1',
  'recordType': 'qualification',
  'disputedByAthleteId': 'a1',
  'disputedByAthleteName': 'Athlete A1',
  'scoresAtDispute': {'a1': '40'},
  'reportedByJudge': 'judge@example.test',
  'status': 'resolved',
  'createdAt': _ts,
  'resolvedBy': 'admin@example.test',
  'resolvedAt': _ts,
  'resolutionNote': 'score kept',
};

class Doc {
  Doc(this.collections, this.subs);
  Map<String, Map<String, Object?>> collections;
  Map<String, Map<String, Map<String, Object?>>> subs;
}

Doc goodExport() => Doc(
  {
    'athletes': {'a1': athleteJson(), 'a2': athleteJson()},
    'matches': {
      'puta_mens_1_16_1': matchJson(),
      'puta_mens_1_8_1': pendingMatch(),
    },
    'judges': {
      'judge@example.test': {
        'role': 'judge',
        'targetStart': 1,
        'targetEnd': 10,
        'assignedDisciplines': ['Puta'],
        'lastUpdated': _ts,
      },
    },
    'bracket_config': {
      'puta_mens': {
        'discipline': 'Puta',
        'category': 'Mens',
        'startStage': '1_16',
        'size': 32,
        'updatedAt': _ts,
      },
    },
    'protests': {'p1': protestJson},
    'settings': {
      'targets': {
        'puta': {'count': 30, 'perTargetMens': 4, 'perTargetWomens': 2},
        'jamby': {'count': 20, 'perTarget': 6},
        'updatedAt': _ts,
      },
    },
    'broadcast': {
      'control': {'view': 'overlay'},
    },
    'judge_feedback': {
      'f1': {'text': 'x'},
    },
    'archives': {
      'Tournament_1_1': {
        'createdAt': _ts,
        'tournamentName': 'Tournament 2026',
        'archiveDate': '2026-09-12 14:03:11.000',
      },
    },
  },
  {
    'archives__results.json': {
      'Tournament_1_1': {'a1': athleteJson()},
    },
    'athletes__results.json': {
      'a1': {
        's1': {
          'discipline': 'Puta',
          'seriesNum': 1,
          'scores': [1, 0, 1],
          'total': 2,
          'category': 'Mens',
          'target': '12A',
          'timestamp': _ts,
        },
      },
    },
  },
);

/// Writes [d] the way backup_firestore.mjs --full does and returns the dir.
Directory writeExport(
  Doc d, {
  void Function(Map<String, Object?> manifest)? tweakManifest,
}) {
  final dir = Directory.systemTemp.createTempSync('atyrau_export_');
  addTearDown(() => dir.deleteSync(recursive: true));
  const enc = JsonEncoder.withIndent('  ');
  final files = <String, String>{};
  String write(String name, Object value) {
    final text = enc.convert(value);
    File('${dir.path}/$name').writeAsStringSync(text);
    return sha256.convert(utf8.encode(text)).toString();
  }

  final collections = <String, Object?>{};
  d.collections.forEach((c, docs) {
    files['$c.json'] = write('$c.json', docs);
    collections[c] = <String, Object?>{'documents': docs.length, 'error': null};
  });
  final subs = <String, Object?>{};
  d.subs.forEach((file, content) {
    files[file] = write(file, content);
    final parent = file.split('__').first;
    final name = file.split('__').last.replaceAll('.json', '');
    subs['$parent/*/$name'] = {
      'documents': content.values.fold<int>(0, (n, m) => n + m.length),
      'parents_scanned': content.length,
      'parents_with_documents': content.length,
      'errors': 0,
      'error_kinds': <String>[],
    };
  });
  final manifest = <String, Object?>{
    'project': 'test-project',
    'created_at': '2026-09-29T00:00:00.000Z',
    'mode': 'read-only full export',
    'collections': collections,
    'subcollections': subs,
    'files': files,
  };
  tweakManifest?.call(manifest);
  File('${dir.path}/manifest.json').writeAsStringSync(enc.convert(manifest));
  return dir;
}

void main() {
  group('document types', () {
    test('athlete', () {
      final w = WarningSink();
      final a = AthleteDoc.parse('athletes/a1', athleteJson(), w);
      expect(a.fullName, 'Athlete A1');
      expect(a.category, Category.mens);
      expect(a.disciplines, [Discipline.puta, Discipline.jamby]);
      expect(a.targetPuta, '12A');
      expect(a.targetAssignment, '');
      expect(a.totalPuta, 40);
      expect(a.totalQalqan, 0);
      expect(a.putaRounds[3], 9);
      expect(a.putaRounds.keys.toList(), [1, 2, 3, 4, 5, 6, 7]);
      expect(a.jambyRounds.length, 5);
      expect(a.shootOffScorePuta, 2);
      expect(a.shootOffScore, isNull);
      expect(a.isFinished, isTrue);
      expect(a.createdAt, const FsTimestamp(1789000000, 500000000));
      expect(a.rank, isNull);
      expect(w.items, isEmpty);
    });

    test('athlete with legacy fields and defaults', () {
      final w = WarningSink();
      final a = AthleteDoc.parse('athletes/a1', {
        'fullName': 'Athlete A1',
        'category': 'Womens',
        'disciplines': ['Qalqan'],
        'shootOffScore': 3,
        'qalqan_rounds': {'round_1': 9, 'round_2': null},
        'isTestData': true,
      }, w);
      expect(a.country, '');
      expect(a.totalPuta, 0);
      expect(a.shootOffScore, 3);
      expect(a.qalqanRounds, {1: 9});
      expect(a.isTestData, isTrue);
      // An unset round is dropped, but not silently: an info-level warning.
      expect(w.items.single.level, WarningLevel.info);
      expect(w.items.single.path, 'athletes/a1');
      expect(w.items.single.message, contains('qalqan_rounds.round_2'));
      expect(w.issues, isEmpty);
    });

    test('match with everything a duel can carry', () {
      final w = WarningSink();
      final m = MatchDoc.parse('matches/m', matchJson(), w);
      expect(m.stage, MatchStage.r16);
      expect(m.status, MatchStatus.finished);
      expect(m.discipline, Discipline.puta);
      expect(m.athlete1Data!.rank, 1);
      expect(m.athlete2Data!.rank, 32);
      expect(m.athlete2Data!.fullName, 'Athlete A2');
      expect(m.roundScores[2]!.athlete2, 7);
      expect(m.roundScores.keys.toList(), [1, 2, 3]);
      expect(m.shootOff1, 1);
      expect(m.shootOff2, isNull);
      expect(m.winnerId, 'a1');
      expect(m.arrowsByRound[1]!.athlete1, [1, 0, 1]);
      expect(m.liveRound!.shots2, [0]);
      expect(m.timer!.phase, 'complete');
      expect(m.timer!.startedAt, isNull);
      // The old shot timer stores counters, not lists (real export).
      expect(m.timer!.shots1, 1);
      expect(m.timer!.shots2, 0);
      expect(m.reopenedBy, 'admin@example.test');
      expect(w.items, isEmpty);
    });

    test('a not yet seeded later-stage match', () {
      final w = WarningSink();
      final m = MatchDoc.parse('matches/m', pendingMatch(), w);
      expect(m.athlete1Id, isNull);
      expect(m.winnerId, isNull, reason: "'' means no winner");
      expect(m.roundScores, isEmpty);
      expect(w.items, isEmpty);
    });

    test('judge uses a pseudonym, never the email', () {
      final w = WarningSink();
      final j = JudgeDoc.parse('judge@example.test', {
        'role': 'admin',
        'targetStart': 1,
        'targetEnd': 5,
        'assignedDisciplines': ['Puta'],
        'lastUpdated': _ts,
        'surprise': 1,
      }, w);
      expect(j.role, JudgeRole.admin);
      expect(j.label, matches(RegExp(r'^judge-[0-9a-f]{8}$')));
      expect(j.label, judgeLabel('judge@example.test'));
      expect(w.items.single.path, 'judges/${j.label}');
      expect(w.items.single.toString(), isNot(contains('example.test')));
    });

    test('bracket config', () {
      final w = WarningSink();
      final b = BracketConfigDoc.parse(
        'bracket_config/puta_mens',
        goodExport().collections['bracket_config']!['puta_mens'],
        w,
      );
      expect(b.startStage, MatchStage.r16);
      expect(b.size, 32);
      expect(b.discipline, Discipline.puta);
      expect(w.items, isEmpty);
    });

    test('protest', () {
      final w = WarningSink();
      final p = ProtestDoc.parse('protests/p1', protestJson, w);
      expect(p.recordType, ProtestRecordType.qualification);
      expect(p.status, ProtestStatus.resolved);
      expect(p.scoresAtDispute, {'a1': '40'});
      expect(p.resolutionNote, 'score kept');
      expect(w.items, isEmpty);
    });

    test('settings targets, archive header, legacy series', () {
      final w = WarningSink();
      final t = TargetsSettings.parse(
        'settings/targets',
        goodExport().collections['settings']!['targets'],
        w,
      );
      expect(t.puta!.perTargetWomens, 2);
      expect(t.jamby!.perTarget, 6);
      expect(t.qalqan, isNull);
      final a = ArchiveDoc.parse('archives/x', {
        'createdAt': _ts,
        'tournamentName': 'Tournament 2026',
        'archiveDate': '2026-09-12 14:03:11.000',
      }, w);
      expect(a.tournamentName, 'Tournament 2026');
      final s = LegacySeriesDoc.parse('athletes/a1/results/s1', {
        'discipline': 'Kishi Fetih',
        'seriesNum': 2,
        'scores': [1, 1],
        'total': 2,
      }, w);
      expect(s.discipline, 'Kishi Fetih');
      expect(w.items, isEmpty);
    });
  });

  group('warnings and errors name the document', () {
    test('unknown field is a warning with the path', () {
      final w = WarningSink();
      AthleteDoc.parse('athletes/a1', athleteJson(extra: {'newField': 1}), w);
      expect(w.items.single.path, 'athletes/a1');
      expect(w.items.single.message, contains('newField'));
    });

    test('unknown field inside a snapshot and a nested object', () {
      final w = WarningSink();
      final json = matchJson();
      (json['athlete1Data']! as Map<String, Object?>)['extraA'] = 1;
      (json['liveRound']! as Map<String, Object?>)['extraL'] = 1;
      MatchDoc.parse('matches/m', json, w);
      expect(
        w.items.map((e) => e.path),
        unorderedEquals(['matches/m/athlete1Data', 'matches/m/liveRound']),
      );
    });

    test('rank is only known inside match snapshots', () {
      final w = WarningSink();
      AthleteDoc.parse('athletes/a1', athleteJson(extra: {'rank': 3}), w);
      expect(w.items.single.message, contains('rank'));
    });

    test('wrong type is an error with path and field', () {
      expect(
        () => AthleteDoc.parse(
          'athletes/a1',
          athleteJson(extra: {'total_puta': 'forty'}),
          WarningSink(),
        ),
        throwsA(
          isA<FirestoreFormatException>()
              .having((e) => e.path, 'path', 'athletes/a1')
              .having((e) => e.message, 'message', contains('total_puta'))
              .having((e) => e.message, 'message', contains('string')),
        ),
      );
    });

    test('non-integer numbers are errors', () {
      expect(
        () => AthleteDoc.parse(
          'athletes/a1',
          athleteJson(extra: {'total_puta': 1.5}),
          WarningSink(),
        ),
        throwsA(isA<FirestoreFormatException>()),
      );
    });

    test('an unknown enum value is an issue, not an error', () {
      final w = WarningSink();
      final m = MatchDoc.parse(
        'matches/m',
        matchJson(extra: {'stage': '1_64'}),
        w,
      );
      expect(m.stage, isNull);
      final i = w.issues.single;
      expect(i.path, 'matches/m');
      expect(i.field, 'stage');
      expect(i.rawValue, '1_64');
    });

    test('unknown category and discipline on a current athlete are issues', () {
      final w = WarningSink();
      final a = AthleteDoc.parse(
        'athletes/a1',
        athleteJson(
          extra: {
            'category': 'Juniors',
            'disciplines': ['Puta', 'Kishi Fetih'],
          },
        ),
        w,
      );
      expect(a.category, isNull);
      expect(a.disciplines, [Discipline.puta]);
      expect(w.issues.map((i) => (i.path, i.field, i.rawValue)), [
        ('athletes/a1', 'category', 'Juniors'),
        ('athletes/a1', 'disciplines', 'Kishi Fetih'),
      ]);
      expect(w.items, isEmpty);
    });

    test('a JSON type error in an enum field is still an error', () {
      expect(
        () => AthleteDoc.parse(
          'athletes/a1',
          athleteJson(extra: {'category': 1}),
          WarningSink(),
        ),
        throwsA(isA<FirestoreFormatException>()),
      );
    });

    test('a bad round key and a bad nested value are errors', () {
      expect(
        () => AthleteDoc.parse(
          'athletes/a1',
          athleteJson(
            extra: {
              'puta_rounds': {'round_1': 5},
            },
          ),
          WarningSink(),
        ),
        throwsA(
          isA<FirestoreFormatException>().having(
            (e) => e.message,
            'message',
            contains('puta_rounds'),
          ),
        ),
      );
      expect(
        () => MatchDoc.parse(
          'matches/m',
          matchJson(
            extra: {
              'roundScores': {
                '1': {'1': 'x', '2': 3},
              },
            },
          ),
          WarningSink(),
        ),
        throwsA(
          isA<FirestoreFormatException>().having(
            (e) => e.path,
            'path',
            'matches/m/roundScores/1',
          ),
        ),
      );
    });

    test('a missing required field and a non-object document', () {
      expect(
        () => AthleteDoc.parse('athletes/a1', {
          'category': 'Mens',
          'disciplines': <String>[],
        }, WarningSink()),
        throwsA(
          isA<FirestoreFormatException>().having(
            (e) => e.message,
            'message',
            contains('fullName'),
          ),
        ),
      );
      expect(
        () => AthleteDoc.parse('athletes/a1', [1], WarningSink()),
        throwsA(isA<FirestoreFormatException>()),
      );
    });
  });

  group('protest categories', () {
    Map<String, Object?> matchProtest(String category, String recordId) => {
      ...protestJson,
      'category': category,
      'recordId': recordId,
      'recordType': 'match',
      'status': 'pending',
    };

    test('a match protest stores the lowercase category of the match id', () {
      final w = WarningSink();
      final p = ProtestDoc.parse(
        'protests/p2',
        matchProtest('mens', 'puta_mens_1_16_1'),
        w,
      );
      expect(p.category, Category.mens);
      expect(p.recordType, ProtestRecordType.match);
      expect(w.items, isEmpty);
      expect(w.issues, isEmpty);
    });

    test('a qualification protest category is read case-insensitively', () {
      final w = WarningSink();
      final p = ProtestDoc.parse('protests/p1', {
        ...protestJson,
        'category': 'womens',
      }, w);
      expect(p.category, Category.womens);
      expect(w.issues, isEmpty);
    });

    test('a match protest whose category disagrees with the match id', () {
      final w = WarningSink();
      final p = ProtestDoc.parse(
        'protests/p2',
        matchProtest('womens', 'jamby_mens_final_1'),
        w,
      );
      expect(p.category, Category.mens, reason: 'the match id wins');
      expect(w.items.single.path, 'protests/p2');
      expect(w.items.single.message, contains('recordId'));
    });

    test('the category comes from a multi-word discipline match id', () {
      final w = WarningSink();
      final p = ProtestDoc.parse('protests/p3', {
        ...matchProtest('azia', 'orta_azia_womens_1_8_2'),
        'discipline': 'Orta Azia',
      }, w);
      expect(p.category, Category.womens);
      expect(w.items.single.message, contains(maskValue('azia')));
      expect(w.items.single.message, isNot(contains('"azia"')));
      expect(w.items.single.rawValue, 'azia');
      expect(w.issues, isEmpty);
    });

    test('unknown values are masked in messages, kept raw in the issue', () {
      final w = WarningSink();
      AthleteDoc.parse(
        'athletes/a1',
        athleteJson(extra: {'category': 'Surname, Name'}),
        w,
      );
      final i = w.issues.single;
      expect(i.rawValue, 'Surname, Name');
      expect(i.message, isNot(contains('Surname')));
      expect(i.message, contains(maskValue('Surname, Name')));
      expect(
        maskValue('Surname, Name'),
        matches(RegExp(r'^value #[0-9a-f]{8} \(13 chars\)$')),
      );
    });

    test('an unknown category on a qualification protest is an issue', () {
      final w = WarningSink();
      final p = ProtestDoc.parse('protests/p1', {
        ...protestJson,
        'category': 'Juniors',
      }, w);
      expect(p.category, isNull);
      expect(w.issues.single.field, 'category');
    });

    test('categoryFromMatchId', () {
      expect(categoryFromMatchId('qalqan_womens_1_4_2'), Category.womens);
      expect(categoryFromMatchId('orta_azia_mens_third_1'), Category.mens);
      expect(categoryFromMatchId('unknown_mens_1_4_2'), isNull);
      expect(categoryFromMatchId('puta_juniors_1_4_2'), isNull);
    });
  });

  group('readExport', () {
    test('reads a consistent export without warnings', () {
      final e = readExport(writeExport(goodExport()).path);
      expect(e.athletes.keys, ['a1', 'a2']);
      expect(e.matches.length, 2);
      expect(e.matches['puta_mens_1_16_1']!.stage, MatchStage.r16);
      expect(e.judges.values.single.role, JudgeRole.judge);
      expect(e.bracketConfigs['puta_mens']!.size, 32);
      expect(e.protests['p1']!.status, ProtestStatus.resolved);
      expect(e.targets!.puta!.count, 30);
      expect(e.archives['Tournament_1_1']!.tournamentName, 'Tournament 2026');
      expect(e.archiveResults['Tournament_1_1']!['a1']!.parsed!.totalPuta, 40);
      expect(
        e.archiveResults['Tournament_1_1']!['a1']!.raw,
        isA<Map<String, dynamic>>(),
      );
      expect(e.athleteSeries['a1']!['s1']!.total, 2);
      expect(e.broadcastCount, 1);
      expect(e.judgeFeedbackCount, 1);
      expect(e.manifest.files.length, 11);
      expect(e.warnings, isEmpty);
      expect(e.issues, isEmpty);
    });

    test('a lowercase match protest reads through readExport', () {
      final d = goodExport();
      d.collections['protests']!['p2'] = {
        ...protestJson,
        'category': 'mens',
        'recordId': 'puta_mens_1_16_1',
        'recordType': 'match',
      };
      final e = readExport(writeExport(d).path);
      expect(e.protests['p2']!.category, Category.mens);
      expect(e.issues, isEmpty);
    });

    test('an unknown category on a current athlete is recorded, no throw', () {
      final d = goodExport();
      d.collections['athletes']!['a2'] = athleteJson(
        extra: {'category': 'Juniors'},
      );
      final e = readExport(writeExport(d).path);
      expect(e.athletes['a2']!.category, isNull);
      final i = e.issues.single;
      expect(
        (i.path, i.field, i.rawValue),
        ('athletes/a2', 'category', 'Juniors'),
      );
    });

    test('archive results parse leniently', () {
      final d = goodExport();
      d.subs['archives__results.json']!['Tournament_1_1']!['a2'] = athleteJson(
        extra: {
          'disciplines': ['Kishi Fetih'],
        },
      );
      d.subs['archives__results.json']!['Tournament_1_1']!['a3'] = athleteJson(
        extra: {'total_puta': 'forty'},
      );
      final e = readExport(writeExport(d).path);
      final r = e.archiveResults['Tournament_1_1']!;
      expect(r['a2']!.parsed!.disciplines, isEmpty);
      expect(r['a3']!.parsed, isNull);
      expect((r['a3']!.raw! as Map<String, dynamic>)['total_puta'], 'forty');
      expect(e.issues, isEmpty, reason: 'archives are only listed');
      final paths = e.warnings.map((w) => w.path).toList();
      expect(paths, contains('archives/Tournament_1_1/results/a2'));
      expect(paths, contains('archives/Tournament_1_1/results/a3'));
      final text = e.warnings.map((w) => w.message).join('\n');
      expect(
        text,
        allOf(contains(maskValue('Kishi Fetih')), contains('total_puta')),
      );
      expect(text, isNot(contains('Kishi Fetih')));
      final masked = e.warnings.singleWhere(
        (w) => w.path == 'archives/Tournament_1_1/results/a2',
      );
      expect(masked.rawValue, 'Kishi Fetih');
    });

    test('permission-denied on athletes/*/results is a warning', () {
      final dir = writeExport(
        goodExport()..subs['athletes__results.json'] = {},
        tweakManifest: (m) {
          final s =
              (m['subcollections']!
                      as Map<String, Object?>)['athletes/*/results']!
                  as Map<String, Object?>;
          s['errors'] = 2;
          s['error_kinds'] = ['permission-denied'];
        },
      );
      final e = readExport(dir.path);
      expect(e.athleteSeries, isEmpty);
      final w = e.warnings.singleWhere(
        (w) => w.path == 'athletes__results.json',
      );
      expect(w.message, contains('firestore.rules'));
      expect(w.message, contains('permission-denied'));
      // Expected in every genuine export: no action needed.
      expect(w.level, WarningLevel.info);
    });

    test('unknown fields and unknown files come back as warnings', () {
      final d = goodExport();
      d.collections['athletes']!['a1'] = athleteJson(extra: {'weird': 1});
      d.subs['archives__results.json']!['Tournament_1_1']!['a1'] = athleteJson(
        extra: {'weirder': 1},
      );
      d.collections['settings']!['other'] = {'x': 1};
      final dir = writeExport(d);
      File('${dir.path}/stray.json').writeAsStringSync('{}');
      final e = readExport(dir.path);
      final paths = e.warnings.map((w) => w.path).toList();
      expect(paths, contains('athletes/a1'));
      expect(paths, contains('archives/Tournament_1_1/results/a1'));
      expect(paths, contains('settings/other'));
      expect(paths, contains('stray.json'));
    });

    test('a wrong type surfaces with the document path', () {
      final d = goodExport();
      d.collections['matches']!['puta_mens_1_16_1'] = matchJson(
        extra: {'score1': 'x'},
      );
      expect(
        () => readExport(writeExport(d).path),
        throwsA(
          isA<FirestoreFormatException>().having(
            (e) => e.path,
            'path',
            'matches/puta_mens_1_16_1',
          ),
        ),
      );
    });

    test('a judge error does not leak the email', () {
      final d = goodExport();
      d.collections['judges']!['judge@example.test'] = {'targetStart': 'x'};
      Object? caught;
      try {
        readExport(writeExport(d).path);
      } on FirestoreFormatException catch (e) {
        caught = e;
      }
      expect(caught, isNotNull);
      expect('$caught', startsWith('judges/judge-'));
      expect('$caught', isNot(contains('example.test')));
    });

    void expectManifestError(
      Doc d,
      String file,
      String fragment, {
      void Function(Directory dir)? mutate,
      void Function(Map<String, Object?> m)? tweak,
    }) {
      final dir = writeExport(d, tweakManifest: tweak);
      mutate?.call(dir);
      expect(
        () => readExport(dir.path),
        throwsA(
          isA<ManifestException>()
              .having((e) => e.file, 'file', file)
              .having((e) => e.message, 'message', contains(fragment)),
        ),
      );
    }

    test('an altered file fails the SHA-256 check and names the file', () {
      expectManifestError(
        goodExport(),
        'matches.json',
        'SHA-256 mismatch',
        mutate: (dir) => File('${dir.path}/matches.json').writeAsStringSync(
          '${File('${dir.path}/matches.json').readAsStringSync()} ',
        ),
      );
    });

    test('a file listed in the manifest but missing', () {
      expectManifestError(
        goodExport(),
        'protests.json',
        'missing',
        mutate: (dir) => File('${dir.path}/protests.json').deleteSync(),
      );
    });

    test('a file the full export must have but the manifest lacks', () {
      expectManifestError(
        goodExport(),
        'judges.json',
        'not listed',
        tweak: (m) =>
            (m['files']! as Map<String, Object?>).remove('judges.json'),
      );
    });

    test('a wrong document count', () {
      expectManifestError(
        goodExport(),
        'athletes.json',
        'manifest says 3',
        tweak: (m) =>
            ((m['collections']! as Map<String, Object?>)['athletes']!
                    as Map<String, Object?>)['documents'] =
                3,
      );
    });

    test('a wrong subcollection count', () {
      expectManifestError(
        goodExport(),
        'archives__results.json',
        'manifest says 5',
        tweak: (m) =>
            ((m['subcollections']!
                        as Map<String, Object?>)['archives/*/results']!
                    as Map<String, Object?>)['documents'] =
                5,
      );
    });

    test('a collection the export could not read', () {
      expectManifestError(
        goodExport(),
        'judges.json',
        'permission-denied',
        tweak: (m) =>
            ((m['collections']! as Map<String, Object?>)['judges']!
                    as Map<String, Object?>)['error'] =
                'permission-denied',
      );
    });

    void Function(Map<String, Object?>) subErrors(
      String key,
      List<String> kinds,
    ) => (m) {
      final s =
          (m['subcollections']! as Map<String, Object?>)[key]!
              as Map<String, Object?>;
      s['errors'] = 2;
      s['error_kinds'] = kinds;
    };

    test('a subcollection with other read failures stays fatal', () {
      expectManifestError(
        goodExport(),
        'athletes__results.json',
        'could not read 2 parent',
        tweak: subErrors('athletes/*/results', [
          'permission-denied',
          'unavailable',
        ]),
      );
      expectManifestError(
        goodExport(),
        'archives__results.json',
        'permission-denied',
        tweak: subErrors('archives/*/results', ['permission-denied']),
      );
    });

    test('a malformed manifest value is a ManifestException', () {
      for (final tweak in <void Function(Map<String, Object?>)>[
        (m) => m['project'] = 5,
        (m) => m['created_at'] = <String>[],
        (m) =>
            ((m['collections']! as Map<String, Object?>)['judges']!
                    as Map<String, Object?>)['error'] =
                7,
        (m) =>
            ((m['subcollections']!
                        as Map<String, Object?>)['archives/*/results']!
                    as Map<String, Object?>)['error_kinds'] =
                'permission-denied',
      ]) {
        expectManifestError(goodExport(), 'manifest.json', '', tweak: tweak);
      }
    });

    test('a manifest file key that escapes the directory is rejected', () {
      for (final key in ['../x.json', 'a/b.json', r'a\b.json', '..']) {
        expectManifestError(
          goodExport(),
          'manifest.json',
          key,
          tweak: (m) => (m['files']! as Map<String, Object?>)[key] = 'ab',
        );
      }
    });

    test('a missing or invalid manifest.json', () {
      final dir = writeExport(goodExport());
      File('${dir.path}/manifest.json').writeAsStringSync('{not json');
      expect(
        () => readExport(dir.path),
        throwsA(
          isA<ManifestException>().having(
            (e) => e.file,
            'file',
            'manifest.json',
          ),
        ),
      );
      File('${dir.path}/manifest.json').deleteSync();
      expect(() => readExport(dir.path), throwsA(isA<ManifestException>()));
    });
  });
}
