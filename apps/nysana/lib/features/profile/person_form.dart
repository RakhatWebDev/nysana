import 'package:flutter/material.dart';
import 'package:nysana_id/nysana_id.dart';
import 'package:nysana_ui/nysana_ui.dart';

import '../../l10n/generated/nysana_app_localizations.dart';
import 'person_details.dart';

/// The text fields of one name form (kk, ru or latin).
final class NameFormFields {
  NameFormFields(this.locale, [NameForm? initial])
    : family = TextEditingController(text: initial?.familyName ?? ''),
      given = TextEditingController(text: initial?.givenName ?? ''),
      patronymic = TextEditingController(text: initial?.patronymic ?? '');

  final NameLocale locale;
  final TextEditingController family;
  final TextEditingController given;
  final TextEditingController patronymic;

  /// Nothing typed in any field.
  bool get isBlank =>
      family.text.trim().isEmpty &&
      given.text.trim().isEmpty &&
      patronymic.text.trim().isEmpty;

  /// Family and given name both typed.
  bool get isComplete =>
      family.text.trim().isNotEmpty && given.text.trim().isNotEmpty;

  /// The typed form (trimmed; no patronymic for latin), or null when blank.
  NameForm? get value {
    if (isBlank) return null;
    final p = patronymic.text.trim();
    return NameForm(
      familyName: family.text.trim(),
      givenName: given.text.trim(),
      patronymic: locale == NameLocale.latin || p.isEmpty ? null : p,
    );
  }

  void dispose() {
    family.dispose();
    given.dispose();
    patronymic.dispose();
  }
}

/// The three name forms with their labels, and an error per half-filled
/// form once [showErrors] is on.
class NameFormsEditor extends StatelessWidget {
  const NameFormsEditor({
    super.key,
    required this.forms,
    required this.showErrors,
  });

  final List<NameFormFields> forms;
  final bool showErrors;

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaAppLocalizations.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(l10n.editNamesHint, style: Theme.of(context).textTheme.bodySmall),
        for (final form in forms) ...[
          const SizedBox(height: NysanaSpacing.md),
          SectionHeading(switch (form.locale) {
            NameLocale.kk => l10n.profileNameKk,
            NameLocale.ru => l10n.profileNameRu,
            NameLocale.latin => l10n.profileNameLatin,
          }),
          const SizedBox(height: NysanaSpacing.xs),
          NysanaTextField(
            key: Key('${form.locale.name}-family'),
            label: l10n.editFamilyName,
            controller: form.family,
            textInputAction: TextInputAction.next,
            errorText:
                showErrors && !form.isBlank && form.family.text.trim().isEmpty
                ? l10n.editNameIncomplete
                : null,
          ),
          const SizedBox(height: NysanaSpacing.sm),
          NysanaTextField(
            key: Key('${form.locale.name}-given'),
            label: l10n.editGivenName,
            controller: form.given,
            textInputAction: TextInputAction.next,
            errorText:
                showErrors && !form.isBlank && form.given.text.trim().isEmpty
                ? l10n.editNameIncomplete
                : null,
          ),
          if (form.locale != NameLocale.latin) ...[
            const SizedBox(height: NysanaSpacing.sm),
            NysanaTextField(
              key: Key('${form.locale.name}-patronymic'),
              label: l10n.editPatronymic,
              controller: form.patronymic,
              textInputAction: TextInputAction.next,
            ),
          ],
        ],
      ],
    );
  }
}

/// Sex as a choice of two; null when not chosen.
class SexChoice extends StatelessWidget {
  const SexChoice({super.key, required this.value, required this.onChanged});

  final PersonSex? value;
  final ValueChanged<PersonSex> onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaAppLocalizations.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeading(l10n.profileSex),
        Wrap(
          spacing: NysanaSpacing.sm,
          children: [
            for (final (sex, label) in [
              (PersonSex.male, l10n.profileSexMale),
              (PersonSex.female, l10n.profileSexFemale),
            ])
              ChoiceChip(
                label: Text(label),
                selected: value == sex,
                onSelected: (_) => onChanged(sex),
              ),
          ],
        ),
      ],
    );
  }
}
