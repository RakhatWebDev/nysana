import 'package:nysana_core/nysana_core.dart';
import 'package:test/test.dart';

import '../support/event_builder.dart';

void main() {
  test('unit keys drop the side, sides come from the subject', () {
    expect(unitKeyOf(const EndSubject('a', 2)), 'end:a:2');
    const r = RoundSubject('m', 3, 2, 'a');
    expect(unitKeyOf(r), 'round:m:3');
    expect(unitSideOf(r), 2);
    expect(unitSideOf(const EndSubject('a', 2)), 1);
  });

  test('unit scores carry value, total and the subject flags', () {
    final b = EventBuilder();
    final l = SubjectLedger(
      (s, v) => checkValue(v, arrows: 3, allowed: const [0, 1]),
    );
    for (final e in orderEvents([
      b.endArrows('a', 1, [1, 1, 0]),
      b.endArrows('b', 1, [1, null, null]),
    ])) {
      l.apply(e);
    }
    final scores = unitScores(l, const [
      StageFlag(FlagCode.scoreConflict, 'end:a:1'),
      StageFlag(FlagCode.tieUnresolved, 'group'),
    ]);
    final a = scores.firstWhere((u) => u.unitKey == 'end:a:1');
    expect(a.side, 1);
    expect(a.arrows, [1, 1, 0]);
    expect(a.total, 2);
    expect(a.flags, [
      {'code': 'score_conflict', 'ref': 'end:a:1'},
    ]);
    expect(scores.firstWhere((u) => u.unitKey == 'end:b:1').flags, isEmpty);
  });
}
