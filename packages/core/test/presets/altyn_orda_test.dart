import 'package:nysana_core/nysana_core.dart';
import 'package:test/test.dart';

DisciplineParams parsed(String key) {
  final p = altynOrdaPresetDrafts.firstWhere((d) => d.key == key);
  final r = parseDisciplineParams(p.params);
  if (r is ParamsInvalid<DisciplineParams>) fail('$key: ${r.errors}');
  return (r as ParamsOk<DisciplineParams>).value;
}

void main() {
  test('three drafts, none frozen, all with open questions', () {
    expect(altynOrdaPresetDrafts.map((d) => d.key), [
      'puta',
      'qalqan',
      'jamby',
    ]);
    for (final d in altynOrdaPresetDrafts) {
      expect(d.frozen, isFalse);
      expect(d.openQuestions, isNotEmpty);
    }
  });

  test('qualification matches spec 4.7', () {
    final puta = parsed('puta').qualification;
    final qalqan = parsed('qalqan').qualification;
    final jamby = parsed('jamby').qualification;
    expect([puta.ends, puta.arrowsPerEnd, puta.endTimeS], [7, 9, 180]);
    expect([qalqan.ends, qalqan.arrowsPerEnd, qalqan.endTimeS], [7, 9, 180]);
    expect([jamby.ends, jamby.arrowsPerEnd, jamby.endTimeS], [5, 5, 100]);
    for (final q in [puta, qalqan, jamby]) {
      expect(q.arrowValues, [0, 1]);
      expect(
        q.tiebreak.whereType<CountEndValueTb>(),
        isEmpty,
        reason: 'no countback',
      );
      expect(q.tiebreak.whereType<CountArrowValueTb>(), isEmpty);
    }
  });

  test('bracket: fixed 32, third place, annul_all, 30 min from match end', () {
    for (final key in ['puta', 'qalqan', 'jamby']) {
      final b = parsed(key).bracket!;
      expect((b.size as FixedBracketSize).size, 32);
      expect(b.thirdPlace, isTrue);
      expect(b.dsqEffect, DsqEffect.annulAll);
      expect(b.protestWindow!.durationS, 1800);
      expect(b.protestWindow!.anchor, 'match_completed');
      expect(b.match.rounds, 3);
    }
    expect(parsed('puta').bracket!.match.arrowsPerRound, 9);
    expect(parsed('jamby').bracket!.match.arrowsPerRound, 5);
  });

  test('shootoff phases per discipline', () {
    final puta = parsed('puta').bracket!.match.shootoff;
    expect((puta[0] as ArrowsPhase).arrows, 9);
    expect((puta[1] as ArrowsPhase).arrows, 1);
    expect((puta[2] as ClosestToCenterPhase).measure, 'mm');
    final qalqan = parsed('qalqan').bracket!.match.shootoff;
    expect((qalqan[2] as ClosestToCenterPhase).measure, 'judged');
    final jamby = parsed('jamby').bracket!.match.shootoff;
    expect(jamby, hasLength(2));
    expect((jamby[0] as ArrowsPhase).arrows, 5);
    expect((jamby[1] as ArrowsPhase).arrowValues, [0, 1, 2, 3, 4, 5]);
  });

  test('input mode, match timing and open questions per discipline', () {
    expect(
      [
        for (final k in ['puta', 'qalqan', 'jamby'])
          parsed(k).qualification.input,
      ],
      ['per_arrow', 'end_total', 'per_arrow'],
    );
    expect(
      [
        for (final k in ['puta', 'qalqan', 'jamby'])
          parsed(k).bracket!.match.input,
      ],
      ['per_arrow', 'end_total', 'per_arrow'],
    );
    expect(
      [
        for (final k in ['puta', 'qalqan', 'jamby'])
          parsed(k).bracket!.match.endTimeS,
      ],
      [180, 180, 100],
    );
    expect(parsed('qalqan').bracket!.match.arrowsPerRound, 9);
    expect(
      [
        for (final k in ['puta', 'qalqan', 'jamby'])
          parsed(k).bracket!.match.shootoff.length,
      ],
      [3, 3, 2],
    );
    final jamby = altynOrdaPresetDrafts.firstWhere((d) => d.key == 'jamby');
    expect(jamby.openQuestions, contains('10.2'));
  });

  test('the drafts are immutable global data', () {
    final puta = altynOrdaPresetDrafts.first;
    expect(() => altynOrdaPresetDrafts.removeLast(), throwsUnsupportedError);
    expect(() => puta.params['stages'] = <Object?>[], throwsUnsupportedError);
    final stages = puta.params['stages']! as List;
    expect(() => stages.clear(), throwsUnsupportedError);
    final qual = (stages.first as Map)['params']! as Map;
    expect(() => qual['ends'] = 1, throwsUnsupportedError);
    expect(() => puta.openQuestions.add('x'), throwsUnsupportedError);
    expect(() => puta.name['en'] = 'x', throwsUnsupportedError);
  });
}
