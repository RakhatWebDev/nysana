import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:nysana_ui/nysana_ui.dart';

import '../../data/operator_repository.dart';
import '../../data/providers.dart';
import '../../l10n/generated/admin_localizations.dart';
import '../../shared/files/file_access.dart';
import '../../shared/preferences.dart';
import '../../shared/texts.dart';
import 'sheet_files.dart';

/// «Списки»: organizers' participant lists turned into Nysana IDs. Upload a
/// new one, get the blank template, open a stored one.
class ListsScreen extends ConsumerWidget {
  const ListsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AdminLocalizations.of(context);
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
              l10n.listsTitle,
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            const SizedBox(height: NysanaSpacing.sm),
            Text(l10n.listsIntro),
            const SizedBox(height: NysanaSpacing.lg),
            Wrap(
              spacing: NysanaSpacing.sm,
              runSpacing: NysanaSpacing.sm,
              children: [
                NysanaButton(
                  label: l10n.listsUpload,
                  icon: Icons.upload_file,
                  onPressed: () => context.go('/lists/new'),
                ),
                TemplateButton(),
              ],
            ),
            const SizedBox(height: NysanaSpacing.xl),
            switch (ref.watch(participantListsProvider)) {
              AsyncData(value: OpOk(:final value)) when value.isEmpty =>
                EmptyState(icon: Icons.list_alt, title: l10n.listsEmpty),
              AsyncData(value: OpOk(:final value)) => Column(
                children: [
                  for (final l in value)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.list_alt),
                      title: Text(l.title),
                      subtitle: Text(
                        '${l10n.date(l.createdAt)} · '
                        '${l10n.listsCounts(l.rows, l.claimed)}',
                      ),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => context.go('/lists/${l.id}'),
                    ),
                ],
              ),
              AsyncData(value: OpFailed(:final error)) => ErrorBanner(
                message: l10n.opError(error),
                onRetry: () => ref.invalidate(participantListsProvider),
              ),
              AsyncError() => ErrorBanner(
                onRetry: () => ref.invalidate(participantListsProvider),
              ),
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

/// Downloads the blank template in the console's language.
class TemplateButton extends ConsumerWidget {
  const TemplateButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AdminLocalizations.of(context);
    return NysanaButton(
      label: l10n.listsTemplate,
      icon: Icons.download,
      variant: NysanaButtonVariant.secondary,
      onPressed: () {
        final language = ref.read(appLocaleProvider).languageCode;
        ref
            .read(fileAccessProvider)
            .save(
              l10n.listsTemplateFile,
              participantTemplate(language),
              mimeType:
                  'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
            );
      },
    );
  }
}
