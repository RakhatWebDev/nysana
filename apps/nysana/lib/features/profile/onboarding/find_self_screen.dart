import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:nysana_id/nysana_id.dart';
import 'package:nysana_ui/nysana_ui.dart';

import '../../../l10n/generated/nysana_app_localizations.dart';
import '../pending_claim_refresher.dart';
import 'onboarding_input.dart';

/// `/me/find`, the first meeting after sign-in (plan task 5): «Найдём вас в
/// реестре».
///
/// 1. Name and year of birth → `find_person_candidates`.
/// 2. «Это я» on a record without an owner → a request to the platform
///    administrator (`request_profile`) → «Заявка отправлена».
/// 3. «Меня здесь нет» → a short form → `register_self` → the person's new
///    Nysana ID number.
///
/// Names are entered in the UI language's form: kk, ru, or latin for en.
/// Every failure shows an [ErrorBanner] whose «Повторить» repeats the step.
class FindSelfScreen extends ConsumerStatefulWidget {
  const FindSelfScreen({super.key});

  @override
  ConsumerState<FindSelfScreen> createState() => _FindSelfScreenState();
}

enum _Step { search, results, register, requested, registered }

enum _Action { search, claim, register }

class _FindSelfScreenState extends ConsumerState<FindSelfScreen> {
  final _family = TextEditingController();
  final _given = TextEditingController();
  final _patronymic = TextEditingController();
  final _year = TextEditingController();
  final _birthDate = TextEditingController();

  var _step = _Step.search;
  _Action? _busy;

  /// The failed step: its error and what «Повторить» repeats.
  (RegistryError, VoidCallback)? _error;

  /// Field errors of the current form, by field.
  final Map<String, String> _fieldErrors = {};

  List<PersonCandidate> _candidates = const [];

  /// The person has seen similar records and said none is them: the next
  /// `register_self` creates the profile (`p_confirm_new`).
  var _sawCandidates = false;

  /// The server found similar records only when registering.
  var _recheck = false;

  PersonSex? _sex;
  String _country = kOnboardingCountries.first;
  Registered? _registered;

  @override
  void dispose() {
    for (final c in [_family, _given, _patronymic, _year, _birthDate]) {
      c.dispose();
    }
    super.dispose();
  }

  String get _language => Localizations.localeOf(context).languageCode;

  RegistryRepository get _registry => ref.read(registryRepositoryProvider);

  /// Runs [call] as [action]: one at a time, with the busy state, and the
  /// banner on failure.
  Future<void> _guard<T>(
    _Action action,
    Future<RegistryResult<T>> Function() call,
    void Function(T value) onOk, {
    required VoidCallback retry,
  }) async {
    if (_busy != null) return;
    setState(() {
      _busy = action;
      _error = null;
    });
    final result = await call();
    if (!mounted) return;
    setState(() {
      _busy = null;
      switch (result) {
        case RegistryOk(:final value):
          onOk(value);
        case RegistryFailed(:final error):
          _error = (error, retry);
      }
    });
  }

  bool _validateNames(NysanaAppLocalizations l10n) {
    _fieldErrors
      ..remove('family')
      ..remove('given');
    if (_family.text.trim().isEmpty) {
      _fieldErrors['family'] = l10n.onboardingRequired;
    }
    if (_given.text.trim().isEmpty) {
      _fieldErrors['given'] = l10n.onboardingRequired;
    }
    return !_fieldErrors.containsKey('family') &&
        !_fieldErrors.containsKey('given');
  }

  void _search() {
    final l10n = NysanaAppLocalizations.of(context);
    final year = parseBirthYear(_year.text, DateTime.now());
    setState(() {
      _validateNames(l10n);
      _fieldErrors.remove('year');
      if (year == null) _fieldErrors['year'] = l10n.onboardingYearInvalid;
    });
    if (_fieldErrors.isNotEmpty || year == null) return;
    final names = namesInput(
      _language,
      family: _family.text,
      given: _given.text,
    );
    unawaited(
      _guard(
        _Action.search,
        () => _registry.findCandidates(
          names,
          birthYear: year,
          languageCode: _language,
        ),
        (candidates) {
          _candidates = candidates;
          _sawCandidates = candidates.isNotEmpty;
          _recheck = false;
          _step = _Step.results;
        },
        retry: _search,
      ),
    );
  }

  Future<void> _claim(PersonCandidate candidate) async {
    final l10n = NysanaAppLocalizations.of(context);
    final confirmed = await showConfirmSheet(
      context,
      title: l10n.onboardingClaimTitle,
      message: l10n.onboardingClaimMessage,
      confirmLabel: l10n.onboardingClaimConfirm,
    );
    if (!confirmed || !mounted) return;
    _sendClaim(candidate);
  }

