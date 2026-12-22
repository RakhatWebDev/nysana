import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:nysana_sync/nysana_sync.dart';
import 'package:nysana_ui/nysana_ui.dart';

import '../../../l10n/generated/nysana_app_localizations.dart';
import '../score_pads.dart';
import '../training_providers.dart';
import '../training_text.dart';
import 'club_text.dart';
import 'comp_setup_screen.dart';

/// A club competition on the leader's phone (`/training/comp/:id`, T33):
/// qualification «Подход N из M» with a row per archer, the table with the
/// cut line, the shoot-off at the cut, the bracket and its matches, the
/// final places and «Завершить». Everything works offline.
class CompScreen extends ConsumerStatefulWidget {
  const CompScreen({required this.compId, super.key});

  final String compId;

  @override
  ConsumerState<CompScreen> createState() => _CompScreenState();
}

class _CompScreenState extends ConsumerState<CompScreen> {
  int _end = 1;

  Future<bool> _write(Future<void> Function(TrainingDiary d) action) async {
    final diary = ref.read(trainingDiaryProvider).value;
    if (diary == null) return false;
    try {
      await action(diary);
      return true;
    } on CompError catch (e) {
      if (e.kind == CompErrorKind.shootoffNeeded) return true;
      _say(switch (e.kind) {
        CompErrorKind.bracketStarted => (l10n) => l10n.compBracketStarted,
        CompErrorKind.qualOpen => (l10n) => l10n.compQualOpen,
        _ => (l10n) => l10n.compMatchesOpen,
      });
      return false;
    } catch (_) {
      _say((l10n) => l10n.compError);
      return false;
    }
  }

