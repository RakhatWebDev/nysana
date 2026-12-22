import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:nysana_ui/nysana_ui.dart';

import '../../data/operator_repository.dart';
import '../../data/pilot_repository.dart';
import '../../l10n/generated/admin_localizations.dart';
import '../../shared/texts.dart';
import 'open_round_admin.dart';

/// The four views of «Пилот».
enum PilotTab {
  open,
  resolved,
  errors,
  weekly,
  openRound,
  seasons;

  static PilotTab fromQuery(String? value) => PilotTab.values.firstWhere(
    (t) => t.name == value,
    orElse: () => PilotTab.open,
  );
}

/// «Пилот»: what the pilot's archers report, what crashes and how many use
/// the app each week. Looked through once a day; nothing alerts.
class PilotScreen extends ConsumerWidget {
  const PilotScreen({super.key, required this.tab});

  final PilotTab tab;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AdminLocalizations.of(context);
    final open = ref.watch(pilotOpenCountProvider).value;
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 960),
        child: ListView(
          padding: const EdgeInsets.all(NysanaSpacing.lg),
          children: [
            Text(
              l10n.pilotTitle,
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            const SizedBox(height: NysanaSpacing.sm),
            Text(l10n.pilotIntro),
            const SizedBox(height: NysanaSpacing.md),
            Wrap(
              spacing: NysanaSpacing.sm,
              children: [
                for (final t in PilotTab.values)
                  ChoiceChip(
                    label: Text(switch (t) {
                      PilotTab.open =>
                        open == null || open == 0
                            ? l10n.pilotTabOpen
                            : '${l10n.pilotTabOpen} · $open',
                      PilotTab.resolved => l10n.pilotTabResolved,
                      PilotTab.errors => l10n.pilotTabErrors,
                      PilotTab.weekly => l10n.pilotTabWeekly,
                      PilotTab.openRound => l10n.pilotTabOpenRound,
                      PilotTab.seasons => l10n.pilotTabSeasons,
                    }),
                    selected: t == tab,
                    onSelected: (_) => context.go('/pilot?tab=${t.name}'),
                  ),
              ],
            ),
            const SizedBox(height: NysanaSpacing.lg),
            switch (tab) {
              PilotTab.open => const _Reports(resolved: false),
              PilotTab.resolved => const _Reports(resolved: true),
              PilotTab.errors => const _Errors(),
              PilotTab.weekly => const Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [_Retention(), _Weekly()],
              ),
              PilotTab.openRound => const OpenRoundAttemptsView(),
              PilotTab.seasons => const OpenRoundSeasonsView(),
            },
          ],
        ),
      ),
    );
  }
}

/// A failed read, a spinner or [data].
Widget _load<T>(
  AsyncValue<OpResult<T>> value,
  AdminLocalizations l10n,
  VoidCallback retry,
  Widget Function(T value) data,
) => switch (value) {
  AsyncData(value: OpOk(:final value)) => data(value),
  AsyncData(value: OpFailed(:final error)) => ErrorBanner(
    message: l10n.opError(error),
    onRetry: retry,
  ),
  AsyncError() => ErrorBanner(onRetry: retry),
  _ => const Padding(
    padding: EdgeInsets.all(NysanaSpacing.xl),
    child: Center(child: CircularProgressIndicator()),
  ),
};

class _Reports extends ConsumerWidget {
  const _Reports({required this.resolved});

  final bool resolved;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AdminLocalizations.of(context);
    return _load(
      ref.watch(pilotReportsProvider(resolved)),
      l10n,
      () => ref.invalidate(pilotReportsProvider(resolved)),
      (reports) => reports.isEmpty
          ? EmptyState(
              icon: Icons.mark_email_read_outlined,
              title: resolved ? l10n.pilotResolvedEmpty : l10n.pilotOpenEmpty,
            )
          : Column(children: [for (final r in reports) _ReportCard(report: r)]),
    );
  }
}

class _ReportCard extends ConsumerStatefulWidget {
  const _ReportCard({required this.report});

  final PilotReport report;