  void _sendClaim(PersonCandidate candidate) => unawaited(
    _guard(
      _Action.claim,
      () => _registry.requestProfile(candidate.personId),
      (_) {
        _step = _Step.requested;
        // The pending request shows in Profile.
        unawaited(ref.read(idRepositoryProvider).refresh());
      },
      retry: () => _sendClaim(candidate),
    ),
  );

  void _register() {
    final l10n = NysanaAppLocalizations.of(context);
    final birthDate = parseBirthDate(_birthDate.text, DateTime.now());
    setState(() {
      _validateNames(l10n);
      _fieldErrors
        ..remove('birthDate')
        ..remove('sex');
      if (birthDate == null) {
        _fieldErrors['birthDate'] = l10n.onboardingBirthDateInvalid;
      }
      if (_sex == null) _fieldErrors['sex'] = l10n.onboardingSexRequired;
      // The server's own rule, checked here first: a child's profile is
      // made by a parent or guardian.
      if (birthDate != null && isMinorToday(birthDate)) {
        _fieldErrors['birthDate'] = NysanaIdLocalizations.of(
          context,
        ).registryMessage(RegistryError.minorRequiresGuardian);
      }
    });
    if (_fieldErrors.isNotEmpty || birthDate == null || _sex == null) return;
    final sex = _sex!;
    final names = namesInput(
      _language,
      family: _family.text,
      given: _given.text,
      patronymic: _patronymic.text,
    );
    unawaited(
      _guard(
        _Action.register,
        () => _registry.registerSelf(
          names: names,
          birthDate: birthDate,
          sex: sex,
          country: _country,
          confirmNew: _sawCandidates,
          languageCode: _language,
        ),
        (outcome) {
          switch (outcome) {
            case final Registered registered:
              _registered = registered;
              _step = _Step.registered;
              // Profile shows the new profile without a restart.
              unawaited(ref.read(idRepositoryProvider).refresh());
            case CandidatesFound(:final candidates):
              _candidates = candidates;
              _sawCandidates = true;
              _recheck = true;
              _step = _Step.results;
          }
        },
        retry: _register,
      ),
    );
  }

  void _toRegister() => setState(() {
    _error = null;
    _fieldErrors.clear();
    _step = _Step.register;
  });