  void _say(String Function(NysanaAppLocalizations) text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(text(NysanaAppLocalizations.of(context)))),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaAppLocalizations.of(context);
    final theme = Theme.of(context);
    final async = ref.watch(trainingCompProvider(widget.compId));
    final v = async.value;
    if (v == null) {
      return Scaffold(
        appBar: AppBar(title: Text(l10n.compTitle)),
        body: async.isLoading
            ? const Center(child: CircularProgressIndicator())
            : EmptyState(
                icon: Icons.search_off,
                title: l10n.trainingNotFound,
                actionLabel: l10n.shellTabTraining,
                onAction: () => context.go('/training'),
              ),
      );
    }
    final cutN = v.finalSize < v.entries.length
        ? v.finalSize
        : v.entries.length;
    final finished = v.status == CompStatus.finished;
    // После перестрелки победитель — над чертой (тестовый вечер).
    final table = switch (v.cut) {
      final cut? when v.qualDone => tableAfterCut(v.table, cut),
      _ => v.table,
    };
    final bracketStarted = v.bracket?.any((m) => m.started) ?? false;
    final canEditQual = !finished && !bracketStarted;
    return Scaffold(
      appBar: AppBar(title: Text(l10n.compTitle)),
      body: ListView(
        padding: const EdgeInsets.all(NysanaSpacing.lg),
        children: [
          Text(
            [
              disciplineName(l10n, v.targetKey) ?? v.targetLabel ?? '',
              if (v.distanceM case final d?) distanceText(l10n, d),
              if (v.isLadder) l10n.compLadder else bracketName(v.bracketSize),
              _statusText(l10n, v.status),
            ].where((s) => s.isNotEmpty).join(' · '),
            key: const ValueKey('comp-header'),
            style: theme.textTheme.bodyMedium,
          ),
          if (v.rejected != null)
            _Note(key: const ValueKey('comp-rejected'), text: l10n.compRejected)
          else if (v.unsent)
            _Note(key: const ValueKey('comp-unsent'), text: l10n.compUnsent),
          if (canEditQual) ...[
            const SizedBox(height: NysanaSpacing.lg),
            _EndPicker(
              ends: v.ends,
              selected: _end,
              onPick: (e) => setState(() => _end = e),
            ),
            for (final e in v.entries)
              ListTile(
                key: ValueKey('comp-entry-${e.id}'),
                contentPadding: EdgeInsets.zero,
                title: Text(e.guest ? '${e.name} · ${l10n.compGuest}' : e.name),
                subtitle: Text(
                  [
                    for (var i = 1; i <= v.ends; i++)
                      e.ends[i] == null ? '·' : '${e.ends[i]!.points}',
                  ].join('  '),
                ),
                trailing: Text(
                  '${e.total}',
                  key: ValueKey('comp-total-${e.id}'),
                  style: theme.textTheme.titleLarge,
                ),
                onTap: () => _enterEnd(v, e),
              ),
          ],
          const SizedBox(height: NysanaSpacing.lg),
          Text(l10n.compTable, style: theme.textTheme.titleMedium),
          for (var i = 0; i < table.length; i++) ...[
            if (i == cutN && cutN < table.length)
              Padding(
                key: const ValueKey('comp-cut-line'),
                padding: const EdgeInsets.symmetric(vertical: NysanaSpacing.xs),
                child: Row(
                  children: [
                    const Expanded(child: Divider()),
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: NysanaSpacing.sm,
                      ),
                      child: Text(
                        v.isLadder
                            ? l10n.compLadderCutLine(cutN)
                            : l10n.compCutLine(cutN),
                        style: theme.textTheme.labelSmall,
                      ),
                    ),
                    const Expanded(child: Divider()),
                  ],
                ),
              ),
            _TableRow(view: v, s: table[i]),
          ],
          if (v.shootoff case final so? when !finished && v.qualDone) ...[
            const SizedBox(height: NysanaSpacing.md),
            NysanaButton(
              key: const ValueKey('comp-shootoff'),
              label: l10n.compShootoffTitle(
                l10n.compShootoffPeople(so.group.length),
                l10n.compShootoffPlaces(so.places),
              ),
              icon: Icons.adjust,
              onPressed: () => _shootoff(v, so),
            ),
          ],
          if (v.shootoffRounds.isNotEmpty && canEditQual)
            TextButton(
              key: const ValueKey('comp-shootoff-undo'),
              onPressed: () =>
                  _write((d) => d.undoShootoffRound(widget.compId)),
              child: Text(l10n.compShootoffUndo),
            ),
          if (v.bracket == null &&
              v.shootoff == null &&
              !finished &&
              v.qualDone) ...[
            const SizedBox(height: NysanaSpacing.md),
            NysanaButton(
              key: const ValueKey('comp-build'),
              label: v.isLadder ? l10n.compBuildLadder : l10n.compBuildBracket,
              icon: v.isLadder
                  ? Icons.stairs_outlined
                  : Icons.account_tree_outlined,
              onPressed: () => _write((d) => d.buildCompBracket(widget.compId)),
            ),
          ],
          if (v.bracket case final bracket? when v.isLadder) ...[
            const SizedBox(height: NysanaSpacing.lg),
            Text(l10n.compLadder, style: theme.textTheme.titleMedium),
            Text(
              l10n.compLadderHint,
              key: const ValueKey('comp-ladder-hint'),
              style: theme.textTheme.bodySmall,
            ),
            // Сверху финал (посев 1), снизу первая ступень.
            for (final m in bracket.reversed)
              _MatchTile(
                view: v,
                match: m,
                onTap: m.ready && !finished ? () => _match(v, m) : null,
              ),
          ] else if (v.bracket case final bracket?) ...[
            const SizedBox(height: NysanaSpacing.lg),
            Text(l10n.compBracket, style: theme.textTheme.titleMedium),
            for (var r = 0; r < v.bracketSize.rounds; r++) ...[
              for (final m in bracket.where((m) => m.round == r))
                _MatchTile(
                  view: v,
                  match: m,
                  onTap: m.ready && !finished ? () => _match(v, m) : null,
                ),
            ],
          ],
          if (v.places case final places?) ...[
            const SizedBox(height: NysanaSpacing.lg),
            Text(l10n.compPlaces, style: theme.textTheme.titleMedium),
            for (final p in places)
              ListTile(
                key: ValueKey('comp-place-${p.entryId}'),
                contentPadding: EdgeInsets.zero,
                leading: Text('${p.place}', style: theme.textTheme.titleLarge),
                title: Text(v.entry(p.entryId)?.name ?? ''),
              ),
          ],
          if (v.bracket != null && !finished) ...[
            const SizedBox(height: NysanaSpacing.lg),
            NysanaButton(
              key: const ValueKey('comp-finish'),
              label: l10n.compFinish,
              icon: Icons.flag_outlined,
              onPressed: v.places == null
                  ? null
                  : () => _write((d) => d.finishComp(widget.compId)),
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _enterEnd(CompView v, CompEntryInfo e) async {
    final result = await showModalBottomSheet<({int? hits, List<int>? scores})>(
      context: context,
      isScrollControlled: true,
      builder: (context) => _PadSheet(
        title:
            '${e.name} · ${NysanaAppLocalizations.of(context).compEndOf(_end, v.ends)}',
        arrows: v.arrows,
        zones: v.scoring == Scoring.zones ? v.target?.zones : null,
        hits: e.ends[_end]?.hits,
        scores: e.ends[_end]?.scores,
        draftKey: 'comp/${e.id}/$_end',
      ),
    );
    if (result == null) return;
    await _write(
      (d) => d.setCompEnd(e.id, _end, hits: result.hits, scores: result.scores),
    );
  }

  Future<void> _shootoff(CompView v, CompError so) async {
    final round = await showModalBottomSheet<ShootoffRound>(
      context: context,
      isScrollControlled: true,
      builder: (context) => _ShootoffSheet(view: v, shootoff: so),
    );
    if (round == null) return;
    await _write((d) => d.addShootoffRound(widget.compId, round));
  }

  Future<void> _match(CompView v, BracketMatch m) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (context) => _MatchSheet(
        compId: widget.compId,
        round: m.round,
        slot: m.slot,
        write: _write,
      ),
    );
  }
}

String _statusText(NysanaAppLocalizations l10n, CompStatus s) => switch (s) {
  CompStatus.qual => l10n.compStatusQual,
  CompStatus.shootoff => l10n.compStatusShootoff,
  CompStatus.bracket => l10n.compStatusBracket,
  CompStatus.finished => l10n.compStatusFinished,
};

/// «1/4», «1/2», «Финал», «За 3-е место» for a match.
String roundName(NysanaAppLocalizations l10n, CompView v, BracketMatch m) {
  if (v.isLadder) {
    return ladderStepName(l10n, v.finalSize, v.bracket?.length ?? 0, m.round);
  }
  if (m.bronze) return l10n.compRoundBronze;
  final left = v.bracketSize.rounds - m.round;
  return switch (left) {
    1 => l10n.compRoundFinal,
    2 => '1/2',
    3 => '1/4',
    _ => '1/8',
  };
}

class _Note extends StatelessWidget {
  const _Note({super.key, required this.text});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: NysanaSpacing.sm),
    child: Text(text, style: Theme.of(context).textTheme.bodySmall),
  );
}

