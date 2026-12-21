import 'dart:developer' as developer;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_web_plugins/url_strategy.dart';
import 'package:nysana_id/nysana_id.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app/app.dart';
import 'data/lessons_repository.dart';
import 'data/open_round_repository.dart';
import 'data/console_repository.dart';
import 'data/media_repository.dart';
import 'data/prize_repository.dart';
import 'data/protocol_repository.dart';
import 'data/broadcast_repository.dart';
import 'data/operator_repository.dart';
import 'data/participant_lists_repository.dart';
import 'data/pilot_repository.dart';
import 'data/setup_repository.dart';
import 'data/supabase_operator_repository.dart';
import 'data/unconfigured_operator_repository.dart';
import 'shared/config.dart';
import 'shared/preferences.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  usePathUrlStrategy();
  const config = AppConfig.fromEnvironment();
  final prefs = await SharedPreferences.getInstance();
  // One Google adapter per page load (GIS initialises once per page).
  final GoogleAuthAdapter google = WebGoogleAuthAdapter(
    clientId: config.googleWebClientId,
  );
  if (config.isConfigured) {
    await Supabase.initialize(
      url: config.apiUrl,
      publishableKey: config.anonKey,
    );
  }
  void log(Object e, StackTrace st) => developer.log(
    'nysana_admin error',
    name: 'nysana_admin',
    error: e,
    stackTrace: st,
  );
  runApp(
    ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        // Google's button only when the build has a Google client id.
        if (config.isConfigured && config.googleWebClientId.isNotEmpty)
          googleAuthAdapterProvider.overrideWithValue(google),
        if (config.isConfigured) ...[
          idRepositoryProvider.overrideWith((ref) {
            final repo = BackendIdRepository(
              SupabaseIdBackend(
                Supabase.instance.client,
                google,
                oauthRedirectTo: kIsWeb
                    ? (config.oauthRedirectUrl.isEmpty
                          ? Uri.base.origin
                          : config.oauthRedirectUrl)
                    : null,
              ),
              onError: log,
            );
            ref.onDispose(repo.dispose);
            return repo;
          }),
          operatorRepositoryProvider.overrideWithValue(
            SupabaseOperatorRepository(Supabase.instance.client, onError: log),
          ),
          participantListsRepositoryProvider.overrideWithValue(
            SupabaseParticipantListsRepository(
              Supabase.instance.client,
              onError: log,
            ),
          ),
          setupRepositoryProvider.overrideWithValue(
            SupabaseSetupRepository(Supabase.instance.client, onError: log),
          ),
          pilotRepositoryProvider.overrideWithValue(
            SupabasePilotRepository(Supabase.instance.client, onError: log),
          ),
          openRoundAdminRepositoryProvider.overrideWithValue(
            SupabaseOpenRoundAdminRepository(
              Supabase.instance.client,
              onError: log,
            ),
          ),
          lessonsAdminRepositoryProvider.overrideWithValue(
            SupabaseLessonsAdminRepository(
              Supabase.instance.client,
              onError: log,
            ),
          ),
          consoleRepositoryProvider.overrideWithValue(
            SupabaseConsoleRepository(Supabase.instance.client, onError: log),
          ),
          mediaRepositoryProvider.overrideWithValue(
            SupabaseMediaRepository(Supabase.instance.client, onError: log),
          ),
          broadcastRepositoryProvider.overrideWithValue(
            SupabaseBroadcastRepository(Supabase.instance.client, onError: log),
          ),
          protocolRepositoryProvider.overrideWithValue(
            SupabaseProtocolRepository(Supabase.instance.client, onError: log),
          ),
          prizeRepositoryProvider.overrideWithValue(
            SupabasePrizeRepository(Supabase.instance.client, onError: log),
          ),
        ] else ...[
          idRepositoryProvider.overrideWithValue(
            const UnconfiguredIdRepository(),
          ),
          operatorRepositoryProvider.overrideWithValue(
            const UnconfiguredOperatorRepository(),
          ),
          participantListsRepositoryProvider.overrideWithValue(
            const UnconfiguredParticipantListsRepository(),
          ),
          setupRepositoryProvider.overrideWithValue(
            const UnconfiguredSetupRepository(),
          ),
          pilotRepositoryProvider.overrideWithValue(
            const UnconfiguredPilotRepository(),
          ),
          consoleRepositoryProvider.overrideWithValue(
            const UnconfiguredConsoleRepository(),
          ),
        ],
      ],
      child: const AdminApp(),
    ),
  );
}
