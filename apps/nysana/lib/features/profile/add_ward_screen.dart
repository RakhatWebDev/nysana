import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:nysana_id/nysana_id.dart';
import 'package:nysana_ui/nysana_ui.dart';

import '../../l10n/generated/nysana_app_localizations.dart';
import 'edit_person_screen.dart';
import 'person_details.dart';
import 'person_form.dart';
import 'person_text.dart';

/// `/me/wards/new`: a profile for someone who cannot make one (task 7):
/// names, birth date, sex, country, who the user is to them. A child's
/// profile (ticked, or under 18 by the birth date) needs the guardian's
/// consent mark; without it nothing is sent. Similar records are shown
/// before anything is created.
class AddWardScreen extends ConsumerStatefulWidget {
  const AddWardScreen({super.key});

  @override
  ConsumerState<AddWardScreen> createState() => _AddWardScreenState();
}

class _AddWardScreenState extends ConsumerState<AddWardScreen> {
  final _forms = [for (final l in NameLocale.values) NameFormFields(l)];
  final _country = TextEditingController(text: 'KZ');
  final _birthDate = TextEditingController();
  PersonSex? _sex;
  WardRelation _relation = WardRelation.parent;
  bool _isChild = false;
  bool _consent = false;
  bool _showErrors = false;
  bool _saving = false;
  String? _error;
  List<PersonCandidate>? _candidates;

  @override
  void dispose() {
    for (final f in _forms) {
      f.dispose();
    }
    _country.dispose();
    _birthDate.dispose();
    super.dispose();
  }

  DateTime? get _birth => parseDate(_birthDate.text);

  /// A child's profile: ticked, or under 18 by the typed birth date.
  bool get _minor {
    final b = _birth;
    return _isChild || (b != null && isMinorToday(b));
  }

  String? get _birthError => _birthDate.text.trim().isNotEmpty && _birth == null
      ? NysanaAppLocalizations.of(context).editBirthDateInvalid
      : null;

  String? get _countryError =>
      _country.text.trim().isNotEmpty && parseCountry(_country.text) == null
      ? NysanaAppLocalizations.of(context).editCountryInvalid
      : null;

  NameForm? _form(NameLocale l) =>
      _forms.firstWhere((f) => f.locale == l).value;

  Future<void> _create({required bool confirmNew}) async {
    final l10n = NysanaAppLocalizations.of(context);
    setState(() {
      _showErrors = true;
      _error = null;
    });
    if (_forms.any((f) => !f.isBlank && !f.isComplete) ||
        _birthError != null ||
        _countryError != null) {
      return;
    }
    if (!_forms.any((f) => f.isComplete)) {
      setState(() => _error = l10n.editNoNames);
      return;
    }
    if (_minor && !_consent) {
      setState(() => _error = l10n.addWardConsentRequired);
      return;
    }
    setState(() => _saving = true);
    final result = await ref
        .read(profileRepositoryProvider)
        .createManagedPerson(
          names: PersonNamesInput(
            kk: _form(NameLocale.kk),
            ru: _form(NameLocale.ru),
            latin: _form(NameLocale.latin),
          ),
          birthDate: _birth,
          sex: _sex,
          country: parseCountry(_country.text),
          relation: _relation,
          isMinor: _isChild,
          guardianConsent: _minor && _consent,
          confirmNew: confirmNew,
        );
    if (result case RegistryOk(value: Registered())) {
      await ref.read(idRepositoryProvider).refresh();
    }
    if (!mounted) return;
    setState(() => _saving = false);
    switch (result) {
      case RegistryOk(value: Registered(:final nysanaNoText)):
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.addWardCreated(nysanaNoText))),
        );
        context.pop();
      case RegistryOk(value: CandidatesFound(:final candidates)):
        setState(() => _candidates = candidates);
      case RegistryFailed(:final error):
        setState(
          () =>
              _error = NysanaIdLocalizations.of(context).registryMessage(error),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaAppLocalizations.of(context);
    final gap = const SizedBox(height: NysanaSpacing.lg);
    final error = _error;
    final candidates = _candidates;
    return Scaffold(
      appBar: AppBar(title: Text(l10n.addWardTitle)),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(NysanaSpacing.lg),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: NysanaSizes.contentMaxWidth,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SectionHeading(l10n.addWardRelation),
                Wrap(
                  spacing: NysanaSpacing.sm,
                  children: [
                    for (final r in [
                      WardRelation.parent,
                      WardRelation.coach,
                      WardRelation.organizer,
                      WardRelation.creator,
                    ])
                      ChoiceChip(
                        label: Text(relationText(l10n, r)),
                        selected: _relation == r,
                        onSelected: (_) => setState(() => _relation = r),
                      ),
                  ],
                ),
                gap,
                NameFormsEditor(forms: _forms, showErrors: _showErrors),
                gap,
                NysanaTextField(
                  key: const Key('birthDate'),
                  label: l10n.profileBirthDate,
                  hint: l10n.editBirthDateHint,
                  controller: _birthDate,
                  keyboardType: TextInputType.datetime,
                  onChanged: (_) => setState(() {}),
                  errorText: _showErrors ? _birthError : null,
                ),
                gap,
                SexChoice(
                  value: _sex,
                  onChanged: (v) => setState(() => _sex = v),
                ),
                gap,
                NysanaTextField(
                  key: const Key('country'),
                  label: l10n.profileCountry,
                  hint: l10n.editCountryHint,
                  controller: _country,
                  errorText: _showErrors ? _countryError : null,
                ),
                gap,
                CheckboxListTile(
                  key: const Key('isChild'),
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  value: _minor,
                  // Under 18 by the birth date is a child whatever the tick.
                  onChanged: _birth != null && isMinorToday(_birth!)
                      ? null
                      : (v) => setState(() => _isChild = v ?? false),
                  title: Text(l10n.addWardIsChild),
                ),
                if (_minor)
                  GuardianConsent(
                    value: _consent,
                    onChanged: (v) => setState(() => _consent = v),
                  ),
                if (error != null) ...[
                  gap,
                  Text(
                    error,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ],
                if (candidates != null && candidates.isNotEmpty) ...[
                  gap,
                  _Candidates(candidates: candidates),
                ],
                gap,
                if (candidates != null && candidates.isNotEmpty)
                  NysanaButton(
                    label: l10n.addWardCreateAnyway,
                    variant: NysanaButtonVariant.secondary,
                    loading: _saving,
                    onPressed: _saving
                        ? null
                        : () => unawaited(_create(confirmNew: true)),
                  )
                else
                  NysanaButton(
                    label: l10n.addWardCreate,
                    loading: _saving,
                    onPressed: _saving
                        ? null
                        : () => unawaited(_create(confirmNew: false)),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Candidates extends StatelessWidget {
  const _Candidates({required this.candidates});

  final List<PersonCandidate> candidates;

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaAppLocalizations.of(context);
    final theme = Theme.of(context);
    return NysanaCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionHeading(l10n.addWardCandidatesTitle),
          for (final c in candidates)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: NysanaSpacing.xs),
              child: Text(
                [
                  if (c.displayName.isNotEmpty) c.displayName,
                  c.nysanaNoText,
                  if (c.birthYear != null) '${c.birthYear}',
                  ?c.country,
                ].join(' · '),
                style: theme.textTheme.bodyLarge,
              ),
            ),
          const SizedBox(height: NysanaSpacing.sm),
          Text(l10n.addWardCandidatesHelp, style: theme.textTheme.bodySmall),
        ],
      ),
    );
  }
}