  @override
  ConsumerState<_ReportCard> createState() => _ReportCardState();
}

class _ReportCardState extends ConsumerState<_ReportCard> {
  var _busy = false;

  Future<void> _toggle() async {
    final r = widget.report;
    setState(() => _busy = true);
    final result = await ref
        .read(pilotRepositoryProvider)
        .resolve(r.id, resolved: r.resolvedAt == null);
    if (!mounted) return;
    setState(() => _busy = false);
    if (result case OpFailed(:final error)) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(AdminLocalizations.of(context).opError(error))),
      );
    }
    ref
      ..invalidate(pilotReportsProvider)
      ..invalidate(pilotOpenCountProvider);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AdminLocalizations.of(context);
    final theme = Theme.of(context);
    final r = widget.report;
    final who = [
      if (r.nysanaNo != null) r.nysanaNo!,
      r.email ?? l10n.pilotGuest,
    ].join(' · ');
    final meta = [
      r.appVersion,
      r.platform,
      if (r.device != null) r.device!,
      if (r.screen != null) l10n.pilotFromScreen(r.screen!),
    ].join(' · ');
    return Card(
      margin: const EdgeInsets.only(bottom: NysanaSpacing.md),
      child: Padding(
        padding: const EdgeInsets.all(NysanaSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${l10n.dateTime(r.createdAt)} · $who',
                    style: theme.textTheme.labelLarge,
                  ),
                ),
                if (r.personId != null)
                  TextButton(
                    onPressed: () => context.go('/people/${r.personId}'),
                    child: Text(l10n.pilotOpenPerson),
                  ),
              ],
            ),
            const SizedBox(height: NysanaSpacing.sm),
            SelectableText(r.text, style: theme.textTheme.bodyLarge),
            const SizedBox(height: NysanaSpacing.sm),
            Text(
              meta,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            if (r.hasShot) ...[
              const SizedBox(height: NysanaSpacing.sm),
              _Shot(reportId: r.id),
            ],
            const SizedBox(height: NysanaSpacing.sm),
            Align(
              alignment: Alignment.centerRight,
              child: r.resolvedAt == null
                  ? FilledButton.icon(
                      onPressed: _busy ? null : () => unawaited(_toggle()),
                      icon: const Icon(Icons.check),
                      label: Text(l10n.pilotResolve),
                    )
                  : OutlinedButton(
                      onPressed: _busy ? null : () => unawaited(_toggle()),
                      child: Text(l10n.pilotReopen),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The screenshot, read only when the operator asks for it.
class _Shot extends ConsumerStatefulWidget {
  const _Shot({required this.reportId});

  final String reportId;

  @override
  ConsumerState<_Shot> createState() => _ShotState();
}

class _ShotState extends ConsumerState<_Shot> {
  var _shown = false;

  @override
  Widget build(BuildContext context) {
    final l10n = AdminLocalizations.of(context);
    if (!_shown) {
      return OutlinedButton.icon(
        onPressed: () => setState(() => _shown = true),
        icon: const Icon(Icons.image_outlined),
        label: Text(l10n.pilotShowShot),
      );
    }
    return _load(
      ref.watch(pilotShotProvider(widget.reportId)),
      l10n,
      () => ref.invalidate(pilotShotProvider(widget.reportId)),
      (bytes) => bytes == null
          ? const SizedBox.shrink()
          : ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 480),
              child: Image.memory(
                bytes,
                fit: BoxFit.contain,
                errorBuilder: (_, _, _) =>
                    const Icon(Icons.broken_image_outlined),
              ),
            ),
    );
  }
}

class _Errors extends ConsumerWidget {
  const _Errors();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AdminLocalizations.of(context);
    final theme = Theme.of(context);
    return _load(
      ref.watch(pilotErrorsProvider),
      l10n,
      () => ref.invalidate(pilotErrorsProvider),
      (groups) => groups.isEmpty
          ? EmptyState(
              icon: Icons.verified_outlined,
              title: l10n.pilotErrorsEmpty,
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(l10n.pilotErrorsIntro),
                const SizedBox(height: NysanaSpacing.sm),
                for (final g in groups)
                  Card(
                    margin: const EdgeInsets.only(bottom: NysanaSpacing.sm),
                    child: ExpansionTile(
                      title: Text('${g.errorType} · ×${g.count}'),
                      subtitle: Text(
                        [
                          l10n.pilotErrorInstalls(g.installs),
                          l10n.pilotErrorLast(l10n.dateTime(g.lastAt)),
                          g.versions.join(', '),
                          if (g.screens.isNotEmpty) g.screens.join(', '),
                        ].join(' · '),
                      ),
                      childrenPadding: const EdgeInsets.all(NysanaSpacing.md),
                      children: [
                        SelectableText(
                          g.stack.isEmpty ? '—' : g.stack,
                          style: theme.textTheme.bodySmall?.copyWith(
                            fontFamily: 'monospace',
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

/// «Возвращаются ли»: phones by the week of their first open. Nothing
/// until there is a first phone.
class _Retention extends ConsumerWidget {
  const _Retention();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AdminLocalizations.of(context);
    final theme = Theme.of(context);
    return _load(
      ref.watch(pilotRetentionProvider),
      l10n,
      () => ref.invalidate(pilotRetentionProvider),
      (cohorts) => cohorts.isEmpty
          ? const SizedBox.shrink()
          : Card(
              margin: const EdgeInsets.only(bottom: NysanaSpacing.lg),
              child: Padding(
                padding: const EdgeInsets.all(NysanaSpacing.lg),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      l10n.pilotBackTitle,
                      style: theme.textTheme.titleMedium,
                    ),
                    const SizedBox(height: NysanaSpacing.xs),
                    Text(l10n.pilotBackIntro),
                    for (final c in cohorts) ...[
                      const SizedBox(height: NysanaSpacing.md),
                      Text(
                        l10n.pilotBackCohort(l10n.date(c.week), c.size),
                        style: theme.textTheme.labelLarge,
                      ),
                      for (final n in PilotCohort.checkpoints)
                        Text(switch (c.back[n]) {
                          final b? => l10n.pilotBackLine(
                            n,
                            b.active,
                            b.trained,
                          ),
                          null => l10n.pilotBackEarly(n),
                        }),
                    ],
                  ],
                ),
              ),
            ),
    );
  }
}

class _Weekly extends ConsumerWidget {
  const _Weekly();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AdminLocalizations.of(context);
    final theme = Theme.of(context);
    return _load(
      ref.watch(pilotWeeklyProvider),
      l10n,
      () => ref.invalidate(pilotWeeklyProvider),
      (weeks) => weeks.isEmpty
          ? EmptyState(
              icon: Icons.insights_outlined,
              title: l10n.pilotWeeklyEmpty,
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(l10n.pilotWeeklyIntro),
                const SizedBox(height: NysanaSpacing.sm),
                for (final w in weeks)
                  Card(
                    margin: const EdgeInsets.only(bottom: NysanaSpacing.sm),
                    child: Padding(
                      padding: const EdgeInsets.all(NysanaSpacing.lg),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            l10n.pilotWeekOf(l10n.date(w.week)),
                            style: theme.textTheme.titleMedium,
                          ),
                          const SizedBox(height: NysanaSpacing.xs),
                          Text(l10n.pilotWeekActive(w.active, w.trained)),
                          if (w.events.isNotEmpty)
                            Text(
                              w.events.entries
                                  .map((e) => '${e.key}: ${e.value}')
                                  .join(' · '),
                              style: theme.textTheme.bodySmall,
                            ),
                          if (w.screens.isNotEmpty) ...[
                            const SizedBox(height: NysanaSpacing.sm),
                            Text(
                              l10n.pilotTopScreens,
                              style: theme.textTheme.labelLarge,
                            ),
                            for (final s in w.screens)
                              Text(
                                '${s.name} — ${l10n.pilotScreenLine(s.installs, s.views)}',
                                style: theme.textTheme.bodySmall,
                              ),
                          ],
                        ],
                      ),
                    ),
                  ),
              ],
            ),
    );
  }
}
