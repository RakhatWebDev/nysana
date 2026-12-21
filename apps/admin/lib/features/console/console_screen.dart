import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nysana_ui/nysana_ui.dart';
import 'package:nysana_id/nysana_id.dart';

import 'bracket_section.dart';
import 'league_section.dart';
import 'queue_section.dart';
import '../protocols/protocol_export_card.dart';
import 'package:go_router/go_router.dart';

import '../../data/console_repository.dart';
import '../../data/console_types.dart';
import '../../data/operator_repository.dart';
import '../../data/providers.dart';
import '../../l10n/generated/admin_localizations.dart';
import '../../shared/texts.dart';

/// The head judge console of one programme's qualification: the steps from
/// approving the rules to publishing, the step at hand with its button for
/// whoever may press it, the worker's state and the table by target.
class ConsoleScreen extends ConsumerStatefulWidget {
  const ConsoleScreen({super.key, required this.competitionId});

  final String competitionId;

  @override
  ConsumerState<ConsoleScreen> createState() => _ConsoleScreenState();
}

class _ConsoleScreenState extends ConsumerState<ConsoleScreen> {
  bool _busy = false;

  void _reload() => ref
    ..invalidate(consoleCompetitionProvider(widget.competitionId))
    ..invalidate(consoleQueueProvider(widget.competitionId));

  Future<void> _press(ConsoleCompetition c, ConsoleStep step) {
    final l10n = AdminLocalizations.of(context);
    return _send(
      title: l10n.consoleStepTitle(step),
      confirm: l10n.consoleConfirm(step),
      action: l10n.consoleAction(step),
      type: step.event!,
      payload: c.payloadOf(step),
      stageId: step == ConsoleStep.rules ? null : c.qualificationStageId,
      tournamentId: c.tournamentId,
      done: l10n.consoleDone(step),
    );
  }

