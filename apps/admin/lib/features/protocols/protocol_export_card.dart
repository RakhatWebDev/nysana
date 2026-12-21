import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nysana_ui/nysana_ui.dart';

import '../../data/operator_repository.dart';
import '../../data/protocol_repository.dart';
import '../../l10n/generated/admin_localizations.dart';
import '../../shared/files/file_access.dart';
import '../../shared/texts.dart';
import 'protocol_document.dart';

/// Read-only export. Re-read the server atomically for each download instead
/// of trusting an earlier console snapshot or reconstructing a ranking.
class ProtocolExportCard extends ConsumerStatefulWidget {
  const ProtocolExportCard({
    super.key,
    required this.tournamentId,
    required this.competitionId,
    required this.allPublished,
  });

  final String tournamentId;
  final String competitionId;
  final bool allPublished;

  @override
  ConsumerState<ProtocolExportCard> createState() => _ProtocolExportCardState();
}

class _ProtocolExportCardState extends ConsumerState<ProtocolExportCard> {
  bool _busy = false;

  Future<void> _download({required bool csv}) async {
    if (_busy || !widget.allPublished) return;
    final tournamentId = widget.tournamentId;
    final competitionId = widget.competitionId;
    final l10n = AdminLocalizations.of(context);
    setState(() => _busy = true);
    var message = l10n.protocolExportFailed;
    try {
      final result = await ref
          .read(protocolRepositoryProvider)
          .published(tournamentId, competitionId);
      if (!mounted) return;
      // Navigation or a refresh changed the programme while awaiting the RPC.
      if (widget.tournamentId != tournamentId ||
          widget.competitionId != competitionId ||
          !widget.allPublished) {
        return;
      }
      switch (result) {
        case OpOk(value: final p?):
          final name = protocolFileStem(p);
          ref
              .read(fileAccessProvider)
              .save(
                '$name.${csv ? 'csv' : 'html'}',
                csv ? buildProtocolCsv(p, l10n) : buildProtocolHtml(p, l10n),
                mimeType: csv
                    ? 'text/csv;charset=utf-8'
                    : 'text/html;charset=utf-8',
              );
          message = l10n.protocolDownloaded;
        case OpOk(value: null):
          message = l10n.protocolUnavailable;
        case OpFailed(:final error):
          message = l10n.opError(error);
      }
    } on Object {
      message = l10n.protocolExportFailed;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AdminLocalizations.of(context);
    return NysanaCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            l10n.protocolTitle,
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: NysanaSpacing.xs),
          Text(l10n.protocolHint),
          const SizedBox(height: NysanaSpacing.md),
          Wrap(
            spacing: NysanaSpacing.sm,
            runSpacing: NysanaSpacing.sm,
            children: [
              FilledButton.icon(
                key: const Key('protocol-html'),
                onPressed: _busy || !widget.allPublished
                    ? null
                    : () => _download(csv: false),
                icon: const Icon(Icons.print_outlined),
                label: Text(l10n.protocolHtml),
              ),
              OutlinedButton.icon(
                key: const Key('protocol-csv'),
                onPressed: _busy || !widget.allPublished
                    ? null
                    : () => _download(csv: true),
                icon: const Icon(Icons.download_outlined),
                label: Text(l10n.protocolCsv),
              ),
            ],
          ),
          const SizedBox(height: NysanaSpacing.sm),
          Text(
            l10n.protocolDisclaimer,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}
