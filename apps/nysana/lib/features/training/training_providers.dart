import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:nysana_id/nysana_id.dart';
import 'package:nysana_sync/nysana_sync.dart';

import '../../shared/preferences.dart';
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
  );
  ref.onDispose(diary.close);
  if (transport != null) unawaited(diary.sync());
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
final _trainingTickProvider = StreamProvider<int>((ref) async* {
  final diary = await ref.watch(trainingDiaryProvider.future);
  yield 0;
  if (diary == null) return;
  var n = 0;
  await for (final _ in diary.changes) {
    yield ++n;
  }
}, name: '_trainingTickProvider');

/// All trainings, newest first; empty for a guest.
final trainingSessionsProvider = FutureProvider<List<TrainingSessionSummary>>((
  ref,
) async {
  ref.watch(_trainingTickProvider);
  final diary = await ref.watch(trainingDiaryProvider.future);
  return diary == null ? const [] : diary.sessions();
}, name: 'trainingSessionsProvider');

/// One training with its blocks and ends; null when there is none.
final trainingSessionProvider =
    FutureProvider.family<TrainingSessionView?, String>((ref, id) async {
      ref.watch(_trainingTickProvider);
      final diary = await ref.watch(trainingDiaryProvider.future);
      return diary?.session(id);
    }, name: 'trainingSessionProvider');

/// The blocks of the last finished training, for «Повторить тренировку».
final trainingLastPlanProvider = FutureProvider<List<BlockSetup>>((ref) async {
  ref.watch(_trainingTickProvider);
  final diary = await ref.watch(trainingDiaryProvider.future);
  return diary?.lastPlan() ?? const [];
}, name: 'trainingLastPlanProvider');

/// How sending to the server goes.
final trainingSyncStateProvider = StreamProvider<TrainingSyncState>((
  ref,
) async* {
  final diary = await ref.watch(trainingDiaryProvider.future);
  // Without a server nothing is ever sent: no state to show.
  if (diary == null || !diary.autoSync) return;
  yield diary.syncState;
  yield* diary.syncStates;
}, name: 'trainingSyncStateProvider');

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
  ref.watch(_trainingTickProvider);
  final filter = ref.watch(trainingProgressFilterProvider);
  final diary = await ref.watch(trainingDiaryProvider.future);
  return diary?.progress(filter: filter);
}, name: 'trainingProgressProvider');

/// The archer's pre-shot routine (T29); null — none yet, or a guest.
final trainingRoutineProvider = FutureProvider<Routine?>((ref) async {
  ref.watch(_trainingTickProvider);
  final diary = await ref.watch(trainingDiaryProvider.future);
  return diary?.routine();
}, name: 'trainingRoutineProvider');

/// «Показывать на таймере подхода»: the routine strip on the end timer. On
/// by default; kept on the device.
final trainingShowRoutineProvider = NotifierProvider<TrainingShowRoutine, bool>(
  TrainingShowRoutine.new,
  name: 'trainingShowRoutineProvider',
);

class TrainingShowRoutine extends Notifier<bool> {
  static const _key = 'nysana.training.showRoutine';

  @override
  bool build() => ref.watch(sharedPreferencesProvider).getBool(_key) ?? true;

  Future<void> set(bool show) async {
    state = show;
    try {
      await ref.read(sharedPreferencesProvider).setBool(_key, show);
    } catch (_) {
      // Kept for this session.
    }
  }
}

/// «Сделал» marks of the drills (T30), newest first.
final trainingDrillLogProvider = FutureProvider<List<DrillLogEntry>>((
  ref,
) async {
  ref.watch(_trainingTickProvider);
  final diary = await ref.watch(trainingDiaryProvider.future);
  return diary?.drillLog() ?? const [];
}, name: 'trainingDrillLogProvider');

/// «Матчи» on «Мой прогресс» (T31): finished matches of all trainings.
final trainingMatchStatsProvider = FutureProvider<MatchStats>((ref) async {
  final sessions = await ref.watch(trainingSessionsProvider.future);
  return computeMatchStats([for (final s in sessions) s.view]);
}, name: 'trainingMatchStatsProvider');

/// «Журнал» (T31): trainings, their matches and drills, newest first.
final trainingJournalProvider = FutureProvider<List<JournalEntry>>((ref) async {
  final sessions = await ref.watch(trainingSessionsProvider.future);
  final drills = await ref.watch(trainingDrillLogProvider.future);
  return journalEntries([for (final s in sessions) s.view], drills);
}, name: 'trainingJournalProvider');

/// A club competition run from this phone (T33); `null` — none or deleted.
final trainingCompProvider = FutureProvider.family<CompView?, String>((
  ref,
  id,
) async {
  ref.watch(_trainingTickProvider);
  final diary = await ref.watch(trainingDiaryProvider.future);
  return diary?.comp(id);
}, name: 'trainingCompProvider');

/// The club's competitions run from this phone, newest first.
final trainingClubCompsProvider = FutureProvider.family<List<CompView>, String>(
  (ref, clubId) async {
    ref.watch(_trainingTickProvider);
    final diary = await ref.watch(trainingDiaryProvider.future);
    return await diary?.comps(clubId: clubId) ?? const [];
  },
  name: 'trainingClubCompsProvider',
);

/// A shared board run from this phone; `null` — none or deleted.
final trainingBoardProvider = FutureProvider.family<BoardView?, String>((
  ref,
  id,
) async {
  ref.watch(_trainingTickProvider);
  final diary = await ref.watch(trainingDiaryProvider.future);
  return diary?.board(id);
}, name: 'trainingBoardProvider');

/// The club's shared boards run from this phone, newest first.
final trainingClubBoardsProvider =
    FutureProvider.family<List<BoardView>, String>((ref, clubId) async {
      ref.watch(_trainingTickProvider);
      final diary = await ref.watch(trainingDiaryProvider.future);
      return await diary?.boards(clubId: clubId) ?? const [];
    }, name: 'trainingClubBoardsProvider');

/// Takes a photo of the target (T20): the camera on a phone, a file or the
/// camera in a browser. Widget tests override it.
typedef TrainingPhotoPicker = Future<Uint8List?> Function();

final trainingPhotoPickerProvider = Provider<TrainingPhotoPicker>(
  (ref) => _pickTargetPhoto,
  name: 'trainingPhotoPickerProvider',
);

Future<Uint8List?> _pickTargetPhoto() async {
  final x = await ImagePicker().pickImage(
    source: ImageSource.camera,
    maxWidth: 1600,
    maxHeight: 1600,
    imageQuality: 70,
  );
  return x?.readAsBytes();
}

/// The bytes of a target photo: from the phone, else from the server;
/// null when neither has it (yet).
final trainingEndPhotoProvider = FutureProvider.family<Uint8List?, String>((
  ref,
  path,
) async {
  final diary = await ref.watch(trainingDiaryProvider.future);
  return diary?.endPhoto(path);
}, name: 'trainingEndPhotoProvider');
