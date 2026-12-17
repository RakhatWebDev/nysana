import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:nysana_admin/app/app.dart';
import 'package:nysana_admin/app/router.dart';
import 'package:nysana_admin/data/console_repository.dart';
import 'package:nysana_admin/data/media_repository.dart';
import 'package:nysana_admin/data/prize_repository.dart';
import 'package:nysana_admin/data/lessons_repository.dart';
import 'package:nysana_admin/data/open_round_repository.dart';
import 'package:nysana_admin/data/operator_repository.dart';
import 'package:nysana_admin/data/operator_types.dart';
import 'package:nysana_admin/data/participant_lists_repository.dart';
import 'package:nysana_admin/data/pilot_repository.dart';
import 'package:nysana_admin/data/setup_repository.dart';
import 'package:nysana_admin/shared/config.dart';
import 'package:nysana_admin/shared/files/file_access.dart';
import 'package:nysana_admin/shared/preferences.dart';
import 'package:nysana_id/nysana_id.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_console_repository.dart';
import 'fake_lessons_admin.dart';
import 'fake_open_round_admin.dart';
import 'fake_operator_repository.dart';
import 'fake_participant_lists.dart';
import 'fake_pilot_repository.dart';
import 'fake_setup_repository.dart';

const testConfig = AppConfig(
  apiUrl: 'http://127.0.0.1:54321',
  anonKey: 'test-anon-key',
);

/// An operator with no profile of their own.
const operatorSession = SignedInSession(
  userId: 'op',
  email: 'op@example.kz',
  isOperator: true,
  profile: ProfileNone(),
);

Future<GoRouter> pumpAdmin(
  WidgetTester tester, {
  required IdRepository id,
  OperatorRepository? operator,
  String location = '/requests',
  AppConfig config = testConfig,
  ParticipantListsRepository? lists,
  FileAccess? files,
  SetupRepository? setup,
  ConsoleRepository? console,
  PilotRepository? pilot,
  OpenRoundAdminRepository? openRound,
  MediaRepository? media,
  PrizeRepository? prizes,
  LessonsAdminRepository? lessons,
  bool settle = true,
}) async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  // A wide window: the console is a desktop web page.
  tester.view.physicalSize = const Size(1400, 1000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  late GoRouter router;
  await tester.pumpWidget(
    ProviderScope(
      key: UniqueKey(),
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        idRepositoryProvider.overrideWithValue(id),
        googleAuthAdapterProvider.overrideWithValue(null),
        operatorRepositoryProvider.overrideWithValue(
          operator ?? FakeOperatorRepository(),
        ),
        appConfigProvider.overrideWithValue(config),
        participantListsRepositoryProvider.overrideWithValue(
          lists ?? FakeParticipantListsRepository(),
        ),
        fileAccessProvider.overrideWithValue(files ?? FakeFileAccess()),
        setupRepositoryProvider.overrideWithValue(
          setup ?? FakeSetupRepository(),
        ),
        consoleRepositoryProvider.overrideWithValue(
          console ?? FakeConsoleRepository(),
        ),
        pilotRepositoryProvider.overrideWithValue(
          pilot ?? FakePilotRepository(),
        ),
        openRoundAdminRepositoryProvider.overrideWithValue(
          openRound ?? FakeOpenRoundAdminRepository(),
        ),
        if (media != null) mediaRepositoryProvider.overrideWithValue(media),
        if (prizes != null) prizeRepositoryProvider.overrideWithValue(prizes),
        lessonsAdminRepositoryProvider.overrideWithValue(
          lessons ?? FakeLessonsAdminRepository(),
        ),
        routerProvider.overrideWith((ref) {
          router = createRouter(initialLocation: location);
          ref.onDispose(router.dispose);
          return router;
        }),
      ],
      child: const AdminApp(),
    ),
  );
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
  }
  return router;
}

Object? _fixture(String name) =>
    jsonDecode(File('test/fixtures/$name.json').readAsStringSync());

/// The pending queue as the local Supabase stack returned it.
List<ProfileRequest> fixtureRequests() => [
  for (final r in _fixture('operator_profile_requests')! as List<dynamic>)
    ProfileRequest.fromJson(r as Map<String, dynamic>),
];

/// A person card as the local Supabase stack returned it.
PersonCard fixtureCard() => PersonCard.fromJson(fixtureCardJson());

Map<String, dynamic> fixtureCardJson() =>
    _fixture('operator_person')! as Map<String, dynamic>;
