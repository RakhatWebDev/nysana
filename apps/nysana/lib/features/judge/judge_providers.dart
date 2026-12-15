import 'package:drift_flutter/drift_flutter.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nysana_id/nysana_id.dart';
import 'package:nysana_sync/nysana_sync.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../shared/preferences.dart';
import 'judge_desk.dart';

/// The server the judge's events go to. Null in a build without server
/// settings: judge mode then shows the targets but cannot start work.
final class JudgeServer {
  const JudgeServer({
    required this.url,
    required this.anonKey,
    required this.client,
  });
  final String url;
  final String anonKey;
  final SupabaseClient client;
}

final judgeServerProvider = Provider<JudgeServer?>(
  (ref) => null,
  name: 'judgeServerProvider',
);

/// The judge's queue and received events on the phone: its own database
/// file, `nysana_judge`.
final judgeStoreProvider = FutureProvider<SyncStore>((ref) async {
  final store = await DriftStore.open(
    driftDatabase(
      name: 'nysana_judge',
      web: DriftWebOptions(
        sqlite3Wasm: Uri.parse('/sqlite3.wasm'),
        driftWorker: Uri.parse('/drift_worker.js'),
      ),
    ),
  );
  ref.onDispose(store.close);
  return store;
}, name: 'judgeStoreProvider');

/// `device_platform` of this phone. `NYSANA_JUDGE_PLATFORM` replaces it
/// only for local end-to-end checks in a browser: the server refuses work
/// from the web in v1, and a real web build says so.
String judgePlatform() {
  const forced = String.fromEnvironment('NYSANA_JUDGE_PLATFORM');
  if (forced.isNotEmpty) return forced;
  if (kIsWeb) return 'web';
  return defaultTargetPlatform == TargetPlatform.iOS ? 'ios' : 'android';
}

/// Session secrets of the engine's saved authors (one phone, one judge:
/// in practice only the current one), next to the app's own session.
final class PrefsSessionVault implements SessionVault {
  const PrefsSessionVault(this._prefs);
  final SharedPreferences _prefs;

  static String _key(String userId) => 'nysana.judge.session.$userId';

  @override
  Future<String?> load(String userId) async => _prefs.getString(_key(userId));

  @override
  Future<void> remove(String userId) => _prefs.remove(_key(userId));

  @override
  Future<void> save(String userId, String secret) =>
      _prefs.setString(_key(userId), secret);
}

/// The judge's desk for one tournament; null for a guest or without a
/// server. Widget tests override it with a fake.
final judgeDeskProvider = FutureProvider.family<JudgeDesk?, String>((
  ref,
  tournamentId,
) async {
  final userId = ref.watch(
    sessionProvider.select(
      (s) => switch (s.value) {
        SignedInSession(:final userId) => userId,
        _ => null,
      },
    ),
  );
  final server = ref.watch(judgeServerProvider);
  if (userId == null || server == null) return null;
  final store = await ref.watch(judgeStoreProvider.future);
  final vault = PrefsSessionVault(ref.watch(sharedPreferencesProvider));
  final transport = SupabaseTransport(
    url: server.url,
    anonKey: server.anonKey,
    vault: vault,
  )..attach(userId, server.client);
  final engine = SyncEngine(
    tournamentId: tournamentId,
    store: store,
    transport: transport,
    vault: vault,
  );
  final desk = EngineJudgeDesk(
    engine: engine,
    store: store,
    transport: transport,
    userId: userId,
    platform: judgePlatform(),
    deviceLabel: 'Nysana · ${judgePlatform()}',
  );
  ref.onDispose(() async {
    await desk.close();
    await transport.close();
  });
  return desk;
}, name: 'judgeDeskProvider');
