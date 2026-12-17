import 'package:flutter/material.dart';
import 'package:nysana_ui/nysana_ui.dart';

import '../../l10n/generated/nysana_competitions_localizations.dart';
import '../data/models.dart';
import '../data/votes.dart';
import '../view/program_view.dart';
import '../view/record_pace.dart';
import 'labels.dart';
import 'records_widgets.dart';
import 'vote_widgets.dart';

/// Rows of [entryIds] are highlighted as the athlete's own.
typedef OwnEntries = Set<String>;

/// The qualification table of a programme.
class QualificationTable extends StatelessWidget {
  const QualificationTable({
    super.key,
    required this.lines,
    this.own = const {},
    this.recordHolders = const {},
    this.recordPaces = const {},
  });

  final List<QualificationLine> lines;
  final OwnEntries own;

  /// Entries whose person holds a country record now: a badge by the name.
  final Set<String> recordHolders;

  /// Entries going for the country record (or past it), by entry id.
  final Map<String, RecordPace> recordPaces;

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaCompetitionsLocalizations.of(context);
    if (lines.isEmpty) {
      return EmptyState(
        icon: Icons.format_list_numbered,
        title: l10n.competitionsQualificationEmpty,
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.symmetric(vertical: NysanaSpacing.sm),
      itemCount: lines.length,
      separatorBuilder: (_, _) => const Divider(height: 1),
      itemBuilder: (context, i) => _QualificationTile(
        line: lines[i],
        isOwn: own.contains(lines[i].standing.entryId),
        recordHolder: recordHolders.contains(lines[i].standing.entryId),
        pace: recordPaces[lines[i].standing.entryId],
      ),
    );
  }
}

class _QualificationTile extends StatelessWidget {
  const _QualificationTile({
    required this.line,
    required this.isOwn,
    this.recordHolder = false,
    this.pace,
  });

