import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:nysana_id/nysana_id.dart';
import 'package:nysana_ui/nysana_ui.dart';

import '../data/operator_repository.dart';
import '../data/pilot_repository.dart';
import '../data/providers.dart';
import '../features/console/console_list_screen.dart';
import '../features/auth/denied_screen.dart';
import '../features/auth/sign_in_screen.dart';
import '../l10n/generated/admin_localizations.dart';
import '../shared/preferences.dart';

/// The frame of every route. By the session: a spinner while it is read,
/// sign-in for a guest, "not an operator" for anyone else, and for an
/// operator the console: a side rail (Requests with the pending count,
/// People) and a top bar (language, refresh, sign-out).
class AdminShell extends ConsumerWidget {
  const AdminShell({super.key, required this.location, required this.child});

  /// The current path, for the selected rail item.
  final String location;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return switch (ref.watch(sessionProvider)) {
      AsyncError() => Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(NysanaSpacing.xl),
            child: ErrorBanner(onRetry: () => ref.invalidate(sessionProvider)),
          ),
        ),
      ),
      AsyncData(value: GuestSession()) => const SignInScreen(),
      AsyncData(value: SignedInSession(profile: ProfileFailed(:final error))) =>
        Scaffold(
          body: Center(
            child: Padding(
              padding: const EdgeInsets.all(NysanaSpacing.xl),
              child: ErrorBanner(
                message: NysanaIdLocalizations.of(context).message(error),
                onRetry: () =>
                    unawaited(ref.read(idRepositoryProvider).refresh()),
              ),
            ),
          ),
        ),
      // The operator flag is known once the profile read is done.
      AsyncData(
        value: SignedInSession(
          profile: ProfileNone() || ProfileLoaded(),
          :final isOperator,
          :final email,
        ),
      ) =>
        isOperator
            ? _Console(location: location, email: email, child: child)
            : _StaffGate(location: location, email: email, child: child),
      _ => const Scaffold(body: Center(child: CircularProgressIndicator())),
    };
  }
}

class _Console extends ConsumerWidget {
  const _Console({
    required this.location,
    required this.email,
    required this.child,
  });

  final String location;
  final String? email;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AdminLocalizations.of(context);
    final selected = location.startsWith('/lessons')
        ? 6
        : location.startsWith('/pilot')
        ? 5
        : location.startsWith('/console')
        ? 4
        : location.startsWith('/tournaments')
        ? 3
        : location.startsWith('/lists')
        ? 2
        : location.startsWith('/people')
        ? 1
        : 0;
    final pending = ref.watch(pendingCountProvider).value;
    final pilotOpen = ref.watch(pilotOpenCountProvider).value;
    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.appTitle),
        actions: [
          IconButton(
            tooltip: l10n.refresh,
            icon: const Icon(Icons.refresh),
            onPressed: () => invalidateOperatorData(ref),
          ),
          const LanguageMenu(),
          PopupMenuButton<void>(
            tooltip: l10n.signOut,
            icon: const Icon(Icons.account_circle_outlined),
            itemBuilder: (context) => [
              if (email != null)
                PopupMenuItem<void>(
                  enabled: false,
                  child: Text(l10n.signedInAs(email!)),
                ),
              PopupMenuItem<void>(
                onTap: () =>
                    unawaited(ref.read(idRepositoryProvider).signOut()),
                child: Text(l10n.signOut),
              ),
            ],
          ),
        ],
      ),
      body: Row(
        children: [
          NavigationRail(
            selectedIndex: selected,
            labelType: NavigationRailLabelType.all,
            onDestinationSelected: (i) => context.go(
              const [
                '/requests',
                '/people',
                '/lists',
                '/tournaments',
                '/console',
                '/pilot',
                '/lessons',
              ][i],
            ),
            destinations: [
              NavigationRailDestination(
                icon: _PendingBadge(
                  count: pending,
                  child: const Icon(Icons.inbox_outlined),
                ),
                selectedIcon: _PendingBadge(
                  count: pending,
                  child: const Icon(Icons.inbox),
                ),
                label: Text(l10n.navRequests),
              ),
              NavigationRailDestination(
                icon: const Icon(Icons.people_outline),
                selectedIcon: const Icon(Icons.people),
                label: Text(l10n.navPeople),
              ),
              NavigationRailDestination(
                icon: const Icon(Icons.list_alt_outlined),
                selectedIcon: const Icon(Icons.list_alt),
                label: Text(l10n.navLists),
              ),
              NavigationRailDestination(
                icon: const Icon(Icons.emoji_events_outlined),
                selectedIcon: const Icon(Icons.emoji_events),
                label: Text(l10n.navTournaments),
              ),
              NavigationRailDestination(
                icon: const Icon(Icons.gavel_outlined),
                selectedIcon: const Icon(Icons.gavel),
                label: Text(l10n.navConsole),
              ),
              NavigationRailDestination(
                icon: _PendingBadge(
                  count: pilotOpen,
                  child: const Icon(Icons.feedback_outlined),
                ),
                selectedIcon: _PendingBadge(
                  count: pilotOpen,
                  child: const Icon(Icons.feedback),
                ),
                label: Text(l10n.navPilot),
              ),
              NavigationRailDestination(
                icon: const Icon(Icons.ondemand_video_outlined),
                selectedIcon: const Icon(Icons.ondemand_video),
                label: Text(l10n.navLessons),
              ),
            ],
          ),
          const VerticalDivider(width: NysanaSizes.borderWidth),
          Expanded(child: child),
        ],
      ),
    );
  }
}

