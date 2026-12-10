import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:nysana_id/nysana_id.dart';
import 'package:nysana_ui/nysana_ui.dart';

import '../../l10n/generated/nysana_app_localizations.dart';
import 'person_details.dart';
import 'person_text.dart';

/// `/me/wards`: the profiles this user keeps for others (task 7), from the
/// session (active `person_manager` rows, so only one's own wards), «Add a
/// person» and how a profile is handed over.
class WardsScreen extends ConsumerWidget {
  const WardsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = NysanaAppLocalizations.of(context);
    final session = ref.watch(sessionProvider).value;
    final wards = session is SignedInSession ? session.wards : const <Ward>[];
    final language = languageOf(context);
    return Scaffold(
      appBar: AppBar(title: Text(l10n.profileWards)),
      floatingActionButton: session is SignedInSession
          ? FloatingActionButton.extended(
              onPressed: () => unawaited(context.push('/me/wards/new')),
              icon: const Icon(Icons.person_add_alt_1_outlined),
              label: Text(l10n.wardsAdd),
            )
          : null,
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          NysanaSpacing.lg,
          NysanaSpacing.lg,
          NysanaSpacing.lg,
          NysanaSpacing.xxxl * 2,
        ),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: NysanaSizes.contentMaxWidth,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (wards.isEmpty)
                  EmptyState(
                    icon: Icons.family_restroom_outlined,
                    title: l10n.wardsEmpty,
                  ),
                for (final ward in wards) ...[
                  NysanaCard(
                    onTap: () =>
                        unawaited(context.push('/me/person/${ward.personId}')),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                ward.names.displayName(language),
                                style: Theme.of(context).textTheme.titleMedium,
                              ),
                              Text(
                                '${ward.nysanaNoText} · '
                                '${relationText(l10n, ward.relation)}',
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            ],
                          ),
                        ),
                        if (ward.isMinor)
                          StatusChip(
                            label: l10n.wardsChild,
                            kind: StatusKind.info,
                          ),
                        const Icon(Icons.chevron_right),
                      ],
                    ),
                  ),
                  const SizedBox(height: NysanaSpacing.sm),
                ],
                const SizedBox(height: NysanaSpacing.lg),
                const TransferHint(),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// «Hand over the profile»: the person claims it themselves with «That's
/// me», and a platform administrator decides.
class TransferHint extends StatelessWidget {
  const TransferHint({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaAppLocalizations.of(context);
    return NysanaCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionHeading(l10n.wardTransferTitle),
          const SizedBox(height: NysanaSpacing.xs),
          Text(
            l10n.wardTransferHelp,
            style: Theme.of(context).textTheme.bodyMedium,
          ),
        ],
      ),
    );
  }
}
