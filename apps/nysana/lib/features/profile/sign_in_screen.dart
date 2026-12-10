import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:nysana_id/nysana_id.dart';
import 'package:nysana_ui/nysana_ui.dart';

import '../../l10n/generated/nysana_app_localizations.dart';
import '../../shared/config.dart';

/// `/sign-in`, outside the shell: Google and an email code
/// ([IdSignInPanel]). A build without server settings says sign-in is
/// unavailable.
///
/// Once signed in (here, or already when opened), it leaves by itself: a
/// person without a profile and without a pending request goes on to find
/// themselves in the registry (`/me/find`), everyone else to Profile.
class SignInScreen extends ConsumerStatefulWidget {
  const SignInScreen({super.key});

  @override
  ConsumerState<SignInScreen> createState() => _SignInScreenState();
}

/// Where a signed-in person goes from `/sign-in`; null while the profile is
/// still being read.
String? signedInDestination(SignedInSession session) =>
    switch (session.profile) {
      ProfileLoading() => null,
      ProfileNone(pendingClaim: null) => '/me/find',
      _ => '/me',
    };

class _SignInScreenState extends ConsumerState<SignInScreen> {
  var _left = false;

  @override
  void initState() {
    super.initState();
    ref.listenManual(sessionProvider, (_, next) {
      if (next case AsyncData(value: final SignedInSession session)) {
        final destination = signedInDestination(session);
        if (destination == null || _left) return;
        _left = true;
        // Not during a build: the listener may fire from initState.
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) context.go(destination);
        });
      }
    }, fireImmediately: true);
  }

  @override
  Widget build(BuildContext context) {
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
          child: configured
              ? const SingleChildScrollView(
                  padding: EdgeInsets.all(NysanaSpacing.xl),
                  child: AutofillGroup(child: IdSignInPanel()),
                )
              : EmptyState(
                  icon: Icons.login,
                  title: l10n.profileSignInUnavailable,
                ),
        ),
      ),
    );
  }
}
