/// Отметки стрел на мишени (T20): где легла каждая стрела на рисунке
/// мишени подхода. Счёт подхода отметки не меняют.
///
/// Координаты — в тысячных долях половины рисунка от его центра: x вправо,
/// y вверх, рисунок — от −[markFace] до [markFace], за краем — до
/// ±[markLimit]. В отметках подхода `null` — «мимо» без места.
library;

import 'dart:math' as math;

/// Край рисунка мишени.
const markFace = 1000;

/// Дальше от центра отметку не поставить (сервер отвергнет).
const markLimit = 1500;

/// Отметок меньше — «мало отметок», без вывода о кучности.
const groupingMinMarks = 10;

/// Смещение центра группы меньше — «кучно по центру».
const groupingCentreRadius = 150;

/// Берём не больше стольких последних отметок.
const groupingMaxMarks = 300;

/// Точка отметки.
final class ArrowMark {
  const ArrowMark(this.x, this.y);

  /// Точка, прижатая к [markLimit].
  factory ArrowMark.clamped(num x, num y) => ArrowMark(
    x.round().clamp(-markLimit, markLimit),
    y.round().clamp(-markLimit, markLimit),
  );

  final int x;
  final int y;

  @override
  bool operator ==(Object other) =>
      other is ArrowMark && other.x == x && other.y == y;

  @override
  int get hashCode => Object.hash(x, y);

  @override
  String toString() => 'ArrowMark($x, $y)';
}

/// Отметки подхода из строки (`training_end.marks`); нет — `null`.
List<ArrowMark?>? marksFromWire(Object? v) {
  if (v is! List) return null;
  return [
    for (final m in v)
      if (m is List && m.length == 2 && m[0] is num && m[1] is num)
        ArrowMark.clamped(m[0] as num, m[1] as num)
      else
        null,
  ];
}

/// Отметки подхода в строку; пусто — `null` (подход без отметок).
List<Object?>? marksToWire(List<ArrowMark?>? marks) =>
    marks == null || marks.isEmpty
    ? null
    : [
        for (final m in marks) m == null ? null : [m.x, m.y],
      ];

/// Куда уходит группа.
enum GroupingDirection {
  centre,
  up,
  upRight,
  right,
  downRight,
  down,
  downLeft,
  left,
  upLeft,
}

/// Кучность по отметкам.
final class Grouping {
  const Grouping({
    required this.points,
    required this.misses,
    required this.centre,
    required this.spread,
    required this.direction,
  });

  /// Отметки с местом, свежие последними.
  final List<ArrowMark> points;

  /// «Мимо» без места.
  final int misses;

  /// Средняя точка; `null` — точек нет.
  final ArrowMark? centre;

  /// Средний разброс от [centre] (в тех же тысячных); `null` — точек нет.
  final int? spread;

  /// Куда смещена группа; `null` — мало отметок.
  final GroupingDirection? direction;

  bool get enough => points.length >= groupingMinMarks;
}

/// Считает кучность по отметкам [marks] (по порядку, свежие последними):
/// берёт не больше [groupingMaxMarks] последних.
Grouping groupingOf(Iterable<ArrowMark?> marks) {
  final all = marks.toList();
  final recent = all.length > groupingMaxMarks
      ? all.sublist(all.length - groupingMaxMarks)
      : all;
  final points = recent.whereType<ArrowMark>().toList();
  final misses = recent.length - points.length;
  if (points.isEmpty) {
    return Grouping(
      points: const [],
      misses: misses,
      centre: null,
      spread: null,
      direction: null,
    );
  }
  final cx = points.fold<int>(0, (a, p) => a + p.x) / points.length;
  final cy = points.fold<int>(0, (a, p) => a + p.y) / points.length;
  final spread =
      points.fold<double>(
        0,
        (a, p) => a + math.sqrt(math.pow(p.x - cx, 2) + math.pow(p.y - cy, 2)),
      ) /
      points.length;
  GroupingDirection? direction;
  if (points.length >= groupingMinMarks) {
    if (math.sqrt(cx * cx + cy * cy) < groupingCentreRadius) {
      direction = GroupingDirection.centre;
    } else {
      // Восемь секторов по 45°, «вправо» — от −22,5° до 22,5°.
      final deg = math.atan2(cy, cx) * 180 / math.pi;
      final sector = (((deg + 360 + 22.5) % 360) ~/ 45);
      direction = const [
        GroupingDirection.right,
        GroupingDirection.upRight,
        GroupingDirection.up,
        GroupingDirection.upLeft,
        GroupingDirection.left,
        GroupingDirection.downLeft,
        GroupingDirection.down,
        GroupingDirection.downRight,
      ][sector];
    }
  }
  return Grouping(
    points: points,
    misses: misses,
    centre: ArrowMark.clamped(cx, cy),
    spread: spread.round(),
    direction: direction,
  );
}
