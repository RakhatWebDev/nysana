import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart'
    show PostgrestException, SupabaseClient;

import 'club_repository.dart' show ClubRpc;

/// Why a coach call failed. Codes are the `P0001` exceptions of
/// `20261224000200_coach.sql`.
enum CoachError implements Exception {
  notCoach,
  notShared,
  notMember,
  invalid,
  notFound,
  foreign,
  network,
  unknown;

  static CoachError ofCode(String? code) => switch (code) {
    'club_not_coach' => notCoach,
    'coach_not_shared' => notShared,
    'club_not_found' => notMember,
    'coach_task_invalid' => invalid,
    'coach_task_not_found' => notFound,
    'coach_task_foreign' => foreign,
    _ => unknown,
  };
}

/// A student who shows trainings to the coaches of a club.
final class CoachStudent {
  const CoachStudent({
    required this.userId,
    required this.nysanaNo,
    this.displayName,
    this.withNotes = false,
  });

  factory CoachStudent.fromJson(Map<String, Object?> j) => CoachStudent(
    userId: j['user_id']! as String,
    nysanaNo: j['nysana_no']! as String,
    displayName: j['display_name'] as String?,
    withNotes: j['with_notes'] == true,
  );

  final String userId;
  final String nysanaNo;

  /// `null` when the person hid their name: show [nysanaNo].
  final String? displayName;
  final bool withNotes;

  String get label => displayName ?? nysanaNo;
}

/// What a coach task asks for.
enum CoachTaskKind {
  /// Shoot [CoachTask.arrows] arrows by the due day.
  volume,

  /// [CoachTask.percent] % hits on [CoachTask.targetKey] over at least
  /// [CoachTask.arrows] arrows.
  result,

  /// Do drill [CoachTask.drillId] [CoachTask.times] times.
  drill,

  /// Anything else ([CoachTask.title]); the student marks it done.
  free;

  static CoachTaskKind fromWire(Object? s) =>
      values.firstWhere((v) => v.name == s, orElse: () => free);
}

DateTime _day(Object? s) {
  final d = DateTime.parse(s! as String);
  return DateTime(d.year, d.month, d.day);
}

