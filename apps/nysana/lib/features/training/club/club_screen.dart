import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:nysana_club/nysana_club.dart';
import 'package:nysana_id/nysana_id.dart';
import 'package:nysana_sync/nysana_sync.dart' show BoardView, CompStatus;
import 'package:nysana_ui/nysana_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../../l10n/generated/nysana_app_localizations.dart';
import '../coach/coach_screens.dart';
import '../../../shared/config.dart';
import '../../../shared/open_round.dart';
import '../training_providers.dart';
import '../training_text.dart';
import 'club_comp_result_screen.dart';
import 'club_events_section.dart';
import 'club_providers.dart';
import 'club_records.dart';
import 'club_schedule_section.dart';
import 'club_text.dart';

/// One club (`/training/club/:id`, T32): the roster, the head's requests,
/// «Пригласить» (QR and code), roles, leaving.
class ClubScreen extends ConsumerWidget {
  const ClubScreen({required this.clubId, super.key});

  final String clubId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = NysanaAppLocalizations.of(context);
    final theme = Theme.of(context);
    final club = ref
        .watch(myClubsProvider)
        .value
        ?.where((c) => c.id == clubId)
        .firstOrNull;
    final roster = ref.watch(clubRosterProvider(clubId));
    final me = switch (ref.watch(sessionProvider).value) {
      SignedInSession(:final userId) => userId,
      _ => null,
    };
    final isHead = club?.isHead ?? false;
    final recordHolders = club?.status == MemberStatus.active
        ? clubRecordHoldersOf(ref, clubId)
        : const <String>{};
    return Scaffold(
      appBar: AppBar(title: Text(club?.name ?? l10n.clubMine)),
      body: switch (roster) {
        // Every row built at once (the club is small): the roster stays
        // findable below the schedule.
        AsyncData(value: (:final members, :final offline)) =>
          SingleChildScrollView(
            padding: const EdgeInsets.all(NysanaSpacing.lg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (offline)
                  Padding(
                    padding: const EdgeInsets.only(bottom: NysanaSpacing.md),
                    child: Text(
                      l10n.clubOffline,
                      key: const ValueKey('club-offline'),
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
                if (club != null && club.status == MemberStatus.active) ...[
                  NysanaHeroCard(
                    padding: const EdgeInsets.all(NysanaSpacing.md),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          club.city,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: NysanaBrand.heroMuted,
                          ),
                        ),
                        const SizedBox(height: NysanaSpacing.xs),
                        Row(
                          children: [
                            const Icon(
                              Icons.groups_outlined,
                              size: NysanaSizes.iconLg,
                            ),
                            const SizedBox(width: NysanaSpacing.sm),
                            Expanded(
                              child: Text(
                                '${l10n.clubRoster}:',
                                style: theme.textTheme.titleMedium?.copyWith(
                                  color: NysanaBrand.heroInk,
                                ),
                              ),
                            ),
                            Text(
                              '${members.where((m) => m.status == MemberStatus.active).length}',
                              key: const ValueKey('club-active-count'),
                              style: theme.textTheme.headlineMedium?.copyWith(
                                color: NysanaBrand.heroInk,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: NysanaSpacing.sm),
                ] else if (club != null)
                  Text(club.city, style: theme.textTheme.bodySmall),
                if (club != null && club.status == MemberStatus.active)
                  _RegionLine(club: club),
                if (club?.joinCode case final code?) ...[
                  const SizedBox(height: NysanaSpacing.md),
                  NysanaButton(
                    key: const ValueKey('club-invite'),
                    label: l10n.clubInvite,
                    icon: Icons.qr_code_2,
                    onPressed: () => _invite(context, ref, code),
                  ),
                ],
                if (isHead &&
                    members.any((m) => m.status == MemberStatus.pending)) ...[
                  const SizedBox(height: NysanaSpacing.lg),
                  Text(l10n.clubRequests, style: theme.textTheme.titleMedium),
                  for (final m in members)
                    if (m.status == MemberStatus.pending)
                      ListTile(
                        key: ValueKey('club-request-${m.userId}'),
                        contentPadding: EdgeInsets.zero,
                        title: Text(m.label),
                        subtitle: Text(m.nysanaNo),
                        trailing: Wrap(
                          spacing: NysanaSpacing.sm,
                          children: [
                            TextButton(
                              key: ValueKey('club-decline-${m.userId}'),
                              onPressed: () => _act(
                                context,
                                ref,
                                (r) =>
                                    r.decide(clubId, m.userId, accept: false),
                              ),
                              child: Text(l10n.clubDecline),
                            ),
                            FilledButton(
                              key: ValueKey('club-accept-${m.userId}'),
                              onPressed: () => _act(
                                context,
                                ref,
                                (r) => r.decide(clubId, m.userId, accept: true),
                              ),
                              child: Text(l10n.clubAccept),
                            ),
                          ],
                        ),
                      ),
                ],
                if (club != null && club.status == MemberStatus.active)
                  ClubNewsSections(club: club),
                if (club != null && club.status == MemberStatus.active)
                  ClubScheduleSection(clubId: clubId, canEdit: club.canLead),
                if (club != null && club.status == MemberStatus.active) ...[
                  const SizedBox(height: NysanaSpacing.lg),
                  _ClubBoards(clubId: clubId),
                ],
                if (club?.canLead ?? false) ...[
                  const SizedBox(height: NysanaSpacing.lg),
                  _ClubComps(clubId: clubId),
                ],
                if (!offline &&
                    club != null &&
                    club.status == MemberStatus.active)
                  _ClubResults(clubId: clubId),
                if (!offline &&
                    club != null &&
                    club.status == MemberStatus.active)
                  ClubRecordsSection(clubId: clubId),
                const SizedBox(height: NysanaSpacing.lg),
                Text(l10n.clubRoster, style: theme.textTheme.titleMedium),
                for (final m in members)
                  if (m.status == MemberStatus.active)
                    ListTile(
                      key: ValueKey('club-member-${m.userId}'),
                      contentPadding: EdgeInsets.zero,
                      title: Text(m.label),
                      trailing: recordHolders.contains(m.userId)
                          ? ClubRecordBadge(
                              key: ValueKey('club-record-badge-${m.userId}'),
                            )
                          : null,
                      subtitle: Text(
                        [
                          m.nysanaNo,
                          for (final r in ClubRole.values)
                            if (m.roles.contains(r)) clubRoleText(l10n, r),
                        ].join(' · '),
                      ),
                      onTap: isHead && m.userId != me && !offline
                          ? () => _memberSheet(context, ref, m)
                          : null,
                    ),
                if (isHead && !offline)
                  _Removed(
                    clubId: clubId,
                    onRestore: (m) =>
                        _act(context, ref, (r) => r.restore(clubId, m.userId)),
                  ),
                if (!offline &&
                    club != null &&
                    club.status == MemberStatus.active)
                  CoachClubSection(club: club),
                if (!isHead && club != null && !offline) ...[
                  const SizedBox(height: NysanaSpacing.lg),
                  NysanaButton(
                    key: const ValueKey('club-leave'),
                    label: l10n.clubLeave,
                    variant: NysanaButtonVariant.text,
                    onPressed: () async {
                      final ok = await _act(
                        context,
                        ref,
                        (r) => r.leave(clubId),
                      );
                      if (ok && context.mounted) context.go('/training/club');
                    },
                  ),
                ],
              ],
            ),
          ),
        AsyncError(:final error) => Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(clubErrorText(l10n, error)),
              const SizedBox(height: NysanaSpacing.md),
              NysanaButton(
                label: l10n.clubRetry,
                onPressed: () => ref.invalidate(clubRosterProvider(clubId)),
              ),
            ],
          ),
        ),
        _ => const Center(child: CircularProgressIndicator()),
      },
    );
  }

  /// Runs [call]; on success refreshes the club, on failure says why.
  Future<bool> _act(
    BuildContext context,
    WidgetRef ref,
    Future<void> Function(ClubRepository) call,
  ) async {
    final l10n = NysanaAppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await call(ref.read(clubRepositoryProvider));
      ref
        ..invalidate(clubRosterProvider(clubId))
        ..invalidate(clubRemovedProvider(clubId))
        ..invalidate(myClubsProvider);
      return true;
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(clubErrorText(l10n, e))));
      return false;
    }
  }

  void _invite(BuildContext context, WidgetRef ref, String code) {
    final l10n = NysanaAppLocalizations.of(context);
    final configured = ref.read(appConfigProvider).publicUrl;
    final base = configured.isNotEmpty
        ? configured
        : (kIsWeb ? Uri.base.origin : '');
    final link = base.isEmpty
        ? null
        : '${base.endsWith('/') ? base.substring(0, base.length - 1) : base}'
              '/club/join/$code';
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (context) => SingleChildScrollView(
        padding: const EdgeInsets.all(NysanaSpacing.lg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (link != null)
              Container(
                key: const ValueKey('club-qr'),
                padding: const EdgeInsets.all(NysanaSpacing.sm),
                decoration: BoxDecoration(
                  color: NysanaColorSchemes.light.onPrimary,
                  borderRadius: BorderRadius.circular(NysanaRadii.md),
                ),
                child: QrImageView(
                  data: link,
                  size: 200,
                  padding: EdgeInsets.zero,
                  backgroundColor: NysanaColorSchemes.light.onPrimary,
                  eyeStyle: const QrEyeStyle(
                    eyeShape: QrEyeShape.square,
                    color: NysanaBrand.graphite,
                  ),
                  dataModuleStyle: const QrDataModuleStyle(
                    dataModuleShape: QrDataModuleShape.square,
                    color: NysanaBrand.graphite,
                  ),
                ),
              ),
            const SizedBox(height: NysanaSpacing.md),
            Text(
              code,
              key: const ValueKey('club-code'),
              style: Theme.of(context).textTheme.headlineMedium,
            ),
            const SizedBox(height: NysanaSpacing.sm),
            Text(l10n.clubInviteHint, textAlign: TextAlign.center),
          ],
        ),
      ),
    );
  }

  void _memberSheet(BuildContext context, WidgetRef ref, ClubMember m) {
    final l10n = NysanaAppLocalizations.of(context);
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheet) {
        Future<void> run(Future<void> Function(ClubRepository) call) async {
          Navigator.of(sheet).pop();
          await _act(context, ref, call);
        }

        Set<ClubRole> toggled(ClubRole r) =>
            m.roles.contains(r) ? ({...m.roles}..remove(r)) : {...m.roles, r};
        return SafeArea(
          child: ListView(
            shrinkWrap: true,
            children: [
              ListTile(title: Text(m.label), subtitle: Text(m.nysanaNo)),
              for (final r in [ClubRole.leader, ClubRole.coach])
                SwitchListTile(
                  key: ValueKey('club-role-${r.name}'),
                  title: Text(clubRoleText(l10n, r)),
                  value: m.roles.contains(r),
                  onChanged: (_) => run(
                    (repo) => repo.setRoles(clubId, m.userId, toggled(r)),
                  ),
                ),
              ListTile(
                key: const ValueKey('club-make-head'),
                leading: const Icon(Icons.star_outline),
                title: Text(l10n.clubMakeHead),
                onTap: () => run(
                  (repo) => repo.setRoles(clubId, m.userId, {
                    ...m.roles,
                    ClubRole.head,
                  }),
                ),
              ),
              ListTile(
                key: const ValueKey('club-remove'),
                leading: const Icon(Icons.person_remove_outlined),
                title: Text(l10n.clubRemove),
                onTap: () => run((repo) => repo.remove(clubId, m.userId)),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// «Отклонённые и исключённые» with «Вернуть»; nothing while empty.
class _Removed extends ConsumerWidget {
  const _Removed({required this.clubId, required this.onRestore});

  final String clubId;
  final ValueChanged<ClubMember> onRestore;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = NysanaAppLocalizations.of(context);
    final people = ref.watch(clubRemovedProvider(clubId)).value ?? const [];
    if (people.isEmpty) return const SizedBox.shrink();
    return ExpansionTile(
      key: const ValueKey('club-removed'),
      tilePadding: EdgeInsets.zero,
      title: Text(l10n.clubRemovedTitle(people.length)),
      children: [
        for (final m in people)
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(m.label),
            subtitle: Text(m.nysanaNo),
            trailing: TextButton(
              key: ValueKey('club-restore-${m.userId}'),
              onPressed: () => onRestore(m),
              child: Text(l10n.clubRestore),
            ),
          ),
      ],
    );
  }
}

/// The club's region (for the regions cup): the head picks it from the
/// list; others only see it.
class _RegionLine extends ConsumerWidget {
  const _RegionLine({required this.club});

  final ClubSummary club;

  Future<void> _pick(BuildContext context, WidgetRef ref) async {
    final l10n = NysanaAppLocalizations.of(context);
    final picked = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final r in kzRegions)
              ListTile(
                key: ValueKey('club-region-$r'),
                title: Text(l10n.regionName(r)),
                selected: r == club.region,
                onTap: () => Navigator.pop(context, r),
              ),
          ],
        ),
      ),
    );
    if (picked == null || picked == club.region) return;
    try {
      await ref.read(openRoundRepositoryProvider).setRegion(club.id, picked);
      ref.invalidate(myClubsProvider);
    } on ClubError catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(clubErrorText(l10n, e))));
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = NysanaAppLocalizations.of(context);
    final text = club.region == null
        ? l10n.clubRegionNotSet
        : l10n.regionName(club.region!);
    return ListTile(
      key: const ValueKey('club-region'),
      contentPadding: EdgeInsets.zero,
      dense: true,
      title: Text(l10n.clubRegion),
      subtitle: Text(text),
      trailing: club.isHead ? const Icon(Icons.edit_outlined) : null,
      onTap: club.isHead ? () => _pick(context, ref) : null,
    );
  }
}

