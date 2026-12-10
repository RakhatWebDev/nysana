import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:nysana_ui/nysana_ui.dart';

import '../../data/operator_repository.dart';
import '../../data/participant_list_types.dart';
import '../../data/participant_lists_repository.dart';
import '../../data/providers.dart';
import '../../l10n/generated/admin_localizations.dart';
import '../../shared/config.dart';
import '../../shared/files/file_access.dart';
import '../../shared/texts.dart';
import 'qr_sheet.dart';
import 'sheet_files.dart';

/// A stored list: every person with their Nysana ID, claim code, whether
/// the profile is taken, and the paper consent; the QR sheet and the CSV.
class ListScreen extends ConsumerWidget {
  const ListScreen({super.key, required this.listId});

  final String listId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AdminLocalizations.of(context);
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(
          maxWidth: NysanaSizes.contentMaxWidth,
        ),
        child: switch (ref.watch(participantListProvider(listId))) {
          AsyncData(value: OpOk(:final value)) => _ListBody(list: value),
          AsyncData(value: OpFailed(:final error)) => Padding(
            padding: const EdgeInsets.all(NysanaSpacing.lg),
            child: ErrorBanner(
              message: l10n.opError(error),
              onRetry: () => ref.invalidate(participantListProvider(listId)),
            ),
          ),
          AsyncError() => Padding(
            padding: const EdgeInsets.all(NysanaSpacing.lg),
            child: ErrorBanner(
              onRetry: () => ref.invalidate(participantListProvider(listId)),
            ),
          ),
          _ => const Center(child: CircularProgressIndicator()),
        },
      ),
    );
  }
}

class _ListBody extends ConsumerStatefulWidget {
  const _ListBody({required this.list});

  final ParticipantList list;

  @override
  ConsumerState<_ListBody> createState() => _ListBodyState();
}

class _ListBodyState extends ConsumerState<_ListBody> {
  bool _printing = false;

  ParticipantList get list => widget.list;

  String get _fileBase =>
      list.title.replaceAll(RegExp(r'[\\/:*?"<>|]+'), ' ').trim();

  Future<void> _sheet() async {
    final config = ref.read(appConfigProvider);
    setState(() => _printing = true);
    try {
      final bytes = await buildQrSheet(
        list,
        claimUri: (code) => config.claimUri(code)!,
      );
      ref
          .read(fileAccessProvider)
          .save('$_fileBase — QR.pdf', bytes, mimeType: 'application/pdf');
    } finally {
      if (mounted) setState(() => _printing = false);
    }
  }

  void _csv(AdminLocalizations l10n) {
    final text = participantListCsv(list, [
      l10n.csvRow,
      'Nysana ID',
      l10n.csvName,
      l10n.csvLatin,
      l10n.csvBirthYear,
      l10n.csvRegion,
      l10n.csvTeam,
      l10n.csvConsent,
    ]);
    ref
        .read(fileAccessProvider)
        .save(
          '$_fileBase — Nysana ID.csv',
          utf8.encode(text),
          mimeType: 'text/csv',
        );
  }

  Future<void> _run(Future<OpResult<Object?>> Function() call) async {
    final messenger = ScaffoldMessenger.of(context);
    final l10n = AdminLocalizations.of(context);
    final result = await call();
    if (!mounted) return;
    ref.invalidate(participantListProvider(list.id));
    if (result case OpFailed(:final error)) {
      messenger.showSnackBar(SnackBar(content: Text(l10n.opError(error))));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AdminLocalizations.of(context);
    final repo = ref.read(participantListsRepositoryProvider);
    final config = ref.watch(appConfigProvider);
    final cards = cardRows(list).length;
    final claimed = list.rows.where((r) => r.claimed || r.managed).length;
    final consented = list.rows
        .where((r) => r.consent == ListConsent.granted)
        .length;
    final canPrint = config.claimUri('X') != null && cards > 0;
    return ListView(
      padding: const EdgeInsets.all(NysanaSpacing.lg),
      children: [
        Row(
          children: [
            IconButton(
              tooltip: l10n.back,
              icon: const Icon(Icons.arrow_back),
              onPressed: () => context.go('/lists'),
            ),
            const SizedBox(width: NysanaSpacing.sm),
            Expanded(
              child: Text(
                list.title,
                style: Theme.of(context).textTheme.headlineSmall,
              ),
            ),
          ],
        ),
        const SizedBox(height: NysanaSpacing.sm),
        Text(
          '${l10n.date(list.createdAt)} · '
          '${l10n.listStats(list.rows.length, claimed, consented)}',
        ),
        const SizedBox(height: NysanaSpacing.lg),
        Wrap(
          spacing: NysanaSpacing.sm,
          runSpacing: NysanaSpacing.sm,
          children: [
            NysanaButton(
              label: l10n.listQrSheet(cards),
              icon: Icons.qr_code_2,
              loading: _printing,
              onPressed: canPrint ? _sheet : null,
            ),
            NysanaButton(
              label: l10n.listCsv,
              icon: Icons.table_view,
              variant: NysanaButtonVariant.secondary,
              onPressed: () => _csv(l10n),
            ),
          ],
        ),
        if (config.claimUri('X') == null) ...[
          const SizedBox(height: NysanaSpacing.sm),
          Text(l10n.listNoPublicUrl),
        ],
        const SizedBox(height: NysanaSpacing.lg),
        for (final r in list.rows)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Text('${r.rowNo}'),
            title: Text('${r.person.nysanaNo} · ${r.person.displayName}'),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  [
                    if (r.birthYear case final y?) l10n.bornIn('$y'),
                    ?r.region,
                    ?r.team,
                  ].join(' · '),
                ),
                const SizedBox(height: NysanaSpacing.xs),
                Wrap(
                  spacing: NysanaSpacing.xs,
                  runSpacing: NysanaSpacing.xs,
                  children: [
                    StatusChip(
                      label: r.created ? l10n.listRowNew : l10n.listRowLinked,
                    ),
                    if (r.claimed)
                      StatusChip(
                        label: l10n.listRowClaimed,
                        kind: StatusKind.success,
                      )
                    else if (r.managed)
                      StatusChip(
                        label: l10n.listRowManaged,
                        kind: StatusKind.success,
                      )
                    else if (r.claimCode case final code?)
                      StatusChip(label: l10n.listRowCode(code)),
                    if (r.person.isMinor) StatusChip(label: l10n.chipMinor),
                    StatusChip(
                      label: l10n.listConsent(r.consent),
                      kind: switch (r.consent) {
                        ListConsent.granted => StatusKind.success,
                        ListConsent.refused => StatusKind.warning,
                        ListConsent.unknown => StatusKind.neutral,
                      },
                    ),
                  ],
                ),
              ],
            ),
            trailing: PopupMenuButton<void>(
              tooltip: l10n.listRowActions,
              itemBuilder: (context) => [
                PopupMenuItem<void>(
                  onTap: () => unawaited(
                    _run(() => repo.recordConsent(r.person.id, granted: true)),
                  ),
                  child: Text(l10n.listConsentYes),
                ),
                PopupMenuItem<void>(
                  onTap: () => unawaited(
                    _run(() => repo.recordConsent(r.person.id, granted: false)),
                  ),
                  child: Text(l10n.listConsentNo),
                ),
                if (!r.claimed)
                  PopupMenuItem<void>(
                    onTap: () =>
                        unawaited(_run(() => repo.reissueCode(r.person.id))),
                    child: Text(l10n.listReissue),
                  ),
                PopupMenuItem<void>(
                  onTap: () => context.go('/people/${r.person.id}'),
                  child: Text(l10n.listOpenPerson),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
