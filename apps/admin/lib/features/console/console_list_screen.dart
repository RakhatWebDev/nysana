import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:nysana_ui/nysana_ui.dart';

import '../../data/operator_repository.dart';
import '../../data/providers.dart';
import '../../l10n/generated/admin_localizations.dart';
import '../../shared/texts.dart';

/// «Пульт»: the tournaments whose console the signed-in person may open,
/// each with its programmes.
class ConsoleListScreen extends ConsumerWidget {
  const ConsoleListScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AdminLocalizations.of(context);
    final lang = Localizations.localeOf(context).languageCode;
    void retry() => ref.invalidate(consoleTournamentsProvider);
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(
          maxWidth: NysanaSizes.contentMaxWidth,
        ),
        child: ListView(
          padding: const EdgeInsets.all(NysanaSpacing.lg),
          children: [
            Text(
              l10n.consoleTitle,
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            const SizedBox(height: NysanaSpacing.sm),
            Text(l10n.consoleIntro),
            const SizedBox(height: NysanaSpacing.lg),
            switch (ref.watch(consoleTournamentsProvider)) {
              AsyncData(value: OpOk(:final value)) when value.isEmpty =>
                EmptyState(
                  icon: Icons.gavel_outlined,
                  title: l10n.consoleEmpty,
                ),
              AsyncData(value: OpOk(:final value)) => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final t in value) ...[
                    Text(
                      t.name(lang),
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    Text(
                      [
                        l10n.date(t.startsOn),
                        if (t.roles.isEmpty)
                          l10n.consoleReadOnly
                        else
                          t.roles.map(l10n.setupRole).join(', '),
                      ].join(' · '),
                    ),
                    for (final p in t.programs)
                      ListTile(
                        key: Key('console-open-${p.competitionId}'),
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.flag_outlined),
                        title: Text(
                          '${p.presetName(lang)} · '
                          '${l10n.setupCategory(p.category)}',
                        ),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => context.go('/console/${p.competitionId}'),
                      ),
                    const SizedBox(height: NysanaSpacing.lg),
                  ],
                ],
              ),
              AsyncData(value: OpFailed(:final error)) => ErrorBanner(
                message: l10n.opError(error),
                onRetry: retry,
              ),
              AsyncError() => ErrorBanner(onRetry: retry),
              _ => const Padding(
                padding: EdgeInsets.all(NysanaSpacing.xl),
                child: Center(child: CircularProgressIndicator()),
              ),
            },
          ],
        ),
      ),
    );
  }
}
