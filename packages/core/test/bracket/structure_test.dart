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

  test('a bracket of 2: one round, a final only, no third place even if '
      'asked', () {
    final s2 = BracketStructure(2, thirdPlace: true);
    expect(s2.rounds, 1);
    expect(s2.slots.map((s) => s.key), ['r1:p1']);
    expect((s2.feed(const MatchSlot(1, 1), 2) as SeedFeed).seed, 2);
    expect(s2.promotion(const MatchSlot(1, 1)), isNull);
    expect(() => s2.feed(MatchSlot.thirdPlace, 1), throwsArgumentError);
  });

  test('invalid sizes, slots and sides are errors, not silent answers', () {
    expect(() => BracketStructure(24, thirdPlace: false), throwsArgumentError);
    expect(() => BracketStructure(1, thirdPlace: false), throwsArgumentError);
    expect(() => s32.feed(const MatchSlot(1, 17), 1), throwsArgumentError);
    expect(() => s32.feed(const MatchSlot(6, 1), 1), throwsArgumentError);
    expect(() => s32.feed(const MatchSlot(1, 1), 3), throwsArgumentError);
    expect(() => s32.promotion(const MatchSlot(0, 1)), throwsArgumentError);
    final s8 = BracketStructure(8, thirdPlace: false);
    expect(() => s8.feed(MatchSlot.thirdPlace, 1), throwsArgumentError);
  });

  test('feed and promotion are inverse for every non-final slot', () {
    for (final slot in s32.slots) {
      final next = s32.promotion(slot);
      if (next == null) continue;
      final (to, side) = next;
      final back = s32.feed(to, side) as WinnerFeed;
      expect(back.from.key, slot.key);
    }
  });

  test('MatchSlot.parse round-trips keys and refuses garbage', () {
    for (final slot in s32.slots) {
      expect(MatchSlot.parse(slot.key).key, slot.key);
    }
    expect(() => MatchSlot.parse('r1p1'), throwsFormatException);
    expect(() => MatchSlot.parse('final'), throwsFormatException);
  });
}
