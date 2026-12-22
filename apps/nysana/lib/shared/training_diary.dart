// The person's training diary, shared by sections: Training writes and
// reads it, Home shows the week and starts a training from it, and the
// weekly summary reminder reads the week. Training re-exports it.

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show AppLifecycleListener;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nysana_id/nysana_id.dart';
import 'package:nysana_sync/nysana_sync.dart';

import 'club_calendar.dart' show clockProvider;
import 'training_store_open.dart';

/// The phone's training diary database, open for the whole app. Widget
/// tests override it with a `MemoryTrainingStore`.
final trainingStoreProvider = FutureProvider<TrainingStore>((ref) async {
  final store = await openTrainingStore();
  ref.onDispose(store.close);
  return store;
}, name: 'trainingStoreProvider');

/// The server of the diary (`training_push` / `training_pull`). Null in a
/// build without server settings and in widget tests: the diary then
/// lives on the phone only.
final trainingTransportProvider = Provider<TrainingTransport?>(
  (ref) => null,
  name: 'trainingTransportProvider',
);

/// The signed-in person's diary; null for a guest. Loading while the
/// stored session is restored. Works offline: writes go to the phone and
/// are sent when the server answers.
final trainingDiaryProvider = FutureProvider<TrainingDiary?>((ref) {
  final owner = ref.watch(
    sessionProvider.select(
      (s) => switch (s.value) {
        null || SessionRestoring() => (restoring: true, userId: null),
        SignedInSession(:final userId) => (restoring: false, userId: userId),
        GuestSession() => (restoring: false, userId: null),
      },
    ),
  );
  if (owner.restoring) return Completer<TrainingDiary?>().future;
  final userId = owner.userId;
  if (userId == null) return null;
  return _openDiary(ref, userId);
}, name: 'trainingDiaryProvider');

Future<TrainingDiary> _openDiary(Ref ref, String userId) async {
  final store = await ref.watch(trainingStoreProvider.future);
  final transport = ref.watch(trainingTransportProvider);
  final diary = TrainingDiary(
    ownerId: userId,
    store: store,
    channel: TrainingChannel(
      ownerId: userId,
      store: store,
      transport: transport ?? const _NoServer(),
    ),
    autoSync: transport != null,
    photos: transport is TrainingPhotoTransport
        ? transport as TrainingPhotoTransport
        : null,
    onError: (e, st) => FlutterError.reportError(
      FlutterErrorDetails(
        exception: e,
        stack: st,
        library: 'nysana training sync',
      ),
    ),
  );
  ref.onDispose(diary.close);
  if (transport != null) {
    unawaited(diary.sync());
    // Back in the app: send what is waiting, and receive what others wrote
    // meanwhile (the copy of a finished club board).
    final life = AppLifecycleListener(
      onResume: () => unawaited(diary.sync(now: true)),
    );
    ref.onDispose(life.dispose);
    // The profile is filled in: the trainings recorded before it go now.
    ref.listen(
      sessionProvider.select(
        (s) => switch (s.value) {
          SignedInSession(profile: ProfileLoaded()) => true,
          _ => false,
        },
      ),
      (_, ready) {
        if (ready) unawaited(diary.sync(now: true));
      },
    );
  }
  return diary;
}

/// A diary without a server: every call is "no network". Never called
/// while auto-sync is off.
final class _NoServer implements TrainingTransport {
  const _NoServer();

  @override
  Future<Map<String, Object?>> pull(String ownerId, int after, int limit) =>
      throw const TransportUnavailable('no server');

  @override
  Future<Map<String, Object?>> push(
    String ownerId,
    Map<String, List<Map<String, Object?>>> changes,
  ) => throw const TransportUnavailable('no server');
}

/// Ticks on every change of the diary (a local write or rows from the
/// server); readers watch it to read again.
final trainingTickProvider = StreamProvider<int>((ref) async* {
  final diary = await ref.watch(trainingDiaryProvider.future);
  yield 0;
  if (diary == null) return;
  var n = 0;
  await for (final _ in diary.changes) {
    yield ++n;
  }
}, name: 'trainingTickProvider');

/// All trainings, newest first; empty for a guest.
final trainingSessionsProvider = FutureProvider<List<TrainingSessionSummary>>((
  ref,
) async {
  ref.watch(trainingTickProvider);
  final diary = await ref.watch(trainingDiaryProvider.future);
  return diary == null ? const [] : diary.sessions();
}, name: 'trainingSessionsProvider');

/// The blocks of the last finished training, for «Повторить тренировку».
final trainingLastPlanProvider = FutureProvider<List<BlockSetup>>((ref) async {
  ref.watch(trainingTickProvider);
  final diary = await ref.watch(trainingDiaryProvider.future);
  return diary?.lastPlan() ?? const [];
}, name: 'trainingLastPlanProvider');

/// This week (Monday to Sunday by the phone's clock, [clockProvider]) for
/// the home screen's «Эта неделя»; an empty week for a guest.
final weekSummaryProvider = FutureProvider<WeekSummary>((ref) async {
  final sessions = await ref.watch(trainingSessionsProvider.future);
  return computeWeekSummary([
    for (final s in sessions) s.view,
  ], at: ref.watch(clockProvider)());
}, name: 'weekSummaryProvider');

/// Which trainings «Мой прогресс» counts for its lines.
final trainingProgressFilterProvider =
    NotifierProvider<_ProgressFilter, ProgressFilter>(
      _ProgressFilter.new,
      name: 'trainingProgressFilterProvider',
    );

class _ProgressFilter extends Notifier<ProgressFilter> {
  @override
  ProgressFilter build() => ProgressFilter.all;

  void set(ProgressFilter f) => state = f;
}

/// «Мой прогресс» now; null for a guest.
final trainingProgressProvider = FutureProvider<TrainingProgress?>((ref) async {
  ref.watch(trainingTickProvider);
  final filter = ref.watch(trainingProgressFilterProvider);
  final diary = await ref.watch(trainingDiaryProvider.future);
  return diary?.progress(filter: filter);
}, name: 'trainingProgressProvider');
