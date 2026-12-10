import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:nysana_id/nysana_id.dart';
import 'package:nysana_ui/nysana_ui.dart';

import '../../l10n/generated/nysana_app_localizations.dart';
import 'person_form.dart';
import 'person_text.dart';
import 'profile_providers.dart';

/// `/me/person/:id/edit`: one's own profile or a ward's. Sends only what
/// changed: a name form edited in one language leaves the others as they
/// are (`update_person` replaces only the forms it is given).
///
/// A child's birth date is read-only (only a platform administrator changes
/// it, `minor_birth_date_locked`); an operator may still edit it.
class EditPersonScreen extends ConsumerWidget {
  const EditPersonScreen({super.key, required this.personId});

  final String personId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = NysanaAppLocalizations.of(context);
    final session = ref.watch(sessionProvider).value;
    final isOperator = session is SignedInSession && session.isOperator;
    final ownPersonId = switch (session) {
      SignedInSession(profile: ProfileLoaded(:final profile)) =>
        profile.personId,
      _ => null,
    };
    final Widget body = switch (ref.watch(personProvider(personId))) {
      AsyncData(value: RegistryOk(value: final profile)) => _Form(
        profile: profile,
        isSelf: profile.personId == ownPersonId,
        isOperator: isOperator,
      ),
      AsyncData(value: RegistryFailed(:final error)) => Padding(
        padding: const EdgeInsets.all(NysanaSpacing.lg),
        child: ErrorBanner(
          message: NysanaIdLocalizations.of(context).registryMessage(error),
          onRetry: () => ref.invalidate(personProvider(personId)),
        ),
      ),
      AsyncError() => Padding(
        padding: const EdgeInsets.all(NysanaSpacing.lg),
        child: ErrorBanner(
          onRetry: () => ref.invalidate(personProvider(personId)),
        ),
      ),
      _ => const Padding(
        padding: EdgeInsets.all(NysanaSpacing.xxl),
        child: Center(child: CircularProgressIndicator()),
      ),
    };
    return Scaffold(
      appBar: AppBar(title: Text(l10n.editTitle)),
      body: SingleChildScrollView(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: NysanaSizes.contentMaxWidth,
            ),
            child: body,
          ),
        ),
      ),
    );
  }
}

class _Form extends ConsumerStatefulWidget {
  const _Form({
    required this.profile,
    required this.isSelf,
    required this.isOperator,
  });

  final Profile profile;
  final bool isSelf;
  final bool isOperator;

  @override
  ConsumerState<_Form> createState() => _FormState();
}

class _FormState extends ConsumerState<_Form> {
  late final List<NameFormFields> _forms;
  late final TextEditingController _country;
  late final TextEditingController _birthDate;
  late PersonSex? _sex;
  bool _guardianConsent = false;
  bool _showErrors = false;
  bool _saving = false;
  String? _error;

  Profile get _p => widget.profile;

  /// The original form of each locale, to compare with.
  NameForm? _original(NameLocale locale) => switch (locale) {
    NameLocale.kk => _p.names.kk,
    NameLocale.ru => _p.names.ru,
    NameLocale.latin => latinForm(_p.names),
  };

  bool get _birthLocked => _p.isMinorOn(DateTime.now()) && !widget.isOperator;

  @override
  void initState() {
    super.initState();
    _forms = [
      for (final l in NameLocale.values) NameFormFields(l, _original(l)),
    ];
    _country = TextEditingController(text: _p.country ?? '');
    final birth = _p.birthDate;
    _birthDate = TextEditingController(
      text: birth == null ? '' : formatDate(birth),
    );
    _sex = _p.sex;
  }

  @override
  void dispose() {
    for (final f in _forms) {
      f.dispose();
    }
    _country.dispose();
    _birthDate.dispose();
    super.dispose();
  }

  /// The typed birth date when it differs from the stored one; null when
  /// unchanged or empty.
  DateTime? get _newBirthDate {
    final d = parseDate(_birthDate.text);
    final old = _p.birthDate;
    if (d == null) return null;
    if (old != null &&
        old.year == d.year &&
        old.month == d.month &&
        old.day == d.day) {
      return null;
    }
    return d;
  }

