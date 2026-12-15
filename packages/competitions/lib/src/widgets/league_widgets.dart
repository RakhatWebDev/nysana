import 'package:flutter/material.dart';
import 'package:nysana_ui/nysana_ui.dart';

import '../../l10n/generated/nysana_competitions_localizations.dart';
import '../data/models.dart';
import '../view/program_view.dart';
import 'labels.dart';
import 'program_widgets.dart';

/// The table of a league: place, archer, points, then ends won, hits and
/// wins-draws-losses.
class LeagueTable extends StatelessWidget {
  const LeagueTable({super.key, required this.lines, this.own = const {}});

  final List<QualificationLine> lines;
  final OwnEntries own;

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaCompetitionsLocalizations.of(context);
    if (lines.isEmpty) {
      return EmptyState(
        icon: Icons.format_list_numbered,
        title: l10n.competitionsLeagueEmpty,
      );
    }
    final theme = Theme.of(context);
    final lang = languageOf(context);
    const tabular = [FontFeature.tabularFigures()];
    return ListView.separated(
      padding: const EdgeInsets.symmetric(vertical: NysanaSpacing.sm),
      itemCount: lines.length,
      separatorBuilder: (_, _) => const Divider(height: 1),
      itemBuilder: (context, i) {
        final s = lines[i].standing;
        final t = s.tiebreak;
        return Container(
          key: ValueKey('league-${s.entryId}'),
          color: own.contains(s.entryId)
              ? theme.colorScheme.secondaryContainer
              : null,
          child: ListTile(
            leading: CircleAvatar(
              radius: 18,
              child: Text(
                s.rank?.toString() ?? '—',
                style: theme.textTheme.labelLarge,
              ),
            ),
            title: Text(entryText(l10n, lines[i].entry, lang)),
            subtitle: Text(
              l10n.competitionsLeagueLine(
                t['sets'] ?? 0,
                t['hits'] ?? 0,
                t['wins'] ?? 0,
                t['draws'] ?? 0,
                t['losses'] ?? 0,
              ),
              style: theme.textTheme.bodySmall?.copyWith(fontFeatures: tabular),
            ),
            trailing: Text(
              l10n.competitionsLeaguePoints(s.total ?? 0),
              style: theme.textTheme.titleMedium?.copyWith(
                fontFeatures: tabular,
              ),
            ),
          ),
        );
      },
    );
  }
}

/// The tours of a league: a row of tour chips, then its matches by target.
class LeagueToursView extends StatefulWidget {
  const LeagueToursView({
    super.key,
    required this.tours,
    required this.entries,
    this.own = const {},
  });

  final List<LeagueTour> tours;
  final Map<String, EntryInfo> entries;
  final OwnEntries own;

  @override
  State<LeagueToursView> createState() => _LeagueToursViewState();
}

class _LeagueToursViewState extends State<LeagueToursView> {
  int? _selected;

  /// The first tour with an unfinished match, else the last.
  int _defaultTour() {
    final tours = widget.tours;
    for (var i = 0; i < tours.length; i++) {
      if (tours[i].matches.any(
        (m) =>
            m.status == MatchStatus.pending ||
            m.status == MatchStatus.inProgress,
      )) {
        return i;
      }
    }
    return tours.length - 1;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaCompetitionsLocalizations.of(context);
    final tours = widget.tours;
    if (tours.isEmpty) {
      return EmptyState(
        icon: Icons.event_note_outlined,
        title: l10n.competitionsToursEmpty,
      );
    }
    final selected = (_selected ?? _defaultTour()).clamp(0, tours.length - 1);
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
              for (var i = 0; i < tours.length; i++)
                Padding(
                  padding: const EdgeInsets.only(right: NysanaSpacing.sm),
                  child: ChoiceChip(
                    key: ValueKey('tour-${tours[i].tour}'),
                    label: Text(l10n.competitionsTour(tours[i].tour)),
                    selected: i == selected,
                    onSelected: (_) => setState(() => _selected = i),
                  ),
                ),
            ],
          ),
        ),
        for (final m in tours[selected].matches)
          if (m.status != MatchStatus.voided)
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
                title: [
                  l10n.competitionsTarget(m.target ?? m.position),
                  if (m.status != MatchStatus.pending &&
                      m.sets1 != null &&
                      m.sets2 != null)
                    '${m.sets1}:${m.sets2}',
                ].join(' · '),
              ),
            ),
      ],
    );
  }
}