/// Someone who is not an operator: the console of their tournaments when
/// they hold a console role there (director, technical delegate, head
/// judge, chief secretary), otherwise "not an operator".
class _StaffGate extends ConsumerWidget {
  const _StaffGate({
    required this.location,
    required this.email,
    required this.child,
  });

  final String location;
  final String? email;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AdminLocalizations.of(context);
    return switch (ref.watch(consoleTournamentsProvider)) {
      AsyncData(value: OpOk(:final value)) when value.isNotEmpty => Scaffold(
        appBar: AppBar(
          title: Text(l10n.navConsole),
          actions: [
            IconButton(
              tooltip: l10n.refresh,
              icon: const Icon(Icons.refresh),
              onPressed: () => invalidateOperatorData(ref),
            ),
            const LanguageMenu(),
            IconButton(
              tooltip: l10n.signOut,
              icon: const Icon(Icons.logout),
              onPressed: () =>
                  unawaited(ref.read(idRepositoryProvider).signOut()),
            ),
          ],
        ),
        body: location.startsWith('/console/')
            ? child
            : const ConsoleListScreen(),
      ),
      AsyncData() => DeniedScreen(email: email),
      AsyncError() => DeniedScreen(email: email),
      _ => const Scaffold(body: Center(child: CircularProgressIndicator())),
    };
  }
}

/// The number of waiting requests on the rail icon (hidden at 0).
class _PendingBadge extends StatelessWidget {
  const _PendingBadge({required this.count, required this.child});

  final int? count;
  final Widget child;

  @override
  Widget build(BuildContext context) => Badge(
    isLabelVisible: (count ?? 0) > 0,
    label: Text('${count ?? 0}'),
    child: child,
  );
}

/// Қазақша · Русский · English, kept on the device.
class LanguageMenu extends ConsumerWidget {
  const LanguageMenu({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AdminLocalizations.of(context);
    final names = {
      'kk': l10n.languageKk,
      'ru': l10n.languageRu,
      'en': l10n.languageEn,
    };
    final current = ref.watch(appLocaleProvider).languageCode;
    return PopupMenuButton<String>(
      tooltip: l10n.language,
      icon: const Icon(Icons.translate),
      initialValue: current,
      onSelected: (code) =>
          unawaited(ref.read(appLocaleProvider.notifier).select(code)),
      itemBuilder: (context) => [
        for (final e in names.entries)
          PopupMenuItem<String>(value: e.key, child: Text(e.value)),
      ],
    );
  }
}
