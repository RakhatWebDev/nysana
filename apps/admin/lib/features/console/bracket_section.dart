import 'package:flutter/material.dart';
import 'package:nysana_ui/nysana_ui.dart';

import '../../data/console_repository.dart';
import '../../data/console_types.dart';
import '../../l10n/generated/admin_localizations.dart';
import '../../shared/texts.dart';

/// One decision of the console: what the dialog asks and which event goes.
typedef ConsoleSend =
    Future<void> Function({
      required String title,
      required String confirm,
      required String action,
      required String type,
      required Map<String, Object?> payload,
      required String? stageId,
      required String done,
      String? supersedesEventId,
    });

/// The bracket of a programme in the head judge console: its steps from
/// building it out of the qualification's seeds to publishing, and the
/// matches with the head judge's own decisions («ближе к центру», finishing
/// a match the judge left open).
class BracketSection extends StatelessWidget {
  const BracketSection({
    super.key,
    required this.competition,
    required this.busy,
    required this.send,
  });

  final ConsoleCompetition competition;
  final bool busy;
  final ConsoleSend send;

  @override
  Widget build(BuildContext context) {
    final l10n = AdminLocalizations.of(context);
    final theme = Theme.of(context);
    final c = competition;
    final b = c.bracket!;
    final step = b.step;
    final block = c.bracketBlockAt(DateTime.now());
    final payload = c.bracketPayloadOf(step, newEventId);
    final size = b.size ?? b.bracketParams?.size.resolve(c.entries.length) ?? 0;
    final rounds = b.rounds;
    // shootoff.judged needs score.correct; match.completed takes it too.
    final mayDecide = c.permissions.contains('score.correct');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(l10n.consoleBracket, style: theme.textTheme.titleLarge),
        const SizedBox(height: NysanaSpacing.sm),
        Wrap(
          spacing: NysanaSpacing.xs,
          runSpacing: NysanaSpacing.xs,
          children: [
            for (final s in BracketStep.values)
              if (s != BracketStep.done)
                Chip(
                  avatar: Icon(
                    s.index < step.index
                        ? Icons.check_circle
                        : s == step
                        ? Icons.radio_button_checked
                        : Icons.radio_button_unchecked,
                    size: 18,
                  ),
                  label: Text(l10n.bracketStepTitle(s)),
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
                  l10n.bracketStepTitle(step),
                  style: theme.textTheme.titleMedium,
                ),
                const SizedBox(height: NysanaSpacing.xs),
                Text(l10n.bracketStepHint(step)),
                if (block != null) ...[
                  const SizedBox(height: NysanaSpacing.sm),
                  Text(
                    l10n.bracketBlock(block, b),
                    style: TextStyle(color: theme.colorScheme.error),
                  ),
                ],
                if (step != BracketStep.done) ...[
                  const SizedBox(height: NysanaSpacing.md),
                  if (c.mayBracket(step))
                    FilledButton(
                      key: const Key('bracket-step'),
                      onPressed: busy || block != null || payload == null
                          ? null
                          : () => send(
                              title: l10n.bracketStepTitle(step),
                              confirm: l10n.bracketConfirm(step, size),
                              action: l10n.bracketAction(step),
                              type: step.event!,
                              payload: payload,
                              stageId: b.stageId,
                              done: l10n.bracketDone(step),
                            ),
                      child: Text(l10n.bracketAction(step)),
                    )
                  else
                    Text(l10n.bracketNotYours(step)),
                ],
              ],
            ),
          ),
        ),
        if (b.startedAt != null) ...[
          const SizedBox(height: NysanaSpacing.sm),
          if (!b.computed)
            Text(l10n.consoleWorkerNotYet)
          else if (b.error != null)
            Text(
              l10n.consoleWorkerError(b.error!),
              style: TextStyle(color: theme.colorScheme.error),
            ),
          for (final f in b.flags) Text(l10n.consoleFlag(f)),
          const SizedBox(height: NysanaSpacing.sm),
          if (b.played.isEmpty)
            Text(l10n.bracketNoMatches)
          else
            for (final m in b.played)
              _MatchTile(
                match: m,
                label: l10n.bracketRound(m, rounds),
                busy: busy,
                mayDecide: mayDecide && b.lifecycle == 'open',
                send: send,
                stageId: b.stageId,
              ),
        ],
      ],
    );
  }
}

class _MatchTile extends StatelessWidget {
  const _MatchTile({
    required this.match,
    required this.label,
    required this.busy,
    required this.mayDecide,
    required this.send,
    required this.stageId,
  });

  final BracketMatchView match;
  final String label;
  final bool busy;
  final bool mayDecide;
  final ConsoleSend send;
  final String stageId;

  String _rounds(List<int?> r) => r.map((v) => v?.toString() ?? '·').join(' ');

  @override
  Widget build(BuildContext context) {
    final l10n = AdminLocalizations.of(context);
    final theme = Theme.of(context);
    final m = match;
    final n1 = m.name1 ?? '?';
    final n2 = m.name2 ?? '?';
    TextStyle? side(String? entry) =>
        m.winnerEntry != null && m.winnerEntry == entry
        ? const TextStyle(fontWeight: FontWeight.bold)
        : null;
    return Card(
      key: Key('bracket-match-${m.kind}-${m.round}-${m.position}'),
      child: Padding(
        padding: const EdgeInsets.all(NysanaSpacing.sm),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '$label · ${l10n.bracketStatus(m)}',
              style: theme.textTheme.labelMedium,
            ),
            const SizedBox(height: NysanaSpacing.xs),
            Row(
              children: [
                Expanded(child: Text(n1, style: side(m.entry1))),
                Text(
                  '${_rounds(m.rounds1)}   ${m.total1}',
                  style: side(m.entry1),
                ),
              ],
            ),
            Row(
              children: [
                Expanded(child: Text(n2, style: side(m.entry2))),
                Text(
                  '${_rounds(m.rounds2)}   ${m.total2}',
                  style: side(m.entry2),
                ),
              ],
            ),
            if (mayDecide && m.needsJudgedShootoff) ...[
              const SizedBox(height: NysanaSpacing.sm),
              Text(l10n.bracketJudgedHint),
              const SizedBox(height: NysanaSpacing.xs),
              Wrap(
                spacing: NysanaSpacing.sm,
                children: [
                  for (final (sideNo, name) in [(1, n1), (2, n2)])
                    OutlinedButton(
                      key: Key('bracket-judged-$sideNo'),
                      onPressed: busy
                          ? null
                          : () => send(
                              title: l10n.bracketByJudged,
                              confirm: l10n.bracketJudgedConfirm(name),
                              action: name,
                              type: 'shootoff.judged',
                              payload: {
                                'match_id': m.matchId,
                                'winner_side': sideNo,
                                'reason_code': 'closest_to_center',
                              },
                              stageId: stageId,
                              done: l10n.bracketJudgedDone,
                            ),
                      child: Text(name),
                    ),
                ],
              ),
            ],
            if (mayDecide && m.needsCompletion) ...[
              const SizedBox(height: NysanaSpacing.sm),
              OutlinedButton(
                key: const Key('bracket-complete'),
                onPressed: busy
                    ? null
                    : () => send(
                        title: l10n.bracketComplete,
                        confirm: l10n.bracketCompleteConfirm(n1, n2),
                        action: l10n.bracketComplete,
                        type: 'match.completed',
                        payload: {'match_id': m.matchId},
                        stageId: stageId,
                        done: l10n.bracketCompleteDone,
                      ),
                child: Text(l10n.bracketComplete),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
