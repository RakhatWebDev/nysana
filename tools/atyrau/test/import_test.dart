import 'dart:io';

import 'package:atyrau/src/firestore/model.dart';
import 'package:atyrau/src/firestore/reader.dart';
import 'package:atyrau/src/import/command.dart';
import 'package:atyrau/src/import/events.dart';
import 'package:atyrau/src/import/registry.dart';
import 'package:atyrau/src/import/session.dart';
import 'package:atyrau/src/import/structure.dart';
import 'package:atyrau/src/precheck.dart';
import 'package:atyrau/src/protocols.dart';
import 'package:atyrau/src/synth.dart';
import 'package:nysana_core/nysana_core.dart'
    show DisciplineParams, ParamsOk, parseDisciplineParams;
import 'package:test/test.dart';

void main() {
  late FirestoreExport ex;
  late ImportPlan plan;

  setUpAll(() {
    final dir = Directory.systemTemp.createTempSync('atyrau_import_');
    addTearDown(() => dir.deleteSync(recursive: true));
    synth(1).writeTo(dir.path);
    ex = readExport('${dir.path}/export');
    plan = planImport(ex);
  });

  group('ids', () {
    test('are UUID v5 of the slug and the source key', () {
      final a = ImportIds('altyn-orda-atyrau-2026');
      expect(
        a.of('entry/Puta/x'),
        ImportIds('altyn-orda-atyrau-2026').of('entry/Puta/x'),
      );
      expect(
        a.of('entry/Puta/x'),
        isNot(ImportIds('other').of('entry/Puta/x')),
      );
      expect(a.of('entry/Puta/x'), matches(RegExp(r'^[0-9a-f-]{14}5')));
      expect(
        ImportIds.organization,
        ImportIds.global('organization/altyn-orda'),
      );
    });
  });

  group('plan', () {
    test('six programmes; test data and unknown values stay out', () {
      expect(
        [for (final p in plan.programs) p.key],
        [
          'Puta/Mens',
          'Puta/Womens',
          'Jamby/Mens',
          'Jamby/Womens',
          'Qalqan/Mens',
          'Qalqan/Womens',
        ],
      );
      expect(plan.athletes.values.where((a) => a.isTestData == true), isEmpty);
      // The Kishi Fetih athlete is in Puta only (the unknown value is dropped).
      final kishi = ex.athletes.entries.singleWhere(
        (e) => ex.issues.any((i) => i.path == 'athletes/${e.key}'),
      );
      expect(
        [
          for (final p in plan.programs)
            if (p.athleteIds.contains(kishi.key)) p.key,
        ],
        ['Puta/Mens'],
      );
      expect(plan.countries, hasLength(6));
      expect(plan.startsOn, '2026-09-05');
      expect(plan.endsOn, '2026-09-06');
    });

    test('targets: discipline field, else targetAssignment', () {
      expect(parseTarget('12A'), (12, 'A'));
      expect(parseTarget(' 3 h '), (3, 'H'));
      expect(parseTarget('12Z'), isNull);
      expect(parseTarget('A12'), isNull);
      expect(parseTarget('0A'), isNull);
      expect(plan.targets.length, 37 + 36 + 37 + 36 + 37 + 37);
    });

    test('scope: in-scope documents of the imported disciplines', () {
      final protest = ex.protests.keys.first;
      expect(plan.inScope('protests/$protest'), isTrue);
      expect(plan.inScope('matches/puta_mens_1_16_1'), isTrue);
      expect(plan.inScope('bracket_config/jamby_womens'), isTrue);
      expect(plan.inScope('archives/Tournament_28_8_1530/results/x'), isFalse);
      expect(plan.inScope('judges/judge-00000000'), isFalse);
    });

    test('imported params: the preset with input end_total', () {
      for (final d in importedDisciplines) {
        final params = importedParams(d);
        final parsed = parseDisciplineParams(params);
        expect(parsed, isA<ParamsOk<DisciplineParams>>(), reason: d.wire);
        final v = (parsed as ParamsOk<DisciplineParams>).value;
        expect(v.qualification.input, 'end_total');
        expect(v.bracket!.match.input, 'end_total');
        expect(v.qualification.shootoff, isNotEmpty);
      }
    });
  });

  group('refusals', () {
    test('an undecided issue in scope and a protest without an outcome', () {
      final r = refusals(plan, PrecheckDecisions.empty);
      expect(
        r.where((l) => l.contains('unknown value in scope')),
        hasLength(1),
      );
      expect(
        r.where((l) => l.contains('protest without an outcome')),
        hasLength(2),
      );
      expect(r.join('\n'), isNot(contains('archives/')));
    });

    test('decided items and outcomes clear them', () {
      final issue = ex.issues.singleWhere(
        (i) => i.path.startsWith('athletes/'),
      );
      final d = PrecheckDecisions(
        decisions: {issueItemId(issue): const Decision(Resolution.dataError)},
        protestOutcomes: {
          for (final id in ex.protests.keys) id: ProtestOutcome.rejected,
        },
      );
      expect(refusals(plan, d), isEmpty);
    });
  });

  group('old match ids', () {
    test('parse discipline, category, stage and number', () {
      final m = parseMatchId('puta_mens_1_16_3')!;
      expect(m.discipline, Discipline.puta);
      expect(m.category, Category.mens);
      expect(m.stage, MatchStage.r16);
      expect(m.number, 3);
      expect(
        parseMatchId('jamby_womens_final_1')!.stage,
        MatchStage.finalStage,
      );
      expect(parseMatchId('qalqan_mens_third_1')!.stage, MatchStage.third);
      expect(
        parseMatchId('orta_azia_womens_1_2_2')!.discipline,
        Discipline.ortaAzia,
      );
      expect(parseMatchId('puta_mens_1_16_x'), isNull);
      expect(parseMatchId('puta_juniors_final_1'), isNull);
      expect(parseMatchId('archery_mens_final_1'), isNull);
    });
  });

  group('printed shoot-off', () {
    ProtocolRow row(String cell, {String total = '33'}) =>
        ProtocolRow(7, {'shootoff': cell, 'total': total}, 'Qalqan|Womens|3|A');

    test('the total without the qualification total', () {
      expect(shootoffTotalOf(row('1+33')), 1);
      expect(shootoffTotalOf(row('9+1+33')), 10);
      expect(shootoffTotalOf(row('2')), 2);
      expect(shootoffTotalOf(row('1+2')), 3);
      expect(shootoffTotalOf(row('-')), isNull);
    });

    test('a malformed cell names the protocol row', () {
      expect(
        () => shootoffTotalOf(row('1+x')),
        throwsA(
          isA<ImportException>().having(
            (e) => e.message,
            'message',
            allOf(
              contains('protocol_qualification.csv line 7 (Qalqan|Womens|3|A)'),
              isNot(contains('1+x')),
            ),
          ),
        ),
      );
    });
  });

  group('registry decisions', () {
    const person = '0190aaaa-bbbb-7ccc-8ddd-eeeeeeeeeeee';

    test('round trip, sorted, no names', () {
      final d = RegistryDecisions({
        'zz': const RegistryDecision(RegistryAction.create, person),
        'aa': const RegistryDecision(RegistryAction.link, person),
      });
      final text = d.toYaml();
      expect(text.indexOf('"aa"'), lessThan(text.indexOf('"zz"')));
      final back = RegistryDecisions.parse(text);
      expect(back.athletes['aa']!.action, RegistryAction.link);
      expect(back.athletes['zz']!.personId, person);
      expect(
        RegistryDecisions.parse(RegistryDecisions().toYaml()).athletes,
        isEmpty,
      );
    });

    test('strict', () {
      for (final bad in [
        'x: 1',
        'athletes: [1]',
        'athletes:\n  a: create',
        'athletes:\n  a: {decision: merge, person_id: "$person"}',
        'athletes:\n  a: {decision: link, person_id: "not-a-uuid"}',
        'athletes:\n  a: {decision: link, person_id: "$person", name: x}',
        'athletes: {a: [',
      ]) {
        expect(
          () => RegistryDecisions.parse(bad),
          throwsA(isA<RegistryFormatException>()),
          reason: bad,
        );
      }
    });
  });
}