class _EndPicker extends StatelessWidget {
  const _EndPicker({
    required this.ends,
    required this.selected,
    required this.onPick,
  });

  final int ends;
  final int selected;
  final ValueChanged<int> onPick;

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaAppLocalizations.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          l10n.compEndOf(selected, ends),
          key: const ValueKey('comp-end-of'),
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: NysanaSpacing.sm),
        Wrap(
          spacing: NysanaSpacing.sm,
          runSpacing: NysanaSpacing.sm,
          children: [
            for (var i = 1; i <= ends; i++)
              ChoiceChip(
                key: ValueKey('comp-end-$i'),
                label: Text('$i'),
                selected: i == selected,
                onSelected: (_) => onPick(i),
              ),
          ],
        ),
      ],
    );
  }
}

class _TableRow extends StatelessWidget {
  const _TableRow({required this.view, required this.s});

  final CompView view;
  final Standing s;

  @override
  Widget build(BuildContext context) {
    final e = view.entry(s.entryId);
    final theme = Theme.of(context);
    return Padding(
      key: ValueKey('comp-row-${s.entryId}'),
      padding: const EdgeInsets.symmetric(vertical: NysanaSpacing.xs),
      child: Row(
        children: [
          SizedBox(
            width: 32,
            child: Text('${s.place}', style: theme.textTheme.bodyLarge),
          ),
          Expanded(child: Text(e?.name ?? '')),
          if (s.tiedAtCut)
            const Padding(
              padding: EdgeInsets.only(right: NysanaSpacing.sm),
              child: Icon(Icons.adjust, size: 16),
            ),
          Text('${s.total}', style: theme.textTheme.titleMedium),
        ],
      ),
    );
  }
}

String _so(BracketMatch m, String side) =>
    m.result?.shootoffWinner == side ? '*' : '';

class _MatchTile extends StatelessWidget {
  const _MatchTile({required this.view, required this.match, this.onTap});

