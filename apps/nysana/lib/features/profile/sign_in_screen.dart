import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:nysana_ui/nysana_ui.dart';

import '../../l10n/generated/nysana_app_localizations.dart';
import '../../shared/config.dart';

/// `/sign-in`, outside the shell. A placeholder: sign-in by email code and
/// Google comes with its own task. A build without server settings says
/// sign-in is unavailable.
class SignInScreen extends ConsumerWidget {
  const SignInScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = NysanaAppLocalizations.of(context);
    final configured = ref.watch(appConfigProvider).isConfigured;
    return Scaffold(
      appBar: AppBar(
        // Opened from Profile it pops back there; opened directly (a cold
        // start, a link) it goes Home.
        leading: BackButton(
          onPressed: () => context.canPop() ? context.pop() : context.go('/'),
        ),
        title: Text(l10n.profileSignInTitle),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            maxWidth: NysanaSizes.contentMaxWidth,
          ),
          child: EmptyState(
            icon: Icons.login,
            title: configured
                ? l10n.profileSignInPlaceholder
                : l10n.profileSignInUnavailable,
          ),
        ),
      ),
    );
  }
}
