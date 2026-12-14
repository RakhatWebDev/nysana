/// Каталог мишеней тренировок (первая волна, T24): зоны, по которым
/// вводится подход, и подсказки по регламенту. Ключ мишени — это
/// `training_block.discipline_key`.
///
/// Цифры регламента (дистанция, стрел, подходов) — только подсказка:
/// стрелок меняет их в листе блока. Источник — спецификация
/// `docs/superpowers/specs/2026-12-14-training-wave1-design.md`.
library;

/// Положение стрелка в подходе у мишени «Орта Азия».
enum Stance {
  /// Стоя, как обычно.
  standing,

  /// Спиной к мишени, разворот для выстрела.
  turning,

  /// С колена (одного или двух).
  kneeling;

  static Stance? fromWire(Object? s) {
    for (final v in values) {
      if (v.name == s) return v;
    }
    return null;
  }
}

/// Мишень каталога.
final class TrainingTarget {
  const TrainingTarget({
    required this.key,
    required this.zones,
    required this.distanceM,
    required this.arrowsPerEnd,
    required this.ends,
    this.stances = const [],
  });

  /// `discipline_key` блока.
  final String key;

  /// Очки за стрелу по возрастанию, первая — 0 (мимо).
  final List<int> zones;

  /// Обычная дистанция.
  final double distanceM;

  /// Стрел в подходе и подходов по регламенту.
  final int arrowsPerEnd;
  final int ends;

  /// Положения по порядку, каждое — на [endsPerStance] подходов подряд;
  /// пусто — мишень без положений.
  final List<Stance> stances;

  /// Наибольшее очко за стрелу.
  int get maxZone => zones.last;

  /// «Мимо или 1»: подход вводится числом попаданий.
  bool get hitsOnly => maxZone == 1;

  /// Подходов подряд в одном положении.
  int get endsPerStance => stances.isEmpty ? 0 : ends ~/ stances.length;

  /// Положение подхода номер [position] (с 1) по шаблону: по
  /// [endsPerStance] подходов на каждое, дальше по кругу.
  Stance? stanceAt(int position) {
    if (stances.isEmpty || position < 1) return null;
    final i = ((position - 1) ~/ endsPerStance) % stances.length;
    return stances[i];
  }
}

/// Пять мишеней первой волны, в порядке показа.
const trainingTargets = <TrainingTarget>[
  TrainingTarget(
    key: 'jamby',
    zones: [0, 1],
    distanceM: 30,
    arrowsPerEnd: 5,
    ends: 5,
  ),
  // Ключ `qalqan` — казахский Қалқан: так назывался Қалқан до каталога,
  // старые записи остаются верными.
  TrainingTarget(
    key: 'qalqan',
    zones: [0, 1],
    distanceM: 50,
    arrowsPerEnd: 9,
    ends: 7,
  ),
  TrainingTarget(
    key: 'qalqan_tr',
    zones: [0, 1, 2],
    distanceM: 50,
    arrowsPerEnd: 9,
    ends: 7,
  ),
  TrainingTarget(
    key: 'puta',
    zones: [0, 1],
    distanceM: 70,
    arrowsPerEnd: 9,
    ends: 7,
  ),
  TrainingTarget(
    key: 'orta_asia',
    zones: [0, 1, 2, 3, 4, 5],
    distanceM: 40,
    arrowsPerEnd: 7,
    ends: 9,
    stances: [Stance.standing, Stance.turning, Stance.kneeling],
  ),
];

/// Мишень каталога по ключу; своя мишень или неизвестный ключ — `null`.
TrainingTarget? targetOf(String? key) {
  for (final t in trainingTargets) {
    if (t.key == key) return t;
  }
  return null;
}
