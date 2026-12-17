import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:nysana_ui/nysana_ui.dart';

import '../../data/operator_repository.dart';
import '../../data/operator_types.dart';
import '../../data/providers.dart';
import '../../l10n/generated/admin_localizations.dart';
import '../../shared/texts.dart';
import 'new_tournament_dialog.dart';

/// «Турниры» (T17): every tournament, newest first, with the «Major
/// tournament» switch. A major tournament gives everyone who shot in it a
/// badge in their profile.
class TournamentsScreen extends ConsumerStatefulWidget {
  const TournamentsScreen({super.key});

  @override
  ConsumerState<TournamentsScreen> createState() => _TournamentsScreenState();
}

class _TournamentsScreenState extends ConsumerState<TournamentsScreen> {
  String? _busy;

  Future<void> _setMajor(OperatorTournament t, bool major) async {
    setState(() => _busy = t.id);
    final result = await ref
        .read(operatorRepositoryProvider)
        .setTournamentMajor(t.id, major: major);
    if (!mounted) return;
    setState(() => _busy = null);
    final l10n = AdminLocalizations.of(context);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(switch (result) {
          OpOk() => major ? l10n.majorOnToast : l10n.majorOffToast,
          OpFailed(:final error) => l10n.opError(error),
        }),
      ),
    );
    ref.invalidate(operatorTournamentsProvider);
  }

  Future<void> _setVote(OperatorTournament t, int? fromEnd) async {
    setState(() => _busy = t.id);
    final result = await ref
        .read(operatorRepositoryProvider)
        .setVoteFromRound(t.id, fromEnd);
    if (!mounted) return;
    setState(() => _busy = null);
    final l10n = AdminLocalizations.of(context);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(switch (result) {
          OpOk() => l10n.voteSavedToast,
          OpFailed(:final error) => l10n.opError(error),
        }),
      ),
    );
    ref.invalidate(voteSettingsProvider);
  }

  static String _voteLabel(AdminLocalizations l10n, int? fromEnd) =>
      switch (fromEnd) {
        1 => l10n.tournamentsVoteFrom1,
        2 => l10n.tournamentsVoteFrom2,
        3 => l10n.tournamentsVoteFrom3,
        4 => l10n.tournamentsVoteFrom4,
        5 => l10n.tournamentsVoteFrom5,
        _ => l10n.tournamentsVoteAll,
      };

  @override
  Widget build(BuildContext context) {
    final l10n = AdminLocalizations.of(context);
    final lang = Localizations.localeOf(context).languageCode;
    // A failed read shows «every round» and still lets the operator set it.
    final votes = switch (ref.watch(voteSettingsProvider)) {
      AsyncData(value: OpOk(:final value)) => value,
      _ => const <String, int?>{},
    };
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(
          maxWidth: NysanaSizes.contentMaxWidth,
        ),
        child: ListView(
          padding: const EdgeInsets.all(NysanaSpacing.lg),
          children: [
            Text(
              l10n.tournamentsTitle,
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            const SizedBox(height: NysanaSpacing.sm),
            Text(l10n.tournamentsIntro),
            const SizedBox(height: NysanaSpacing.md),
            Align(
              alignment: Alignment.centerLeft,
              child: FilledButton.icon(
                key: const Key('setup-new-tournament'),
                onPressed: () async {
                  final id = await showNewTournamentDialog(context);
                  if (id == null || !context.mounted) return;
                  ref.invalidate(operatorTournamentsProvider);
                  context.go('/tournaments/$id');
                },
                icon: const Icon(Icons.add),
                label: Text(l10n.setupNewTitle),
              ),
            ),
            const SizedBox(height: NysanaSpacing.lg),
            switch (ref.watch(operatorTournamentsProvider)) {
              AsyncData(value: OpOk(:final value)) when value.isEmpty =>
                EmptyState(
                  icon: Icons.emoji_events_outlined,
                  title: l10n.tournamentsEmpty,
                ),
              AsyncData(value: OpOk(:final value)) => Column(
                children: [
                  for (final t in value)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      onTap: () => context.go('/tournaments/${t.id}'),
                      title: Text(t.name(lang)),
                      subtitle: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            [
                              l10n.date(t.startsOn),
                              t.slug,
                              if (!t.isPublic) l10n.tournamentsPrivate,
                            ].join(' · '),
                          ),
                          Wrap(
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: NysanaSpacing.sm,
                            children: [
                              Text(l10n.tournamentsVote),
                              DropdownButton<int>(
                                key: Key('vote-round-${t.id}'),
                                value: votes[t.id] ?? 0,
                                onChanged: _busy == null
                                    ? (v) => _setVote(t, v == 0 ? null : v)
                                    : null,
                                items: [
                                  for (final v in const [0, 5, 4, 3, 2, 1])
                                    DropdownMenuItem(
                                      value: v,
                                      child: Text(
                                        _voteLabel(l10n, v == 0 ? null : v),
                                      ),
                                    ),
                                ],
                              ),
                            ],
                          ),
                        ],
                      ),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(l10n.tournamentsMajor),
                          const SizedBox(width: NysanaSpacing.sm),
                          Switch(
                            value: t.major,
                            onChanged: _busy == null
                                ? (v) => _setMajor(t, v)
                                : null,
                          ),
                        ],
                      ),
                    ),
                ],
              ),
              AsyncData(value: OpFailed(:final error)) => ErrorBanner(
                message: l10n.opError(error),
                onRetry: () => ref.invalidate(operatorTournamentsProvider),
              ),
              AsyncError() => ErrorBanner(
                onRetry: () => ref.invalidate(operatorTournamentsProvider),
              ),
              _ => const Padding(
                padding: EdgeInsets.all(NysanaSpacing.xl),
                child: Center(child: CircularProgressIndicator()),
              ),
            },
          ],
        ),
      ),
    );
  }
}