  void _back() {
    if (_busy != null) return;
    final previous = switch (_step) {
      _Step.results => _Step.search,
      _Step.register => _Step.results,
      _ => null,
    };
    if (previous == null) {
      context.canPop() ? context.pop() : context.go('/me');
      return;
    }
    setState(() {
      _error = null;
      _fieldErrors.clear();
      _step = previous;
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaAppLocalizations.of(context);
    final session = ref.watch(sessionProvider);
    final done = _step == _Step.registered || _step == _Step.requested;
    final Widget body = switch (session) {
      _ when done => _steps(context, l10n),
      AsyncData(value: GuestSession()) => EmptyState(
        icon: Icons.person_outline,
        title: l10n.profileGuestInvite,
        actionLabel: l10n.profileSignIn,
        onAction: () => context.push('/sign-in'),
      ),
      AsyncData(value: SignedInSession(profile: ProfileLoaded())) => EmptyState(
        icon: Icons.badge_outlined,
        title: l10n.onboardingHasProfile,
        actionLabel: l10n.onboardingToProfile,
        onAction: () => context.go('/me'),
      ),
      AsyncData(
        value: SignedInSession(profile: ProfileNone(pendingClaim: _?)),
      ) =>
        _requested(context, l10n),
      AsyncData(value: SignedInSession(profile: ProfileFailed(:final error))) =>
        ErrorBanner(
          message: NysanaIdLocalizations.of(context).message(error),
          onRetry: () => unawaited(ref.read(idRepositoryProvider).refresh()),
        ),
      AsyncData(value: SignedInSession(profile: ProfileNone())) => _steps(
        context,
        l10n,
      ),
      AsyncError() => ErrorBanner(
        onRetry: () => ref.invalidate(sessionProvider),
      ),
      _ => const Center(child: CircularProgressIndicator()),
    };
    return PopScope(
      canPop: _step == _Step.search || done,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
      },
      child: Scaffold(
        appBar: AppBar(
          leading: done ? null : BackButton(onPressed: _back),
          automaticallyImplyLeading: !done,
          title: Text(l10n.onboardingTitle),
        ),
        body: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: NysanaSizes.contentMaxWidth,
            ),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(NysanaSpacing.xl),
              child: body,
            ),
          ),
        ),
      ),
    );
  }

  Widget _steps(BuildContext context, NysanaAppLocalizations l10n) {
    final error = _error;
    final children = switch (_step) {
      _Step.search => _searchForm(context, l10n),
      _Step.results => _results(context, l10n),
      _Step.register => _registerForm(context, l10n),
      _Step.requested => [_requested(context, l10n)],
      _Step.registered => [_number(context, l10n)],
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (error != null) ...[
          ErrorBanner(
            message: NysanaIdLocalizations.of(
              context,
            ).registryMessage(error.$1),
            onRetry: error.$2,
          ),
          const SizedBox(height: NysanaSpacing.lg),
        ],
        ...children,
      ],
    );
  }

  List<Widget> _nameFields(
    NysanaAppLocalizations l10n, {
    required bool patronymic,
  }) {
    final latin = _language == 'en';
    return [
      if (latin) ...[
        Text(
          l10n.onboardingLatinHint,
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: NysanaSpacing.sm),
      ],
      NysanaTextField(
        label: l10n.onboardingFamilyName,
        controller: _family,
        errorText: _fieldErrors['family'],
        textInputAction: TextInputAction.next,
        autofillHints: const [AutofillHints.familyName],
        enabled: _busy == null,
      ),
      const SizedBox(height: NysanaSpacing.md),
      NysanaTextField(
        label: l10n.onboardingGivenName,
        controller: _given,
        errorText: _fieldErrors['given'],
        textInputAction: TextInputAction.next,
        autofillHints: const [AutofillHints.givenName],
        enabled: _busy == null,
      ),
      if (patronymic && !latin) ...[
        const SizedBox(height: NysanaSpacing.md),
        NysanaTextField(
          label: l10n.onboardingPatronymic,
          controller: _patronymic,
          textInputAction: TextInputAction.next,
          autofillHints: const [AutofillHints.middleName],
          enabled: _busy == null,
        ),
      ],
    ];
  }

  List<Widget> _searchForm(
    BuildContext context,
    NysanaAppLocalizations l10n,
  ) => [
    Text(l10n.onboardingIntro, style: Theme.of(context).textTheme.bodyMedium),
    const SizedBox(height: NysanaSpacing.xl),
    ..._nameFields(l10n, patronymic: false),
    const SizedBox(height: NysanaSpacing.md),
    TextField(
      controller: _year,
      enabled: _busy == null,
      keyboardType: TextInputType.number,
      textInputAction: TextInputAction.search,
      inputFormatters: [
        FilteringTextInputFormatter.digitsOnly,
        LengthLimitingTextInputFormatter(4),
      ],
      onSubmitted: (_) => _search(),
      decoration: InputDecoration(
        labelText: l10n.onboardingBirthYear,
        errorText: _fieldErrors['year'],
      ),
    ),
    const SizedBox(height: NysanaSpacing.xl),
    NysanaButton(
      label: l10n.onboardingSearch,
      icon: Icons.search,
      expanded: true,
      loading: _busy == _Action.search,
      onPressed: _busy == null ? _search : null,
    ),
  ];

  List<Widget> _results(BuildContext context, NysanaAppLocalizations l10n) {
    final theme = Theme.of(context);
    return [
      Text(
        _candidates.isEmpty
            ? l10n.onboardingNoResults
            : l10n.onboardingResultsTitle,
        style: theme.textTheme.titleMedium,
      ),
      if (_recheck) ...[
        const SizedBox(height: NysanaSpacing.sm),
        Text(l10n.onboardingResultsRecheck, style: theme.textTheme.bodyMedium),
      ],
      const SizedBox(height: NysanaSpacing.lg),
      for (final candidate in _candidates) ...[
        _CandidateCard(
          candidate: candidate,
          busy: _busy != null,
          onClaim: () => unawaited(_claim(candidate)),
        ),
        const SizedBox(height: NysanaSpacing.sm),
      ],
      const SizedBox(height: NysanaSpacing.lg),
      NysanaButton(
        label: _candidates.isEmpty
            ? l10n.onboardingCreateProfile
            : l10n.onboardingNotHere,
        variant: _candidates.isEmpty
            ? NysanaButtonVariant.primary
            : NysanaButtonVariant.secondary,
        expanded: true,
        onPressed: _busy == null ? _toRegister : null,
      ),
    ];
  }

  List<Widget> _registerForm(
    BuildContext context,
    NysanaAppLocalizations l10n,
  ) {
    final theme = Theme.of(context);
    final countries = countryNames(l10n);
    return [
      Text(l10n.onboardingRegisterTitle, style: theme.textTheme.titleMedium),
      const SizedBox(height: NysanaSpacing.lg),
      ..._nameFields(l10n, patronymic: true),
      const SizedBox(height: NysanaSpacing.md),
      TextField(
        controller: _birthDate,
        enabled: _busy == null,
        keyboardType: TextInputType.datetime,
        inputFormatters: [
          FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
          LengthLimitingTextInputFormatter(10),
        ],
        decoration: InputDecoration(
          labelText: l10n.onboardingBirthDate,
          hintText: l10n.onboardingBirthDateHint,
          helperText: l10n.onboardingBirthDatePrivate,
          errorText: _fieldErrors['birthDate'],
          errorMaxLines: 3,
        ),
      ),
      const SizedBox(height: NysanaSpacing.lg),
      Text(l10n.onboardingSex, style: theme.textTheme.labelLarge),
      const SizedBox(height: NysanaSpacing.sm),
      SegmentedButton<PersonSex>(
        segments: [
          ButtonSegment(
            value: PersonSex.male,
            label: Text(l10n.onboardingSexMale),
          ),
          ButtonSegment(
            value: PersonSex.female,
            label: Text(l10n.onboardingSexFemale),
          ),
        ],
        selected: {?_sex},
        emptySelectionAllowed: true,
        onSelectionChanged: _busy == null
            ? (selection) => setState(() {
                _sex = selection.firstOrNull;
                _fieldErrors.remove('sex');
              })
            : null,
      ),
      if (_fieldErrors['sex'] case final sexError?) ...[
        const SizedBox(height: NysanaSpacing.xs),
        Text(
          sexError,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.error,
          ),
        ),
      ],
      const SizedBox(height: NysanaSpacing.lg),
      DropdownButtonFormField<String>(
        initialValue: _country,
        decoration: InputDecoration(labelText: l10n.onboardingCountry),
        items: [
          for (final code in kOnboardingCountries)
            DropdownMenuItem(value: code, child: Text(countries[code]!)),
        ],
        onChanged: _busy == null
            ? (code) => setState(() => _country = code ?? _country)
            : null,
      ),
      const SizedBox(height: NysanaSpacing.xl),
      NysanaButton(
        label: l10n.onboardingRegister,
        expanded: true,
        loading: _busy == _Action.register,
        onPressed: _busy == null ? _register : null,
      ),
    ];
  }

  Widget _requested(BuildContext context, NysanaAppLocalizations l10n) {
    final state = EmptyState(
      icon: Icons.hourglass_top,
      title: l10n.onboardingRequestedTitle,
      message: l10n.onboardingRequestedMessage,
      actionLabel: l10n.onboardingToProfile,
      onAction: () => context.go('/me'),
    );
    // Read the profile again until the administrator decides.
    final waiting = switch (ref.watch(sessionProvider)) {
      AsyncData(value: SignedInSession(profile: ProfileNone())) => true,
      _ => false,
    };
    return waiting ? PendingClaimRefresher(child: state) : state;
  }

  Widget _number(BuildContext context, NysanaAppLocalizations l10n) {
    final theme = Theme.of(context);
    final registered = _registered!;
    return Column(
      children: [
        const SizedBox(height: NysanaSpacing.xl),
        Text(
          l10n.onboardingRegisteredTitle,
          style: theme.textTheme.titleMedium,
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: NysanaSpacing.md),
        SelectableText(
          registered.nysanaNoText,
          style: theme.textTheme.displaySmall?.copyWith(
            color: theme.colorScheme.primary,
          ),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: NysanaSpacing.md),
        Text(
          l10n.onboardingRegisteredMessage,
          style: theme.textTheme.bodyMedium,
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: NysanaSpacing.xl),
        NysanaButton(
          label: l10n.onboardingToProfile,
          onPressed: () => context.go('/me'),
        ),
      ],
    );
  }
}

class _CandidateCard extends StatelessWidget {
  const _CandidateCard({
    required this.candidate,
    required this.busy,
    required this.onClaim,
  });

  final PersonCandidate candidate;
  final bool busy;
  final VoidCallback onClaim;

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaAppLocalizations.of(context);
    final theme = Theme.of(context);
    final countries = countryNames(l10n);
    final details = [
      candidate.nysanaNoText,
      if (candidate.birthYear case final year?) '$year',
      if (candidate.country case final country?) countries[country] ?? country,
    ].join(' · ');
    return NysanaCard(
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  candidate.displayName.isEmpty
                      ? l10n.onboardingNoName
                      : candidate.displayName,
                  style: theme.textTheme.titleSmall,
                ),
                const SizedBox(height: NysanaSpacing.xs),
                Text(
                  details,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: NysanaSpacing.md),
          if (candidate.hasOwner)
            StatusChip(label: l10n.onboardingOwned)
          else
            NysanaButton(
              label: l10n.onboardingThisIsMe,
              variant: NysanaButtonVariant.secondary,
              onPressed: busy ? null : onClaim,
            ),
        ],
      ),
    );
  }
}
