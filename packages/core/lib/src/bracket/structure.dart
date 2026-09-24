import 'seeding.dart';

final class MatchSlot {
  final int round;
  final int position;
  final bool third;
  const MatchSlot(this.round, this.position) : third = false;
  const MatchSlot._third() : round = 0, position = 1, third = true;

  static const MatchSlot thirdPlace = MatchSlot._third();

  String get key => third ? 'third' : 'r$round:p$position';

  static MatchSlot parse(String key) {
    if (key == 'third') return thirdPlace;
    final m = RegExp(r'^r(\d+):p(\d+)$').firstMatch(key)!;
    return MatchSlot(int.parse(m.group(1)!), int.parse(m.group(2)!));
  }
}

sealed class Feed {
  const Feed();
}

final class SeedFeed extends Feed {
  final int seed;
  const SeedFeed(this.seed);
}

final class WinnerFeed extends Feed {
  final MatchSlot from;
  const WinnerFeed(this.from);
}

final class LoserFeed extends Feed {
  final MatchSlot from;
  const LoserFeed(this.from);
}

final class BracketStructure {
  BracketStructure(this.size, {required this.thirdPlace})
    : assert(size >= 2 && (size & (size - 1)) == 0),
      _pairs = seedPairs(size);

  final int size;
  final bool thirdPlace;
  final List<(int, int)> _pairs;

  int get rounds {
    var r = 0;
    for (var n = size; n > 1; n >>= 1) {
      r++;
    }
    return r;
  }

  int matchesInRound(int round) => size >> round;

  List<MatchSlot> get slots => [
    for (var r = 1; r <= rounds; r++)
      for (var p = 1; p <= matchesInRound(r); p++) MatchSlot(r, p),
    if (thirdPlace && rounds >= 2) MatchSlot.thirdPlace,
  ];

  Feed feed(MatchSlot slot, int side) {
    if (slot.third) return LoserFeed(MatchSlot(rounds - 1, side));
    if (slot.round == 1) {
      final (a, b) = _pairs[slot.position - 1];
      return SeedFeed(side == 1 ? a : b);
    }
    return WinnerFeed(MatchSlot(slot.round - 1, 2 * slot.position - 2 + side));
  }

  /// Куда уходит победитель [slot]: матч следующего круга и сторона.
  (MatchSlot, int)? promotion(MatchSlot slot) {
    if (slot.third || slot.round >= rounds) return null;
    return (
      MatchSlot(slot.round + 1, (slot.position + 1) ~/ 2),
      slot.position.isOdd ? 1 : 2,
    );
  }
}
