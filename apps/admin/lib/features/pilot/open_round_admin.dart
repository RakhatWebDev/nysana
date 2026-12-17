import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nysana_ui/nysana_ui.dart';

import '../../data/open_round_repository.dart';
import '../../l10n/generated/admin_localizations.dart';
import '../../shared/texts.dart';

String _code(Object e) => e is OpenRoundAdminError ? e.code : 'network';

/// «Открытый тур» in «Пилот»: the week's attempts, counted or why not, and
/// «Снять» / «Вернуть» on a complaint.
class OpenRoundAttemptsView extends ConsumerStatefulWidget {
  const OpenRoundAttemptsView({super.key});

  @override
  ConsumerState<OpenRoundAttemptsView> createState() =>
      _OpenRoundAttemptsViewState();
}

class _OpenRoundAttemptsViewState extends ConsumerState<OpenRoundAttemptsView> {
  DateTime? _week;

  Future<void> _toggle(OpenRoundAttempt a) async {
    final l10n = AdminLocalizations.of(context);
    String? reason;
    if (!a.excluded) {
      final text = TextEditingController();
      reason = await showDialog<String>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(l10n.orExcludeTitle),
          content: TextField(
            key: const ValueKey('or-exclude-reason'),
            controller: text,
            maxLength: 500,
            decoration: InputDecoration(labelText: l10n.orExcludeReason),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(l10n.cancel),
            ),
            FilledButton(
              key: const ValueKey('or-exclude-confirm'),
              onPressed: () => Navigator.pop(context, text.text.trim()),
              child: Text(l10n.orExclude),
            ),
          ],
        ),
      );
      // Not disposed here: the dialog still animates out with it.
      if (reason == null || reason.isEmpty) return;
    }
    try {
      await ref
          .read(openRoundAdminRepositoryProvider)
          .exclude(a.compId, a.userId, excluded: !a.excluded, reason: reason);
      ref.invalidate(openRoundAttemptsProvider(_week));
    } on Object catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(l10n.orError(_code(e)))));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AdminLocalizations.of(context);
    final theme = Theme.of(context);
    return switch (ref.watch(openRoundAttemptsProvider(_week))) {
      AsyncData(value: (final week, final rows)) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(l10n.orIntro),
          const SizedBox(height: NysanaSpacing.sm),
          Row(
            children: [
              IconButton(
                key: const ValueKey('or-prev'),
                tooltip: l10n.orPrev,
                icon: const Icon(Icons.chevron_left),
                onPressed: () => setState(
                  () => _week = week.subtract(const Duration(days: 7)),
                ),
              ),
              Text(
                l10n.orWeekOf(
                  l10n.date(week),
                  l10n.date(week.add(const Duration(days: 6))),
                ),
                key: const ValueKey('or-week'),
                style: theme.textTheme.titleMedium,
              ),
              IconButton(
                key: const ValueKey('or-next'),
                tooltip: l10n.orNext,
                icon: const Icon(Icons.chevron_right),
                onPressed: _week == null
                    ? null
                    : () => setState(
                        () => _week = week.add(const Duration(days: 7)),
                      ),
              ),
            ],
          ),
          if (rows.isEmpty)
            EmptyState(icon: Icons.flag_outlined, title: l10n.orEmpty)
          else
            for (final a in rows)
              Card(
                key: ValueKey('or-row-${a.compId}-${a.userId}'),
                margin: const EdgeInsets.only(bottom: NysanaSpacing.sm),
                child: ListTile(
                  title: Text([?a.name, ?a.nysanaNo, ?a.club].join(' · ')),
                  subtitle: Text(
                    [
                      l10n.orHits(a.hits),
                      l10n.orSex(a.sex ?? 'x'),
                      a.counted
                          ? l10n.orCounted
                          : l10n.orReason(a.reason ?? ''),
                      ?a.exclusionReason,
                    ].join(' · '),
                  ),
                  trailing: a.attempt == 1
                      ? TextButton(
                          key: ValueKey('or-toggle-${a.compId}-${a.userId}'),
                          onPressed: () => _toggle(a),
                          child: Text(
                            a.excluded ? l10n.orRestore : l10n.orExclude,
                          ),
                        )
                      : null,
                ),
              ),
        ],
      ),
      AsyncError(:final error) => EmptyState(
        icon: Icons.cloud_off_outlined,
        title: l10n.orError(_code(error)),
      ),
      _ => const Center(child: CircularProgressIndicator()),
    };
  }
}

