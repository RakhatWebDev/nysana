import 'dart:async';

import 'package:flutter/material.dart';
import 'package:nysana_ui/nysana_ui.dart';

import 'l10n/generated/showcase_localizations.dart';

void main() => runApp(const ShowcaseApp());

/// Every nysana_ui component on one page, with a light/dark toggle and a
/// kk/ru/en switch, for checking by eye.
class ShowcaseApp extends StatefulWidget {
  const ShowcaseApp({super.key});

  @override
  State<ShowcaseApp> createState() => _ShowcaseAppState();
}

class _ShowcaseAppState extends State<ShowcaseApp> {
  var _dark = false;
  var _locale = const Locale('kk');

  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    onGenerateTitle: (context) => ShowcaseLocalizations.of(context).appTitle,
    theme: NysanaTheme.light(),
    darkTheme: NysanaTheme.dark(),
    themeMode: _dark ? ThemeMode.dark : ThemeMode.light,
    locale: _locale,
    localizationsDelegates: const [
      ShowcaseLocalizations.delegate,
      ...NysanaUiLocalizations.localizationsDelegates,
    ],
    supportedLocales: NysanaUiLocalizations.supportedLocales,
    home: ShowcasePage(
      dark: _dark,
      onDarkChanged: (value) => setState(() => _dark = value),
      locale: _locale,
      onLocaleChanged: (value) => setState(() => _locale = value),
    ),
  );
}

class ShowcasePage extends StatefulWidget {
  const ShowcasePage({
    super.key,
    required this.dark,
    required this.onDarkChanged,
    required this.locale,
    required this.onLocaleChanged,
  });

  final bool dark;
  final ValueChanged<bool> onDarkChanged;
  final Locale locale;
  final ValueChanged<Locale> onLocaleChanged;

  @override
  State<ShowcasePage> createState() => _ShowcasePageState();
}

class _ShowcasePageState extends State<ShowcasePage> {
  final _email = TextEditingController(text: 'aliya@');
  var _tab = 1;
  var _saving = false;
  bool? _sheetAnswer;
  Timer? _saveTimer;

  @override
  void dispose() {
    _saveTimer?.cancel();
    _email.dispose();
    super.dispose();
  }

  void _save() {
    setState(() => _saving = true);
    _saveTimer = Timer(
      const Duration(seconds: 2),
      () => setState(() => _saving = false),
    );
  }

  Future<void> _askToLeave(ShowcaseLocalizations s) async {
    final answer = await showConfirmSheet(
      context,
      title: s.sheetTitle,
      message: s.sheetMessage,
      confirmLabel: s.sheetConfirm,
    );
    if (mounted) setState(() => _sheetAnswer = answer);
  }

