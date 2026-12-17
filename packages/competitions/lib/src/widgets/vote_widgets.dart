import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nysana_ui/nysana_ui.dart';

import '../../l10n/generated/nysana_competitions_localizations.dart';
import '../data/competitions_repository.dart';
import '../data/models.dart';
import '../data/votes.dart';
import '../providers.dart';
import 'labels.dart';

/// The line under a bracket match: an invitation while voting is open and
/// the person has not voted, the shares once they have (or once voting is
/// closed). Nothing without voting.
String? voteLine(NysanaCompetitionsLocalizations l10n, MatchVotes? v) {
  if (v == null) return null;
  if (v.myEntry == null && v.open) return l10n.competitionsVoteInvite;
  final p1 = v.percent1;
  if (p1 == null) return null;
  return l10n.competitionsVoteShares(p1, v.percent2!);
}

/// «Кто победит?» on the match card: two buttons, then the shares with the
/// person's own choice marked. Percentages appear after the own vote; the
/// vote changes until the first score. A guest gets [onSignIn].
class MatchVoteSection extends ConsumerStatefulWidget {
  const MatchVoteSection({
    super.key,
    required this.tournamentId,
    required this.match,
    required this.entries,
    required this.signedIn,
    this.onSignIn,
  });

  final String tournamentId;
  final BracketMatch match;
  final Map<String, EntryInfo> entries;
  final bool signedIn;
  final VoidCallback? onSignIn;

  @override
  ConsumerState<MatchVoteSection> createState() => _MatchVoteSectionState();
}

class _MatchVoteSectionState extends ConsumerState<MatchVoteSection> {
  bool _changing = false;
  bool _busy = false;

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaCompetitionsLocalizations.of(context);
    final theme = Theme.of(context);
    final lang = languageOf(context);
    final v = ref
        .watch(matchVotesProvider(widget.tournamentId))
        .value?[widget.match.id];
    final m = widget.match;
    if (v == null || m.entry1 == null || m.entry2 == null) {
      return const SizedBox.shrink();
    }
    final voted = v.myEntry != null;
    if (!v.open && v.total == 0) return const SizedBox.shrink();
    final pick = v.open && (!voted || _changing);
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );

    String name(String id) => entryText(l10n, widget.entries[id], lang);

    return NysanaCard(
      key: const ValueKey('match-vote'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                Icons.how_to_vote_outlined,
                color: theme.colorScheme.primary,
              ),
              const SizedBox(width: NysanaSpacing.sm),
              Expanded(
                child: Text(
                  l10n.competitionsVoteTitle,
                  style: theme.textTheme.titleMedium,
                ),
              ),
              if (!v.open)
                Text(l10n.competitionsVoteClosed, style: muted)
              else
                Text(l10n.competitionsVotePoints(v.points), style: muted),
            ],
          ),
          const SizedBox(height: NysanaSpacing.sm),
          if (pick && !widget.signedIn)
            OutlinedButton.icon(
              key: const ValueKey('vote-sign-in'),
              onPressed: widget.onSignIn,
              icon: const Icon(Icons.login),
              label: Text(l10n.competitionsVoteSignIn),
            )
          else if (pick)
            for (final (i, id) in [(1, m.entry1!), (2, m.entry2!)])
              Padding(
                padding: const EdgeInsets.only(bottom: NysanaSpacing.xs),
                child: OutlinedButton(
                  key: ValueKey('vote-$i'),
                  onPressed: _busy ? null : () => _vote(id),
                  child: Text(
                    name(id),
                    textAlign: TextAlign.center,
                    style: v.myEntry == id
                        ? const TextStyle(fontWeight: FontWeight.w700)
                        : null,
                  ),
                ),
              )
          else ...[
            _Share(
              key: const ValueKey('vote-share-1'),
              name: name(m.entry1!),
              percent: v.percent1 ?? 0,
              mine: v.myEntry == m.entry1,
            ),
            const SizedBox(height: NysanaSpacing.xs),
            _Share(
              key: const ValueKey('vote-share-2'),
              name: name(m.entry2!),
              percent: v.percent2 ?? 0,
              mine: v.myEntry == m.entry2,
            ),
            const SizedBox(height: NysanaSpacing.xs),
            Row(
              children: [
                Expanded(
                  child: Text(
                    l10n.competitionsVoteCount(v.total),
                    style: muted,
                  ),
                ),
                if (v.open && voted)
                  TextButton(
                    key: const ValueKey('vote-change'),
                    onPressed: () => setState(() => _changing = true),
                    child: Text(l10n.competitionsVoteChange),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _vote(String entryId) async {
    final repo = ref.read(competitionsRepositoryProvider);
    final messenger = ScaffoldMessenger.of(context);
    final l10n = NysanaCompetitionsLocalizations.of(context);
    setState(() => _busy = true);
    try {
      try {
        await repo.vote(widget.match.id, entryId);
      } on VoteException catch (e) {
        if (e.error != VoteError.aliasRequired || !mounted) rethrow;
        final alias = await showPredictorAliasDialog(context, repo);
        if (alias == null) return;
        ref.invalidate(myPredictorAliasProvider);
        await repo.vote(widget.match.id, entryId);
      }
      if (mounted) setState(() => _changing = false);
    } on VoteException catch (e) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            e.error == VoteError.closed
                ? l10n.competitionsVoteClosedNow
                : l10n.competitionsVoteFailed,
          ),
        ),
      );
    } finally {
      ref.invalidate(matchVotesProvider(widget.tournamentId));
      if (mounted) setState(() => _busy = false);
    }
  }
}

