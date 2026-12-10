import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nysana_id/nysana_id.dart';
import 'package:nysana_ui/nysana_ui.dart';

import '../../l10n/generated/admin_localizations.dart';
import '../../shared/config.dart';

/// Operator sign-in: packages/id's panel (Google and an email code). After
/// sign-in the session changes and AdminShell shows the console, or "not an
/// operator".
class SignInScreen extends ConsumerWidget {
  const SignInScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AdminLocalizations.of(context);
    final configured = ref.watch(appConfigProvider).isConfigured;
    return Scaffold(
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(NysanaSpacing.xl),
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: NysanaSizes.contentMaxWidth,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  l10n.signInTitle,
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                const SizedBox(height: NysanaSpacing.sm),
                Text(l10n.signInSubtitle),
                const SizedBox(height: NysanaSpacing.xl),
                if (configured)
                  const AutofillGroup(child: IdSignInPanel())
                else
                  EmptyState(icon: Icons.login, title: l10n.signInUnavailable),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
