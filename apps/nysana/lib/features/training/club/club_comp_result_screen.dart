import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nysana_club/nysana_club.dart';
import 'package:nysana_ui/nysana_ui.dart';

import '../../../l10n/generated/nysana_app_localizations.dart';
import '../training_text.dart';
import 'club_providers.dart';
import 'club_text.dart';

/// A finished club competition for every member
/// (`/training/club/:id/result/:compId`, T34): places, the qualification
/// table and the bracket, read from the server.
class ClubCompResultScreen extends ConsumerWidget {
  const ClubCompResultScreen({required this.compId, super.key});

  final String compId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = NysanaAppLocalizations.of(context);
    final theme = Theme.of(context);
    final async = ref.watch(clubCompetitionProvider(compId));
    return Scaffold(
      appBar: AppBar(title: Text(l10n.compResultTitle)),
      body: switch (async) {
        AsyncData(value: final c) => ListView(
          padding: const EdgeInsets.all(NysanaSpacing.lg),
          children: [
            Text(
              [
                sessionWhen(context, c.startedAt),
                compDiscipline(l10n, c.disciplineKey, c.disciplineLabel),
                if (c.distanceM case final d?) distanceText(l10n, d),
              ].where((s) => s.isNotEmpty).join(' · '),
              key: const ValueKey('result-header'),
              style: theme.textTheme.bodySmall,
            ),
            if (c.places.isNotEmpty) ...[
              const SizedBox(height: NysanaSpacing.lg),
              Text(l10n.compPlaces, style: theme.textTheme.titleMedium),
              for (final p in [
                ...c.places,
              ]..sort((a, b) => a.place.compareTo(b.place)))
                ListTile(
                  key: ValueKey('result-place-${p.entryId}'),
                  contentPadding: EdgeInsets.zero,
                  leading: SizedBox(width: 32, child: Text('${p.place}')),
                  title: Text(_name(l10n, c.entry(p.entryId))),
                ),
            ],
            const SizedBox(height: NysanaSpacing.lg),
            Text(l10n.compTable, style: theme.textTheme.titleMedium),
            // Равные по сумме — в порядке итоговых мест (перестрелка на
            // черте, сетка), чтобы таблица не спорила с местами.
            for (final (i, e)
                in ([...c.entries]..sort((a, b) {
                      final d = b.total.compareTo(a.total);
                      if (d != 0) return d;
                      return _placeOf(
                        c,
                        a.entryId,
                      ).compareTo(_placeOf(c, b.entryId));
                    }))
                    .indexed)
              ListTile(
                key: ValueKey('result-row-${e.entryId}'),
                contentPadding: EdgeInsets.zero,
                leading: SizedBox(width: 32, child: Text('${i + 1}')),
                title: Text(_name(l10n, e)),
                trailing: Text(
                  '${e.total}',
                  style: theme.textTheme.titleMedium,
                ),
              ),
            if (c.matches.isNotEmpty) ...[
              const SizedBox(height: NysanaSpacing.lg),
              Text(
                c.ladder ? l10n.compLadder : l10n.compBracket,
                style: theme.textTheme.titleMedium,
              ),
              // Лесенка — сверху финал, снизу первая ступень.
              for (final m in c.ladder ? c.matches.reversed : c.matches)
                ListTile(
                  key: ValueKey('result-match-${m.round}-${m.slot}'),
                  contentPadding: EdgeInsets.zero,
                  leading: SizedBox(
                    width: 48,
                    child: Text(
                      c.ladder
                          ? ladderStepName(
                              l10n,
                              c.bracketSize,
                              c.matches.length,
                              m.round,
                            )
                          : _round(l10n, c.bracketSize, m),
                    ),
                  ),
                  title: Text(
                    '${_name(l10n, c.entry(m.entryA))} — '
                    '${_name(l10n, c.entry(m.entryB))}',
                  ),
                  // A shoot-off winner is marked with «*».
                  subtitle: Text(
                    '${m.sumA}${m.shootoffWinner == 'a' ? '*' : ''}:'
                    '${m.sumB}${m.shootoffWinner == 'b' ? '*' : ''}',
                  ),
                ),
            ],
          ],
        ),
        AsyncError(:final error) => Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(clubErrorText(l10n, error)),
              const SizedBox(height: NysanaSpacing.md),
              NysanaButton(
                label: l10n.clubRetry,
                onPressed: () =>
                    ref.invalidate(clubCompetitionProvider(compId)),
              ),
            ],
          ),
        ),
        _ => const Center(child: CircularProgressIndicator()),
      },
    );
  }

  static String _name(NysanaAppLocalizations l10n, ClubCompetitionEntry? e) =>
      switch (e) {
        null => '—',
        ClubCompetitionEntry(guest: true) => '${e.name} (${l10n.compGuest})',
        _ => e.name,
      };

  /// «1/4», «1/2», «Финал», «За 3-е место» from the bracket size.
  static String _round(
    NysanaAppLocalizations l10n,
    int size,
    ClubCompetitionMatch m,
  ) {
    final rounds = switch (size) {
      4 => 2,
      8 => 3,
      _ => 4,
    };
    final left = rounds - m.round;
    if (left == 1 && m.slot == 1) return l10n.compRoundBronze;
    return switch (left) {
      1 => l10n.compRoundFinal,
      2 => '1/2',
      3 => '1/4',
      _ => '1/8',
    };
  }
}

/// The target's name, or the archer's own label.
String compDiscipline(
  NysanaAppLocalizations l10n,
  String? key,
  String? label,
) => (key == null ? null : disciplineName(l10n, key)) ?? label ?? '';

/// Итоговое место участника; без места — в конец.
int _placeOf(ClubCompetition c, String entryId) {
  for (final p in c.places) {
    if (p.entryId == entryId) return p.place;
  }
  return 1 << 20;
}
