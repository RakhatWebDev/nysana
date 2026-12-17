import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nysana_club/nysana_club.dart';
import 'package:nysana_sync/nysana_sync.dart' show targetOf;
import 'package:nysana_ui/nysana_ui.dart';

import '../../../l10n/generated/nysana_app_localizations.dart';
import '../../../shared/training_names.dart';
import '../training_text.dart' show sessionWhen;

/// Club records (`club_records`): members only, on the server only.
final clubRecordsRepositoryProvider = Provider<ClubRecordsRepository>(
  (ref) => const UnconfiguredClubRecordsRepository(),
  name: 'clubRecordsRepositoryProvider',
);

/// A club's records; read afresh each time a screen that shows them opens.
final clubRecordsProvider = FutureProvider.autoDispose
    .family<List<ClubRecord>, String>(
      (ref, clubId) => ref.watch(clubRecordsRepositoryProvider).records(clubId),
      name: 'clubRecordsProvider',
    );

/// User ids holding a record of [clubId] now; empty while unknown.
Set<String> clubRecordHoldersOf(WidgetRef ref, String clubId) =>
    clubRecordHolders(ref.watch(clubRecordsProvider(clubId)).value ?? const []);

/// «Жамбы · 30 м · Мужчины».
String clubRecordTitle(NysanaAppLocalizations l10n, ClubRecord r) => [
  disciplineName(l10n, r.targetKey) ?? r.targetKey,
  if (targetOf(r.targetKey) case final t?) distanceText(l10n, t.distanceM),
  r.women ? l10n.recordsSexWomen : l10n.recordsSexMen,
].join(' · ');

/// The «рекордсмен клуба» mark beside a name.
class ClubRecordBadge extends StatelessWidget {
  const ClubRecordBadge({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaAppLocalizations.of(context);
    return Tooltip(
      message: l10n.clubRecordHolder,
      child: Icon(
        Icons.emoji_events,
        size: NysanaSizes.iconMd,
        color: NysanaColors.of(context).accent,
        semanticLabel: l10n.clubRecordHolder,
      ),
    );
  }
}

/// «Рекорды клуба» on the club page; a record opens its history.
class ClubRecordsSection extends ConsumerWidget {
  const ClubRecordsSection({super.key, required this.clubId});

  final String clubId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = NysanaAppLocalizations.of(context);
    final theme = Theme.of(context);
    final records = ref.watch(clubRecordsProvider(clubId)).value;
    // Extra: nothing while loading or when the read failed.
    if (records == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: NysanaSpacing.lg),
      child: Column(
        key: const ValueKey('club-records'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(l10n.clubRecordsTitle, style: theme.textTheme.titleMedium),
          if (records.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: NysanaSpacing.xs),
              child: Text(
                l10n.clubRecordsEmpty,
                key: const ValueKey('club-records-empty'),
                style: theme.textTheme.bodySmall,
              ),
            ),
          for (final r in records)
            ListTile(
              key: ValueKey(
                'club-record-${r.targetKey}-${r.women ? 'f' : 'm'}',
              ),
              contentPadding: EdgeInsets.zero,
              leading: const ClubRecordBadge(),
              title: Text(clubRecordTitle(l10n, r)),
              subtitle: Text(r.holders.map((h) => h.displayName).join(', ')),
              trailing: Text(
                l10n.recordsOutOf(r.total, r.max),
                style: theme.textTheme.titleMedium?.copyWith(
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              onTap: () => showModalBottomSheet<void>(
                context: context,
                showDragHandle: true,
                isScrollControlled: true,
                builder: (_) => _History(record: r),
              ),
            ),
        ],
      ),
    );
  }
}

class _History extends StatelessWidget {
  const _History({required this.record});

  final ClubRecord record;

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaAppLocalizations.of(context);
    final theme = Theme.of(context);
    return SafeArea(
      child: ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(
          NysanaSpacing.md,
          0,
          NysanaSpacing.md,
          NysanaSpacing.md,
        ),
        children: [
          Text(l10n.recordsHistoryTitle, style: theme.textTheme.titleLarge),
          Text(clubRecordTitle(l10n, record)),
          const SizedBox(height: NysanaSpacing.sm),
          for (final h in record.history)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: SizedBox(
                width: 56,
                child: Text(
                  l10n.recordsOutOf(h.total, record.max),
                  style: theme.textTheme.titleSmall,
                ),
              ),
              title: Text(h.displayName),
              subtitle: Text(
                [
                  sessionWhen(context, h.at),
                  if (h.equalled) l10n.recordsEqualledShort,
                ].join(' · '),
              ),
            ),
        ],
      ),
    );
  }
}
