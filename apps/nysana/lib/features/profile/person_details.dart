import 'package:flutter/material.dart';
import 'package:nysana_id/nysana_id.dart';
import 'package:nysana_ui/nysana_ui.dart';

import '../../l10n/generated/nysana_app_localizations.dart';
import 'person_text.dart';

/// A profile's names in the three forms and its details: country, sex,
/// birth date (never on the public page). Read-only; «Edit» opens the form.
class PersonDetails extends StatelessWidget {
  const PersonDetails({super.key, required this.profile, this.onEdit});

  final Profile profile;
  final VoidCallback? onEdit;

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaAppLocalizations.of(context);
    final missing = l10n.profileNameMissing;
    final names = profile.names;
    final birthDate = profile.birthDate;
    final sex = profile.sex;
    return NysanaCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionHeading(
            l10n.profileNamesTitle,
            trailing: onEdit == null
                ? null
                : NysanaButton(
                    label: l10n.profileEdit,
                    icon: Icons.edit_outlined,
                    variant: NysanaButtonVariant.text,
                    onPressed: onEdit,
                  ),
          ),
          _Row(l10n.profileNameKk, formLine(names.kk) ?? missing),
          _Row(l10n.profileNameRu, formLine(names.ru) ?? missing),
          _Row(
            l10n.profileNameLatin,
            (names.latin?.trim().isNotEmpty ?? false) ? names.latin! : missing,
          ),
          const SizedBox(height: NysanaSpacing.md),
          SectionHeading(l10n.profileDetailsTitle),
          _Row(l10n.profileCountry, profile.country ?? missing),
          _Row(l10n.profileSex, sex == null ? missing : sexText(l10n, sex)),
          _Row(
            l10n.profileBirthDate,
            birthDate == null ? missing : formatDate(birthDate),
            note: l10n.profileBirthDatePrivate,
          ),
        ],
      ),
    );
  }
}

/// A small section title with an optional action on the right.
class SectionHeading extends StatelessWidget {
  const SectionHeading(this.text, {super.key, this.trailing});

  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      children: [
        Expanded(
          child: Semantics(
            header: true,
            child: Text(
              text,
              style: theme.textTheme.titleSmall?.copyWith(
                color: theme.colorScheme.primary,
              ),
            ),
          ),
        ),
        ?trailing,
      ],
    );
  }
}

class _Row extends StatelessWidget {
  const _Row(this.label, this.value, {this.note});

  final String label;
  final String value;
  final String? note;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: NysanaSpacing.xs),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: 2,
            child: Text(label, style: theme.textTheme.bodyMedium),
          ),
          Expanded(
            flex: 3,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(value, style: theme.textTheme.bodyLarge),
                if (note != null) Text(note!, style: theme.textTheme.bodySmall),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// An empty history block of a profile: Tournaments, League or Training.
class HistoryBlock extends StatelessWidget {
  const HistoryBlock({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
  });

  final IconData icon;
  final String title;
  final String message;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return NysanaCard(
      child: Row(
        children: [
          Icon(icon, color: theme.colorScheme.primary),
          const SizedBox(width: NysanaSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: theme.textTheme.titleSmall),
                Text(message, style: theme.textTheme.bodySmall),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
