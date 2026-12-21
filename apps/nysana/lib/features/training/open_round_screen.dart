import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:nysana_club/nysana_club.dart';
import 'package:nysana_ui/nysana_ui.dart';

import '../../l10n/generated/nysana_app_localizations.dart';
import '../../shared/open_round.dart';

/// «Открытый тур» (`/training/open-round`, spec 2026-12-17-open-round-design):
/// the week table (men and women apart, earlier weeks by arrows) and the
/// season table; a link to the regions cup once it is visible.
class OpenRoundScreen extends ConsumerStatefulWidget {
  const OpenRoundScreen({super.key});

  @override
  ConsumerState<OpenRoundScreen> createState() => _OpenRoundScreenState();
}

class _OpenRoundScreenState extends ConsumerState<OpenRoundScreen> {
  /// The Monday shown; `null` — this week.
  DateTime? _week;
  OpenRoundSex? _sex;

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaAppLocalizations.of(context);
    final cup = ref.watch(regionCupProvider(null)).value;
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: Text(l10n.openRoundTitle),
          actions: [
            if (cup?.visible ?? false)
              IconButton(
                key: const ValueKey('open-round-cup'),
                tooltip: l10n.regionCupTitle,
                icon: const Icon(Icons.emoji_events_outlined),
                onPressed: () => context.push('/training/open-round/cup'),
              ),
          ],
          bottom: TabBar(
            tabs: [
              Tab(text: l10n.openRoundWeek),
              Tab(text: l10n.openRoundSeason),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            _WeekTab(
              week: _week,
              sex: _sex,
              onWeek: (w) => setState(() => _week = w),
              onSex: (s) => setState(() => _sex = s),
            ),
            _SeasonTab(sex: _sex, onSex: (s) => setState(() => _sex = s)),
          ],
        ),
      ),
    );
  }
}

String _day(BuildContext context, DateTime d) =>
    DateFormat.MMMd(Localizations.localeOf(context).toString()).format(d);

String _fullDay(BuildContext context, DateTime d) =>
    DateFormat.yMMMd(Localizations.localeOf(context).toString()).format(d);

class _SexSwitch extends StatelessWidget {
  const _SexSwitch({required this.sex, required this.onSex});

  final OpenRoundSex sex;
  final ValueChanged<OpenRoundSex> onSex;

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaAppLocalizations.of(context);
    return SegmentedButton<OpenRoundSex>(
      key: const ValueKey('open-round-sex'),
      segments: [
        ButtonSegment(value: OpenRoundSex.men, label: Text(l10n.openRoundMen)),
        ButtonSegment(
          value: OpenRoundSex.women,
          label: Text(l10n.openRoundWomen),
        ),
      ],
      selected: {sex},
      onSelectionChanged: (s) => onSex(s.first),
    );
  }
}

class _Rows extends StatelessWidget {
  const _Rows({required this.rows, required this.season});

  final List<OpenRoundRow> rows;
  final bool season;

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaAppLocalizations.of(context);
    final theme = Theme.of(context);
    if (rows.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: NysanaSpacing.xl),
        child: Text(
          l10n.openRoundEmpty,
          key: const ValueKey('open-round-empty'),
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyMedium,
        ),
      );
    }
    return Column(
      children: [
        for (final (i, r) in rows.indexed)
          ListTile(
            key: ValueKey('open-round-row-$i'),
            contentPadding: EdgeInsets.zero,
            selected: r.me,
            leading: SizedBox(
              width: 32,
              child: Text('${r.place}', style: theme.textTheme.titleLarge),
            ),
            title: Text(r.name ?? l10n.openRoundHiddenName),
            subtitle: Text(
              [
                ?r.club,
                if (r.region case final region?) l10n.regionName(region),
                if (season && r.weeks != null) l10n.openRoundWeeks(r.weeks!),
              ].join(' · '),
            ),
            trailing: Text('${r.score}', style: theme.textTheme.titleMedium),
          ),
      ],
    );
  }
}

class _WeekTab extends ConsumerWidget {
  const _WeekTab({
    required this.week,
    required this.sex,
    required this.onWeek,
    required this.onSex,
  });

