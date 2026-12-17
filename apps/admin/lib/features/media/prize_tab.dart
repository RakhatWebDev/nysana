import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nysana_ui/nysana_ui.dart';

import '../../data/operator_repository.dart';
import '../../data/prize_repository.dart';
import '../../l10n/generated/admin_localizations.dart';
import '../../shared/texts.dart';

/// The drum of one tournament, or of one of its programmes.
final prizePoolProvider = FutureProvider.autoDispose
    .family<OpResult<PrizePool>, (String, String?)>(
      (ref, key) => ref
          .watch(prizeRepositoryProvider)
          .pool(key.$1, competitionId: key.$2),
      name: 'prizePoolProvider',
    );

/// The draws of a tournament, names in a language.
final prizeDrawsProvider = FutureProvider.autoDispose
    .family<OpResult<List<PrizeDraw>>, (String, String)>(
      (ref, key) => ref
          .watch(prizeRepositoryProvider)
          .draws(key.$1, languageCode: key.$2),
      name: 'prizeDrawsProvider',
    );

/// «Розыгрыш» of one tournament (media helper, step 3): the drum, «Разыграть»,
/// the winner on a big screen for the projector, and what was drawn.
class PrizeTab extends ConsumerStatefulWidget {
  const PrizeTab({
    super.key,
    required this.tournamentId,
    required this.programs,
  });

  final String tournamentId;

  /// Programme id → its name, in the tournament's order.
  final Map<String, String> programs;

  @override
  ConsumerState<PrizeTab> createState() => _PrizeTabState();
}

class _PrizeTabState extends ConsumerState<PrizeTab> {
  final _prize = TextEditingController();

  /// The programme the draw is limited to; null — the whole tournament.
  String? _program;
  bool _busy = false;
  OpError? _error;

  @override
  void initState() {
    super.initState();
    _prize.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _prize.dispose();
    super.dispose();
  }

  String get _lang => Localizations.localeOf(context).languageCode;

  void _reload() {
    ref
      ..invalidate(prizePoolProvider)
      ..invalidate(prizeDrawsProvider);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AdminLocalizations.of(context);
    final program = widget.programs.containsKey(_program) ? _program : null;
    final pool = ref.watch(prizePoolProvider((widget.tournamentId, program)));
    final draws = ref.watch(prizeDrawsProvider((widget.tournamentId, _lang)));
    final eligible = switch (pool) {
      AsyncData(value: OpOk(:final value)) => value.eligible,
      _ => 0,
    };
    final canDraw = !_busy && eligible > 0 && _prize.text.trim().isNotEmpty;

    return ListView(
      children: [
        Text(l10n.prizeIntro),
        const SizedBox(height: NysanaSpacing.md),
        if (widget.programs.length > 1)
          DropdownButton<String?>(
            key: const Key('prize-program'),
            value: program,
            items: [
              DropdownMenuItem(child: Text(l10n.prizeWholeTournament)),
              for (final MapEntry(:key, :value) in widget.programs.entries)
                DropdownMenuItem(value: key, child: Text(value)),
            ],
            onChanged: (v) => setState(() => _program = v),
          ),
        switch (pool) {
          AsyncData(value: OpOk(:final value)) => Text(
            l10n.prizePool(value.eligible, value.participants, value.owned),
            key: const Key('prize-pool'),
            style: Theme.of(context).textTheme.titleMedium,
          ),
          AsyncData(value: OpFailed(:final error)) => ErrorBanner(
            message: l10n.opError(error),
            onRetry: _reload,
          ),
          AsyncError() => ErrorBanner(onRetry: _reload),
          _ => const LinearProgressIndicator(),
        },
        const SizedBox(height: NysanaSpacing.sm),
        Row(
          children: [
            Expanded(
              child: TextField(
                key: const Key('prize-name'),
                controller: _prize,
                maxLength: 100,
                decoration: InputDecoration(labelText: l10n.prizeName),
                onSubmitted: (_) => canDraw ? _draw(program) : null,
              ),
            ),
            const SizedBox(width: NysanaSpacing.sm),
            FilledButton.icon(
              key: const Key('prize-draw'),
              onPressed: canDraw ? () => _draw(program) : null,
              icon: const Icon(Icons.casino_outlined),
              label: Text(l10n.prizeDraw),
            ),
          ],
        ),
        if (_error case final error?)
          Padding(
            padding: const EdgeInsets.only(top: NysanaSpacing.sm),
            child: ErrorBanner(message: l10n.opError(error), onRetry: _reload),
          ),
        const SizedBox(height: NysanaSpacing.lg),
        Text(l10n.prizeHistory, style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: NysanaSpacing.xs),
        switch (draws) {
          AsyncData(value: OpOk(:final value)) when value.isEmpty => Text(
            l10n.prizeNone,
          ),
          AsyncData(value: OpOk(:final value)) => Column(
            children: [for (final d in value) _drawTile(context, d)],
          ),
          AsyncData(value: OpFailed(:final error)) => ErrorBanner(
            message: l10n.opError(error),
            onRetry: _reload,
          ),
          AsyncError() => ErrorBanner(onRetry: _reload),
          _ => const LinearProgressIndicator(),
        },
      ],
    );
  }

