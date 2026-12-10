import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nysana_id/nysana_id.dart';
import 'package:nysana_ui/nysana_ui.dart';

import '../l10n/generated/admin_localizations.dart';
import '../shared/preferences.dart';
import 'router.dart';

/// Nysana Admin: the operator's web console.
class AdminApp extends ConsumerWidget {
  const AdminApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Start the session subscription at launch.
    ref.listen(sessionProvider, (_, _) {});
    return MaterialApp.router(
      routerConfig: ref.watch(routerProvider),
      onGenerateTitle: (context) => AdminLocalizations.of(context).appTitle,
      theme: NysanaTheme.light(),
      darkTheme: NysanaTheme.dark(),
      themeMode: ref.watch(appThemeModeProvider),
      // Shows why a session ended (expired, a failed Google return).
      builder: (context, child) => IdNoticeListener(child: child!),
      locale: ref.watch(appLocaleProvider),
      supportedLocales: AdminLocalizations.supportedLocales,
      localizationsDelegates: const [
        AdminLocalizations.delegate,
        NysanaIdLocalizations.delegate,
        ...NysanaUiLocalizations.localizationsDelegates,
      ],
    );
  }
}
