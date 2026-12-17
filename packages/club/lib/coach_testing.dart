/// An in-memory [CoachRepository] for widget tests.
library;

import 'package:nysana_club/nysana_club.dart';

/// A pretend server: the signed-in person [me], students shared with the
/// coaches of each club, their training rows and tasks.
final class FakeCoachRepository implements CoachRepository {
  FakeCoachRepository({this.me = 'u1'});

  final String me;
  bool offline = false;

  /// Calls, in order: `setShare(club0, true, false)`, `saveTask(…)`, …
  final List<String> calls = [];

  /// Club id → «and my notes» of [me].
  final Map<String, bool> shares = {};

  /// Club id → students the coach [me] sees there.
  final Map<String, List<CoachStudent>> studentsOf = {};

  /// Student id → training rows (`{'table': …, 'row': …}`) in pull order.
  final Map<String, List<Map<String, Object?>>> rowsOf = {};

  /// All tasks, newest first.
  final List<CoachTask> allTasks = [];

  void _guard() {
    if (offline) throw CoachError.network;
  }

  void _requireStudent(String clubId, String studentId) {
    final list = studentsOf[clubId];
    if (list == null) throw CoachError.notCoach;
    if (!list.any((s) => s.userId == studentId)) throw CoachError.notShared;
  }

  @override
  Future<void> setShare(
    String clubId, {
    required bool share,
    bool notes = false,
  }) async {
    _guard();
    calls.add('setShare($clubId, $share, $notes)');
    if (share) {
      shares[clubId] = notes;
    } else {
      shares.remove(clubId);
    }
  }

  @override
  Future<Map<String, bool>> myShares() async {
    _guard();
    return {...shares};
  }

  @override
  Future<List<CoachStudent>> students(String clubId) async {
    _guard();
    return [...studentsOf[clubId] ?? (throw CoachError.notCoach)];
  }

  @override
  Future<Map<String, Object?>> studentPull(
    String clubId,
    String studentId,
    int after,
    int limit,
  ) async {
    _guard();
    _requireStudent(clubId, studentId);
    final rows = rowsOf[studentId] ?? const [];
    final page = rows.skip(after).take(limit).toList();
    return {
      'rows': page,
      'cursor': after + page.length,
      'more': after + page.length < rows.length,
    };
  }

  @override
  Future<List<CoachTask>> tasks(String clubId, String studentId) async {
    _guard();
    _requireStudent(clubId, studentId);
    return [
      for (final t in allTasks)
        if (t.clubId == clubId && t.studentId == studentId) t,
    ];
  }

  @override
  Future<List<CoachTask>> myTasks() async {
    _guard();
    return [
      for (final t in allTasks)
        if (t.studentId == me) t,
    ];
  }

  @override
  Future<void> saveTask(CoachTask task) async {
    _guard();
    _requireStudent(task.clubId, task.studentId);
    calls.add('saveTask(${task.kind.name})');
    allTasks
      ..removeWhere((t) => t.id == task.id)
      ..insert(0, task);
  }

  @override
  Future<void> deleteTask(String id) async {
    _guard();
    calls.add('deleteTask($id)');
    allTasks.removeWhere((t) => t.id == id);
  }

  @override
  Future<void> setTaskDone(String id, {required bool done}) async {
    _guard();
    calls.add('setTaskDone($id, $done)');
    final i = allTasks.indexWhere((t) => t.id == id);
    if (i < 0) throw CoachError.notFound;
    allTasks[i] = allTasks[i].withDone(done ? DateTime.now() : null);
  }
}
