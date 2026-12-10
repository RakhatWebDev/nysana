import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:nysana_ui/nysana_ui.dart';

import '../l10n/generated/nysana_app_localizations.dart';

/// An address the app does not know, with a way back to Home.
class NotFoundScreen extends StatelessWidget {
  const NotFoundScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaAppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            maxWidth: NysanaSizes.contentMaxWidth,
          ),
          child: EmptyState(
            icon: Icons.explore_off_outlined,
            title: l10n.shellNotFound,
            actionLabel: l10n.shellNotFoundAction,
            onAction: () => context.go('/'),
          ),
        ),
      ),
    );
  }
}