  @override
  Widget build(BuildContext context) {
    final s = ShowcaseLocalizations.of(context);
    final text = Theme.of(context).textTheme;
    final emailValid = _email.text.isEmpty || _email.text.contains('.');

    return Scaffold(
      appBar: AppBar(title: Text(s.appTitle)),
      bottomNavigationBar: NysanaBottomBar(
        currentIndex: _tab,
        onSelected: (i) => setState(() => _tab = i),
        items: [
          NysanaBottomBarItem(
            icon: Icons.home_outlined,
            selectedIcon: Icons.home,
            label: s.tabHome,
          ),
          NysanaBottomBarItem(
            icon: Icons.emoji_events_outlined,
            selectedIcon: Icons.emoji_events,
            label: s.tabTournaments,
          ),
          NysanaBottomBarItem(
            icon: Icons.leaderboard_outlined,
            selectedIcon: Icons.leaderboard,
            label: s.tabLeague,
          ),
          NysanaBottomBarItem(
            icon: Icons.fitness_center_outlined,
            selectedIcon: Icons.fitness_center,
            label: s.tabTraining,
          ),
          NysanaBottomBarItem(
            icon: Icons.person_outline,
            selectedIcon: Icons.person,
            label: s.tabProfile,
          ),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            maxWidth: NysanaSizes.contentMaxWidth,
          ),
          child: ListView(
            padding: const EdgeInsets.all(NysanaSpacing.lg),
            children: [
              _Controls(
                dark: widget.dark,
                onDarkChanged: widget.onDarkChanged,
                locale: widget.locale,
                onLocaleChanged: widget.onLocaleChanged,
              ),
              _Section(
                title: s.sectionTypography,
                children: [
                  Text(s.typographyHeadline, style: text.headlineSmall),
                  Text(s.typographyBody, style: text.bodyLarge),
                  for (final weight in const [
                    FontWeight.w400,
                    FontWeight.w500,
                    FontWeight.w600,
                    FontWeight.w700,
                  ])
                    Text(
                      s.kazakhLetters,
                      style: text.titleMedium?.copyWith(fontWeight: weight),
                    ),
                ],
              ),
              _Section(
                title: s.sectionButtons,
                children: [
                  NysanaButton(
                    label: _saving ? s.buttonLoading : s.buttonPrimary,
                    loading: _saving,
                    onPressed: _save,
                  ),
                  NysanaButton(
                    label: s.buttonAdd,
                    icon: Icons.add,
                    onPressed: () {},
                  ),
                  NysanaButton(
                    label: s.buttonSecondary,
                    variant: NysanaButtonVariant.secondary,
                    onPressed: () {},
                  ),
                  NysanaButton(
                    label: s.buttonText,
                    variant: NysanaButtonVariant.text,
                    onPressed: () {},
                  ),
                  NysanaButton(label: s.buttonDisabled, onPressed: null),
                ],
              ),
              _Section(
                title: s.sectionTextField,
                children: [
                  NysanaTextField(
                    label: s.fieldNameLabel,
                    hint: s.fieldNameHint,
                    textInputAction: TextInputAction.next,
                  ),
                  NysanaTextField(
                    label: s.fieldEmailLabel,
                    controller: _email,
                    keyboardType: TextInputType.emailAddress,
                    errorText: emailValid ? null : s.fieldEmailError,
                    onChanged: (_) => setState(() {}),
                  ),
                ],
              ),
              _Section(
                title: s.sectionCard,
                children: [
                  NysanaCard(
                    onTap: () {},
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(s.cardTitle, style: text.titleMedium),
                        const SizedBox(height: NysanaSpacing.xs),
                        Text(s.cardSubtitle, style: text.bodyMedium),
                        const SizedBox(height: NysanaSpacing.md),
                        StatusChip(label: s.chipOpen, kind: StatusKind.success),
                      ],
                    ),
                  ),
                ],
              ),
              _Section(
                title: s.sectionStatusChips,
                children: [
                  Wrap(
                    spacing: NysanaSpacing.sm,
                    runSpacing: NysanaSpacing.sm,
                    children: [
                      StatusChip(label: s.chipDraft),
                      StatusChip(
                        label: s.chipConfirmed,
                        kind: StatusKind.success,
                        icon: Icons.check,
                      ),
                      StatusChip(
                        label: s.chipPending,
                        kind: StatusKind.warning,
                        icon: Icons.schedule,
                      ),
                      StatusChip(
                        label: s.chipRejected,
                        kind: StatusKind.error,
                        icon: Icons.close,
                      ),
                      StatusChip(
                        label: s.chipNew,
                        kind: StatusKind.info,
                        icon: Icons.info_outline,
                      ),
                    ],
                  ),
                ],
              ),
              _Section(
                title: s.sectionEmptyState,
                children: [
                  NysanaCard(
                    child: EmptyState(
                      icon: Icons.emoji_events_outlined,
                      title: s.emptyTitle,
                      message: s.emptyMessage,
                      actionLabel: s.emptyAction,
                      onAction: () {},
                    ),
                  ),
                ],
              ),
              _Section(
                title: s.sectionBanners,
                children: [
                  ErrorBanner(onRetry: () {}),
                  ErrorBanner(message: s.errorMessage, onRetry: () {}),
                  const OfflineBanner(),
                ],
              ),
              _Section(
                title: s.sectionConfirmSheet,
                children: [
                  NysanaButton(
                    label: s.sheetOpen,
                    variant: NysanaButtonVariant.secondary,
                    onPressed: () => _askToLeave(s),
                  ),
                  if (_sheetAnswer != null)
                    Text(_sheetAnswer! ? s.sheetAnswerYes : s.sheetAnswerNo),
                ],
              ),
              _Section(
                title: s.sectionBottomBar,
                children: [
                  Text(
                    [
                      s.tabHome,
                      s.tabTournaments,
                      s.tabLeague,
                      s.tabTraining,
                      s.tabProfile,
                    ][_tab],
                    style: text.bodyLarge,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Controls extends StatelessWidget {
  const _Controls({
    required this.dark,
    required this.onDarkChanged,
    required this.locale,
    required this.onLocaleChanged,
  });

  final bool dark;
  final ValueChanged<bool> onDarkChanged;
  final Locale locale;
  final ValueChanged<Locale> onLocaleChanged;

  @override
  Widget build(BuildContext context) {
    final s = ShowcaseLocalizations.of(context);
    return NysanaCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(s.darkTheme),
            value: dark,
            onChanged: onDarkChanged,
          ),
          const SizedBox(height: NysanaSpacing.sm),
          SegmentedButton<String>(
            showSelectedIcon: false,
            segments: [
              ButtonSegment(value: 'kk', label: Text(s.languageKk)),
              ButtonSegment(value: 'ru', label: Text(s.languageRu)),
              ButtonSegment(value: 'en', label: Text(s.languageEn)),
            ],
            selected: {locale.languageCode},
            onSelectionChanged: (value) => onLocaleChanged(Locale(value.first)),
          ),
        ],
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: NysanaSpacing.xl),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: Theme.of(context).textTheme.titleLarge),
        for (final child in children) ...[
          const SizedBox(height: NysanaSpacing.md),
          child,
        ],
      ],
    ),
  );
}
