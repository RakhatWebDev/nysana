import 'dart:math';

import 'diary.dart';
import 'match.dart';
import 'progress.dart';

/// Меньше стольких стрел за окно — уровень стрелка неизвестен, его
/// спрашивают («Сколько из N ты обычно попадаешь?»).
const archerLevelMinArrows = 30;

/// Уровень стрелка для виртуального соперника: доля попавших стрел (0..1)
/// в блоках с подходами и матчах на мишени [targetKey] и дистанции
/// [distanceM] за последние [progressWindowDays] дней до [now]. Меньше
/// [archerLevelMinArrows] стрел — `null`. Стрелы соперника не считаются.
double? archerLevel(
  List<TrainingSessionView> sessions, {
  required String? targetKey,
  required double? distanceM,
  required DateTime now,
}) {
  final from = now.subtract(const Duration(days: progressWindowDays));
  var arrows = 0;
  var hits = 0;
  for (final v in sessions) {
    if (v.session.startedAt.isBefore(from)) continue;
    for (final b in v.blocks) {
      if (!b.isScored ||
          b.disciplineKey != targetKey ||
          b.distanceM != distanceM) {
        continue;
      }
      for (final e in b.ends) {
        arrows += e.arrows;
        hits += e.hitCount;
      }
    }
  }
  if (arrows < archerLevelMinArrows) return null;
  return hits / arrows;
}

/// Сколько стрел стрелка попало в каждую зону (> 0) мишени [targetKey] на
/// дистанции [distanceM] за последние [progressWindowDays] дней: по ним
/// виртуальный соперник выбирает, куда попасть. Стрелы соперника и
/// мишени «попал или нет» не считаются.
Map<int, int> archerZones(
  List<TrainingSessionView> sessions, {
  required String? targetKey,
  required double? distanceM,
  required DateTime now,
}) {
  final from = now.subtract(const Duration(days: progressWindowDays));
  final counts = <int, int>{};
  for (final v in sessions) {
    if (v.session.startedAt.isBefore(from)) continue;
    for (final b in v.blocks) {
      if (!b.isScored ||
          b.disciplineKey != targetKey ||
          b.distanceM != distanceM) {
        continue;
      }
      for (final e in b.ends) {
        for (final x in e.scores ?? const <int>[]) {
          if (x > 0) counts[x] = (counts[x] ?? 0) + 1;
        }
      }
    }
  }
  return counts;
}

/// Зерно случайности подхода [end] матча [blockId]: подход виртуального
/// соперника вытягивается один раз — вернувшись на экран, стрелок видит
/// тот же, а не перетягивает до удобного. FNV-1a, одинаково на всех
/// платформах.
int virtualSeed(String blockId, int end) {
  var h = 0x811c9dc5;
  for (final c in '$blockId#$end'.codeUnits) {
    h = ((h ^ c) * 0x01000193) & 0xffffffff;
  }
  return h;
}

/// Виртуальный соперник матча: стреляет на уровне стрелка с поправкой
/// ситуации.
final class VirtualOpponent {
  VirtualOpponent({
    required this.scenario,
    required this.level,
    required List<int> zones,
    required this.arrows,
    Map<int, int> zoneCounts = const {},
    Random? random,
  }) : zones = List.unmodifiable(zones),
       zoneCounts = Map.unmodifiable(zoneCounts),
       _random = random ?? Random();

  final MatchScenario scenario;

  /// Доля попаданий стрелка (0..1).
  final double level;

  /// Зоны мишени блока (`[0, 1]` — «попал или нет»).
  final List<int> zones;
  final int arrows;

  /// Куда попадает стрелок ([archerZones]); пусто — во все зоны поровну.
  final Map<int, int> zoneCounts;
  final Random _random;

  /// Стартовая разница по ситуации: «догоняю» −3 (−2 задаётся явно в
  /// [MatchSetup.startDiff]), «удержи» +2.
  int get startDiff => switch (scenario) {
    MatchScenario.catchUp => -3,
    MatchScenario.hold => 2,
    _ => 0,
  };

  /// Лишних попаданий за подход сверх уровня стрелка.
  double get _bonus => switch (scenario) {
    MatchScenario.pressure => 1.5,
    MatchScenario.hold => 1.0,
    _ => 0,
  };

  /// Вероятность попадания одной стрелы.
  double get hitChance =>
      (level + _bonus / arrows).clamp(0.05, 0.98).toDouble();

  bool get _hitsOnly => zones.length == 2 && zones[0] == 0 && zones[1] == 1;

  /// Подход соперника: попадания (мишень «попал или нет») или очки стрел.
  ({int? hits, List<int>? scores}) nextEnd() {
    final p = hitChance;
    if (_hitsOnly) {
      var hits = 0;
      for (var i = 0; i < arrows; i++) {
        if (_random.nextDouble() < p) hits++;
      }
      return (hits: hits, scores: null);
    }
    final scoring = [
      for (final z in zones)
        if (z > 0) z,
    ];
    // Зона попадания — как у стрелка; «давит» и «удержи» берут лучшую из
    // двух, то есть целят выше его обычного.
    final weights = [
      for (final z in scoring) zoneCounts.isEmpty ? 1 : (zoneCounts[z] ?? 0),
    ];
    final total = weights.fold(0, (a, b) => a + b);
    int zone() {
      if (total == 0) return scoring[_random.nextInt(scoring.length)];
      var r = _random.nextInt(total);
      for (var i = 0; i < scoring.length; i++) {
        r -= weights[i];
        if (r < 0) return scoring[i];
      }
      return scoring.last;
    }

    final strong =
        scenario == MatchScenario.pressure || scenario == MatchScenario.hold;
    return (
      hits: null,
      scores: [
        for (var i = 0; i < arrows; i++)
          _random.nextDouble() < p
              ? (strong ? max(zone(), zone()) : zone())
              : 0,
      ],
    );
  }
}