/// «Общая доска»: any member starts one (pilot prep part 3); boards kept
/// on this phone, open ones first.
class _ClubBoards extends ConsumerWidget {
  const _ClubBoards({required this.clubId});

  final String clubId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = NysanaAppLocalizations.of(context);
    final boards = [
      ...ref.watch(trainingClubBoardsProvider(clubId)).value ?? <BoardView>[],
    ]..sort((a, b) => a.finished == b.finished ? 0 : (a.finished ? 1 : -1));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(l10n.boardTitle, style: Theme.of(context).textTheme.titleMedium),
        for (final b in boards.take(5))
          ListTile(
            key: ValueKey('club-board-${b.id}'),
            contentPadding: EdgeInsets.zero,
            title: Text(sessionWhen(context, b.startedAt)),
            subtitle: Text(
              [
                if (b.openRound) l10n.openRoundTitle,
                disciplineName(l10n, b.targetKey) ?? b.targetLabel ?? '',
                l10n.boardPeople(b.entries.length),
                if (!b.finished) l10n.boardOpen,
              ].where((s) => s.isNotEmpty).join(' · '),
            ),
            trailing: b.finished
                ? const Icon(Icons.flag)
                : const Icon(Icons.chevron_right),
            onTap: () => context.push('/training/board/${b.id}'),
          ),
        const SizedBox(height: NysanaSpacing.sm),
        NysanaButton(
          key: const ValueKey('club-board-new'),
          label: l10n.boardNew,
          icon: Icons.grid_on,
          variant: NysanaButtonVariant.secondary,
          onPressed: () => context.push('/training/club/$clubId/board'),
        ),
        const SizedBox(height: NysanaSpacing.sm),
        NysanaButton(
          key: const ValueKey('club-open-round-new'),
          label: l10n.openRoundTitle,
          icon: Icons.flag_circle_outlined,
          variant: NysanaButtonVariant.secondary,
          onPressed: () => context.push('/training/club/$clubId/board?open=1'),
        ),
        TextButton(
          key: const ValueKey('club-open-round-table'),
          onPressed: () => context.push('/training/open-round'),
          child: Text(l10n.openRoundWeekTitle),
        ),
      ],
    );
  }
}

