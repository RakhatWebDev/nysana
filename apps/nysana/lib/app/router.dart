import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:nysana_id/nysana_id.dart';

import '../features/training/open_round_screen.dart';
import '../features/training/lessons_screen.dart';
import '../features/training/coach/coach_screens.dart';
import '../features/home/home_screen.dart';
import '../features/tournaments/arena/arena_screen.dart';
import '../features/judge/judge.dart';
import '../features/league/league_screen.dart';
import '../features/profile/add_ward_screen.dart';
import '../features/profile/claim_screen.dart';
import '../features/profile/edit_person_screen.dart';
import '../features/profile/me_screen.dart';
import '../features/profile/nysana_no.dart';
import '../features/profile/onboarding/find_self_screen.dart';
import '../features/profile/public_person_screen.dart';
import '../features/profile/report_screen.dart';
import '../features/profile/sign_in_screen.dart';
import '../features/profile/ward_screen.dart';
import '../features/profile/wards_screen.dart';
import '../features/tournaments/match_screen.dart';
import '../features/tournaments/my_tournament_screen.dart';
import '../features/tournaments/predictors_screen.dart';
import '../features/tournaments/records_screen.dart';
import '../features/tournaments/tournament_screen.dart';
import '../features/tournaments/tournaments_screen.dart';
import '../features/training/club/board_screen.dart';
import '../features/training/club/board_setup_screen.dart';
import '../features/training/club/club_comp_result_screen.dart';
import '../features/training/club/club_event_screen.dart';
import '../features/training/club/club_join_screen.dart';
import '../features/training/club/club_screen.dart';
import '../features/training/club/comp_screen.dart';
import '../features/training/club/comp_setup_screen.dart';
import '../features/training/club/my_club_screen.dart';
import '../features/training/progress_screen.dart';
import '../features/training/journey/journey_screen.dart';
import '../features/training/routine_screen.dart';
import '../features/training/drill_screen.dart';
import '../features/training/drills_screen.dart';
import '../features/training/gear_screen.dart';
import '../features/training/journal_screen.dart';
import '../features/training/session_screen.dart';
import '../features/training/training_screen.dart';
import 'not_found_screen.dart';
import 'shell_scaffold.dart';