  final DateTime? week;
  final OpenRoundSex? sex;
  final ValueChanged<DateTime?> onWeek;
  final ValueChanged<OpenRoundSex> onSex;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = NysanaAppLocalizations.of(context);
    final theme = Theme.of(context);
    final table = ref.watch(openRoundWeekProvider(week));
    return switch (table) {
      AsyncData(:final value) => RefreshIndicator(
        onRefresh: () => ref.refresh(openRoundWeekProvider(week).future),
        child: ListView(
          padding: const EdgeInsets.all(NysanaSpacing.lg),
          children: [
            Row(
              children: [
                IconButton(
                  key: const ValueKey('open-round-prev'),
                  tooltip: l10n.openRoundPrevWeek,
                  icon: const Icon(Icons.chevron_left),
                  onPressed: () =>
                      onWeek(value.week.subtract(const Duration(days: 7))),
                ),
                Expanded(
                  child: Text(
                    l10n.openRoundWeekOf(
                      _day(context, value.week),
                      _day(context, value.week.add(const Duration(days: 6))),
                    ),
                    key: const ValueKey('open-round-dates'),
                    textAlign: TextAlign.center,
                    style: theme.textTheme.titleMedium,
                  ),
                ),
                IconButton(
                  key: const ValueKey('open-round-next'),
                  tooltip: l10n.openRoundNextWeek,
                  icon: const Icon(Icons.chevron_right),
                  onPressed: value.isCurrent
                      ? null
                      : () {
                          final next = value.week.add(const Duration(days: 7));
                          onWeek(next == value.currentWeek ? null : next);
                        },
                ),
              ],
            ),
            Text(
              l10n.openRoundFormat,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium,
            ),
            const SizedBox(height: NysanaSpacing.md),
            if (value.mine case final m?) ...[
              if (m.counted)
                NysanaHeroCard(
                  key: const ValueKey('open-round-mine'),
                  child: Text(
                    openRoundMineText(l10n, m)!,
                    style: theme.textTheme.titleLarge?.copyWith(
                      color: NysanaBrand.heroInk,
                    ),
                  ),
                )
              else
                NysanaCard(
                  key: const ValueKey('open-round-mine'),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        openRoundMineText(l10n, m)!,
                        style: theme.textTheme.titleMedium,
                      ),
                      if (m.reason case final r? when !m.counted) ...[
                        const SizedBox(height: NysanaSpacing.xs),
                        Text(
                          openRoundReasonText(l10n, r),
                          style: theme.textTheme.bodySmall,
                        ),
                        if (r == OpenRoundReason.noSex)
                          TextButton(
                            key: const ValueKey('open-round-profile'),
                            onPressed: () => context.go('/me'),
                            child: Text(l10n.openRoundToProfile),
                          ),
                      ],
                    ],
                  ),
                ),
              const SizedBox(height: NysanaSpacing.md),
            ],
            _SexSwitch(
              sex: sex ?? value.mySex ?? OpenRoundSex.men,
              onSex: onSex,
            ),
            const SizedBox(height: NysanaSpacing.sm),
            _Rows(
              rows: value.of(sex ?? value.mySex ?? OpenRoundSex.men),
              season: false,
            ),
            const SizedBox(height: NysanaSpacing.lg),
            Text(l10n.openRoundRules, style: theme.textTheme.bodySmall),
          ],
        ),
      ),
      AsyncError() => EmptyState(
        icon: Icons.cloud_off_outlined,
        title: l10n.openRoundError,
        actionLabel: l10n.clubRetry,
        onAction: () => ref.invalidate(openRoundWeekProvider(week)),
      ),
      _ => const Center(child: CircularProgressIndicator()),
    };
  }
}

class _SeasonTab extends ConsumerStatefulWidget {
  const _SeasonTab({required this.sex, required this.onSex});

  final OpenRoundSex? sex;
  final ValueChanged<OpenRoundSex> onSex;

  @override
  ConsumerState<_SeasonTab> createState() => _SeasonTabState();
}

class _SeasonTabState extends ConsumerState<_SeasonTab> {
  String? _season;

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaAppLocalizations.of(context);
    final theme = Theme.of(context);
    final mySex = ref.watch(openRoundWeekProvider(null)).value?.mySex;
    final sex = widget.sex ?? mySex ?? OpenRoundSex.men;
    return switch (ref.watch(openRoundSeasonProvider(_season))) {
      AsyncData(:final value) => ListView(
        padding: const EdgeInsets.all(NysanaSpacing.lg),
        children: [
          if (value.season case final s?) ...[
            if (value.seasons.length > 1)
              Wrap(
                spacing: NysanaSpacing.sm,
                runSpacing: NysanaSpacing.sm,
                children: [
                  for (final o in value.seasons)
                    ChoiceChip(
                      key: ValueKey('open-round-season-${o.id}'),
                      label: Text(o.name),
                      selected: o.id == s.id,
                      onSelected: (_) => setState(() => _season = o.id),
                    ),
                ],
              )
            else
              Text(s.name, style: theme.textTheme.titleMedium),
            const SizedBox(height: NysanaSpacing.xs),
            Text(
              l10n.openRoundSeasonInfo(
                _fullDay(context, s.startsOn),
                _fullDay(context, s.endsOn),
                s.bestWeeks,
              ),
              key: const ValueKey('open-round-season-info'),
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: NysanaSpacing.md),
            _SexSwitch(sex: sex, onSex: widget.onSex),
            const SizedBox(height: NysanaSpacing.sm),
            _Rows(rows: value.of(sex), season: true),
          ] else
            Padding(
              padding: const EdgeInsets.symmetric(vertical: NysanaSpacing.xl),
              child: Text(
                l10n.openRoundNoSeason,
                key: const ValueKey('open-round-no-season'),
                textAlign: TextAlign.center,
              ),
            ),
        ],
      ),
      AsyncError() => EmptyState(
        icon: Icons.cloud_off_outlined,
        title: l10n.openRoundError,
        actionLabel: l10n.clubRetry,
        onAction: () => ref.invalidate(openRoundSeasonProvider(_season)),
      ),
      _ => const Center(child: CircularProgressIndicator()),
    };
  }
}