class _Share extends StatelessWidget {
  const _Share({
    super.key,
    required this.name,
    required this.percent,
    required this.mine,
  });

  final String name;
  final int percent;
  final bool mine;

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaCompetitionsLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                name,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: mine ? FontWeight.w700 : null,
                ),
              ),
            ),
            if (mine) ...[
              Icon(
                Icons.check_circle,
                size: NysanaSizes.iconSm,
                color: scheme.primary,
              ),
              const SizedBox(width: NysanaSpacing.xs),
              Text(
                l10n.competitionsVoteMine,
                style: theme.textTheme.labelMedium,
              ),
              const SizedBox(width: NysanaSpacing.sm),
            ],
            Text(
              '$percent%',
              style: theme.textTheme.titleSmall?.copyWith(
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
        const SizedBox(height: NysanaSpacing.xs),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(
            value: percent / 100,
            minHeight: 8,
            backgroundColor: scheme.surfaceContainerHighest,
            color: mine ? scheme.primary : scheme.outline,
          ),
        ),
      ],
    );
  }
}

/// Asks the pseudonym for the predictors table and stores it; null when
/// cancelled.
Future<String?> showPredictorAliasDialog(
  BuildContext context,
  CompetitionsRepository repo,
) => showDialog<String>(
  context: context,
  builder: (_) => _AliasDialog(repo: repo),
);

class _AliasDialog extends StatefulWidget {
  const _AliasDialog({required this.repo});

  final CompetitionsRepository repo;

  @override
  State<_AliasDialog> createState() => _AliasDialogState();
}

class _AliasDialogState extends State<_AliasDialog> {
  final _controller = TextEditingController();
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final l10n = NysanaCompetitionsLocalizations.of(context);
    final text = _controller.text.trim();
    if (text.length < 2 || text.length > 24) {
      setState(() => _error = l10n.competitionsAliasInvalid);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final alias = await widget.repo.setPredictorAlias(text);
      if (mounted) Navigator.of(context).pop(alias);
    } on VoteException catch (e) {
      setState(
        () => _error = switch (e.error) {
          VoteError.aliasTaken => l10n.competitionsAliasTaken,
          VoteError.aliasInvalid => l10n.competitionsAliasInvalid,
          _ => l10n.competitionsVoteFailed,
        },
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaCompetitionsLocalizations.of(context);
    return AlertDialog(
      title: Text(l10n.competitionsAliasTitle),
      content: TextField(
        key: const ValueKey('alias-field'),
        controller: _controller,
        autofocus: true,
        maxLength: 24,
        decoration: InputDecoration(
          helperText: l10n.competitionsAliasHint,
          helperMaxLines: 2,
          errorText: _error,
        ),
        onSubmitted: (_) => _busy ? null : _save(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(MaterialLocalizations.of(context).cancelButtonLabel),
        ),
        FilledButton(
          key: const ValueKey('alias-save'),
          onPressed: _busy ? null : _save,
          child: Text(l10n.competitionsAliasSave),
        ),
      ],
    );
  }
}

/// The predictors table of a tournament: rank, pseudonym, points; the
/// person's own row marked.
class PredictorTableView extends StatelessWidget {
  const PredictorTableView({super.key, required this.rows});

  final List<PredictorRow> rows;

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaCompetitionsLocalizations.of(context);
    final theme = Theme.of(context);
    return ListView(
      padding: const EdgeInsets.symmetric(vertical: NysanaSpacing.sm),
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: NysanaSpacing.lg,
            vertical: NysanaSpacing.sm,
          ),
          child: Text(
            l10n.competitionsPredictorsRules,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        if (rows.isEmpty)
          EmptyState(
            icon: Icons.how_to_vote_outlined,
            title: l10n.competitionsPredictorsEmpty,
          ),
        for (final r in rows)
          Container(
            key: ValueKey('predictor-${r.alias}'),
            color: r.isMe ? theme.colorScheme.secondaryContainer : null,
            child: ListTile(
              leading: CircleAvatar(
                radius: 18,
                child: Text('${r.rank}', style: theme.textTheme.labelLarge),
              ),
              title: Text(
                r.isMe
                    ? '${r.alias} · ${l10n.competitionsPredictorsMe}'
                    : r.alias,
              ),
              subtitle: Text(
                l10n.competitionsPredictorsLine(r.correct, r.decided, r.votes),
              ),
              trailing: Text(
                '${r.points}',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ),
      ],
    );
  }
}
