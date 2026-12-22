import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:nysana/app/app.dart';
import 'package:nysana/app/router.dart';
import 'package:nysana/features/training/coach/coach_providers.dart';
import 'package:nysana/features/training/club/club_providers.dart';
import 'package:nysana/features/training/score_pads.dart';
import 'package:nysana/features/training/training_providers.dart';
import 'package:nysana/shared/config.dart';
import 'package:nysana/shared/open_round.dart';
import 'package:nysana/shared/preferences.dart';
import 'package:nysana_club/nysana_club.dart';
import 'package:nysana_club/coach_testing.dart';
import 'package:nysana_club/testing.dart';
import 'package:nysana_competitions/nysana_competitions.dart';
import 'package:nysana_competitions/testing.dart';
import 'package:nysana_id/nysana_id.dart';
import 'package:nysana_id/testing.dart';
import 'package:nysana_sync/nysana_sync.dart';
import 'package:nysana_ui/nysana_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A configured build. It never reaches a server: tests override the
/// repository with a fake.
const testConfig = AppConfig(
  apiUrl: 'http://127.0.0.1:54321',
  anonKey: 'test-anon-key',
  publicUrl: 'https://nysana.test',
);

/// The running app of a widget test.
final class AppHarness {
  AppHarness._(this.router, this.prefs);

  final GoRouter router;
  final SharedPreferences prefs;

  /// The location of the top route (a pushed one included).
  String get location => router.state.uri.toString();
}

/// Pumps [NysanaApp] on [location] with [id] as the repository, [registry]
/// (a [FakeRegistryRepository] by default), [profile] (an empty
/// [FakeProfileRepository] by default), [competitions] (an empty
/// [FakeCompetitionsRepository] by default), [google] (none by default)
/// [training] (the diary's store; a new in-memory one by default) and
/// [club] (an empty [FakeClubRepository] by default) and [coach] (an
/// empty [FakeCoachRepository] by default).
///
/// A first launch starts from the preferences in [saved]. With [relaunch],
/// the previous app is torn down and the preferences store it wrote is
/// read again, as after a restart.
///
/// [retry] goes to the ProviderScope: a test that makes a provider fail
/// passes `(_, _) => null`.
///
/// Only pumps one frame: the caller pumps further (`pump()` while a spinner
/// may be visible, else `pumpAndSettle()`).
Future<AppHarness> pumpApp(
  WidgetTester tester, {
  required IdRepository id,
  ProfileRepository? profile,
  RegistryRepository? registry,
  CompetitionsRepository? competitions,
  GoogleAuthAdapter? google,
  TrainingStore? training,
  ClubRepository? club,
  CoachRepository? coach,
  OpenRoundRepository? openRound,
  String location = '/',
  AppConfig config = testConfig,
  Map<String, Object> saved = const {},
  bool relaunch = false,
  Duration? Function(int retryCount, Object error)? retry,
  List<Override> overrides = const [],
}) async {
  resetDoubleTapGuard();
  if (relaunch) {
    await tester.pumpWidget(const SizedBox.shrink());
    SharedPreferences.resetStatic();
  } else {
    SharedPreferences.setMockInitialValues(saved);
  }
  final prefs = await SharedPreferences.getInstance();
  late GoRouter router;
  await tester.pumpWidget(
    ProviderScope(
      // A new scope per pump: a second pumpApp in one test starts afresh.
      key: UniqueKey(),
      retry: retry,
      overrides: [
        ...overrides,
        sharedPreferencesProvider.overrideWithValue(prefs),
        idRepositoryProvider.overrideWithValue(id),
        profileRepositoryProvider.overrideWithValue(
          profile ?? FakeProfileRepository(),
        ),
        registryRepositoryProvider.overrideWithValue(
          registry ?? FakeRegistryRepository(),
        ),
        competitionsRepositoryProvider.overrideWithValue(
          competitions ?? FakeCompetitionsRepository(),
        ),
        googleAuthAdapterProvider.overrideWithValue(google),
        clubRepositoryProvider.overrideWithValue(club ?? FakeClubRepository()),
        coachRepositoryProvider.overrideWithValue(
          coach ?? FakeCoachRepository(),
        ),
        // No server by default: the open round card stays hidden.
        openRoundRepositoryProvider.overrideWithValue(
          openRound ?? const UnconfiguredOpenRoundRepository(),
        ),
        // The diary on the phone: in memory (no server, no auto-send).
        trainingStoreProvider.overrideWith(
          (ref) async => training ?? MemoryTrainingStore(),
        ),
        appConfigProvider.overrideWithValue(config),
        routerProvider.overrideWith((ref) {
          router = createRouter(initialLocation: location);
          ref.onDispose(router.dispose);
          return router;
        }),
      ],
      child: const NysanaApp(),
    ),
  );
  return AppHarness._(router, prefs);
}

/// The bottom bar tab labelled [label].
Finder tab(String label) => find.descendant(
  of: find.byType(NysanaBottomBar),
  matching: find.text(label),
);

/// The ru tab labels, in bar order.
const ruTabs = ['Главная', 'Турниры', 'Тренировки', 'Мой клуб', 'Профиль'];

/// A public page for [number] (`person_public`), with a ru name.
PublicPerson publicPerson(
  int number, {
  String ru = 'Тестов Айдар',
  String? country = 'KZ',
  bool isMinor = false,
}) => PublicPerson(
  nysanaNo: number,
  nysanaNoText: formatNysanaNo(number),
  displayNameKk: ru,
  displayNameRu: ru,
  displayNameEn: 'Testov Aidar',
  country: country,
  isMinor: isMinor,
);

/// Profiles with public pages for KZ-10001 and KZ-0042.
FakeProfileRepository publicProfiles() => FakeProfileRepository()
  ..publicPeople[10001] = publicPerson(10001)
  ..publicPeople[42] = publicPerson(42);