String _wireDay(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-'
    '${d.month.toString().padLeft(2, '0')}-'
    '${d.day.toString().padLeft(2, '0')}';

/// A task from a coach to a student.
final class CoachTask {
  const CoachTask({
    required this.id,
    required this.clubId,
    required this.studentId,
    required this.kind,
    required this.startsOn,
    required this.dueOn,
    this.coachId,
    this.coachName,
    this.clubName,
    this.title,
    this.arrows,
    this.percent,
    this.targetKey,
    this.drillId,
    this.times,
    this.comment,
    this.doneAt,
  });

  factory CoachTask.fromJson(Map<String, Object?> j) => CoachTask(
    id: j['id']! as String,
    clubId: j['club_id']! as String,
    coachId: j['coach_id'] as String?,
    studentId: j['student_id']! as String,
    coachName: j['coach_name'] as String?,
    clubName: j['club_name'] as String?,
    kind: CoachTaskKind.fromWire(j['kind']),
    title: j['title'] as String?,
    arrows: (j['arrows'] as num?)?.toInt(),
    percent: (j['percent'] as num?)?.toInt(),
    targetKey: j['target_key'] as String?,
    drillId: j['drill_id'] as String?,
    times: (j['times'] as num?)?.toInt(),
    comment: j['comment'] as String?,
    startsOn: _day(j['starts_on']),
    dueOn: _day(j['due_on']),
    doneAt: j['done_at'] == null
        ? null
        : DateTime.parse(j['done_at']! as String),
  );

  final String id;
  final String clubId;
  final String? coachId;
  final String studentId;
  final String? coachName;
  final String? clubName;
  final CoachTaskKind kind;
  final String? title;
  final int? arrows;
  final int? percent;
  final String? targetKey;
  final String? drillId;
  final int? times;
  final String? comment;

  /// First day that counts (local date).
  final DateTime startsOn;

  /// Last day that counts (local date).
  final DateTime dueOn;
  final DateTime? doneAt;

  /// What `coach_task_save` takes.
  Map<String, Object?> toJson() => {
    'id': id,
    'club_id': clubId,
    'student_id': studentId,
    'kind': kind.name,
    'title': title,
    'arrows': arrows,
    'percent': percent,
    'target_key': targetKey,
    'drill_id': drillId,
    'times': times,
    'comment': comment,
    'starts_on': _wireDay(startsOn),
    'due_on': _wireDay(dueOn),
  };

  CoachTask withDone(DateTime? at) => CoachTask(
    id: id,
    clubId: clubId,
    coachId: coachId,
    studentId: studentId,
    coachName: coachName,
    clubName: clubName,
    kind: kind,
    title: title,
    arrows: arrows,
    percent: percent,
    targetKey: targetKey,
    drillId: drillId,
    times: times,
    comment: comment,
    startsOn: startsOn,
    dueOn: dueOn,
    doneAt: at,
  );
}

/// Coaching: a student's share, a coach's students, their trainings
/// (read-only) and tasks.
abstract interface class CoachRepository {
  /// Shows (or hides) the signed-in person's trainings to the coaches of
  /// [clubId]; [notes] also shows notes and match reflections.
  Future<void> setShare(String clubId, {required bool share, bool notes});

  /// Club id → «and my notes», for the clubs the person shares with.
  Future<Map<String, bool>> myShares();

  /// Students of [clubId] who share (coaches only).
  Future<List<CoachStudent>> students(String clubId);

  /// A page of a student's trainings in the `training_pull` format.
  Future<Map<String, Object?>> studentPull(
    String clubId,
    String studentId,
    int after,
    int limit,
  );

  /// Tasks of all club coaches to [studentId], newest due first.
  Future<List<CoachTask>> tasks(String clubId, String studentId);

  /// The signed-in person's tasks from their clubs.
  Future<List<CoachTask>> myTasks();

  Future<void> saveTask(CoachTask task);
  Future<void> deleteTask(String id);
  Future<void> setTaskDone(String id, {required bool done});
}

/// [CoachRepository] over Postgres functions.
final class CoachRpcRepository implements CoachRepository {
  CoachRpcRepository(this._rpc, {this.isNetworkError = _always});

  factory CoachRpcRepository.supabase(
    SupabaseClient client, {
    bool Function(Object error) isNetworkError = _always,
  }) => CoachRpcRepository(
    (fn, params) => client.rpc<Object?>(fn, params: params),
    isNetworkError: isNetworkError,
  );

  final ClubRpc _rpc;
  final bool Function(Object error) isNetworkError;

  static bool _always(Object _) => true;

  Future<Object?> _call(String fn, Map<String, Object?> params) async {
    try {
      return await _rpc(fn, params);
    } on PostgrestException catch (e) {
      throw CoachError.ofCode(e.message);
    } on CoachError {
      rethrow;
    } on TimeoutException {
      throw CoachError.network;
    } catch (e) {
      throw isNetworkError(e) ? CoachError.network : CoachError.unknown;
    }
  }

  List<Map<String, Object?>> _rows(Object? r) => [
    for (final x in (r as List<Object?>? ?? const []))
      (x! as Map).cast<String, Object?>(),
  ];

  @override
  Future<void> setShare(
    String clubId, {
    required bool share,
    bool notes = false,
  }) => _call('coach_share_set', {
    'p_club': clubId,
    'p_share': share,
    'p_notes': notes,
  });

  @override
  Future<Map<String, bool>> myShares() async => {
    for (final r in _rows(await _call('my_coach_shares', const {})))
      r['club_id']! as String: r['with_notes'] == true,
  };

  @override
  Future<List<CoachStudent>> students(String clubId) async => [
    for (final r in _rows(await _call('coach_students', {'p_club': clubId})))
      CoachStudent.fromJson(r),
  ];

  @override
  Future<Map<String, Object?>> studentPull(
    String clubId,
    String studentId,
    int after,
    int limit,
  ) async =>
      ((await _call('coach_student_pull', {
                'p_club': clubId,
                'p_student': studentId,
                'p_after': after,
                'p_limit': limit,
              }))!
              as Map)
          .cast();

  @override
  Future<List<CoachTask>> tasks(String clubId, String studentId) async => [
    for (final r in _rows(
      await _call('coach_tasks', {'p_club': clubId, 'p_student': studentId}),
    ))
      CoachTask.fromJson(r),
  ];

  @override
  Future<List<CoachTask>> myTasks() async => [
    for (final r in _rows(await _call('my_coach_tasks', const {})))
      CoachTask.fromJson(r),
  ];

  @override
  Future<void> saveTask(CoachTask task) =>
      _call('coach_task_save', {'p_task': task.toJson()});

  @override
  Future<void> deleteTask(String id) =>
      _call('coach_task_delete', {'p_id': id});

  @override
  Future<void> setTaskDone(String id, {required bool done}) =>
      _call('coach_task_done', {'p_id': id, 'p_done': done});
}

/// A build without server settings: every call fails with
/// [CoachError.network].
final class UnconfiguredCoachRepository implements CoachRepository {
  const UnconfiguredCoachRepository();

  Never _fail() => throw CoachError.network;

  @override
  Future<void> setShare(
    String clubId, {
    required bool share,
    bool notes = false,
  }) async => _fail();
  @override
  Future<Map<String, bool>> myShares() async => _fail();
  @override
  Future<List<CoachStudent>> students(String clubId) async => _fail();
  @override
  Future<Map<String, Object?>> studentPull(
    String clubId,
    String studentId,
    int after,
    int limit,
  ) async => _fail();
  @override
  Future<List<CoachTask>> tasks(String clubId, String studentId) async =>
      _fail();
  @override
  Future<List<CoachTask>> myTasks() async => _fail();
  @override
  Future<void> saveTask(CoachTask task) async => _fail();
  @override
  Future<void> deleteTask(String id) async => _fail();
  @override
  Future<void> setTaskDone(String id, {required bool done}) async => _fail();
}
