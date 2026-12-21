import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:nysana_id/nysana_id.dart';
import 'package:nysana_ui/nysana_ui.dart';

import '../../l10n/generated/nysana_app_localizations.dart';
import 'own_profile_view.dart';
import 'pending_claim_refresher.dart';
import 'preferences_section.dart';

/// Profile (`/me`): the person's Nysana ID, or an invitation to sign in,
/// and the language and theme choice in every state.
///
/// Reads the session only from `sessionProvider`, so a change (a sign-in,
/// a refresh) shows without a restart.
class MeScreen extends ConsumerWidget {
  const MeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = NysanaAppLocalizations.of(context);
    final Widget state = switch (ref.watch(sessionProvider)) {
      // The stream failed: packages/ui's generic text. Retrying subscribes
      // again (refresh() is a no-op for a guest).
      AsyncError() => _Padded(
        ErrorBanner(onRetry: () => ref.invalidate(sessionProvider)),
      ),
      AsyncData(value: GuestSession()) => EmptyState(
        icon: Icons.person_outline,
        title: l10n.profileGuestInvite,
        actionLabel: l10n.profileSignIn,
        onAction: () => context.push('/sign-in'),
      ),
      // A failed read never looks like "no profile".
      AsyncData(value: SignedInSession(profile: ProfileFailed(:final error))) =>
        _Padded(
          ErrorBanner(
            message: NysanaIdLocalizations.of(context).message(error),
            onRetry: () => unawaited(ref.read(idRepositoryProvider).refresh()),
          ),
        ),
      // Signed in without a profile: find oneself in the registry, or wait
      // for the administrator to review the request.
      AsyncData(
        value: SignedInSession(profile: ProfileNone(:final pendingClaim)),
      ) =>
        Column(
          children: [
            pendingClaim == null
                ? EmptyState(
                    icon: Icons.person_search_outlined,
                    title: l10n.profileNoneInvite,
                    actionLabel: l10n.profileFindSelf,
                    onAction: () => context.push('/me/find'),
                  )
                // The approval shows here without a restart.
                : PendingClaimRefresher(
                    child: EmptyState(
                      icon: Icons.hourglass_top,
                      title: l10n.profileClaimPending,
                    ),
                  ),
            _SignOutButton(label: l10n.profileSignOut),
          ],
        ),
      // With a profile: number, QR code, public page, names, wards (task 6).
      AsyncData(
        value: SignedInSession(
          profile: ProfileLoaded(:final profile),
          :final wards,
        ),
      ) =>
        OwnProfileView(
          key: ValueKey(profile.personId),
          profile: profile,
          wards: wards,
        ),
      // Loading, SessionRestoring and ProfileLoading: a spinner, so the
      // invitation never flashes while the stored session is read.
      _ => const Padding(
        padding: EdgeInsets.all(NysanaSpacing.xxl),
        child: Center(child: CircularProgressIndicator()),
      ),
    };
    return Scaffold(
      appBar: AppBar(title: Text(l10n.shellTabProfile)),
      body: SingleChildScrollView(
        padding: const EdgeInsets.only(bottom: NysanaSpacing.xl),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            state,
            const PreferencesSection(),
            // Pilot feedback: for everyone, guests included.
            ListTile(
              leading: const Icon(Icons.feedback_outlined),
              title: Text(l10n.reportOpen),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => context.push('/me/report'),
            ),
          ],
        ),
      ),
    );
  }
}

class _SignOutButton extends ConsumerWidget {
  const _SignOutButton({required this.label});

  final String label;

  @override
  Widget build(BuildContext context, WidgetRef ref) => NysanaButton(
    label: label,
    variant: NysanaButtonVariant.text,
    onPressed: () => unawaited(ref.read(idRepositoryProvider).signOut()),
  );
}

class _Padded extends StatelessWidget {
  const _Padded(this.child);

  final Widget child;

  @override
  Widget build(BuildContext context) =>
      Padding(padding: const EdgeInsets.all(NysanaSpacing.lg), child: child);
}
