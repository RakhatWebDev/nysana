import 'package:flutter_test/flutter_test.dart';
import 'package:nysana_admin/data/console_types.dart';

import '../support/fake_console_repository.dart';

ConsoleCompetition _c({
  String lifecycle = 'certified',
  bool seeded = true,
  Map<String, Object?>? bracket,
}) => ConsoleCompetition.fromJson(
  consoleCompetitionJson(
    approved: true,
    lifecycle: lifecycle,
    startedAt: '2027-03-06T05:00:00Z',
    seeded: seeded,
    bracket: bracket ?? bracketJson(),
  ).cast<String, dynamic>(),
);

void main() {
  final now = DateTime.utc(2027, 3, 6, 12);

  test('the bracket waits for a certified qualification', () {
    expect(
      _c(lifecycle: 'validated').bracketBlockAt(now),
      BracketBlock.qualificationNotCertified,
    );
    expect(_c(lifecycle: 'published').bracketBlockAt(now), isNull);
    expect(_c(seeded: false).bracketBlockAt(now), BracketBlock.noSeeds);
  });

  test('the start payload puts the seeds in a bracket of the fixed size', () {
    var n = 0;
    final p = _c().bracketPayloadOf(BracketStep.start, () => 'id${++n}')!;
    expect(p['seeds'], ['e1', 'e2', null, null]);
    expect(p['entries'], [
      {'entry_id': 'e1'},
      {'entry_id': 'e2'},
    ]);
    final matches = (p['matches']! as List).cast<Map<String, Object?>>();
    // 4 places: two semifinals, the final, the match for third place.
    expect(matches.map((m) => '${m['kind']}:${m['round']}:${m['position']}'), [
      'main:1:1',
      'main:1:2',
      'main:2:1',
      'third:2:1',
    ]);
    expect(matches.map((m) => m['match_id']).toSet(), hasLength(4));
  });

  test('steps follow the stage', () {
    expect(_c().bracket!.step, BracketStep.start);
    final b = _c(bracket: bracketJson(started: true)).bracket!;
    expect(b.step, BracketStep.close);
    expect(b.rounds, 2);
  });

  test('close waits while a match is open', () {
    final c = _c(
      bracket: bracketJson(started: true, matches: [bracketMatchJson()]),
    );
    expect(c.bracketBlockAt(now), BracketBlock.matchesOpen);
    expect(c.bracket!.open, 1);
  });

  test(
    'a level match asks the head judge, a finished one asks to complete',
    () {
      final level = BracketMatchView.fromJson(
        bracketMatchJson(rounds1: [6, 6, 6], rounds2: [5, 6, 7]).cast(),
      );
      expect(level.needsJudgedShootoff, isTrue);
      final open = BracketMatchView.fromJson(
        bracketMatchJson(rounds2: [6, null, null]).cast(),
      );
      expect(open.needsJudgedShootoff, isFalse);
      final missing = BracketMatchView.fromJson(
        bracketMatchJson(
          status: 'decided',
          flags: ['match_completion_missing'],
        ).cast(),
      );
      expect(missing.needsCompletion, isTrue);
      expect(missing.needsJudgedShootoff, isFalse);
    },
  );
}
