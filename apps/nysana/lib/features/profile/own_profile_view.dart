import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:nysana_competitions/nysana_competitions.dart'
    show RecordTitlesCard, TrophiesCard;
import 'package:nysana_id/nysana_id.dart';
import 'package:nysana_ui/nysana_ui.dart';

import '../../l10n/generated/nysana_app_localizations.dart';
import '../../shared/judge_work.dart';
import 'person_details.dart';
import 'person_text.dart';
import 'profile_card.dart';

/// Profile with a profile (task 6): the number and QR code, the public
/// page switch, the names and details, the empty history blocks, «My
/// wards» and «Sign out».
class OwnProfileView extends ConsumerStatefulWidget {
  const OwnProfileView({super.key, required this.profile, required this.wards});

  final Profile profile;
  final List<Ward> wards;

  @override
  ConsumerState<OwnProfileView> createState() => _OwnProfileViewState();
}

class _OwnProfileViewState extends ConsumerState<OwnProfileView> {
  bool _saving = false;

  Future<void> _setPublic(bool published) async {
    setState(() => _saving = true);
    final result = await ref
        .read(profileRepositoryProvider)
        .setPublic(widget.profile.personId, published);
    if (result is RegistryOk) {
      await ref.read(idRepositoryProvider).refresh();
    }
    if (!mounted) return;
    setState(() => _saving = false);
    if (result case RegistryFailed(:final error)) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            NysanaIdLocalizations.of(context).registryMessage(error),
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaAppLocalizations.of(context);
    final profile = widget.profile;
    final gap = const SizedBox(height: NysanaSpacing.md);
    return Padding(
      padding: const EdgeInsets.all(NysanaSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ProfileCard(
            name: profile.names.displayName(languageOf(context)),
            numberText: profile.nysanaNoText,
            isPublic: profile.isPublic,
            isMinor: profile.isMinorOn(DateTime.now()),
            busy: _saving,
            onPublicChanged: (v) => unawaited(_setPublic(v)),
          ),
          gap,
          PersonDetails(
            profile: profile,
            onEdit: () =>
                unawaited(context.push('/me/person/${profile.personId}/edit')),
          ),
          gap,
          RecordTitlesCard(
            onOpenTournament: (slug) => context.go('/tournaments/$slug'),
          ),
          TrophiesCard(
            onOpenTournament: (slug) => context.go('/tournaments/$slug'),
          ),
          gap,
          HistoryBlock(
            icon: Icons.emoji_events_outlined,
            title: l10n.shellTabTournaments,
            message: l10n.profileTournamentsEmpty,
          ),
          gap,
          HistoryBlock(
            icon: Icons.leaderboard_outlined,
            title: l10n.shellTabLeague,
            message: l10n.profileLeagueEmpty,
          ),
          gap,
          HistoryBlock(
            icon: Icons.fitness_center_outlined,
            title: l10n.shellTabTraining,
            message: l10n.profileTrainingEmpty,
          ),
          gap,
          // «Судейство» only for a person with a judge assignment (T22).
          if (ref.watch(judgeWorkProvider).value case final work?
              when work.isNotEmpty) ...[
            NysanaCard(
              onTap: () => unawaited(context.push('/judge')),
              child: Row(
                children: [
                  Icon(
                    Icons.sports_outlined,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                  const SizedBox(width: NysanaSpacing.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          l10n.judgeTitle,
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                        Text(
                          l10n.judgeProfileHint(work.length),
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  const Icon(Icons.chevron_right),
                ],
              ),
            ),
            gap,
          ],
          NysanaCard(
            onTap: () => unawaited(context.push('/me/wards')),
            child: Row(
              children: [
                Icon(
                  Icons.family_restroom_outlined,
                  color: Theme.of(context).colorScheme.primary,
                ),
                const SizedBox(width: NysanaSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.wards.isEmpty
                            ? l10n.profileWards
                            : '${l10n.profileWards} · ${widget.wards.length}',
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                      Text(
                        l10n.profileWardsHint,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                const Icon(Icons.chevron_right),
              ],
            ),
          ),
          gap,
          NysanaButton(
            label: l10n.profileSignOut,
            variant: NysanaButtonVariant.text,
            onPressed: () =>
                unawaited(ref.read(idRepositoryProvider).signOut()),
          ),
        ],
      ),
    );
  }
}