  /// A ward becomes a child by the new birth date: consent is needed.
  bool get _needsConsent {
    final d = _newBirthDate;
    return !widget.isSelf &&
        d != null &&
        !_p.isMinorOn(DateTime.now()) &&
        isMinorToday(d);
  }

  String? get _birthError {
    final text = _birthDate.text.trim();
    if (text.isEmpty || _birthLocked) return null;
    return parseDate(text) == null
        ? NysanaAppLocalizations.of(context).editBirthDateInvalid
        : null;
  }

  String? get _countryError {
    final text = _country.text.trim();
    if (text.isEmpty) return null;
    return parseCountry(text) == null
        ? NysanaAppLocalizations.of(context).editCountryInvalid
        : null;
  }

  Future<void> _save() async {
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
    if (_needsConsent && !_guardianConsent) {
      setState(() => _error = l10n.addWardConsentRequired);
      return;
    }
    final patch = <NameLocale, NameForm?>{
      for (final f in _forms)
        if (f.value != _original(f.locale)) f.locale: f.value,
    };
    final country = parseCountry(_country.text);
    final sex = _sex;
    setState(() => _saving = true);
    final result = await ref
        .read(profileRepositoryProvider)
        .updatePerson(
          _p.personId,
          names: patch.isEmpty ? null : NamesPatch(patch),
          birthDate: _birthLocked ? null : _newBirthDate,
          sex: sex != _p.sex ? sex : null,
          country: country != _p.country ? country : null,
          guardianConsent: _needsConsent && _guardianConsent,
        );
    if (result is RegistryOk) {
      await ref.read(idRepositoryProvider).refresh();
      ref.invalidate(personProvider(_p.personId));
    }
    if (!mounted) return;
    switch (result) {
      case RegistryOk():
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(l10n.editSaved)));
        context.pop();
      case RegistryFailed(:final error):
        setState(() {
          _saving = false;
          _error = NysanaIdLocalizations.of(context).registryMessage(error);
        });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaAppLocalizations.of(context);
    final gap = const SizedBox(height: NysanaSpacing.lg);
    final error = _error;
    return Padding(
      padding: const EdgeInsets.all(NysanaSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          NameFormsEditor(forms: _forms, showErrors: _showErrors),
          gap,
          NysanaTextField(
            key: const Key('country'),
            label: l10n.profileCountry,
            hint: l10n.editCountryHint,
            controller: _country,
            errorText: _showErrors ? _countryError : null,
          ),
          gap,
          SexChoice(value: _sex, onChanged: (v) => setState(() => _sex = v)),
          gap,
          NysanaTextField(
            key: const Key('birthDate'),
            label: l10n.profileBirthDate,
            hint: l10n.editBirthDateHint,
            controller: _birthDate,
            enabled: !_birthLocked,
            keyboardType: TextInputType.datetime,
            onChanged: (_) => setState(() {}),
            errorText: _showErrors ? _birthError : null,
          ),
          const SizedBox(height: NysanaSpacing.xs),
          Text(
            _birthLocked
                ? l10n.editBirthDateLocked
                : l10n.profileBirthDatePrivate,
            style: Theme.of(context).textTheme.bodySmall,
          ),
          if (_needsConsent) ...[
            gap,
            GuardianConsent(
              value: _guardianConsent,
              onChanged: (v) => setState(() => _guardianConsent = v),
            ),
          ],
          if (error != null) ...[
            gap,
            Text(
              error,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ],
          gap,
          NysanaButton(
            label: l10n.editSave,
            loading: _saving,
            onPressed: _saving ? null : () => unawaited(_save()),
          ),
        ],
      ),
    );
  }
}

/// The guardian's consent mark with what it means (task 7).
class GuardianConsent extends StatelessWidget {
  const GuardianConsent({
    super.key,
    required this.value,
    required this.onChanged,
  });

  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaAppLocalizations.of(context);
    return NysanaCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CheckboxListTile(
            key: const Key('guardianConsent'),
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            value: value,
            onChanged: (v) => onChanged(v ?? false),
            title: Text(l10n.addWardConsent),
          ),
          Text(
            l10n.addWardConsentHelp,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}
