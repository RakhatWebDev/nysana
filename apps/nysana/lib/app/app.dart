import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nysana_competitions/nysana_competitions.dart';
import 'package:nysana_id/nysana_id.dart';
import 'package:nysana_ui/nysana_ui.dart';

import '../l10n/generated/nysana_app_localizations.dart';
import '../shared/preferences.dart';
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
    return MaterialApp.router(
      routerConfig: ref.watch(routerProvider),
      onGenerateTitle: (context) => NysanaAppLocalizations.of(context).appTitle,
      theme: NysanaTheme.light(),
      darkTheme: NysanaTheme.dark(),
      themeMode: ref.watch(appThemeModeProvider),
      locale: ref.watch(appLocaleProvider),
      // A session ended elsewhere, a failed Google return: one SnackBar.
      builder: (context, child) => IdNoticeListener(child: child!),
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
