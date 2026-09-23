import 'package:nysana_core/nysana_core.dart';
import 'package:test/test.dart';

void main() {
  final s32 = BracketStructure(32, thirdPlace: true);

  test('rounds and slot order', () {
    expect(s32.rounds, 5);
    expect(s32.slots.length, 16 + 8 + 4 + 2 + 1 + 1);
    expect(s32.slots.first.key, 'r1:p1');
    expect(s32.slots[s32.slots.length - 2].key, 'r5:p1');
    expect(s32.slots.last.key, 'third');
  });

  test('feeds: seeds in round 1, winners later, semi losers into third', () {
    expect((s32.feed(const MatchSlot(1, 2), 1) as SeedFeed).seed, 17);
    expect((s32.feed(const MatchSlot(1, 2), 2) as SeedFeed).seed, 16);
    final w = s32.feed(const MatchSlot(2, 3), 2) as WinnerFeed;
    expect(w.from.key, 'r1:p6');
    final l1 = s32.feed(MatchSlot.thirdPlace, 1) as LoserFeed;
    final l2 = s32.feed(MatchSlot.thirdPlace, 2) as LoserFeed;
    expect([l1.from.key, l2.from.key], ['r4:p1', 'r4:p2']);
  });

  test('promotion matches the legacy rule (odd position -> side 1)', () {
    final (next1, side1) = s32.promotion(const MatchSlot(1, 5))!;
    expect([next1.key, side1], ['r2:p3', 1]);
    final (next2, side2) = s32.promotion(const MatchSlot(1, 6))!;
    expect([next2.key, side2], ['r2:p3', 2]);
    expect(s32.promotion(const MatchSlot(5, 1)), isNull);
    expect(s32.promotion(MatchSlot.thirdPlace), isNull);
  });

  test('no third place slot when disabled', () {
    expect(BracketStructure(8, thirdPlace: false).slots.map((s) => s.key), [
      'r1:p1',
      'r1:p2',
      'r1:p3',
      'r1:p4',
      'r2:p1',
      'r2:p2',
      'r3:p1',
    ]);
  });
}
