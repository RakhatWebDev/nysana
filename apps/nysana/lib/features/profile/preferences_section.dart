import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nysana_ui/nysana_ui.dart';

import '../../l10n/generated/nysana_app_localizations.dart';
import '../../shared/club_calendar.dart';
import '../../shared/preferences.dart';
import '../../shared/weekly_summary.dart';

/// The language (kk, ru, en, each named in itself) and theme choice. Saved on
/// the device; shown on Profile for everyone, guests included.
class PreferencesSection extends ConsumerWidget {
  const PreferencesSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = NysanaAppLocalizations.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Heading(l10n.settingsLanguage),
        RadioGroup<String>(
          groupValue: ref.watch(appLocaleProvider).languageCode,
          onChanged: (code) {
            if (code != null) {
              unawaited(ref.read(appLocaleProvider.notifier).select(code));
            }
          },
          child: Column(
            children: [
              for (final (code, name) in [
                ('kk', l10n.settingsLanguageKk),
                ('ru', l10n.settingsLanguageRu),
                ('en', l10n.settingsLanguageEn),
              ])
                RadioListTile<String>(value: code, title: Text(name)),
            ],
          ),
        ),
        _Heading(l10n.settingsTheme),
        RadioGroup<ThemeMode>(
          groupValue: ref.watch(appThemeModeProvider),
          onChanged: (mode) {
            if (mode != null) {
              unawaited(ref.read(appThemeModeProvider.notifier).select(mode));
            }
          },
          child: Column(
            children: [
              for (final (mode, name) in [
                (ThemeMode.system, l10n.settingsThemeSystem),
                (ThemeMode.light, l10n.settingsThemeLight),
                (ThemeMode.dark, l10n.settingsThemeDark),
              ])
                RadioListTile<ThemeMode>(value: mode, title: Text(name)),
            ],
          ),
        ),
        // The phone's own reminders; the web has none.
        if (!kIsWeb) ...[
          _Heading(l10n.settingsReminders),
          SwitchListTile(
            key: const ValueKey('settings-club-reminders'),
            title: Text(l10n.settingsClubReminders),
            subtitle: Text(l10n.settingsClubRemindersHint),
            value: ref.watch(clubRemindersEnabledProvider),
            onChanged: (on) => unawaited(
              ref.read(clubRemindersEnabledProvider.notifier).select(on),
            ),
          ),
          SwitchListTile(
            key: const ValueKey('settings-weekly-summary'),
            title: Text(l10n.settingsWeeklySummary),
            subtitle: Text(l10n.settingsWeeklySummaryHint),
            value: ref.watch(weeklySummaryEnabledProvider),
            onChanged: (on) => unawaited(
              ref.read(weeklySummaryEnabledProvider.notifier).select(on),
            ),
          ),
        ],
      ],
    );
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(
        NysanaSpacing.lg,
        NysanaSpacing.xl,
        NysanaSpacing.lg,
        NysanaSpacing.xs,
      ),
      child: Semantics(
        header: true,
        child: Text(
          text,
          style: theme.textTheme.titleSmall?.copyWith(
            color: theme.colorScheme.primary,
          ),
        ),
      ),
    );
  }
}
