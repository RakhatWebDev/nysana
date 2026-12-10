import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nysana_id/nysana_id.dart';
import 'package:nysana_ui/nysana_ui.dart';

import '../../l10n/generated/admin_localizations.dart';

/// A signed-in account that is not a platform operator. The server refuses
/// every operator call anyway; this screen only says so and offers sign-out.
class DeniedScreen extends ConsumerWidget {
  const DeniedScreen({super.key, this.email});

  final String? email;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AdminLocalizations.of(context);
    return Scaffold(
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            maxWidth: NysanaSizes.contentMaxWidth,
          ),
          child: EmptyState(
            icon: Icons.lock_outline,
            title: l10n.deniedTitle,
            message: [
              if (email != null) l10n.signedInAs(email!),
              l10n.deniedMessage,
            ].join('\n'),
            actionLabel: l10n.signOut,
            onAction: () => unawaited(ref.read(idRepositoryProvider).signOut()),
          ),
        ),
      ),
    );
  }
}
