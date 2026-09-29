import 'seeding.dart';

final class MatchSlot {
  final int round;
  final int position;
  final bool third;
  const MatchSlot(this.round, this.position) : third = false;
  const MatchSlot._third() : round = 0, position = 1, third = true;

  static const MatchSlot thirdPlace = MatchSlot._third();

  String get key => third ? 'third' : 'r$round:p$position';

  // Слоты сравнивают по [key]: `==` без `hashCode` недопустим, а `hashCode`
  // в ядре запрещён (§4.5).
  static final RegExp _keyPattern = RegExp(r'^r(\d+):p(\d+)$');

  /// Слот по ключу `r<круг>:p<позиция>` или `third`; иначе
  /// [FormatException].
  static MatchSlot parse(String key) {
    if (key == 'third') return thirdPlace;
    final m = _keyPattern.firstMatch(key);
    if (m == null) throw FormatException('not a match slot key', key);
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
    : _pairs = _checkedPairs(size),
      rounds = _roundsOf(size);

  final int size;
  final bool thirdPlace;
  final List<(int, int)> _pairs;

  /// Число кругов: log2([size]).
  final int rounds;

  static List<(int, int)> _checkedPairs(int size) {
    if (size < 2 || (size & (size - 1)) != 0) {
      throw ArgumentError.value(size, 'size', 'must be a power of two >= 2');
    }
    return seedPairs(size);
  }

  static int _roundsOf(int size) {
    var r = 0;
    for (var n = size; n > 1; n >>= 1) {
      r++;
    }
    return r;
  }

  /// [slot] существует в этой сетке, [side] — 1 или 2; иначе
  /// [ArgumentError] (раньше — только `assert`, и в релизе неверный слот
  /// молча давал чужой источник).
  void _check(MatchSlot slot, [int side = 1]) {
    if (side != 1 && side != 2) {
      throw ArgumentError.value(side, 'side', 'must be 1 or 2');
    }
    final ok = slot.third
        ? thirdPlace && rounds >= 2
        : slot.round >= 1 &&
              slot.round <= rounds &&
              slot.position >= 1 &&
              slot.position <= matchesInRound(slot.round);
    if (!ok) {
      throw ArgumentError.value(slot.key, 'slot', 'not in a bracket of $size');
    }
  }

  int matchesInRound(int round) => size >> round;

  List<MatchSlot> get slots => [
    for (var r = 1; r <= rounds; r++)
      for (var p = 1; p <= matchesInRound(r); p++) MatchSlot(r, p),
    if (thirdPlace && rounds >= 2) MatchSlot.thirdPlace,
  ];

  Feed feed(MatchSlot slot, int side) {
    _check(slot, side);
    if (slot.third) return LoserFeed(MatchSlot(rounds - 1, side));
    if (slot.round == 1) {
      final (a, b) = _pairs[slot.position - 1];
      return SeedFeed(side == 1 ? a : b);
    }
    return WinnerFeed(MatchSlot(slot.round - 1, 2 * slot.position - 2 + side));
  }

  /// Куда уходит победитель [slot]: матч следующего круга и сторона.
  (MatchSlot, int)? promotion(MatchSlot slot) {
    _check(slot);
    if (slot.third || slot.round >= rounds) return null;
    return (
      MatchSlot(slot.round + 1, (slot.position + 1) ~/ 2),
      slot.position.isOdd ? 1 : 2,
    );
  }
}
