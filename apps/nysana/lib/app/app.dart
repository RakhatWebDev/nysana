import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nysana_competitions/nysana_competitions.dart';
import 'package:nysana_id/nysana_id.dart';
import 'package:nysana_ui/nysana_ui.dart';

import '../l10n/generated/nysana_app_localizations.dart';
import '../shared/club_reminder_sync.dart';
import '../shared/pilot.dart';
import '../shared/preferences.dart';
import '../shared/weekly_summary.dart';
import '../features/profile/claim_screen.dart';
import 'router.dart';

/// Nysana Live: the router, the brand themes and the kk/ru/en strings.
class NysanaApp extends ConsumerWidget {
  const NysanaApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Starts the repository (and with it the Supabase auth subscription) at
    // launch rather than on the first visit to Profile. Listening does not
    // rebuild the app, and the router never watches the session.
    ref.listen(sessionProvider, (_, _) {});
    final router = ref.watch(routerProvider);
    return MaterialApp.router(
      routerConfig: router,
      onGenerateTitle: (context) => NysanaAppLocalizations.of(context).appTitle,
      theme: NysanaTheme.light(),
      darkTheme: NysanaTheme.dark(),
      themeMode: ref.watch(appThemeModeProvider),
      locale: ref.watch(appLocaleProvider),
      // A session ended elsewhere, a failed Google return: one SnackBar.
      // A claim code waiting through a sign-in that left the page.
      // The pilot's screen counter follows the router (anonymous). Club
      // training reminders follow the club schedules (a tap opens the club);
      // the Monday summary follows the diary.
      builder: (context, child) => PilotObserver(
        router: router,
        telemetry: ref.watch(pilotProvider),
        child: IdNoticeListener(
          child: ClubReminderSync(
            onOpen: (path) => unawaited(router.push<void>(path)),
            child: WeeklySummarySync(
              child: PendingClaimCodeRedirect(router: router, child: child!),
            ),
          ),
        ),
      ),
      supportedLocales: NysanaAppLocalizations.supportedLocales,
      localizationsDelegates: const [
        NysanaAppLocalizations.delegate,
        NysanaIdLocalizations.delegate,
        NysanaCompetitionsLocalizations.delegate,
        ...NysanaUiLocalizations.localizationsDelegates,
      ],
    );
  }
}
