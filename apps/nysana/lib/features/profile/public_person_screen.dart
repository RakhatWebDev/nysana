import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:nysana_id/nysana_id.dart';
import 'package:nysana_ui/nysana_ui.dart';

import '../../l10n/generated/nysana_app_localizations.dart';

/// `/p/KZ-10001`: a person's public page by Nysana ID number, outside the
/// shell. A placeholder for now: it shows the number and reads nothing.
/// [number] is null when the address holds no valid number.
class PublicPersonScreen extends StatelessWidget {
  const PublicPersonScreen({super.key, required this.number});

  final int? number;

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaAppLocalizations.of(context);
    final number = this.number;
    return Scaffold(
      appBar: AppBar(
        leading: BackButton(
          onPressed: () => context.canPop() ? context.pop() : context.go('/'),
        ),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            maxWidth: NysanaSizes.contentMaxWidth,
          ),
          child: number == null
              ? EmptyState(
                  icon: Icons.person_off_outlined,
                  title: l10n.profilePublicNotFound,
                )
              : EmptyState(
                  icon: Icons.person_outline,
                  title: formatNysanaNo(number),
                  message: l10n.profilePublicPlaceholder,
                ),
        ),
      ),
    );
  }
}
