import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:nysana_id/nysana_id.dart';
import 'package:nysana_ui/nysana_ui.dart';

import '../../l10n/generated/nysana_app_localizations.dart';
import '../../shared/config.dart';
import '../../shared/preferences.dart';

/// Where a claim code waits while its holder signs in: Google's redirect
/// (the web fallback) returns to the app's origin, not to `/c/<code>`.
const pendingClaimCodeKey = 'pending_claim_code';

/// The profile a claim code leads to, read for the signed-in account.
final claimPreviewProvider = FutureProvider.autoDispose
    .family<RegistryResult<ClaimPreview>, ({String code, String locale})>(
      (ref, arg) => ref
          .watch(profileRepositoryProvider)
          .claimPreview(arg.code, locale: arg.locale),
      name: 'claimPreviewProvider',
    );

/// `/c/<code>`: the QR of the accreditation card opens here. A guest signs
/// in first; then the archer takes the profile as their own, or a parent
/// or coach takes a child's as a ward.
class ClaimScreen extends ConsumerWidget {
  const ClaimScreen({super.key, required this.code});

  final String code;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = NysanaAppLocalizations.of(context);
    final configured = ref.watch(appConfigProvider).isConfigured;
    final normalized = normalizeClaimCode(code);
    final Widget body = !configured
        ? EmptyState(icon: Icons.login, title: l10n.profileSignInUnavailable)
        : switch (ref.watch(sessionProvider)) {
            AsyncData(value: GuestSession()) => _Guest(code: normalized),
            AsyncData(value: final SignedInSession session)
                when session.profile is! ProfileLoading =>
              _SignedIn(code: normalized, session: session),
            _ => const Padding(
              padding: EdgeInsets.all(NysanaSpacing.xxl),
              child: Center(child: CircularProgressIndicator()),
            ),
          };
    return Scaffold(
      appBar: AppBar(
        leading: BackButton(
          onPressed: () => context.canPop() ? context.pop() : context.go('/'),
        ),
        title: Text(l10n.claimTitle),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(NysanaSpacing.xl),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: NysanaSizes.contentMaxWidth,
            ),
            child: body,
          ),
        ),
      ),
    );
  }
}

class _Guest extends ConsumerStatefulWidget {
  const _Guest({required this.code});

  final String code;

  @override
  ConsumerState<_Guest> createState() => _GuestState();
}

class _GuestState extends ConsumerState<_Guest> {
  @override
  void initState() {
    super.initState();
    unawaited(
      ref
          .read(sharedPreferencesProvider)
          .setString(pendingClaimCodeKey, widget.code),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaAppLocalizations.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(l10n.claimGuestIntro),
        const SizedBox(height: NysanaSpacing.xl),
        const AutofillGroup(child: IdSignInPanel()),
      ],
    );
  }
}

class _SignedIn extends ConsumerStatefulWidget {
  const _SignedIn({required this.code, required this.session});

  final String code;
  final SignedInSession session;

  @override
  ConsumerState<_SignedIn> createState() => _SignedInState();
}

class _SignedInState extends ConsumerState<_SignedIn> {
  ClaimAs? _busy;
  RegistryError? _error;

  @override
  void initState() {
    super.initState();
    // Signed in on this screen: the code no longer needs to wait.
    unawaited(ref.read(sharedPreferencesProvider).remove(pendingClaimCodeKey));
  }