/// The app's routes.
///
/// * Five tabs: home, tournaments, training, club and profile.
///   League remains an independent deep-linkable branch, sharing the club
///   tab highlight. Existing club URLs remain unchanged.
/// * Inside the Tournaments tab: `/tournaments/:slug` (a tournament) and
///   `/tournaments/:slug/me` (the athlete in it).
/// * Inside the Training tab: `/training/s/:id` (one training, T15) and
///   `/training/progress` («Мой прогресс», T16), `/training/routine`
///   («Мой ритуал», T29), `/training/drills[/:id]` («Упражнения», T30), `/training/journal`
///   («Журнал», T31).
/// * Outside the shell, without the bottom bar: `/sign-in`, `/p/:no`
///   (a person's public page by Nysana ID number), `/c/:code` (taking a
///   profile with the claim code of an accreditation card), `/records`
///   (country records) and `/match/:slug/:id` (a bracket match's card;
///   `?big=1` — the commentator's mode).
///
/// * Judge mode (T22), outside the shell: `/judge` («Судейство») and
///   `/judge/:assignment/:competition` («Мои мишени», with the bracket)
///   and `/judge/:assignment/:competition/match/:match` (one match).
///
/// Every route is open to a guest; nothing routes on the session. Reserved,
/// not used yet: `/t`, `/a`, and the `/me` children of later
/// tasks. App routes never use the auth callback's query names (`code`,
/// `access_token`, `error`, …).
GoRouter createRouter({String initialLocation = '/'}) => GoRouter(
  initialLocation: initialLocation,
  errorBuilder: (context, state) => const NotFoundScreen(),
  routes: [
    GoRoute(
      path: '/arena',
      builder: (_, _) => const ArenaScreen(),
      routes: [
        GoRoute(
          path: ':slug',
          builder: (_, state) =>
              ArenaTournamentScreen(slug: state.pathParameters['slug']!),
        ),
      ],
    ),
    StatefulShellRoute.indexedStack(
      builder: (context, state, navigationShell) => ShellScaffold(
        navigationShell: navigationShell,
        location: state.uri.path,
      ),
      branches: [
        StatefulShellBranch(
          routes: [GoRoute(path: '/', builder: (_, _) => const HomeScreen())],
        ),
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: '/tournaments',
              builder: (_, _) => const TournamentsScreen(),
              routes: [
                // A tournament by its slug, and the signed-in athlete's own
                // view of it («я в турнире»).
                GoRoute(
                  path: ':slug',
                  builder: (_, state) =>
                      TournamentScreen(slug: state.pathParameters['slug']!),
                  routes: [
                    GoRoute(
                      path: 'me',
                      builder: (_, state) => MyTournamentScreen(
                        slug: state.pathParameters['slug']!,
                      ),
                    ),
                    // «Прогнозисты»: the table of «Кто победит?» votes.
                    GoRoute(
                      path: 'predictors',
                      builder: (_, state) =>
                          PredictorsScreen(slug: state.pathParameters['slug']!),
                    ),
                  ],
                ),
              ],
            ),
          ],
        ),
        StatefulShellBranch(
          routes: [
            GoRoute(path: '/league', builder: (_, _) => const LeagueScreen()),
          ],
        ),
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: '/training',
              // `?start=new|repeat`: Home's start buttons.
              builder: (_, state) =>
                  TrainingScreen(start: state.uri.queryParameters['start']),
              routes: [
                // «Мой прогресс» (T16).
                GoRoute(
                  path: 'progress',
                  builder: (_, _) => const TrainingProgressScreen(),
                ),
                GoRoute(
                  path: 'journey',
                  builder: (_, _) => const JourneyScreen(),
                ),
                // «Мой ритуал» (T29).
                GoRoute(
                  path: 'routine',
                  builder: (_, _) => const RoutineScreen(),
                ),
                // «Моё снаряжение» (T26): a bow, a set, a comparison.
                GoRoute(
                  path: 'gear',
                  builder: (_, _) => const GearScreen(),
                  routes: [
                    GoRoute(
                      path: 'bow/:id',
                      builder: (_, state) =>
                          BowScreen(bowId: state.pathParameters['id']!),
                    ),
                    GoRoute(
                      path: 'set/:id',
                      builder: (_, state) =>
                          ArrowSetScreen(setId: state.pathParameters['id']!),
                    ),
                    GoRoute(
                      path: 'compare',
                      builder: (_, _) => const GearCompareScreen(),
                    ),
                  ],
                ),
                // «Журнал» (T31).
                GoRoute(
                  path: 'journal',
                  builder: (_, _) => const JournalScreen(),
                ),
                // «Упражнения» and one drill (T30).
                GoRoute(
                  path: 'drills',
                  builder: (_, _) => const DrillsScreen(),
                  routes: [
                    GoRoute(
                      path: ':id',
                      builder: (_, state) =>
                          DrillScreen(drillId: state.pathParameters['id']!),
                    ),
                  ],
                ),
                // «Открытый тур» and «Кубок областей» (open round spec).
                GoRoute(
                  path: 'open-round',
                  builder: (_, _) => const OpenRoundScreen(),
                  routes: [
                    GoRoute(
                      path: 'cup',
                      builder: (_, _) => const RegionCupScreen(),
                    ),
                  ],
                ),
                // «Задания тренера» (T21).
                GoRoute(
                  path: 'tasks',
                  builder: (_, _) => const MyTasksScreen(),
                ),
                // A club competition on the leader's phone (T33).
                GoRoute(
                  path: 'comp/:id',
                  builder: (_, state) =>
                      CompScreen(compId: state.pathParameters['id']!),
                ),
                // A shared board on the phone that keeps it.
                GoRoute(
                  path: 'board/:id',
                  builder: (_, state) =>
                      BoardScreen(boardId: state.pathParameters['id']!),
                ),
                // One training: its blocks and the next end (T15).
                GoRoute(
                  path: 's/:id',
                  builder: (_, state) => TrainingSessionScreen(
                    sessionId: state.pathParameters['id']!,
                  ),
                ),
              ],
            ),
          ],
        ),
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: '/me',
              builder: (_, _) => const MeScreen(),
              // Profile's own screens: finding oneself (task 5); a ward and
              // its form, one's own form (`/me/person/<own id>/edit`), the
              // wards and a new one (tasks 6–7).
              routes: [
                // Find oneself in the registry or register (task 5).
                GoRoute(
                  path: 'find',
                  builder: (_, _) => const FindSelfScreen(),
                ),
                // «Сообщить о проблеме» (pilot feedback).
                GoRoute(
                  path: 'report',
                  builder: (_, _) => const ReportScreen(),
                ),
                GoRoute(
                  path: 'wards',
                  builder: (_, _) => const WardsScreen(),
                  routes: [
                    GoRoute(
                      path: 'new',
                      builder: (_, _) => const AddWardScreen(),
                    ),
                  ],
                ),
                GoRoute(
                  path: 'person/:id',
                  builder: (_, state) =>
                      WardScreen(personId: state.pathParameters['id']!),
                  routes: [
                    GoRoute(
                      path: 'edit',
                      builder: (_, state) => EditPersonScreen(
                        personId: state.pathParameters['id']!,
                      ),
                    ),
                    // «Я в турнире» on behalf of a ward (T09).
                    GoRoute(
                      path: 'tournaments/:slug',
                      builder: (_, state) => MyTournamentScreen(
                        slug: state.pathParameters['slug']!,
                        personId: state.pathParameters['id'],
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ],
        ),
        StatefulShellBranch(
          routes: [
            // «Мой клуб» and one club (T32).
            GoRoute(
              path: '/training/club',
              builder: (_, _) => const MyClubScreen(),
              routes: [
                GoRoute(
                  path: ':id',
                  builder: (_, state) =>
                      ClubScreen(clubId: state.pathParameters['id']!),
                  routes: [
                    // A new club competition (T33).
                    GoRoute(
                      path: 'comp',
                      builder: (_, state) => CompSetupScreen(
                        clubId: state.pathParameters['id']!,
                        fromEvent: state.uri.queryParameters['event'],
                      ),
                    ),
                    // A club event (T39).
                    GoRoute(
                      path: 'event/:eventId',
                      builder: (_, state) => ClubEventScreen(
                        clubId: state.pathParameters['id']!,
                        eventId: state.pathParameters['eventId']!,
                      ),
                    ),
                    // A new shared board (pilot prep part 3); `?open=1`
                    // — the weekly open round board.
                    GoRoute(
                      path: 'board',
                      builder: (_, state) => BoardSetupScreen(
                        clubId: state.pathParameters['id']!,
                        openRound: state.uri.queryParameters['open'] == '1',
                      ),
                    ),
                    // A finished competition for every member (T34).
                    GoRoute(
                      path: 'result/:compId',
                      builder: (_, state) => ClubCompResultScreen(
                        compId: state.pathParameters['compId']!,
                      ),
                    ),
                    // «Мои ученики» and one student's card (T21).
                    GoRoute(
                      path: 'students',
                      builder: (_, state) => CoachStudentsScreen(
                        clubId: state.pathParameters['id']!,
                      ),
                    ),
                    GoRoute(
                      path: 'student/:uid',
                      builder: (_, state) => CoachStudentScreen(
                        clubId: state.pathParameters['id']!,
                        studentId: state.pathParameters['uid']!,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ],
        ),
      ],
    ),
    GoRoute(path: '/sign-in', builder: (_, _) => const SignInScreen()),
    // The match card; `?big=1` — the commentator's mode.
    GoRoute(
      path: '/match/:slug/:id',
      builder: (_, state) => MatchScreen(
        slug: state.pathParameters['slug']!,
        matchId: state.pathParameters['id']!,
        big: state.uri.queryParameters['big'] == '1',
      ),
    ),
    // «Рекорды Казахстана»: country records, open to a guest.
    GoRoute(path: '/records', builder: (_, _) => const RecordsScreen()),
    // «Уроки»: video lessons, open to a guest.
    GoRoute(path: '/lessons', builder: (_, _) => const LessonsScreen()),
    GoRoute(
      path: '/judge',
      builder: (_, _) => const JudgeHomeScreen(),
      routes: [
        GoRoute(
          path: ':assignment/:competition',
          builder: (_, state) => JudgeTargetsScreen(
            assignmentId: state.pathParameters['assignment']!,
            competitionId: state.pathParameters['competition']!,
          ),
          routes: [
            GoRoute(
              path: 'match/:match',
              builder: (_, state) => JudgeMatchScreen(
                assignmentId: state.pathParameters['assignment']!,
                competitionId: state.pathParameters['competition']!,
                matchId: state.pathParameters['match']!,
              ),
            ),
          ],
        ),
      ],
    ),
    // The QR or code of a club: ask to join it (T32).
    GoRoute(
      path: '/club/join/:code',
      builder: (_, state) =>
          ClubJoinScreen(code: state.pathParameters['code']!.toUpperCase()),
    ),
    // The QR of an accreditation card: take the profile with its code.
    GoRoute(
      path: '/c/:code',
      builder: (_, state) => ClaimScreen(code: state.pathParameters['code']!),
    ),
    GoRoute(
      path: '/p/:no',
      // The only redirect in the app, and not keyed on the session: a valid
      // number in another form goes to its canonical address
      // (`/p/10001` → `/p/KZ-10001`). An invalid one stays and the page
      // shows its own not-found state.
      redirect: (context, state) {
        final raw = state.pathParameters['no'] ?? '';
        final number = parseNysanaNo(raw);
        if (number == null) return null;
        final canonical = formatNysanaNo(number);
        return raw == canonical ? null : '/p/$canonical';
      },
      builder: (_, state) => PublicPersonScreen(
        number: parseNysanaNo(state.pathParameters['no'] ?? ''),
      ),
    ),
  ],
);

/// The app's one [GoRouter], created once. Tests override it to start
/// elsewhere (`createRouter(initialLocation: …)`).
final routerProvider = Provider<GoRouter>((ref) {
  final router = createRouter();
  ref.onDispose(router.dispose);
  return router;
}, name: 'routerProvider');
