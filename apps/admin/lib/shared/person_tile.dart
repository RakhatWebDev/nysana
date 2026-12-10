import 'package:flutter/material.dart';
import 'package:nysana_ui/nysana_ui.dart';

import '../data/operator_types.dart';
import '../l10n/generated/admin_localizations.dart';

/// A person in a list: «KZ-10001 · Тестов Альфа», year and country, and
/// chips for merged / has an account / child / anonymized.
class PersonTile extends StatelessWidget {
  const PersonTile({
    super.key,
    required this.person,
    this.onTap,
    this.trailing,
  });

  final PersonBrief person;
  final VoidCallback? onTap;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final l10n = AdminLocalizations.of(context);
    final p = person;
    final details = [
      if (p.latinName != p.displayName) ?p.latinName,
      if (p.birthYear case final year?) l10n.bornIn('$year'),
      ?p.country,
    ].join(' · ');
    return ListTile(
      contentPadding: EdgeInsets.zero,
      onTap: onTap,
      leading: const Icon(Icons.person_outline),
      title: Text('${p.nysanaNo} · ${p.displayName}'),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (details.isNotEmpty) Text(details),
          if (p.isMerged || p.owned || p.isMinor || p.anonymized)
            Padding(
              padding: const EdgeInsets.only(top: NysanaSpacing.xs),
              child: Wrap(
                spacing: NysanaSpacing.xs,
                runSpacing: NysanaSpacing.xs,
                children: [
                  if (p.isMerged)
                    StatusChip(
                      label: l10n.chipMerged,
                      kind: StatusKind.warning,
                    ),
                  if (p.owned)
                    StatusChip(label: l10n.chipOwned, kind: StatusKind.success),
                  if (p.isMinor) StatusChip(label: l10n.chipMinor),
                  if (p.anonymized)
                    StatusChip(
                      label: l10n.chipAnonymized,
                      kind: StatusKind.error,
                    ),
                ],
              ),
            ),
        ],
      ),
      trailing:
          trailing ?? (onTap == null ? null : const Icon(Icons.chevron_right)),
    );
  }
}
