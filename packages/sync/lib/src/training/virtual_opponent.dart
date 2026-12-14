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

/// Виртуальный соперник матча: стреляет на уровне стрелка с поправкой
/// ситуации.
final class VirtualOpponent {
  VirtualOpponent({
    required this.scenario,
    required this.level,
    required List<int> zones,
    required this.arrows,
    Random? random,
  }) : zones = List.unmodifiable(zones),
       _random = random ?? Random();

  final MatchScenario scenario;

  /// Доля попаданий стрелка (0..1).
  final double level;

  /// Зоны мишени блока (`[0, 1]` — «попал или нет»).
  final List<int> zones;
  final int arrows;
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
    final half = (scoring.length + 1) ~/ 2;
    final strong =
        scenario == MatchScenario.pressure || scenario == MatchScenario.hold;
    final pool = strong
        ? scoring.sublist(scoring.length - half)
        : scoring.sublist(0, half);
    return (
      hits: null,
      scores: [
        for (var i = 0; i < arrows; i++)
          _random.nextDouble() < p ? pool[_random.nextInt(pool.length)] : 0,
      ],
    );
  }
}
