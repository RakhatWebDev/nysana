import 'package:nysana_core/nysana_core.dart';
import 'package:test/test.dart';

import '../support/event_builder.dart';

DisciplineParams parsed(String key) {
  final p = altynOrdaPresetDrafts.firstWhere((d) => d.key == key);
  final r = parseDisciplineParams(p.params);
  if (r is ParamsInvalid<DisciplineParams>) fail('$key: ${r.errors}');
  return (r as ParamsOk<DisciplineParams>).value;
}

void main() {
  test('three drafts, not frozen yet, owner answers leave no open '
      'questions', () {
    expect(altynOrdaPresetDrafts.map((d) => d.key), [
      'puta',
      'qalqan',
      'jamby',
    ]);
    for (final d in altynOrdaPresetDrafts) {
      expect(d.frozen, isFalse);
      expect(d.openQuestions, isEmpty);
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
  });

  test('the qualification boundary uses the duel shootoff chain '
      '(answer 1)', () {
    for (final key in ['puta', 'qalqan', 'jamby']) {
      final d = parsed(key);
      final boundary = d.qualification.shootoff!;
      final duel = d.bracket!.match.shootoff;
      expect(boundary, hasLength(duel.length), reason: key);
      for (var i = 0; i < duel.length; i++) {
        final (q, m) = (boundary[i], duel[i]);
        switch ((q, m)) {
          case (ArrowsPhase(), ArrowsPhase()):
            final (qa, ma) = (q as ArrowsPhase, m as ArrowsPhase);
            expect([qa.arrows, qa.arrowValues], [ma.arrows, ma.arrowValues]);
          case (ClosestToCenterPhase(), ClosestToCenterPhase()):
            expect(
              (q as ClosestToCenterPhase).measure,
              (m as ClosestToCenterPhase).measure,
            );
          default:
            fail('$key phase $i differs: $q vs $m');
        }
      }
    }
  });

  test('qualification protest window: 30 minutes from unit submit (5a)', () {
    for (final key in ['puta', 'qalqan', 'jamby']) {
      final pw = parsed(key).qualification.protestWindow!;
      expect([pw.durationS, pw.anchor], [1800, 'unit_submitted'], reason: key);
    }
  });

  test('jamby: a tie after the last shootoff phase flags '
      'shootoff_exhausted; the judge records who goes on (answer 2)', () {
    final p = parsed('jamby').bracket!.match;
    final b = EventBuilder(stageId: 'e');
    final events = [
      for (var r = 1; r <= p.rounds; r++) ...[
        ...b.round('m', r, 1, 'x', [1, 1, 0, 0, 0]),
        ...b.round('m', r, 2, 'y', [0, 0, 1, 1, 0]),
      ],
      ...b.shootoff('m', 1, 'x', 1, [1, 0, 1, 0, 1]),
      ...b.shootoff('m', 2, 'y', 1, [0, 1, 1, 1, 0]),
      ...b.shootoff('m', 1, 'x', 2, [4]),
      ...b.shootoff('m', 2, 'y', 2, [4]),
    ];
    MatchResult decide({int? judged}) {
      final ledger = SubjectLedger(matchValueValidator(p, {'m'}));
      for (final e in orderEvents(events)) {
        ledger.apply(e);
      }
      return decideMatch(
        MatchInputs(
          matchId: 'm',
          entry1: 'x',
          entry2: 'y',
          available1: true,
          available2: true,
          measuredMm: const {},
          judgedWinnerSide: judged,
          legacyWinnerEntry: null,
          completedEventId: judged == null ? null : 'done-1',
          completedAtMs: judged == null ? null : 7000,
        ),
        p,
        ledger,
      );
    }

    final open = decide();
    expect(open.status, 'in_progress');
    expect(
      [for (final f in open.flags) '${f.code}:${f.ref}'],
      ['shootoff_exhausted:m'],
    );
    final closed = decide(judged: 2);
    expect(
      [closed.status, closed.method, closed.winnerSide, closed.flags],
      ['decided', 'judged', 2, isEmpty],
    );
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
