import 'package:flutter/material.dart';
import 'package:nysana_ui/nysana_ui.dart';

import '../../data/console_repository.dart';
import '../../data/console_types.dart';
import '../../l10n/generated/admin_localizations.dart';
import '../../shared/texts.dart';
import 'bracket_section.dart' show ConsoleSend;

/// The league of a programme in the head judge console: its steps from
/// drawing up the round robin to publishing, the league table and the
/// matches by tour, with «Завершить матч» for a match the judge left open.
class LeagueSection extends StatefulWidget {
  const LeagueSection({
    super.key,
    required this.competition,
    required this.busy,
    required this.send,
  });

  final ConsoleCompetition competition;
  final bool busy;
  final ConsoleSend send;

  @override
  State<LeagueSection> createState() => _LeagueSectionState();
}

class _LeagueSectionState extends State<LeagueSection> {
  int? _tour;

  @override
  Widget build(BuildContext context) {
    final l10n = AdminLocalizations.of(context);
    final theme = Theme.of(context);
    final c = widget.competition;
    final l = c.league!;
    final step = l.step;
    final block = l.blockAt(DateTime.now(), rulesApproved: c.rulesApproved);
    final mayDecide =
        c.permissions.contains('score.correct') && l.lifecycle == 'open';
    final tours = l.tours;
    final tour = tours.contains(_tour)
        ? _tour!
        : tours.firstWhere(
            (t) => l.matches.any((m) => m.tour == t && m.open),
            orElse: () => tours.isEmpty ? 1 : tours.last,
          );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(l10n.consoleLeague, style: theme.textTheme.titleLarge),
        const SizedBox(height: NysanaSpacing.sm),
        Wrap(
          spacing: NysanaSpacing.xs,
          runSpacing: NysanaSpacing.xs,
          children: [
            for (final s in LeagueStep.values)
              if (s != LeagueStep.done)
                Chip(
                  avatar: Icon(
                    s.index < step.index
                        ? Icons.check_circle
                        : s == step
                        ? Icons.radio_button_checked
                        : Icons.radio_button_unchecked,
                    size: 18,
                  ),
                  label: Text(l10n.leagueStepTitle(s)),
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
                  step == LeagueStep.done
                      ? l10n.consolePublished
                      : l10n.leagueStepTitle(step),
                  style: theme.textTheme.titleMedium,
                ),
                const SizedBox(height: NysanaSpacing.xs),
                Text(l10n.leagueStepHint(step)),
                if (block != null) ...[
                  const SizedBox(height: NysanaSpacing.sm),
                  Text(
                    l10n.leagueBlock(block, l),
                    style: TextStyle(color: theme.colorScheme.error),
                  ),
                ],
                if (step != LeagueStep.done) ...[
                  const SizedBox(height: NysanaSpacing.md),
                  if (step.permission != null &&
                      c.permissions.contains(step.permission))
                    FilledButton(
                      key: const Key('league-step'),
                      onPressed: widget.busy || block != null
                          ? null
                          : () => widget.send(
                              title: l10n.leagueStepTitle(step),
                              confirm: l10n.leagueConfirm(
                                step,
                                l.entries.length,
                              ),
                              action: l10n.leagueAction(step),
                              type: step.event!,
                              payload: l.payloadOf(step, newEventId),
                              stageId: l.stageId,
                              done: l10n.leagueDone(step),
                            ),
                      child: Text(l10n.leagueAction(step)),
                    )
                  else
                    Text(l10n.leagueNotYours(step)),
                ],
              ],
            ),
          ),
        ),
        if (l.startedAt == null) ...[
          const SizedBox(height: NysanaSpacing.sm),
          for (final (i, e) in l.entries.indexed)
            Text(
              '${i + 1}. ${e.name}  ${e.nysanaNo == null ? '' : 'KZ-${e.nysanaNo}'}',
            ),
        ] else ...[
          const SizedBox(height: NysanaSpacing.sm),
          if (!l.computed)
            Text(l10n.consoleWorkerNotYet)
          else if (l.error != null)
            Text(
              l10n.consoleWorkerError(l.error!),
              style: TextStyle(color: theme.colorScheme.error),
            ),
          // A match waiting for «Подтвердить матч» has its button below.
          for (final f in l.flags)
            if (!f.startsWith('match_completion_missing'))
              Text(l10n.consoleFlag(f)),
          const SizedBox(height: NysanaSpacing.md),
          Text(l10n.leagueTable, style: theme.textTheme.titleMedium),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: DataTable(
              key: const Key('league-table'),
              columns: [
                DataColumn(label: Text(l10n.consoleColRank), numeric: true),
                DataColumn(label: Text(l10n.consoleColArcher)),
                DataColumn(label: Text(l10n.leagueColPoints), numeric: true),
                DataColumn(label: Text(l10n.leagueColSets), numeric: true),
                DataColumn(label: Text(l10n.leagueColHits), numeric: true),
                DataColumn(label: Text(l10n.leagueColWdl)),
              ],
              rows: [
                for (final r in l.standing)
                  DataRow(
                    cells: [
                      DataCell(Text(r.rank?.toString() ?? '—')),
                      DataCell(Text(r.name)),
                      DataCell(Text('${r.points}')),
                      DataCell(Text('${r.sets}')),
                      DataCell(Text('${r.hits}')),
                      DataCell(Text('${r.wins}-${r.draws}-${r.losses}')),
                    ],
                  ),
              ],
            ),
          ),
          const SizedBox(height: NysanaSpacing.md),
          Wrap(
            spacing: NysanaSpacing.xs,
            children: [
              for (final t in tours)
                ChoiceChip(
                  key: Key('league-tour-$t'),
                  label: Text(l10n.leagueTour(t)),
                  selected: t == tour,
                  onSelected: (_) => setState(() => _tour = t),
                ),
            ],
          ),
          const SizedBox(height: NysanaSpacing.sm),
          for (final m in l.matches)
            if (m.tour == tour)
              _LeagueMatchTile(
                match: m,
                busy: widget.busy,
                mayDecide: mayDecide,
                send: widget.send,
                stageId: l.stageId,
              ),
        ],
      ],
    );
  }
}

class _LeagueMatchTile extends StatelessWidget {
  const _LeagueMatchTile({
    required this.match,
    required this.busy,
    required this.mayDecide,
    required this.send,
    required this.stageId,
  });

  final LeagueMatchView match;
  final bool busy;
  final bool mayDecide;
  final ConsoleSend send;
  final String stageId;

  String _ends(List<int?> r) => r.map((v) => v?.toString() ?? '·').join(' ');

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
      key: Key('league-match-${m.tour}-${m.position}'),
      child: Padding(
        padding: const EdgeInsets.all(NysanaSpacing.sm),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              [
                if (m.target != null) l10n.leagueTarget(m.target!),
                l10n.leagueStatus(m),
              ].join(' · '),
              style: theme.textTheme.labelMedium,
            ),
            const SizedBox(height: NysanaSpacing.xs),
            Row(
              children: [
                Expanded(child: Text(n1, style: side(m.entry1))),
                Text(
                  '${_ends(m.ends1)}   ${m.sets1} (${m.total1})',
                  style: side(m.entry1),
                ),
              ],
            ),
            Row(
              children: [
                Expanded(child: Text(n2, style: side(m.entry2))),
                Text(
                  '${_ends(m.ends2)}   ${m.sets2} (${m.total2})',
                  style: side(m.entry2),
                ),
              ],
            ),
            if (mayDecide && m.needsCompletion) ...[
              const SizedBox(height: NysanaSpacing.sm),
              OutlinedButton(
                key: const Key('league-complete'),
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