  final QualificationLine line;
  final bool isOwn;
  final bool recordHolder;
  final RecordPace? pace;

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaCompetitionsLocalizations.of(context);
    final theme = Theme.of(context);
    final lang = languageOf(context);
    final s = line.standing;
    final region = line.entry?.delegationName.resolve(lang) ?? '';
    return Container(
      key: ValueKey('qualification-${s.entryId}'),
      color: isOwn ? theme.colorScheme.secondaryContainer : null,
      child: ListTile(
        leading: _PlaceBadge(place: s.rank, shared: s.tieGroup != null),
        title: recordHolder
            ? Row(
                children: [
                  Flexible(child: Text(entryText(l10n, line.entry, lang))),
                  const SizedBox(width: NysanaSpacing.xs),
                  RecordBadge(key: ValueKey('record-badge-${s.entryId}')),
                ],
              )
            : Text(entryText(l10n, line.entry, lang)),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              [
                if (region.isNotEmpty) region,
                if (s.seed != null) l10n.competitionsSeed(s.seed!),
              ].join(' · '),
            ),
            if (pace case final p?)
              _RecordPaceLine(
                key: ValueKey('record-pace-${s.entryId}'),
                pace: p,
              ),
          ],
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (s.qualified)
              Padding(
                padding: const EdgeInsets.only(right: NysanaSpacing.sm),
                child: Tooltip(
                  message: l10n.competitionsQualified,
                  child: Icon(
                    Icons.check_circle,
                    size: NysanaSizes.iconMd,
                    color: NysanaColors.of(context).success.fill,
                    semanticLabel: l10n.competitionsQualified,
                  ),
                ),
              ),
            Text(
              s.total?.toString() ?? '—',
              style: theme.textTheme.titleMedium?.copyWith(
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// «Идёт на рекорд: нужно N из M» / «Новый рекорд».
class _RecordPaceLine extends StatelessWidget {
  const _RecordPaceLine({super.key, required this.pace});

  final RecordPace pace;

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaCompetitionsLocalizations.of(context);
    final colors = NysanaColors.of(context);
    final text = switch (pace) {
      RecordChase(:final need, :final left) => l10n.competitionsRecordChase(
        need,
        left,
      ),
      RecordBeaten(:final record) => l10n.competitionsRecordBeaten(record),
    };
    return Padding(
      padding: const EdgeInsets.only(top: NysanaSpacing.xs),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            pace is RecordBeaten ? Icons.emoji_events : Icons.trending_up,
            size: NysanaSizes.iconSm,
            color: colors.accent,
          ),
          const SizedBox(width: NysanaSpacing.xs),
          Flexible(
            child: Text(
              text,
              style: Theme.of(context).textTheme.labelMedium?.copyWith(
                color: colors.accent,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PlaceBadge extends StatelessWidget {
  const _PlaceBadge({required this.place, this.shared = false});

  final int? place;
  final bool shared;

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaCompetitionsLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final medal = place != null && place! <= 3;
    final text = place == null ? '—' : '$place${shared ? '=' : ''}';
    return Semantics(
      label: shared ? l10n.competitionsTie : null,
      child: CircleAvatar(
        radius: 18,
        backgroundColor: medal
            ? NysanaColors.of(context).accent
            : scheme.surfaceContainerHighest,
        foregroundColor: medal
            ? NysanaColors.of(context).onAccent
            : scheme.onSurfaceVariant,
        child: Text(text, style: Theme.of(context).textTheme.labelLarge),
      ),
    );
  }
}

/// The bracket: a row of round chips, then the matches of the chosen round.
class BracketView extends StatefulWidget {
  const BracketView({
    super.key,
    required this.rounds,
    required this.entries,
    this.own = const {},
    this.onOpenMatch,
    this.votes = const {},
  });

  final List<BracketRound> rounds;
  final Map<String, EntryInfo> entries;
  final OwnEntries own;

  /// Opens a match's card; null — matches are not tappable.
  final ValueChanged<BracketMatch>? onOpenMatch;

  /// «Кто победит?» by match id.
  final Map<String, MatchVotes> votes;

  @override
  State<BracketView> createState() => _BracketViewState();
}

class _BracketViewState extends State<BracketView> {
  int? _selected;

  /// The first round with an unfinished match, else the final.
  int _defaultRound() {
    final rounds = widget.rounds;
    for (var i = 0; i < rounds.length; i++) {
      final open = rounds[i].matches.any(
        (m) =>
            m.status == MatchStatus.inProgress ||
            (m.status == MatchStatus.pending &&
                m.entry1 != null &&
                m.entry2 != null),
      );
      if (open) return i;
    }
    final finalIndex = rounds.indexWhere((r) => r.label is FinalRound);
    return finalIndex >= 0 ? finalIndex : 0;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaCompetitionsLocalizations.of(context);
    final rounds = widget.rounds;
    if (rounds.isEmpty) {
      return EmptyState(
        icon: Icons.account_tree_outlined,
        title: l10n.competitionsBracketEmpty,
      );
    }
    final selected = (_selected ?? _defaultRound()).clamp(0, rounds.length - 1);
    final round = rounds[selected];
    // One scrollable (round chips, then the matches), so it nests in the
    // tournament page's scroll view at any height.
    return ListView(
      padding: const EdgeInsets.only(bottom: NysanaSpacing.lg),
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(
            horizontal: NysanaSpacing.lg,
            vertical: NysanaSpacing.sm,
          ),
          child: Row(
            children: [
              for (var i = 0; i < rounds.length; i++)
                Padding(
                  padding: const EdgeInsets.only(right: NysanaSpacing.sm),
                  child: ChoiceChip(
                    label: Text(roundText(l10n, rounds[i].label)),
                    selected: i == selected,
                    onSelected: (_) => setState(() => _selected = i),
                  ),
                ),
            ],
          ),
        ),
        for (final m in round.matches)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              NysanaSpacing.lg,
              NysanaSpacing.xs,
              NysanaSpacing.lg,
              NysanaSpacing.sm,
            ),
            child: MatchCard(
              match: m,
              entries: widget.entries,
              own: widget.own,
              onTap: widget.onOpenMatch == null
                  ? null
                  : () => widget.onOpenMatch!(m),
              votes: widget.votes[m.id],
            ),
          ),
      ],
    );
  }
}

/// One bracket match: both sides with their round scores and total.
class MatchCard extends StatelessWidget {
  const MatchCard({
    super.key,
    required this.match,
    required this.entries,
    this.own = const {},
    this.title,
    this.onTap,
    this.votes,
  });

  final BracketMatch match;
  final Map<String, EntryInfo> entries;
  final OwnEntries own;

  /// «Кто победит?» of this match: an invitation or the shares.
  final MatchVotes? votes;

  /// Opens the match card; null — not tappable.
  final VoidCallback? onTap;

  /// Shown above the sides (e.g. the round's name).
  final String? title;

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaCompetitionsLocalizations.of(context);
    final theme = Theme.of(context);
    final m = match;
    final method = m.status == MatchStatus.decided
        ? methodText(l10n, m.method)
        : null;
    final vote = voteLine(l10n, votes);
    return NysanaCard(
      key: ValueKey('match-${m.id}'),
      onTap: onTap,
      padding: const EdgeInsets.all(NysanaSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (title != null || m.status == MatchStatus.inProgress)
            Padding(
              padding: const EdgeInsets.only(bottom: NysanaSpacing.sm),
              child: Row(
                children: [
                  if (title != null)
                    Expanded(
                      child: Text(title!, style: theme.textTheme.labelLarge),
                    )
                  else
                    const Spacer(),
                  if (m.status == MatchStatus.inProgress)
                    StatusChip(
                      label: m.liveRound == null
                          ? l10n.competitionsOutcomeLive
                          : l10n.competitionsMatchLive(m.liveRound!),
                      kind: StatusKind.error,
                      icon: Icons.circle,
                    ),
                ],
              ),
            ),
          _Side(match: m, side: 1, entries: entries, own: own),
          const SizedBox(height: NysanaSpacing.xs),
          _Side(match: m, side: 2, entries: entries, own: own),
          if (method != null)
            Padding(
              padding: const EdgeInsets.only(top: NysanaSpacing.xs),
              child: Text(
                method,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          if (vote != null)
            Padding(
              key: ValueKey('match-vote-line-${m.id}'),
              padding: const EdgeInsets.only(top: NysanaSpacing.xs),
              child: Row(
                children: [
                  Icon(
                    Icons.how_to_vote_outlined,
                    size: NysanaSizes.iconSm,
                    color: theme.colorScheme.primary,
                  ),
                  const SizedBox(width: NysanaSpacing.xs),
                  Expanded(
                    child: Text(
                      vote,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.primary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _Side extends StatelessWidget {
  const _Side({
    required this.match,
    required this.side,
    required this.entries,
    required this.own,
  });

  final BracketMatch match;
  final int side;
  final Map<String, EntryInfo> entries;
  final OwnEntries own;

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaCompetitionsLocalizations.of(context);
    final theme = Theme.of(context);
    final lang = languageOf(context);
    final id = side == 1 ? match.entry1 : match.entry2;
    final rounds = side == 1 ? match.rounds1 : match.rounds2;
    final total = side == 1 ? match.total1 : match.total2;
    final winner = id != null && match.winnerEntry == id;
    final decided = match.status == MatchStatus.decided;
    final name = id == null
        ? (decided && match.method == MatchMethod.bye
              ? l10n.competitionsBye
              : l10n.competitionsTbd)
        : entryText(l10n, entries[id], lang);
    final shotRounds = rounds.whereType<int>().toList();
    final style = theme.textTheme.bodyLarge?.copyWith(
      fontWeight: winner ? FontWeight.w700 : null,
      color: id == null ? theme.colorScheme.onSurfaceVariant : null,
    );
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: NysanaSpacing.sm,
        vertical: NysanaSpacing.xs,
      ),
      decoration: BoxDecoration(
        color: id != null && own.contains(id)
            ? theme.colorScheme.secondaryContainer
            : null,
        borderRadius: BorderRadius.circular(NysanaRadii.sm),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              name,
              style: style,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (shotRounds.isNotEmpty)
            Text(
              shotRounds.join(' '),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          const SizedBox(width: NysanaSpacing.md),
          SizedBox(
            width: 36,
            child: Text(
              total?.toString() ?? '',
              textAlign: TextAlign.end,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: winner ? FontWeight.w700 : null,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Final places of a programme.
class FinalPlacesList extends StatelessWidget {
  const FinalPlacesList({super.key, required this.places, this.own = const {}});

  final List<PlaceLine> places;
  final OwnEntries own;

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaCompetitionsLocalizations.of(context);
    final lang = languageOf(context);
    if (places.isEmpty) {
      return EmptyState(
        icon: Icons.emoji_events_outlined,
        title: l10n.competitionsResultsEmpty,
      );
    }
    final scheme = Theme.of(context).colorScheme;
    return ListView.separated(
      padding: const EdgeInsets.symmetric(vertical: NysanaSpacing.sm),
      itemCount: places.length,
      separatorBuilder: (_, _) => const Divider(height: 1),
      itemBuilder: (context, i) {
        final p = places[i];
        final region = p.entry?.delegationName.resolve(lang) ?? '';
        return Container(
          key: ValueKey('place-${p.entry?.id}'),
          color: p.entry != null && own.contains(p.entry!.id)
              ? scheme.secondaryContainer
              : null,
          child: ListTile(
            leading: _PlaceBadge(place: p.place),
            title: Text(entryText(l10n, p.entry, lang)),
            subtitle: region.isEmpty ? null : Text(region),
          ),
        );
      },
    );
  }
}