  final CompView view;
  final BracketMatch match;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaAppLocalizations.of(context);
    final m = match;
    String side(String? id, bool open) => open
        ? l10n.compWaiting
        : id == null
        ? '—'
        : view.entry(id)?.name ?? '';
    final score = m.isBye
        ? l10n.compBye
        : m.started
        // Победитель перестрелки при равном счёте — «*», как на странице
        // итогов клуба.
        ? '${m.sumA}${_so(m, 'a')} : ${m.sumB}${_so(m, 'b')}'
        : '';
    return ListTile(
      key: ValueKey('comp-match-${m.round}-${m.slot}'),
      contentPadding: EdgeInsets.zero,
      leading: SizedBox(width: 48, child: Text(roundName(l10n, view, m))),
      title: Text('${side(m.a, m.aOpen)} — ${side(m.b, m.bOpen)}'),
      subtitle: score.isEmpty ? null : Text(score),
      trailing: m.done && !m.isBye ? const Icon(Icons.check) : null,
      onTap: onTap,
    );
  }
}

/// One end of one archer: hits or a score per arrow.
class _PadSheet extends StatelessWidget {
  const _PadSheet({
    required this.title,
    required this.arrows,
    this.zones,
    this.hits,
    this.scores,
    this.draftKey,
  });

  final String title;
  final int arrows;
  final List<int>? zones;
  final int? hits;
  final List<int>? scores;

  /// Keeps the arrows of an unfinished end; not used when correcting one.
  final String? draftKey;

  @override
  Widget build(BuildContext context) {
    final z = zones;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(NysanaSpacing.lg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(title, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: NysanaSpacing.md),
            if (z != null)
              ZonesPad(
                key: const ValueKey('comp-pad'),
                arrows: arrows,
                zones: z,
                initial: scores,
                draftKey: scores == null ? draftKey : null,
                onDone: (s) =>
                    Navigator.of(context).pop((hits: null, scores: s)),
              )
            else
              HitsPad(
                key: const ValueKey('comp-pad'),
                arrows: arrows,
                selected: hits,
                onPick: (h) =>
                    Navigator.of(context).pop((hits: h, scores: null)),
              ),
          ],
        ),
      ),
    );
  }
}

/// «Перестрелка: 4 человека на 3 места»: one arrow each, then who of equal
/// arrows was closer to the centre.
class _ShootoffSheet extends StatefulWidget {
  const _ShootoffSheet({required this.view, required this.shootoff});

  final CompView view;
  final CompError shootoff;

  @override
  State<_ShootoffSheet> createState() => _ShootoffSheetState();
}

class _ShootoffSheetState extends State<_ShootoffSheet> {
  final _arrows = <String, int>{};
  String? _closest;

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaAppLocalizations.of(context);
    final theme = Theme.of(context);
    final v = widget.view;
    final so = widget.shootoff;
    final zones = v.scoring == Scoring.zones
        ? (v.target?.zones ?? const [0, 1])
        : const [0, 1];
    final complete = so.group.every(_arrows.containsKey);
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(NysanaSpacing.lg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              l10n.compShootoffTitle(
                l10n.compShootoffPeople(so.group.length),
                l10n.compShootoffPlaces(so.places),
              ),
              key: const ValueKey('comp-shootoff-title'),
              style: theme.textTheme.titleMedium,
            ),
            const SizedBox(height: NysanaSpacing.xs),
            Text(
              '${l10n.compShootoffRound(v.shootoffRounds.length + 1)} · '
              '${l10n.compShootoffHint}',
              style: theme.textTheme.bodySmall,
            ),
            for (final id in so.group) ...[
              const SizedBox(height: NysanaSpacing.md),
              Text(v.entry(id)?.name ?? ''),
              const SizedBox(height: NysanaSpacing.xs),
              Wrap(
                spacing: NysanaSpacing.sm,
                children: [
                  for (final z in zones)
                    ChoiceChip(
                      key: ValueKey('comp-so-$id-$z'),
                      label: Text(z == 0 ? l10n.trainingMissShort : '$z'),
                      selected: _arrows[id] == z,
                      onSelected: (_) => setState(() => _arrows[id] = z),
                    ),
                  FilterChip(
                    key: ValueKey('comp-so-closest-$id'),
                    label: Text(l10n.compClosest),
                    selected: _closest == id,
                    onSelected: (on) =>
                        setState(() => _closest = on ? id : null),
                  ),
                ],
              ),
            ],
            const SizedBox(height: NysanaSpacing.lg),
            NysanaButton(
              key: const ValueKey('comp-so-save'),
              label: l10n.compShootoffSave,
              icon: Icons.check,
              onPressed: complete
                  ? () => Navigator.of(context).pop(
                      ShootoffRound(arrows: {..._arrows}, closest: _closest),
                    )
                  : null,
            ),
          ],
        ),
      ),
    );
  }
}

