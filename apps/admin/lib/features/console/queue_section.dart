import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nysana_ui/nysana_ui.dart';

import '../../data/console_types.dart';
import '../../data/operator_repository.dart';
import '../../data/providers.dart';
import '../../l10n/generated/admin_localizations.dart';
import '../../shared/texts.dart';
import 'bracket_section.dart';

/// «Спорное»: what waits for the head judge in the programme. Events in
/// quarantine are accepted or rejected (`quarantine.resolved`); a unit
/// where judges entered different values, or a value the rules don't
/// allow, is settled by a correction (`score.corrected` over one of the
/// entered values). Hidden while nothing waits.
class QueueSection extends ConsumerWidget {
  const QueueSection({
    super.key,
    required this.competition,
    required this.busy,
    required this.send,
  });

  final ConsoleCompetition competition;
  final bool busy;
  final ConsoleSend send;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final queue = switch (ref.watch(
      consoleQueueProvider(competition.competitionId),
    )) {
      AsyncData(value: OpOk(:final value)) => value,
      _ => ConsoleQueue.empty,
    };
    if (queue.isEmpty) return const SizedBox.shrink();
    final l10n = AdminLocalizations.of(context);
    final theme = Theme.of(context);
    final mayResolve = competition.permissions.contains('quarantine.resolve');
    final mayCorrect = competition.permissions.contains('score.correct');
    return Column(
      key: const Key('console-queue'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: NysanaSpacing.lg),
        Text(l10n.consoleQueue, style: theme.textTheme.titleLarge),
        if (!mayResolve && !mayCorrect) Text(l10n.queueOnlyHeadJudge),
        if (queue.conflicts.isNotEmpty) ...[
          const SizedBox(height: NysanaSpacing.sm),
          Text(l10n.queueConflicts, style: theme.textTheme.titleMedium),
          for (final c in queue.conflicts)
            _ConflictCard(conflict: c, busy: busy || !mayCorrect, send: send),
        ],
        if (queue.quarantined.isNotEmpty) ...[
          const SizedBox(height: NysanaSpacing.sm),
          Text(l10n.queueQuarantine, style: theme.textTheme.titleMedium),
          for (final q in queue.quarantined)
            _QuarantineCard(event: q, busy: busy || !mayResolve, send: send),
        ],
      ],
    );
  }
}

class _QuarantineCard extends StatelessWidget {
  const _QuarantineCard({
    required this.event,
    required this.busy,
    required this.send,
  });

  final QueueQuarantined event;
  final bool busy;
  final ConsoleSend send;

  void _resolve(AdminLocalizations l10n, String outcome) => send(
    title: outcome == 'accept' ? l10n.queueAccept : l10n.queueReject,
    confirm: outcome == 'accept'
        ? l10n.queueAcceptConfirm
        : l10n.queueRejectConfirm,
    action: outcome == 'accept' ? l10n.queueAccept : l10n.queueReject,
    type: 'quarantine.resolved',
    payload: {
      'outcome': outcome,
      'event_ids': [event.eventId],
    },
    stageId: null,
    done: l10n.queueResolved,
  );

  @override
  Widget build(BuildContext context) {
    final l10n = AdminLocalizations.of(context);
    final e = event;
    final reason = l10n.queueReason(e.reason);
    return Card(
      key: Key('queue-q-${e.eventId}'),
      child: Padding(
        padding: const EdgeInsets.all(NysanaSpacing.sm),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              [
                if (e.entryName != null) e.entryName!,
                l10n.queueWhat(e.subject),
                if (e.value.json != null) '${e.value}',
              ].join(' · '),
              style: Theme.of(context).textTheme.titleSmall,
            ),
            Text(
              [
                e.type,
                l10n.queueBy(e.author),
                if (reason.isNotEmpty) reason,
              ].join(' · '),
            ),
            const SizedBox(height: NysanaSpacing.xs),
            Wrap(
              spacing: NysanaSpacing.sm,
              children: [
                FilledButton(
                  key: const Key('queue-accept'),
                  onPressed: busy ? null : () => _resolve(l10n, 'accept'),
                  child: Text(l10n.queueAccept),
                ),
                OutlinedButton(
                  key: const Key('queue-reject'),
                  onPressed: busy ? null : () => _resolve(l10n, 'reject'),
                  child: Text(l10n.queueReject),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _ConflictCard extends StatelessWidget {
  const _ConflictCard({
    required this.conflict,
    required this.busy,
    required this.send,
  });

  final QueueConflict conflict;
  final bool busy;
  final ConsoleSend send;

  void _correct(
    AdminLocalizations l10n,
    QueueCandidate over,
    Map<String, Object?> value,
    String shown,
  ) => send(
    title: l10n.queueConflicts,
    confirm: l10n.queueCorrectConfirm(
      shown,
      conflict.entryName ?? '?',
      l10n.queueWhat(conflict.subject),
    ),
    action: l10n.queueCorrect,
    type: 'score.corrected',
    payload: {'value': value, 'reason_code': 'head_judge_decision'},
    stageId: conflict.stageId,
    done: l10n.queueCorrected,
    supersedesEventId: over.eventId,
  );

  Future<void> _other(BuildContext context, AdminLocalizations l10n) async {
    final total = await showDialog<int>(
      context: context,
      builder: (_) => const _ValueDialog(),
    );
    if (total == null || conflict.candidates.isEmpty) return;
    _correct(l10n, conflict.candidates.first, {
      'kind': 'total',
      'total': total,
    }, '$total');
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AdminLocalizations.of(context);
    final c = conflict;
    return Card(
      key: Key('queue-c-${c.unitId}-${c.side}'),
      child: Padding(
        padding: const EdgeInsets.all(NysanaSpacing.sm),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              [
                c.entryName ?? '?',
                l10n.queueWhat(c.subject),
                if (c.invalid) l10n.queueInvalid,
              ].join(' · '),
              style: Theme.of(context).textTheme.titleSmall,
            ),
            for (final v in c.candidates)
              Text('${v.value} · ${l10n.queueBy(v.author)}'),
            const SizedBox(height: NysanaSpacing.xs),
            Wrap(
              spacing: NysanaSpacing.sm,
              runSpacing: NysanaSpacing.xs,
              children: [
                for (final v in c.candidates)
                  if (v.value.json != null)
                    OutlinedButton(
                      key: Key('queue-take-${v.eventId}'),
                      onPressed: busy
                          ? null
                          : () => _correct(
                              l10n,
                              v,
                              v.value.json!.cast<String, Object?>(),
                              '${v.value}',
                            ),
                      child: Text(l10n.queueTake('${v.value}')),
                    ),
                TextButton(
                  key: const Key('queue-other'),
                  onPressed: busy ? null : () => _other(context, l10n),
                  child: Text(l10n.queueOther),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _ValueDialog extends StatefulWidget {
  const _ValueDialog();

  @override
  State<_ValueDialog> createState() => _ValueDialogState();
}

class _ValueDialogState extends State<_ValueDialog> {
  final _value = TextEditingController();

  @override
  void dispose() {
    _value.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AdminLocalizations.of(context);
    final v = int.tryParse(_value.text);
    return AlertDialog(
      title: Text(l10n.queueOther),
      content: TextField(
        key: const Key('queue-value'),
        controller: _value,
        autofocus: true,
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        decoration: InputDecoration(labelText: l10n.queueValueLabel),
        onChanged: (_) => setState(() {}),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          key: const Key('queue-value-ok'),
          onPressed: v == null ? null : () => Navigator.of(context).pop(v),
          child: Text(l10n.queueCorrect),
        ),
      ],
    );
  }
}