/// «Сезоны тура»: dates by the federation calendar and best weeks counted.
class OpenRoundSeasonsView extends ConsumerWidget {
  const OpenRoundSeasonsView({super.key});

  Future<void> _edit(
    BuildContext context,
    WidgetRef ref, [
    OpenRoundSeasonRow? s,
  ]) async {
    final l10n = AdminLocalizations.of(context);
    final name = TextEditingController(text: s?.name ?? '');
    final starts = TextEditingController(
      text: s == null ? '' : openRoundYmd(s.startsOn),
    );
    final ends = TextEditingController(
      text: s == null ? '' : openRoundYmd(s.endsOn),
    );
    final best = TextEditingController(text: '${s?.bestWeeks ?? 10}');
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(s == null ? l10n.seasonAdd : s.name),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              key: const ValueKey('season-name'),
              controller: name,
              decoration: InputDecoration(labelText: l10n.seasonName),
            ),
            TextField(
              key: const ValueKey('season-starts'),
              controller: starts,
              decoration: InputDecoration(labelText: l10n.seasonStarts),
            ),
            TextField(
              key: const ValueKey('season-ends'),
              controller: ends,
              decoration: InputDecoration(labelText: l10n.seasonEnds),
            ),
            TextField(
              key: const ValueKey('season-best'),
              controller: best,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(labelText: l10n.seasonBest),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            key: const ValueKey('season-save'),
            onPressed: () => Navigator.pop(context, true),
            child: Text(l10n.seasonSave),
          ),
        ],
      ),
    );
    final values = (
      name: name.text.trim(),
      starts: DateTime.tryParse('${starts.text.trim()}T00:00:00Z'),
      ends: DateTime.tryParse('${ends.text.trim()}T00:00:00Z'),
      best: int.tryParse(best.text.trim()),
    );
    // The controllers are not disposed here: the dialog still animates out
    // with them; they go with it.
    if (ok != true) return;
    try {
      if (values.starts == null || values.ends == null || values.best == null) {
        throw const OpenRoundAdminError('season_invalid');
      }
      await ref
          .read(openRoundAdminRepositoryProvider)
          .saveSeason(
            id: s?.id,
            name: values.name,
            startsOn: values.starts!,
            endsOn: values.ends!,
            bestWeeks: values.best!,
          );
      ref.invalidate(openRoundSeasonsProvider);
    } on Object catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(l10n.seasonError(_code(e)))));
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AdminLocalizations.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(l10n.seasonsIntro),
        const SizedBox(height: NysanaSpacing.sm),
        Align(
          alignment: Alignment.centerLeft,
          child: FilledButton.icon(
            key: const ValueKey('season-add'),
            onPressed: () => _edit(context, ref),
            icon: const Icon(Icons.add),
            label: Text(l10n.seasonAdd),
          ),
        ),
        const SizedBox(height: NysanaSpacing.sm),
        switch (ref.watch(openRoundSeasonsProvider)) {
          AsyncData(:final value) when value.isEmpty => EmptyState(
            icon: Icons.date_range_outlined,
            title: l10n.seasonsEmpty,
          ),
          AsyncData(:final value) => Column(
            children: [
              for (final s in value)
                Card(
                  key: ValueKey('season-${s.id}'),
                  child: ListTile(
                    title: Text(s.name),
                    subtitle: Text(
                      l10n.seasonLine(
                        l10n.date(s.startsOn),
                        l10n.date(s.endsOn),
                        s.bestWeeks,
                      ),
                    ),
                    onTap: () => _edit(context, ref, s),
                    trailing: IconButton(
                      key: ValueKey('season-delete-${s.id}'),
                      tooltip: l10n.seasonDelete,
                      icon: const Icon(Icons.delete_outline),
                      onPressed: () async {
                        await ref
                            .read(openRoundAdminRepositoryProvider)
                            .deleteSeason(s.id);
                        ref.invalidate(openRoundSeasonsProvider);
                      },
                    ),
                  ),
                ),
            ],
          ),
          AsyncError(:final error) => EmptyState(
            icon: Icons.cloud_off_outlined,
            title: l10n.orError(_code(error)),
          ),
          _ => const Center(child: CircularProgressIndicator()),
        },
      ],
    );
  }
}