/// «Кубок областей» (`/training/open-round/cup`): regions by open round
/// entries in the month; hidden until clubs from three regions exist.
class RegionCupScreen extends ConsumerStatefulWidget {
  const RegionCupScreen({super.key});

  @override
  ConsumerState<RegionCupScreen> createState() => _RegionCupScreenState();
}

class _RegionCupScreenState extends ConsumerState<RegionCupScreen> {
  DateTime? _month;

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaAppLocalizations.of(context);
    final theme = Theme.of(context);
    final locale = Localizations.localeOf(context).toString();
    return Scaffold(
      appBar: AppBar(title: Text(l10n.regionCupTitle)),
      body: switch (ref.watch(regionCupProvider(_month))) {
        AsyncData(:final value) => ListView(
          padding: const EdgeInsets.all(NysanaSpacing.lg),
          children: [
            Row(
              children: [
                IconButton(
                  key: const ValueKey('cup-prev'),
                  icon: const Icon(Icons.chevron_left),
                  onPressed: () => setState(
                    () => _month = DateTime.utc(
                      value.month.year,
                      value.month.month - 1,
                    ),
                  ),
                ),
                Expanded(
                  child: Text(
                    DateFormat.yMMMM(locale).format(value.month),
                    key: const ValueKey('cup-month'),
                    textAlign: TextAlign.center,
                    style: theme.textTheme.titleMedium,
                  ),
                ),
                IconButton(
                  key: const ValueKey('cup-next'),
                  icon: const Icon(Icons.chevron_right),
                  onPressed: _month == null
                      ? null
                      : () => setState(() {
                          final next = DateTime.utc(
                            value.month.year,
                            value.month.month + 1,
                          );
                          final now = DateTime.now().toUtc();
                          _month =
                              next.year == now.year && next.month == now.month
                              ? null
                              : next;
                        }),
                ),
              ],
            ),
            Text(l10n.regionCupHint, style: theme.textTheme.bodySmall),
            const SizedBox(height: NysanaSpacing.md),
            if (value.rows.isEmpty)
              Text(
                l10n.regionCupEmpty,
                key: const ValueKey('cup-empty'),
                textAlign: TextAlign.center,
              )
            else ...[
              Row(
                children: [
                  const SizedBox(width: 32),
                  const Expanded(child: SizedBox()),
                  SizedBox(
                    width: 56,
                    child: Text(
                      l10n.regionCupPoints,
                      style: theme.textTheme.labelSmall,
                    ),
                  ),
                  SizedBox(
                    width: 56,
                    child: Text(
                      l10n.regionCupTop5,
                      style: theme.textTheme.labelSmall,
                    ),
                  ),
                ],
              ),
              for (final r in value.rows)
                Padding(
                  key: ValueKey('cup-row-${r.region}'),
                  padding: const EdgeInsets.symmetric(
                    vertical: NysanaSpacing.sm,
                  ),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 32,
                        child: Text(
                          '${r.place}',
                          style: theme.textTheme.titleLarge,
                        ),
                      ),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(l10n.regionName(r.region)),
                            Text(
                              '${l10n.regionCupPeople}: ${r.people}',
                              style: theme.textTheme.bodySmall,
                            ),
                          ],
                        ),
                      ),
                      SizedBox(
                        width: 56,
                        child: Text(
                          '${r.points}',
                          style: theme.textTheme.titleMedium,
                        ),
                      ),
                      SizedBox(
                        width: 56,
                        child: Text(r.top5Avg?.toStringAsFixed(1) ?? '—'),
                      ),
                    ],
                  ),
                ),
            ],
          ],
        ),
        AsyncError() => EmptyState(
          icon: Icons.cloud_off_outlined,
          title: l10n.openRoundError,
          actionLabel: l10n.clubRetry,
          onAction: () => ref.invalidate(regionCupProvider(_month)),
        ),
        _ => const Center(child: CircularProgressIndicator()),
      },
    );
  }
}
