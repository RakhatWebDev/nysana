import 'package:nysana_club/nysana_club.dart';
import 'package:nysana_sync/nysana_sync.dart';

/// Where a coach task stands.
enum TaskState {
  /// Still time, not met yet.
  open,

  /// Met (or, for a free task, marked done).
  done,

  /// The due day passed, not met: «не успел», no reproach.
  missed,
}

/// A task's progress, computed on the phone from the student's trainings.
final class TaskProgress {
  const TaskProgress({
    required this.value,
    required this.goal,
    required this.state,
    this.arrows,
  });

  /// Arrows shot (volume), % hits (result), times done (drill), 0/1 (free).
  final int value;
  final int goal;
  final TaskState state;

  /// Result tasks: arrows counted on the target so far.
  final int? arrows;

  double get share => goal == 0 ? 0 : (value / goal).clamp(0, 1).toDouble();
}

DateTime _day(DateTime t) {
  final l = t.toLocal();
  return DateTime(l.year, l.month, l.day);
}

/// Progress of [task] by [sessions] and [drills] at [now]. Counts what was
/// done from [CoachTask.startsOn] to [CoachTask.dueOn] (local days).
TaskProgress taskProgress(
  CoachTask task,
  List<TrainingSessionView> sessions,
  List<DrillLogEntry> drills,
  DateTime now,
) {
  bool inWindow(DateTime day) =>
      !day.isBefore(task.startsOn) && !day.isAfter(task.dueOn);

  late final int value;
  late final int goal;
  late final bool met;
  int? counted;
  switch (task.kind) {
    case CoachTaskKind.volume:
      var n = 0;
      for (final v in sessions) {
        if (inWindow(_day(v.session.startedAt))) n += v.arrows;
      }
      value = n;
      goal = task.arrows ?? 0;
      met = n >= goal;
    case CoachTaskKind.result:
      var arrows = 0;
      var hits = 0;
      for (final v in sessions) {
        if (!inWindow(_day(v.session.startedAt))) continue;
        for (final b in v.blocks) {
          if (!b.isScored || b.target?.key != task.targetKey) continue;
          for (final e in b.ends) {
            arrows += e.arrows;
            hits += e.hitCount;
          }
        }
      }
      counted = arrows;
      value = arrows == 0 ? 0 : (hits * 100 / arrows).round();
      goal = task.percent ?? 0;
      met = arrows >= (task.arrows ?? 0) && arrows > 0 && value >= goal;
    case CoachTaskKind.drill:
      value = drills
          .where((d) => d.drillId == task.drillId && inWindow(d.doneOn))
          .length;
      goal = task.times ?? 1;
      met = value >= goal;
    case CoachTaskKind.free:
      value = task.doneAt == null ? 0 : 1;
      goal = 1;
      met = value == 1;
  }
  final state = met
      ? TaskState.done
      : _day(now).isAfter(task.dueOn)
      ? TaskState.missed
      : TaskState.open;
  return TaskProgress(value: value, goal: goal, state: state, arrows: counted);
}