  Widget _drawTile(BuildContext context, PrizeDraw d) {
    final l10n = AdminLocalizations.of(context);
    final time = TimeOfDay.fromDateTime(d.drawnAt).format(context);
    final program = widget.programs[d.entryCompetitionId];
    final strike = d.handed
        ? null
        : const TextStyle(decoration: TextDecoration.lineThrough);
    return ListTile(
      key: ValueKey('prize-${d.id}'),
      leading: Text(time),
      title: Text('${d.prize} · ${d.name}', style: strike),
      subtitle: Text(
        [
          d.nysanaNo,
          if (d.regionIn(_lang).isNotEmpty) d.regionIn(_lang),
          ?program,
          if (!d.handed) l10n.prizeNotHanded,
        ].join(' · '),
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            key: Key('prize-show-${d.id}'),
            tooltip: l10n.prizeShow,
            icon: const Icon(Icons.tv),
            onPressed: () => _showWinner(context, d),
          ),
          if (d.handed)
            IconButton(
              key: Key('prize-not-handed-${d.id}'),
              tooltip: l10n.prizeNotHanded,
              icon: const Icon(Icons.person_off_outlined),
              onPressed: _busy ? null : () => _notHanded(context, d),
            ),
        ],
      ),
    );
  }

  Future<void> _draw(String? program) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final result = await ref
        .read(prizeRepositoryProvider)
        .draw(
          widget.tournamentId,
          _prize.text.trim(),
          competitionId: program,
          languageCode: _lang,
        );
    if (!mounted) return;
    setState(() => _busy = false);
    _reload();
    switch (result) {
      case OpOk(:final value):
        _prize.clear();
        await _showWinner(context, value);
      case OpFailed(:final error):
        setState(() => _error = error);
    }
  }

  Future<void> _notHanded(BuildContext context, PrizeDraw d) async {
    final l10n = AdminLocalizations.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        content: Text(l10n.prizeNotHandedConfirm),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(l10n.prizeCancel),
          ),
          FilledButton(
            key: const Key('prize-not-handed-confirm'),
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(l10n.prizeNotHanded),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final result = await ref.read(prizeRepositoryProvider).notHanded(d.id);
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (result case OpFailed(:final error)) _error = error;
    });
    _reload();
  }

  /// The big screen for the projector: the prize, the name, the region.
  Future<void> _showWinner(BuildContext context, PrizeDraw d) {
    final l10n = AdminLocalizations.of(context);
    final region = d.regionIn(_lang);
    return showDialog<void>(
      context: context,
      useSafeArea: false,
      builder: (context) {
        final theme = Theme.of(context);
        final scheme = theme.colorScheme;
        return Dialog.fullscreen(
          key: const Key('prize-screen'),
          backgroundColor: scheme.primaryContainer,
          child: Stack(
            children: [
              Center(
                child: Padding(
                  padding: const EdgeInsets.all(NysanaSpacing.xl),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          d.prize,
                          textAlign: TextAlign.center,
                          style: theme.textTheme.displaySmall?.copyWith(
                            color: scheme.onPrimaryContainer,
                          ),
                        ),
                        const SizedBox(height: NysanaSpacing.lg),
                        Text(
                          l10n.prizeWinner,
                          style: theme.textTheme.titleLarge?.copyWith(
                            color: scheme.onPrimaryContainer,
                          ),
                        ),
                        Text(
                          d.name,
                          key: const Key('prize-screen-name'),
                          textAlign: TextAlign.center,
                          style: theme.textTheme.displayLarge?.copyWith(
                            color: scheme.onPrimaryContainer,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        if (region.isNotEmpty)
                          Text(
                            region,
                            style: theme.textTheme.headlineMedium?.copyWith(
                              color: scheme.onPrimaryContainer,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
              Positioned(
                top: NysanaSpacing.md,
                right: NysanaSpacing.md,
                child: IconButton(
                  key: const Key('prize-screen-close'),
                  tooltip: l10n.prizeClose,
                  icon: Icon(Icons.close, color: scheme.onPrimaryContainer),
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