  Future<void> _claim(ClaimAs as) async {
    setState(() {
      _busy = as;
      _error = null;
    });
    final result = await ref
        .read(profileRepositoryProvider)
        .claimWithCode(widget.code, as);
    if (!mounted) return;
    switch (result) {
      case RegistryOk(value: final personId):
        await ref.read(idRepositoryProvider).refresh();
        if (!mounted) return;
        context.go(as == ClaimAs.self ? '/me' : '/me/person/$personId');
      case RegistryFailed(:final error):
        setState(() {
          _busy = null;
          _error = error;
        });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaAppLocalizations.of(context);
    final idL10n = NysanaIdLocalizations.of(context);
    final locale = Localizations.localeOf(context).languageCode;
    final arg = (code: widget.code, locale: locale);
    return switch (ref.watch(claimPreviewProvider(arg))) {
      AsyncData(value: RegistryOk(value: final preview)) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          NysanaCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Nysana ID',
                  style: Theme.of(context).textTheme.labelMedium,
                ),
                Text(
                  preview.nysanaNoText,
                  style: Theme.of(context).textTheme.headlineMedium,
                ),
                const SizedBox(height: NysanaSpacing.xs),
                Text(
                  preview.displayName,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                if (preview.isMinor) ...[
                  const SizedBox(height: NysanaSpacing.sm),
                  StatusChip(label: l10n.claimChildChip),
                ],
              ],
            ),
          ),
          const SizedBox(height: NysanaSpacing.lg),
          ..._actions(context, preview, l10n),
          if (_error case final error?) ...[
            const SizedBox(height: NysanaSpacing.lg),
            Text(
              idL10n.registryMessage(error),
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ],
        ],
      ),
      AsyncData(value: RegistryFailed(:final error)) => EmptyState(
        icon: Icons.qr_code_2,
        title: idL10n.registryMessage(error),
        actionLabel: l10n.claimToProfile,
        onAction: () => context.go('/me'),
      ),
      AsyncError() => ErrorBanner(
        onRetry: () => ref.invalidate(claimPreviewProvider(arg)),
      ),
      _ => const Padding(
        padding: EdgeInsets.all(NysanaSpacing.xxl),
        child: Center(child: CircularProgressIndicator()),
      ),
    };
  }

  List<Widget> _actions(
    BuildContext context,
    ClaimPreview preview,
    NysanaAppLocalizations l10n,
  ) {
    final ownProfile = widget.session.profile is ProfileLoaded;
    switch (preview.status) {
      case ClaimCodeStatus.mine:
        return [
          Text(l10n.claimAlreadyYours),
          const SizedBox(height: NysanaSpacing.md),
          NysanaButton(
            label: l10n.claimToProfile,
            onPressed: () => context.go(
              preview.isMinor ? '/me/person/${preview.personId}' : '/me',
            ),
          ),
        ];
      case ClaimCodeStatus.used:
      case ClaimCodeStatus.owned:
        return [Text(l10n.claimTaken)];
      case ClaimCodeStatus.available when preview.isMinor:
        return [
          Text(l10n.claimChildIntro),
          const SizedBox(height: NysanaSpacing.md),
          NysanaButton(
            label: l10n.claimAsParent,
            icon: Icons.family_restroom,
            loading: _busy == ClaimAs.parent,
            onPressed: _busy == null ? () => _claim(ClaimAs.parent) : null,
          ),
          const SizedBox(height: NysanaSpacing.sm),
          NysanaButton(
            label: l10n.claimAsCoach,
            icon: Icons.sports,
            variant: NysanaButtonVariant.secondary,
            loading: _busy == ClaimAs.coach,
            onPressed: _busy == null ? () => _claim(ClaimAs.coach) : null,
          ),
        ];
      case ClaimCodeStatus.available when ownProfile:
        return [Text(l10n.claimHaveOwnProfile)];
      case ClaimCodeStatus.available:
        return [
          Text(l10n.claimSelfIntro),
          const SizedBox(height: NysanaSpacing.md),
          NysanaButton(
            label: l10n.claimAsSelf,
            icon: Icons.verified_user_outlined,
            loading: _busy == ClaimAs.self,
            onPressed: _busy == null ? () => _claim(ClaimAs.self) : null,
          ),
        ];
    }
  }
}

/// After a sign-in that left the page (Google's redirect lands on `/`):
/// back to the claim code that was waiting, once.
class PendingClaimCodeRedirect extends ConsumerStatefulWidget {
  const PendingClaimCodeRedirect({
    super.key,
    required this.router,
    required this.child,
  });

  final GoRouter router;
  final Widget child;

  @override
  ConsumerState<PendingClaimCodeRedirect> createState() =>
      _PendingClaimCodeRedirectState();
}

class _PendingClaimCodeRedirectState
    extends ConsumerState<PendingClaimCodeRedirect> {
  @override
  void initState() {
    super.initState();
    ref.listenManual(sessionProvider, (_, next) {
      if (next case AsyncData(value: SignedInSession())) {
        final prefs = ref.read(sharedPreferencesProvider);
        final code = prefs.getString(pendingClaimCodeKey);
        if (code == null) return;
        unawaited(prefs.remove(pendingClaimCodeKey));
        final path = '/c/$code';
        if (widget.router.state.uri.path == path) return;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) widget.router.go(path);
        });
      }
    }, fireImmediately: true);
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
