import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nysana_ui/nysana_ui.dart';

import '../../l10n/generated/nysana_competitions_localizations.dart';
import '../data/models.dart';
import '../data/records.dart';
import '../providers.dart';
import 'labels.dart';

/// The name on a record line: as in the tournament's table, else
/// «Участник № 12».
String recordLineName(
  NysanaCompetitionsLocalizations l10n,
  EntryDisplay display,
  String languageCode,
) {
  final name = display.name(languageCode);
  if (name != null) return name;
  final bib = display.bib;
  return bib == null || bib.isEmpty
      ? l10n.competitionsAthleteUnknown
      : l10n.competitionsAthleteHidden(bib);
}

String recordSexText(NysanaCompetitionsLocalizations l10n, RecordSex sex) =>
    switch (sex) {
      RecordSex.m => l10n.recordsMen,
      RecordSex.f => l10n.recordsWomen,
    };

/// The «рекордсмен» mark beside a name.
class RecordBadge extends StatelessWidget {
  const RecordBadge({super.key, this.tooltip});

  /// What the record is («Қалқан, 59 из 63»); null — just the title.
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaCompetitionsLocalizations.of(context);
    final label = tooltip == null
        ? l10n.recordsHolderTitle
        : '${l10n.recordsHolderTitle}: $tooltip';
    return Tooltip(
      message: label,
      child: Icon(
        Icons.emoji_events,
        size: NysanaSizes.iconMd,
        color: NysanaColors.of(context).accent,
        semanticLabel: label,
      ),
    );
  }
}

/// «Рекордсмен Казахстана» in a profile: the country records the person
/// holds now ([personId] — a managed profile, [nysanaNo] — a public page,
/// neither — the signed-in person). Nothing when there are none.
class RecordTitlesCard extends ConsumerWidget {
  const RecordTitlesCard({
    super.key,
    this.personId,
    this.nysanaNo,
    this.onOpenTournament,
  });

  final String? personId;
  final int? nysanaNo;
  final ValueChanged<String>? onOpenTournament;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final no = nysanaNo;
    final async = no != null
        ? ref.watch(publicRecordTitlesProvider(no))
        : ref.watch(recordTitlesProvider(personId));
    return switch (async) {
      AsyncData(:final value) when value.isNotEmpty => Padding(
        padding: const EdgeInsets.only(bottom: NysanaSpacing.md),
        child: RecordTitlesView(
          titles: value,
          onOpenTournament: onOpenTournament,
        ),
      ),
      _ => const SizedBox.shrink(),
    };
  }
}

class RecordTitlesView extends StatelessWidget {
  const RecordTitlesView({
    super.key,
    required this.titles,
    this.onOpenTournament,
  });

  final List<RecordTitle> titles;
  final ValueChanged<String>? onOpenTournament;

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaCompetitionsLocalizations.of(context);
    final theme = Theme.of(context);
    final lang = languageOf(context);
    final open = onOpenTournament;
    return NysanaCard(
      key: const ValueKey('record-titles'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const RecordBadge(),
              const SizedBox(width: NysanaSpacing.sm),
              Expanded(
                child: Text(
                  l10n.recordsHolderTitle,
                  style: theme.textTheme.titleMedium?.copyWith(
                    color: theme.colorScheme.primary,
                  ),
                ),
              ),
            ],
          ),
          for (final t in titles)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(
                l10n.recordsTitleLine(
                  t.categoryName.resolve(lang),
                  l10n.recordsOutOf(t.total, t.max),
                ),
                style: theme.textTheme.titleSmall,
              ),
              subtitle: Text(
                [
                  recordSexText(l10n, t.sex),
                  '${t.tournamentName.resolve(lang)} · ${t.onDate.year}',
                ].join(' · '),
              ),
              trailing: open == null
                  ? null
                  : Icon(
                      Icons.chevron_right,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
              onTap: open == null ? null : () => open(t.tournamentSlug),
            ),
        ],
      ),
    );
  }
}

/// Country records by category, men and women; a record opens its history.
class CountryRecordsView extends StatelessWidget {
  const CountryRecordsView({
    super.key,
    required this.records,
    this.today,
    this.onOpenTournament,
    this.onOpenPerson,
  });

  final CountryRecords records;

