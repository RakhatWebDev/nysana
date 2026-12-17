import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../features/lessons/lessons_screen.dart';
import '../features/lists/import_screen.dart';
import '../features/lists/list_screen.dart';
import '../features/lists/lists_screen.dart';
import '../features/people/people_screen.dart';
import '../features/pilot/pilot_screen.dart';
import '../features/people/person_screen.dart';
import '../features/requests/requests_screen.dart';
import '../features/console/console_list_screen.dart';
import '../features/console/console_screen.dart';
import '../features/tournaments/setup_screen.dart';
import '../features/tournaments/tournaments_screen.dart';
import '../data/operator_types.dart';
import 'admin_shell.dart';

/// Every route sits inside [AdminShell], which shows sign-in, "not an
/// operator" or the console by the session. No redirect is keyed on the
/// session, so a link opened before sign-in still lands where it pointed.
GoRouter createRouter({String initialLocation = '/requests'}) => GoRouter(
  initialLocation: initialLocation,
  redirect: (context, state) => state.uri.path == '/' ? '/requests' : null,
  routes: [
    ShellRoute(
      builder: (context, state, child) =>
          AdminShell(location: state.uri.path, child: child),
      routes: [
        GoRoute(path: '/', redirect: (_, _) => '/requests'),
        GoRoute(
          path: '/requests',
          builder: (_, state) => RequestsScreen(
            status: switch (state.uri.queryParameters['status']) {
              'approved' => RequestStatus.approved,
              'rejected' => RequestStatus.rejected,
              _ => RequestStatus.pending,
            },
          ),
        ),
        GoRoute(
          path: '/people',
          builder: (_, state) =>
              PeopleScreen(query: state.uri.queryParameters['q'] ?? ''),
          routes: [
            GoRoute(
              path: ':id',
              builder: (_, state) =>
                  PersonScreen(personId: state.pathParameters['id']!),
            ),
          ],
        ),
        GoRoute(
          path: '/tournaments',
          builder: (_, _) => const TournamentsScreen(),
          routes: [
            GoRoute(
              path: ':id',
              builder: (_, state) =>
                  SetupScreen(tournamentId: state.pathParameters['id']!),
            ),
          ],
        ),
        GoRoute(
          path: '/console',
          builder: (_, _) => const ConsoleListScreen(),
          routes: [
            GoRoute(
              path: ':id',
              builder: (_, state) =>
                  ConsoleScreen(competitionId: state.pathParameters['id']!),
            ),
          ],
        ),
        // «Пилот»: reports, crashes, the weekly counter.
        GoRoute(
          path: '/pilot',
          builder: (_, state) => PilotScreen(
            tab: PilotTab.fromQuery(state.uri.queryParameters['tab']),
          ),
        ),
        // «Уроки»: video lessons of the app.
        GoRoute(path: '/lessons', builder: (_, _) => const LessonsScreen()),
        GoRoute(
          path: '/lists',
          builder: (_, _) => const ListsScreen(),
          routes: [
            GoRoute(path: 'new', builder: (_, _) => const ImportScreen()),
            GoRoute(
              path: ':id',
              builder: (_, state) =>
                  ListScreen(listId: state.pathParameters['id']!),
            ),
          ],
        ),
      ],
    ),
  ],
);

final routerProvider = Provider<GoRouter>((ref) {
  final router = createRouter();
  ref.onDispose(router.dispose);
  return router;
}, name: 'routerProvider');