  /// Asks, then sends one decision and says what the server answered.
  Future<void> _send({
    required String title,
    required String confirm,
    required String action,
    required String type,
    required Map<String, Object?> payload,
    required String? stageId,
    required String tournamentId,
    required String done,
    String? supersedesEventId,
  }) async {
    final l10n = AdminLocalizations.of(context);
    // One event id per decision: a repeat after a lost answer is the same
    // event, and the server answers it as a duplicate.
    final eventId = newEventId();
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(confirm),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            key: const Key('console-confirm'),
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(action),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _busy = true);
    final result = await ref
        .read(consoleRepositoryProvider)
        .send(
          eventId: eventId,
          tournamentId: tournamentId,
          type: type,
          payload: payload,
          stageId: stageId,
          supersedesEventId: supersedesEventId,
        );
    if (!mounted) return;
    setState(() => _busy = false);
    final text = switch (result) {
      OpOk(value: ConsoleAccepted()) => done,
      OpOk(value: ConsoleQuarantined()) => l10n.consoleQuarantined,
      OpOk(value: ConsoleRejected(:final reason)) => l10n.consoleReason(reason),
      OpFailed(:final error) => l10n.opError(error),
    };
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
    _reload();
  }

  /// [_send] for the sections, in the programme's tournament.
  ConsoleSend _sendFor(ConsoleCompetition c) =>
      ({
        required title,
        required confirm,
        required action,
        required type,
        required payload,
        required stageId,
        required done,
        supersedesEventId,
      }) => _send(
        title: title,
        confirm: confirm,
        action: action,
        type: type,
        payload: payload,
        stageId: stageId,
        tournamentId: c.tournamentId,
        done: done,
        supersedesEventId: supersedesEventId,
      );

  Future<void> _drawLots(ConsoleCompetition c) async {
    final l10n = AdminLocalizations.of(context);
    setState(() => _busy = true);
    final result = await ref
        .read(consoleRepositoryProvider)
        .drawLots(c.qualificationStageId!, c.tieGroups);
    if (!mounted) return;
    setState(() => _busy = false);
    final text = switch (result) {
      OpOk(value: ConsoleAccepted()) => l10n.consoleLotsDrawn,
      OpOk(value: ConsoleQuarantined()) => l10n.consoleQuarantined,
      OpOk(value: ConsoleRejected(:final reason)) => l10n.consoleReason(reason),
      OpFailed(:final error) => l10n.opError(error),
    };
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
    _reload();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AdminLocalizations.of(context);
    final body = switch (ref.watch(
      consoleCompetitionProvider(widget.competitionId),
    )) {
      AsyncData(value: OpOk(:final value)) => _content(context, value),
      AsyncData(value: OpFailed(:final error)) => ErrorBanner(
        message: l10n.opError(error),
        onRetry: _reload,
      ),
      AsyncError() => ErrorBanner(onRetry: _reload),
      _ => const Center(child: CircularProgressIndicator()),
    };
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 900),
        child: body,
      ),
    );
  }

  Widget _content(BuildContext context, ConsoleCompetition c) {
    final l10n = AdminLocalizations.of(context);
    final lang = Localizations.localeOf(context).languageCode;
    final theme = Theme.of(context);
    final step = c.step;
    final q = c.qualification;
    final block = c.blockAt(DateTime.now());
    final league = c.league != null;
    // A league has no qualification: of its steps only the rules are here,
    // the rest is the league section.
    final showSteps = !league || step == ConsoleStep.rules;
    final isOperator = switch (ref.watch(sessionProvider).value) {
      SignedInSession(isOperator: true) => true,
      _ => false,
    };
    return ListView(
      padding: const EdgeInsets.all(NysanaSpacing.lg),
      children: [
        NysanaHeroCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                c.tournamentName(lang),
                style: theme.textTheme.headlineSmall?.copyWith(
                  color: NysanaBrand.heroInk,
                ),
              ),
              const SizedBox(height: NysanaSpacing.sm),
              Text('${c.presetName(lang)} · ${l10n.setupCategory(c.category)}'),
            ],
          ),
        ),
        const SizedBox(height: NysanaSpacing.sm),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton.icon(
            onPressed: () => context.go(
              isOperator ? '/tournaments/${c.tournamentId}' : '/console',
            ),
            icon: const Icon(Icons.arrow_back),
            label: Text(isOperator ? l10n.setupTabPrograms : l10n.consoleTitle),
          ),
        ),
        Text(league ? l10n.consoleLeague : l10n.consoleQualification),
        const SizedBox(height: NysanaSpacing.md),
        if (showSteps) ...[
          Wrap(
            spacing: NysanaSpacing.xs,
            runSpacing: NysanaSpacing.xs,
            children: [
              for (final s in ConsoleStep.values)
                if (s != ConsoleStep.done)
                  Chip(
                    avatar: Icon(
                      s.index < step.index
                          ? Icons.check_circle
                          : s == step
                          ? Icons.radio_button_checked
                          : Icons.radio_button_unchecked,
                      size: 18,
                    ),
                    label: Text(l10n.consoleStepTitle(s)),
                  ),
            ],
          ),
          const SizedBox(height: NysanaSpacing.md),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(NysanaSpacing.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    step == ConsoleStep.done
                        ? l10n.consolePublished
                        : l10n.consoleStepTitle(step),
                    style: theme.textTheme.titleMedium,
                  ),
                  const SizedBox(height: NysanaSpacing.xs),
                  Text(l10n.consoleStepHint(step)),
                  if (block != null) ...[
                    const SizedBox(height: NysanaSpacing.sm),
                    Text(
                      block == ConsoleBlock.protestWindow
                          ? l10n.consoleProtestWindow(
                              l10n.dateTime(c.protestDeadline!),
                            )
                          : l10n.consoleBlock(block),
                      style: TextStyle(color: theme.colorScheme.error),
                    ),
                  ],
                  if (step != ConsoleStep.done) ...[
                    const SizedBox(height: NysanaSpacing.md),
                    if (c.may(step))
                      FilledButton(
                        key: const Key('console-step'),
                        onPressed: _busy || block != null
                            ? null
                            : () => _press(c, step),
                        child: Text(l10n.consoleAction(step)),
                      )
                    else
                      Text(l10n.consoleNotYours(step)),
                  ],
                ],
              ),
            ),
          ),
        ],
        if (q?.startedAt != null) ...[
          const SizedBox(height: NysanaSpacing.md),
          if (!q!.computed)
            Text(l10n.consoleWorkerNotYet)
          else if (q.error != null)
            Text(
              l10n.consoleWorkerError(q.error!),
              style: TextStyle(color: theme.colorScheme.error),
            ),
          for (final f in q.flags) Text(l10n.consoleFlag(f)),
          if (c.mayDrawLots) ...[
            const SizedBox(height: NysanaSpacing.sm),
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                key: const Key('console-draw-lots'),
                onPressed: _busy ? null : () => _drawLots(c),
                icon: const Icon(Icons.casino_outlined),
                label: Text(l10n.consoleDrawLots),
              ),
            ),
          ],
        ],
        if (c.bracket != null) ...[
          const SizedBox(height: NysanaSpacing.lg),
          BracketSection(competition: c, busy: _busy, send: _sendFor(c)),
        ],
        if (league) ...[
          const SizedBox(height: NysanaSpacing.lg),
          LeagueSection(competition: c, busy: _busy, send: _sendFor(c)),
        ],
        if (c.quarantined > 0) ...[
          const SizedBox(height: NysanaSpacing.sm),
          Text(l10n.consoleQuarantineCount(c.quarantined)),
        ],
        QueueSection(competition: c, busy: _busy, send: _sendFor(c)),
        const SizedBox(height: NysanaSpacing.lg),
        ProtocolExportCard(
          key: ValueKey('protocol-${c.competitionId}'),
          tournamentId: c.tournamentId,
          competitionId: c.competitionId,
          allPublished:
              c.stages.isNotEmpty &&
              c.stages.every((s) => s.lifecycle == 'published'),
        ),
        const SizedBox(height: NysanaSpacing.lg),
        if (league)
          const SizedBox.shrink()
        else if (c.entries.isEmpty)
          EmptyState(icon: Icons.group_outlined, title: l10n.setupNoEntries)
        else
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: DataTable(
              columns: [
                DataColumn(label: Text(l10n.consoleColTarget)),
                DataColumn(label: Text(l10n.consoleColArcher)),
                DataColumn(label: Text(l10n.consoleColEnds), numeric: true),
                DataColumn(label: Text(l10n.consoleColTotal), numeric: true),
                DataColumn(label: Text(l10n.consoleColRank), numeric: true),
              ],
              rows: [
                for (final e in c.entries)
                  DataRow(
                    cells: [
                      DataCell(
                        Text(
                          e.target == null ? '—' : '${e.target}${e.position}',
                        ),
                      ),
                      DataCell(Text('${e.name}  ${e.nysanaId}')),
                      DataCell(Text('${e.endsSubmitted}/${e.endsEntered}')),
                      DataCell(Text(e.total?.toString() ?? '—')),
                      DataCell(
                        Text(
                          e.rank == null
                              ? '—'
                              : '${e.rank}'
                                    '${c.tieUnresolved && e.tieGroup != null ? '=' : ''}',
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ),
      ],
    );
  }
}
