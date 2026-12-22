import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nysana_club/nysana_club.dart';
import 'package:nysana_id/nysana_id.dart';
import 'package:nysana_sync/nysana_sync.dart';

/// Coaching on the server (T21). A build without server settings and
/// widget tests override it; unset, every call fails as offline.
final coachRepositoryProvider = Provider<CoachRepository>(
  (ref) => const UnconfiguredCoachRepository(),
  name: 'coachRepositoryProvider',
);

final _signedInProvider = Provider<bool>(
  (ref) => ref.watch(sessionProvider.select((s) => s.value is SignedInSession)),
);

/// Club id → «and my notes» for the clubs where the person shows their
/// trainings to the coaches.
final myCoachSharesProvider = FutureProvider.autoDispose<Map<String, bool>>((
  ref,
) {
  if (!ref.watch(_signedInProvider)) return const {};
  return ref.watch(coachRepositoryProvider).myShares();
}, name: 'myCoachSharesProvider');

/// Students of a club who share (the coach's «Мои ученики»).
final coachStudentsProvider = FutureProvider.autoDispose
    .family<List<CoachStudent>, String>(
      (ref, clubId) => ref.watch(coachRepositoryProvider).students(clubId),
      name: 'coachStudentsProvider',
    );

/// A student's trainings read for the coach: (club id, student id).
typedef StudentKey = (String clubId, String studentId);

/// What a coach sees of a student: trainings with blocks and ends and the
/// drill log. Kept in memory only, read again on every open.
typedef StudentData = ({
  List<TrainingSessionView> sessions,
  List<DrillLogEntry> drills,
});

final class _StudentTransport implements TrainingTransport {
  _StudentTransport(this._repo, this._club);

  final CoachRepository _repo;
  final String _club;

  @override
  Future<Map<String, Object?>> pull(
    String ownerId,
    int after,
    int limit,
  ) async {
    try {
      return await _repo.studentPull(_club, ownerId, after, limit);
    } on CoachError catch (e) {
      if (e == CoachError.network) throw const TransportUnavailable('offline');
      rethrow;
    }
  }

  @override
  Future<Map<String, Object?>> push(
    String ownerId,
    Map<String, List<Map<String, Object?>>> changes,
  ) async => const {'rejected': <Object?>[]};
}

final studentDataProvider = FutureProvider.autoDispose
    .family<StudentData, StudentKey>((ref, key) async {
      final (clubId, studentId) = key;
      final store = MemoryTrainingStore();
      final diary = TrainingDiary(
        ownerId: studentId,
        store: store,
        channel: TrainingChannel(
          ownerId: studentId,
          store: store,
          transport: _StudentTransport(
            ref.watch(coachRepositoryProvider),
            clubId,
          ),
        ),
        autoSync: false,
      );
      try {
        final report = await diary.sync();
        // The student took the access back, and other refusals: said as such.
        if (report?.error case (final e, final st)?) {
          Error.throwWithStackTrace(e, st);
        }
        if (report?.offline ?? false) throw CoachError.network;
        return (
          sessions: [for (final s in await diary.sessions()) s.view],
          drills: await diary.drillLog(),
        );
      } finally {
        await diary.close();
      }
    }, name: 'studentDataProvider');

/// Tasks of all club coaches to a student.
final studentTasksProvider = FutureProvider.autoDispose
    .family<List<CoachTask>, StudentKey>(
      (ref, key) => ref.watch(coachRepositoryProvider).tasks(key.$1, key.$2),
      name: 'studentTasksProvider',
    );

/// The signed-in person's tasks from their coaches; empty when offline.
final myCoachTasksProvider = FutureProvider.autoDispose<List<CoachTask>>((
  ref,
) async {
  if (!ref.watch(_signedInProvider)) return const [];
  return ref.watch(coachRepositoryProvider).myTasks();
}, name: 'myCoachTasksProvider');
