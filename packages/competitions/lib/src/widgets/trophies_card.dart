import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nysana_ui/nysana_ui.dart';

import '../../l10n/generated/nysana_competitions_localizations.dart';
import '../data/models.dart';
import '../providers.dart';
import 'labels.dart';

/// «Трофеи» (T17) of the signed-in person ([personId] null) or of a managed
/// profile: medals for places 1–3 and badges of major tournaments, newest
/// first. A trophy opens its tournament via [onOpenTournament] (slug).
/// [showEmpty]: say so when there are none (own and ward profile); the
/// public page leaves the card out instead.
class TrophiesCard extends ConsumerWidget {
  const TrophiesCard({
    super.key,
    this.personId,
    this.nysanaNo,
    this.showEmpty = true,
    this.onOpenTournament,
  });

  /// A managed profile; null — the signed-in person (unless [nysanaNo]).
  final String? personId;

  /// The public page of this number: reads only what is public.
  final int? nysanaNo;
  final bool showEmpty;
  final ValueChanged<String>? onOpenTournament;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final no = nysanaNo;
    final async = no != null
        ? ref.watch(publicTrophiesProvider(no))
        : ref.watch(trophiesProvider(personId));
    return switch (async) {
      AsyncData(:final value) when value.isEmpty && !showEmpty =>
        const SizedBox.shrink(),
      AsyncData(:final value) => TrophiesView(
        trophies: value,
        onOpenTournament: onOpenTournament,
      ),
      // Trophies are extra: a failed read hides the card, never blocks.
      AsyncError() => const SizedBox.shrink(),
      _ => const SizedBox.shrink(),
    };
  }
}

/// The card itself, for given [trophies].
class TrophiesView extends StatelessWidget {
  const TrophiesView({
    super.key,
    required this.trophies,
    this.onOpenTournament,
  });

  final List<Trophy> trophies;
  final ValueChanged<String>? onOpenTournament;

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaCompetitionsLocalizations.of(context);
    final theme = Theme.of(context);
    final lang = languageOf(context);
    return NysanaCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            l10n.trophiesTitle,
            style: theme.textTheme.titleMedium?.copyWith(
              color: theme.colorScheme.primary,
            ),
          ),
          const SizedBox(height: NysanaSpacing.sm),
          if (trophies.isEmpty)
            Text(
              l10n.trophiesEmpty,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            )
          else
            for (final t in trophies)
              _TrophyTile(trophy: t, lang: lang, onOpen: onOpenTournament),
        ],
      ),
    );
  }
}

class _TrophyTile extends StatelessWidget {
  const _TrophyTile({required this.trophy, required this.lang, this.onOpen});

  final Trophy trophy;
  final String lang;
  final ValueChanged<String>? onOpen;

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaCompetitionsLocalizations.of(context);
    final theme = Theme.of(context);
    final t = trophy;
    final tournament = '${t.tournamentName.resolve(lang)} · ${t.startsOn.year}';
    final (Widget badge, String title, String subtitle) = switch (t.kind) {
      TrophyKind.medal => (
        _Medal(place: t.place ?? 0),
        l10n.trophiesPlace(t.place ?? 0),
        [
          t.disciplineName.resolve(lang),
          t.categoryName.resolve(lang),
          tournament,
        ].where((s) => s.isNotEmpty).join(' · '),
      ),
      TrophyKind.major => (
        CircleAvatar(
          radius: 18,
          backgroundColor: theme.colorScheme.primaryContainer,
          child: Icon(
            Icons.workspace_premium,
            color: theme.colorScheme.onPrimaryContainer,
            semanticLabel: l10n.trophiesMajor,
          ),
        ),
        l10n.trophiesMajor,
        tournament,
      ),
    };
    final open = onOpen;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: badge,
      title: Text(title, style: theme.textTheme.titleSmall),
      subtitle: Text(subtitle),
      trailing: open == null
          ? null
          : Icon(
              Icons.chevron_right,
              color: theme.colorScheme.onSurfaceVariant,
            ),
      onTap: open == null ? null : () => open(t.tournamentSlug),
    );
  }
}

/// A round medal with the place in it: gold for 1, the surface tones for 2
/// and 3 (outlined), so it reads in both themes without new colours.
class _Medal extends StatelessWidget {
  const _Medal({required this.place});

  final int place;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = NysanaColors.of(context);
    final (Color fill, Color ink) = switch (place) {
      1 => (colors.accent, colors.onAccent),
      2 => (
        theme.colorScheme.surfaceContainerHighest,
        theme.colorScheme.onSurface,
      ),
      _ => (
        theme.colorScheme.secondaryContainer,
        theme.colorScheme.onSecondaryContainer,
      ),
    };
    return Container(
      width: 36,
      height: 36,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: fill,
        shape: BoxShape.circle,
        border: Border.all(color: theme.colorScheme.outlineVariant),
      ),
      child: Text(
        '$place',
        style: theme.textTheme.titleSmall?.copyWith(
          color: ink,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}
