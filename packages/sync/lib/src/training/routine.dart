/// Пределы ритуала (миграция 20261216000100).
const minRoutineSteps = 1;
const maxRoutineSteps = 8;
const maxRoutineStepTitleLength = 60;
const maxRoutineStepSeconds = 60;
const maxAnchorPhraseLength = 120;

/// Шаг ритуала перед выстрелом: название и, по желанию, секунды.
final class RoutineStep {
  const RoutineStep({required this.title, this.seconds});

  final String title;
  final int? seconds;

  /// Шаг из строки `steps`; не объект или без названия — `null`.
  static RoutineStep? fromWire(Object? v) {
    if (v is! Map) return null;
    final title = v['title'];
    if (title is! String) return null;
    final s = v['seconds'];
    return RoutineStep(title: title, seconds: s is num ? s.toInt() : null);
  }

  Map<String, Object?> toWire() => {'title': title, 'seconds': seconds};

  @override
  bool operator ==(Object other) =>
      other is RoutineStep && other.title == title && other.seconds == seconds;

  @override
  int get hashCode => Object.hash(title, seconds);

  @override
  String toString() => 'RoutineStep($title, $seconds)';
}

/// Ритуал стрелка (строка `training_routine`): шаги и фраза-якорь.
final class Routine {
  const Routine({required this.id, required this.steps, this.anchorPhrase});

  final String id;
  final List<RoutineStep> steps;
  final String? anchorPhrase;
}

/// Отметка «Сделал» упражнения библиотеки (строка `training_drill_log`).
final class DrillLogEntry {
  const DrillLogEntry({
    required this.id,
    required this.drillId,
    required this.doneOn,
    this.sessionId,
  });

  final String id;

  /// Id карточки упражнения (`assets/training/drills.json`).
  final String drillId;

  /// День (местная полночь).
  final DateTime doneOn;

  /// Тренировка, на которой сделано, или `null`.
  final String? sessionId;
}