/// A bracket match: three ends of A, three of B, the sums; a tie asks who
/// was closer to the centre.
class _MatchSheet extends ConsumerWidget {
  const _MatchSheet({
    required this.compId,
    required this.round,
    required this.slot,
    required this.write,
  });

  final String compId;
  final int round;
  final int slot;
  final Future<bool> Function(Future<void> Function(TrainingDiary d)) write;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = NysanaAppLocalizations.of(context);
    final theme = Theme.of(context);
    final v = ref.watch(trainingCompProvider(compId)).value;
    final m = v?.bracket
        ?.where((m) => m.round == round && m.slot == slot)
        .firstOrNull;
    if (v == null || m == null || m.a == null || m.b == null) {
      return const SizedBox.shrink();
    }
    final ends = m.result;
    final a = ends?.endsA ?? const <int>[];
    final b = ends?.endsB ?? const <int>[];
    final zones = v.scoring == Scoring.zones ? v.target?.zones : null;

    Future<void> enter(String side, int endNo) async {
      final name = v.entry(side == 'a' ? m.a! : m.b!)?.name ?? '';
      final r = await showModalBottomSheet<({int? hits, List<int>? scores})>(
        context: context,
        isScrollControlled: true,
        builder: (context) => _PadSheet(
          title: '$name · ${l10n.trainingEndNumber(endNo)}',
          arrows: v.arrows,
          zones: zones,
          draftKey: (side == 'a' ? a : b).length >= endNo
              ? null
              : 'match/$compId/$round/$slot/$side/$endNo',
        ),
      );
      if (r == null) return;
      await write(
        (d) => d.setMatchEnd(
          compId,
          round,
          slot,
          endNo,
          side,
          hits: r.hits,
          scores: r.scores,
        ),
      );
    }

    Widget row(String side, String id, List<int> list) => Padding(
      padding: const EdgeInsets.symmetric(vertical: NysanaSpacing.xs),
      child: Row(
        children: [
          Expanded(child: Text(v.entry(id)?.name ?? '')),
          for (var i = 1; i <= compMatchEnds; i++)
            Padding(
              padding: const EdgeInsets.only(left: NysanaSpacing.xs),
              child: OutlinedButton(
                key: ValueKey('comp-m-$side-$i'),
                onPressed: i <= list.length + 1 ? () => enter(side, i) : null,
                child: Text(i <= list.length ? '${list[i - 1]}' : '·'),
              ),
            ),
          SizedBox(
            width: 40,
            child: Text(
              '${list.fold(0, (s, x) => s + x)}',
              textAlign: TextAlign.end,
              style: theme.textTheme.titleMedium,
            ),
          ),
        ],
      ),
    );

    final tie =
        a.length == compMatchEnds &&
        b.length == compMatchEnds &&
        m.sumA == m.sumB;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(NysanaSpacing.lg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(roundName(l10n, v, m), style: theme.textTheme.titleMedium),
            const SizedBox(height: NysanaSpacing.sm),
            row('a', m.a!, a),
            row('b', m.b!, b),
            if (tie) ...[
              const SizedBox(height: NysanaSpacing.md),
              Text(l10n.compWhoCloser),
              const SizedBox(height: NysanaSpacing.sm),
              Wrap(
                spacing: NysanaSpacing.sm,
                children: [
                  for (final (side, id) in [('a', m.a!), ('b', m.b!)])
                    ChoiceChip(
                      key: ValueKey('comp-m-closer-$side'),
                      label: Text(v.entry(id)?.name ?? ''),
                      selected: ends?.shootoffWinner == side,
                      onSelected: (_) => write(
                        (d) => d.setMatchShootoff(compId, round, slot, side),
                      ),
                    ),
                ],
              ),
            ],
            if (m.winner case final w?) ...[
              const SizedBox(height: NysanaSpacing.md),
              FilledButton(
                key: const ValueKey('comp-m-done'),
                onPressed: () => Navigator.of(context).pop(),
                child: Text('${v.entry(w)?.name ?? ''} ✓'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