/// «Соревнования клуба» run from this phone and «Клубное соревнование» to
/// start one (head and leader, T33).
class _ClubComps extends ConsumerWidget {
  const _ClubComps({required this.clubId});

  final String clubId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = NysanaAppLocalizations.of(context);
    final comps = ref.watch(trainingClubCompsProvider(clubId)).value ?? [];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          l10n.compClubComps,
          style: Theme.of(context).textTheme.titleMedium,
        ),
        for (final c in comps)
          ListTile(
            key: ValueKey('club-comp-${c.id}'),
            contentPadding: EdgeInsets.zero,
            title: Text(sessionWhen(context, c.startedAt)),
            subtitle: Text(
              [
                disciplineName(l10n, c.targetKey) ?? c.targetLabel ?? '',
                l10n.compShootoffPeople(c.entries.length),
              ].join(' · '),
            ),
            trailing: c.status == CompStatus.finished
                ? const Icon(Icons.flag)
                : const Icon(Icons.chevron_right),
            onTap: () => context.push('/training/comp/${c.id}'),
          ),
        const SizedBox(height: NysanaSpacing.sm),
        NysanaButton(
          key: const ValueKey('club-comp-new'),
          label: l10n.compTitle,
          icon: Icons.emoji_events_outlined,
          variant: NysanaButtonVariant.secondary,
          onPressed: () => context.push('/training/club/$clubId/comp'),
        ),
      ],
    );
  }
}

/// Finished competitions of the club from the server: every member sees
/// them; a tap opens places, table and bracket.
class _ClubResults extends ConsumerWidget {
  const _ClubResults({required this.clubId});

  final String clubId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = NysanaAppLocalizations.of(context);
    final comps = ref.watch(clubCompetitionsProvider(clubId)).value;
    if (comps == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: NysanaSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            l10n.compResults,
            style: Theme.of(context).textTheme.titleMedium,
          ),
          if (comps.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: NysanaSpacing.xs),
              child: Text(
                l10n.compResultsEmpty,
                key: const ValueKey('club-results-empty'),
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          for (final c in comps)
            ListTile(
              key: ValueKey('club-result-${c.compId}'),
              contentPadding: EdgeInsets.zero,
              title: Text(sessionWhen(context, c.startedAt)),
              subtitle: Text(
                [
                  compDiscipline(l10n, c.disciplineKey, c.disciplineLabel),
                  l10n.compShootoffPeople(c.entrants),
                  if (c.winner case final w?) l10n.compWinner(w),
                ].where((s) => s.isNotEmpty).join(' · '),
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () =>
                  context.push('/training/club/$clubId/result/${c.compId}'),
            ),
        ],
      ),
    );
  }
}