  /// For «days held»; defaults to now.
  final DateTime? today;
  final ValueChanged<String>? onOpenTournament;
  final ValueChanged<int>? onOpenPerson;

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaCompetitionsLocalizations.of(context);
    final theme = Theme.of(context);
    final lang = languageOf(context);
    return ListView(
      padding: const EdgeInsets.all(NysanaSpacing.md),
      children: [
        Text(
          l10n.recordsIntro,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        if (records.records.isEmpty) ...[
          const SizedBox(height: NysanaSpacing.md),
          Text(l10n.recordsEmpty, key: const ValueKey('records-empty')),
        ],
        for (final c in records.categories) ...[
          const SizedBox(height: NysanaSpacing.md),
          NysanaCard(
            key: ValueKey('records-${c.key}'),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  '${c.name.resolve(lang)} · ${l10n.recordsMax(c.max)}',
                  style: theme.textTheme.titleMedium?.copyWith(
                    color: theme.colorScheme.primary,
                  ),
                ),
                for (final sex in RecordSex.values)
                  _RecordTile(
                    category: c,
                    sex: sex,
                    record: records.recordOf(c.key, sex),
                    today: today,
                    onOpenTournament: onOpenTournament,
                    onOpenPerson: onOpenPerson,
                  ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _RecordTile extends StatelessWidget {
  const _RecordTile({
    required this.category,
    required this.sex,
    required this.record,
    this.today,
    this.onOpenTournament,
    this.onOpenPerson,
  });

  final RecordCategory category;
  final RecordSex sex;
  final CountryRecord? record;
  final DateTime? today;
  final ValueChanged<String>? onOpenTournament;
  final ValueChanged<int>? onOpenPerson;

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaCompetitionsLocalizations.of(context);
    final theme = Theme.of(context);
    final lang = languageOf(context);
    final r = record;
    return ListTile(
      key: ValueKey('record-${category.key}-${sex.name}'),
      contentPadding: EdgeInsets.zero,
      title: Text(recordSexText(l10n, sex)),
      subtitle: Text(
        r == null
            ? l10n.recordsNone
            : [
                for (final h in r.holders)
                  '${recordLineName(l10n, h.display, lang)} · '
                      '${h.tournamentName.resolve(lang)} · ${h.onDate.year}',
              ].join('\n'),
      ),
      trailing: r == null
          ? null
          : Text(
              l10n.recordsOutOf(r.total, category.max),
              style: theme.textTheme.titleMedium?.copyWith(
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
      onTap: r == null
          ? null
          : () => showModalBottomSheet<void>(
              context: context,
              isScrollControlled: true,
              showDragHandle: true,
              builder: (_) => RecordHistorySheet(
                title:
                    '${category.name.resolve(lang)} · '
                    '${recordSexText(l10n, sex)}',
                max: category.max,
                lines: r.history,
                today: today,
                onOpenTournament: onOpenTournament,
                onOpenPerson: onOpenPerson,
              ),
            ),
    );
  }
}

/// The history of one record, newest first.
class RecordHistorySheet extends StatelessWidget {
  const RecordHistorySheet({
    super.key,
    required this.title,
    required this.max,
    required this.lines,
    this.today,
    this.onOpenTournament,
    this.onOpenPerson,
  });

  final String title;
  final int max;
  final List<RecordLine> lines;
  final DateTime? today;
  final ValueChanged<String>? onOpenTournament;
  final ValueChanged<int>? onOpenPerson;

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaCompetitionsLocalizations.of(context);
    final theme = Theme.of(context);
    final lang = languageOf(context);
    final now = today ?? DateTime.now();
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
          Text(l10n.recordsHistory, style: theme.textTheme.titleLarge),
          Text(title, style: theme.textTheme.bodyMedium),
          const SizedBox(height: NysanaSpacing.sm),
          for (final h in lines)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: SizedBox(
                width: 56,
                child: Text(
                  l10n.recordsOutOf(h.total, max),
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              title: Text(recordLineName(l10n, h.display, lang)),
              subtitle: Text(
                [
                  h.tournamentName.resolve(lang),
                  MaterialLocalizations.of(context).formatShortDate(h.onDate),
                  if (h.kind == RecordKind.equal) l10n.recordsEqualled,
                  if (h.until == null)
                    l10n.recordsStanding(h.daysHeld(now))
                  else
                    l10n.recordsHeld(h.daysHeld(now)),
                ].join(' · '),
              ),
              onTap: switch ((h.nysanaNo, onOpenPerson, onOpenTournament)) {
                (final int no, final ValueChanged<int> open, _) => () {
                  Navigator.of(context).pop();
                  open(no);
                },
                (_, _, final ValueChanged<String> open) => () {
                  Navigator.of(context).pop();
                  open(h.tournamentSlug);
                },
                _ => null,
              },
            ),
        ],
      ),
    );
  }
}
