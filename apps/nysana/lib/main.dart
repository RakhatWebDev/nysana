import 'dart:developer' as developer;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nysana_club/nysana_club.dart';
import 'package:nysana_competitions/nysana_competitions.dart';
import 'package:flutter_web_plugins/url_strategy.dart';
import 'package:nysana_id/nysana_id.dart';
import 'package:nysana_sync/nysana_sync.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app/app.dart';
import 'features/tournaments/arena/arena_repository.dart';
import 'features/training/coach/coach_providers.dart';
import 'features/judge/judge.dart';
import 'features/training/club/club_providers.dart';
import 'features/training/club/club_records.dart';
import 'features/training/training_providers.dart';
import 'shared/lessons.dart';
import 'shared/open_round.dart';
import 'shared/config.dart';
import 'shared/judge_work.dart';
import 'shared/local_reminders.dart';
import 'shared/pilot.dart';
import 'shared/preferences.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Path URLs on the web: https://<host>/p/KZ-10001, never /#/p/….
  usePathUrlStrategy();
  const config = AppConfig.fromEnvironment();
  // Read before the first frame, so it already has the saved language and
  // theme.
  final prefs = await SharedPreferences.getInstance();
  // One Google adapter per launch, made here and never in a provider or a
  // build method: GIS initialises once per page, so a second adapter would
  // be redirect-only. Only the Supabase backend gets it.
  final GoogleAuthAdapter google = kIsWeb
      ? WebGoogleAuthAdapter(clientId: config.googleWebClientId)
      : MobileGoogleAuthAdapter(
          serverClientId: config.googleWebClientId,
          clientId: defaultTargetPlatform == TargetPlatform.iOS
              ? config.googleIosClientId
              : null,
        );
  if (config.isConfigured) {
    await Supabase.initialize(
      url: config.apiUrl,
      publishableKey: config.anonKey,
    );
  }
  // The pilot's counter, crash records and reports (our own server only).
  // Off for automatic runs (the iPhone tour in CI), which must not count
  // as archers.
  const counted = bool.fromEnvironment('NYSANA_PILOT', defaultValue: true);
  final pilot = config.isConfigured && counted
      ? PilotTelemetry(
          prefs: prefs,
          transport: SupabasePilotTransport(Supabase.instance.client),
          meta: await PilotTelemetry.readMeta(prefs),
        )
      : PilotTelemetry.disabled();
  if (pilot.enabled) {
    final previous = FlutterError.onError;
    FlutterError.onError = (details) {
      pilot.error(details.exception, details.stack);
      previous?.call(details);
    };
    PlatformDispatcher.instance.onError = (error, stack) {
      pilot.error(error, stack);
      // Not handled here: the default report (the console) still runs.
      return false;
    };
  }
  runApp(
    ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        pilotProvider.overrideWithValue(pilot),
        if (config.isConfigured)
          idRepositoryProvider.overrideWith((ref) {
            final repo = BackendIdRepository(
              SupabaseIdBackend(
                Supabase.instance.client,
                google,
                // On the web, Google's page returns to this app's own origin
                // unless NYSANA_OAUTH_REDIRECT_URL says otherwise.
                oauthRedirectTo: kIsWeb
                    ? (config.oauthRedirectUrl.isEmpty
                          ? Uri.base.origin
                          : config.oauthRedirectUrl)
                    : null,
              ),
              onError: (e, st) => developer.log(
                'nysana_id error',
                name: 'nysana_id',
                error: e,
                stackTrace: st,
              ),
            );
            ref.onDispose(repo.dispose);
            return repo;
          })
        else
          // No server settings (CI, a build without defines): a guest-only
          // shell that never touches Supabase.
          idRepositoryProvider.overrideWithValue(
            const UnconfiguredIdRepository(),
          ),
        // Profiles, publication and wards: the same client, or nothing to
        // reach in an unconfigured build.
        if (config.isConfigured)
          profileRepositoryProvider.overrideWith(
            (ref) => SupabaseProfileRepository(
              Supabase.instance.client,
              onError: (e, st) => developer.log(
                'nysana_id error',
                name: 'nysana_id',
                error: e,
                stackTrace: st,
              ),
            ),
          )
        else
          profileRepositoryProvider.overrideWithValue(
            const UnconfiguredProfileRepository(),
          ),
        registryRepositoryProvider.overrideWithValue(
          config.isConfigured
              ? SupabaseRegistryRepository(
                  Supabase.instance.client,
                  onError: (e, st) => developer.log(
                    'nysana_id registry error',
                    name: 'nysana_id',
                    error: e,
                    stackTrace: st,
                  ),
                )
              : const UnconfiguredRegistryRepository(),
        ),
        // Public tournaments and the athlete's own entries (Competitions).
        competitionsRepositoryProvider.overrideWithValue(
          config.isConfigured
              ? SupabaseCompetitionsRepository(
                  Supabase.instance.client,
                  onError: (e, st) => developer.log(
                    'competitions error',
                    name: 'nysana_competitions',
                    error: e,
                    stackTrace: st,
                  ),
                )
              : const UnconfiguredCompetitionsRepository(),
        ),
        if (config.isConfigured)
          arenaRepositoryProvider.overrideWithValue(
            SupabaseArenaRepository(Supabase.instance.client),
          ),
        // Clubs (T32): on the server only.
        if (config.isConfigured)
          clubRepositoryProvider.overrideWithValue(
            ClubRpcRepository.supabase(Supabase.instance.client),
          ),
        // The weekly open round and the regions cup: on the server only.
        if (config.isConfigured)
          openRoundRepositoryProvider.overrideWithValue(
            OpenRoundRpcRepository.supabase(Supabase.instance.client),
          ),
        // Club records: on the server only.
        if (config.isConfigured)
          clubRecordsRepositoryProvider.overrideWithValue(
            ClubRecordsRpcRepository.supabase(Supabase.instance.client),
          ),
        // «Уроки»: on the server only.
        if (config.isConfigured)
          lessonsRepositoryProvider.overrideWithValue(
            RpcLessonsRepository.supabase(Supabase.instance.client),
          ),
        // Coaching (T21): on the server only.
        if (config.isConfigured)
          coachRepositoryProvider.overrideWithValue(
            CoachRpcRepository.supabase(Supabase.instance.client),
          ),
        // Club training reminders: the phone's own notifications (the
        // web shows the schedule only).
        if (!kIsWeb)
          reminderSchedulerProvider.overrideWithValue(LocalReminderScheduler()),
        // The training diary is sent to the same server (T14, T15); a
        // build without server settings keeps it on the phone.
        if (config.isConfigured)
          trainingTransportProvider.overrideWithValue(
            SupabaseTrainingTransport(Supabase.instance.client),
          ),
        // Judge mode (T22): assignments and the sync engine's server.
        if (config.isConfigured) ...[
          judgeWorkRepositoryProvider.overrideWithValue(
            SupabaseJudgeWorkRepository(Supabase.instance.client),
          ),
          judgeServerProvider.overrideWithValue(
            JudgeServer(
              url: config.apiUrl,
              anonKey: config.anonKey,
              client: Supabase.instance.client,
            ),
          ),
        ],
        // Google's UI only when the build has a Google client id; the same
        // adapter the backend uses.
        if (config.isConfigured && config.googleSignInOn(defaultTargetPlatform))
          googleAuthAdapterProvider.overrideWithValue(google),
      ],
      child: const NysanaApp(),
    ),
  );
}
