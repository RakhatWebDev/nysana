import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nysana_sync/nysana_sync.dart';
import 'package:nysana_ui/nysana_ui.dart';

import '../../l10n/generated/nysana_app_localizations.dart';
import '../../shared/judge_work.dart';
import 'judge_desk.dart';
import 'judge_end_sheet.dart';
import 'judge_providers.dart';
import 'judge_text.dart';

/// `/judge/:assignment/:competition/match/:match`: one bracket match. The
/// judge enters each round for both archers; on a level score the
/// shoot-off phases follow the programme's rules (arrows, then closest to
/// centre: measured here in mm, or judged by the head judge on the
/// console); once the winner is known the judge finishes the match.
class JudgeMatchScreen extends ConsumerWidget {
  const JudgeMatchScreen({
    super.key,
    required this.assignmentId,
    required this.competitionId,
    required this.matchId,
  });

  final String assignmentId;
  final String competitionId;
  final String matchId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = NysanaAppLocalizations.of(context);
    final work = ref.watch(judgeWorkProvider);
    return switch (work) {
      AsyncData(:final value) => () {
        final a = value
            .where((a) => a.assignmentId == assignmentId)
            .firstOrNull;
        final p = a?.programs
            .where((p) => p.competitionId == competitionId)
            .firstOrNull;
        final b = p?.bracket;
        final m = b?.match(matchId);
        if (a == null || b == null || m == null || !m.playable) {
          return Scaffold(
            appBar: AppBar(title: Text(l10n.judgeMatch)),
            body: EmptyState(
              icon: Icons.search_off_outlined,
              title: l10n.judgeNotFound,
            ),
          );
        }
        return _MatchDesk(assignment: a, bracket: b, match: m);
      }(),
      AsyncError() => Scaffold(
        appBar: AppBar(title: Text(l10n.judgeMatch)),
        body: ErrorBanner(onRetry: () => ref.invalidate(judgeWorkProvider)),
      ),
      _ => const Scaffold(body: Center(child: CircularProgressIndicator())),
    };
  }
}

class _MatchDesk extends ConsumerStatefulWidget {
  const _MatchDesk({
    required this.assignment,
    required this.bracket,
    required this.match,
  });

  final JudgeAssignment assignment;
  final JudgeBracket bracket;
  final JudgeBracketMatch match;

  @override
  ConsumerState<_MatchDesk> createState() => _MatchDeskState();
}

class _MatchDeskState extends ConsumerState<_MatchDesk> {
  JudgeDesk? _desk;
  StreamSubscription<void>? _changes;
  bool? _working;
  bool _starting = false;
  String? _error;
  JudgeMatchBoard _board = const JudgeMatchBoard();

  JudgeBracket get _b => widget.bracket;
  JudgeBracketMatch get _m => widget.match;

  @override
  void dispose() {
    unawaited(_changes?.cancel());
    super.dispose();
  }

  Future<void> _attach(JudgeDesk desk) async {
    if (identical(desk, _desk)) return;
    _desk = desk;
    await _changes?.cancel();
    _changes = desk.changes.listen((_) => unawaited(_reload()));
    final working = await desk.isWorking(widget.assignment.scope);
    if (!mounted) return;
    setState(() => _working = working);
    await _reload();
  }

  Future<void> _reload() async {
    final desk = _desk;
    if (desk == null || _working != true) return;
    final board = await desk.matchBoard(_b.stageId, _m.matchId);
    if (mounted) setState(() => _board = board);
  }

  Future<void> _start() async {
    final desk = _desk;
    if (desk == null) return;
    setState(() {
      _starting = true;
      _error = null;
    });
    try {
      await desk.startWork(widget.assignment.scope);
      if (!mounted) return;
      setState(() => _working = true);
      await _reload();
    } on JudgeDeskError catch (e) {
      if (mounted) setState(() => _error = e.code);
    } finally {
      if (mounted) setState(() => _starting = false);
    }
  }

  Future<void> _guard(Future<void> Function(JudgeDesk desk) action) async {
    final desk = _desk;
    if (desk == null) return;
    try {
      await action(desk);
    } on JudgeDeskError catch (e) {
      if (mounted) setState(() => _error = e.code);
    }
    await _reload();
  }

  String _name(int side) => side == 1 ? _m.name1 : _m.name2;
  String _entry(int side) => side == 1 ? _m.entry1! : _m.entry2!;

  Future<void> _enterRound(int round, int side) async {
    final l10n = NysanaAppLocalizations.of(context);
    final value = await showJudgeScoreSheet(
      context,
      title: _name(side),
      subtitle: _roundLabel(l10n, round),
      perArrow: _b.input == JudgeInput.perArrow,
      arrows: _b.arrowsPerRound,
      values: _b.arrowValues,
    );
    if (value == null) return;
    await _guard(
      (desk) => desk.enterScore(
        stageId: _b.stageId,
        subject: {
          'subject': 'round',
          'match_id': _m.matchId,
          'round': round,
          'side': side,
          'entry_id': _entry(side),
        },
        total: value.total,
        arrows: value.arrows,
      ),
    );
  }

  Future<void> _enterShootoff(int phase, int side) async {
    final l10n = NysanaAppLocalizations.of(context);
    final p = _b.shootoff[phase - 1];
    final value = await showJudgeScoreSheet(
      context,
      title: _name(side),
      subtitle: l10n.judgeShootoffPhase(phase),
      perArrow: _b.input == JudgeInput.perArrow,
      arrows: p.arrows!,
      values: p.arrowValues,
    );
    if (value == null) return;
    await _guard(
      (desk) => desk.enterScore(
        stageId: _b.stageId,
        subject: {
          'subject': 'shootoff',
          'match_id': _m.matchId,
          'side': side,
          'entry_id': _entry(side),
          'phase': phase,
        },
        total: value.total,
        arrows: value.arrows,
      ),
    );
  }

  Future<void> _measure(int side) async {
    final mm = await showDialog<int>(
      context: context,
      builder: (_) => _MmDialog(name: _name(side)),
    );
    if (mm == null) return;
    await _guard(
      (desk) => desk.recordMatch(
        stageId: _b.stageId,
        type: 'shootoff.measured',
        payload: {
          'match_id': _m.matchId,
          'side': side,
          'entry_id': _entry(side),
          'distance_mm': mm,
        },
      ),
    );
  }

  Future<void> _complete() => _guard(
    (desk) => desk.recordMatch(
      stageId: _b.stageId,
      type: 'match.completed',
      payload: {'match_id': _m.matchId},
    ),
  );

  /// `round:2:1` → «Раунд 2 · Имя», `so:1:2` → «Перестрелка 1 · Имя».
  /// «Подход N» in a league (a set), «Раунд N» in a bracket.
  String _roundLabel(NysanaAppLocalizations l10n, int n) =>
      _b.isLeague ? l10n.judgeEndN(n) : l10n.judgeRoundN(n);

  String _problemLabel(NysanaAppLocalizations l10n, String key) {
    final [kind, n, side] = key.split(':');
    final what = kind == 'round'
        ? _roundLabel(l10n, int.parse(n))
        : l10n.judgeShootoffPhase(int.parse(n));
    return '$what · ${_name(int.parse(side))}';
  }

  /// A value that counts: entered and not refused by the server.
  static int? _value(JudgeEnd? e) =>
      e == null ||
          e.status == ScreenStatus.rejected ||
          e.status == ScreenStatus.conflict
      ? null
      : e.total;

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaAppLocalizations.of(context);
    final theme = Theme.of(context);
    final deskAsync = ref.watch(
      judgeDeskProvider(widget.assignment.tournamentId),
    );
    if (deskAsync case AsyncData(value: final desk?)) {
      unawaited(_attach(desk));
    }
    final hasDesk = deskAsync is AsyncData && deskAsync.value != null;
    final board = _board;
    final closed = board.inputClosed;
    final canEnter =
        _working == true &&
        _b.phase == JudgePhase.scoring &&
        closed == null &&
        !board.completed;

    // Shoot-off: only after every round of both sides is in and level.
    var roundsIn = true;
    var sum1 = 0;
    var sum2 = 0;
    for (var r = 1; r <= _b.rounds; r++) {
      final v1 = _value(board.round(r, 1));
      final v2 = _value(board.round(r, 2));
      if (v1 == null || v2 == null) roundsIn = false;
      sum1 += v1 ?? 0;
      sum2 += v2 ?? 0;
    }
    // League: ends won by each side (a level end goes to nobody).
    var sets = (0, 0);
    for (var r = 1; r <= _b.rounds; r++) {
      final v1 = _value(board.round(r, 1));
      final v2 = _value(board.round(r, 2));
      if (v1 == null || v2 == null) continue;
      if (v1 > v2) sets = (sets.$1 + 1, sets.$2);
      if (v2 > v1) sets = (sets.$1, sets.$2 + 1);
    }
    final shootoffRows = <Widget>[];
    if (roundsIn && sum1 == sum2) {
      for (var i = 1; i <= _b.shootoff.length; i++) {
        final phase = _b.shootoff[i - 1];
        if (phase.arrows != null) {
          shootoffRows.add(
            _ScoreRow(
              label: l10n.judgeShootoffPhase(i),
              left: board.shootoff(i, 1),
              right: board.shootoff(i, 2),
              onLeft: canEnter ? () => unawaited(_enterShootoff(i, 1)) : null,
              onRight: canEnter ? () => unawaited(_enterShootoff(i, 2)) : null,
            ),
          );
          final v1 = _value(board.shootoff(i, 1));
          final v2 = _value(board.shootoff(i, 2));
          if (v1 == null || v2 == null || v1 != v2) break;
        } else if (!board.decided) {
          shootoffRows.add(
            Padding(
              padding: const EdgeInsets.symmetric(vertical: NysanaSpacing.sm),
              child: Text(
                phase.measure == 'mm'
                    ? l10n.judgeClosestMm
                    : l10n.judgeClosestJudged,
              ),
            ),
          );
          if (phase.measure == 'mm' && canEnter) {
            shootoffRows.add(
              Wrap(
                spacing: NysanaSpacing.sm,
                children: [
                  for (final side in const [1, 2])
                    OutlinedButton(
                      key: Key('judge-mm-$side'),
                      onPressed: () => unawaited(_measure(side)),
                      child: Text(_name(side)),
                    ),
                ],
              ),
            );
          }
          break;
        }
      }
    }

    final problems = [
      for (final MapEntry(:key, :value) in board.scores.entries)
        if (_problems.contains(value.status)) (key, value),
    ];
    final winner = switch (board.winnerSide) {
      1 => _m.name1,
      2 => _m.name2,
      _ => null,
    };

    return Scaffold(
      appBar: AppBar(
        title: Text(
          _b.isLeague
              ? judgeRoundName(l10n, _b, _m)
              : '${l10n.judgeMatch} · ${judgeRoundName(l10n, _b, _m)}',
        ),
        actions: [
          if (_working == true)
            IconButton(
              tooltip: l10n.judgeSyncNow,
              icon: const Icon(Icons.sync),
              onPressed: () => unawaited(_desk?.syncNow()),
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(NysanaSpacing.lg),
        children: [
          if (board.offline) ...[
            const OfflineBanner(),
            const SizedBox(height: NysanaSpacing.sm),
          ],
          if (board.unsent > 0) ...[
            StatusChip(
              label: l10n.judgeUnsent(board.unsent),
              kind: StatusKind.warning,
              icon: Icons.cloud_upload_outlined,
            ),
            const SizedBox(height: NysanaSpacing.sm),
          ],
          if (_error case final code?) ...[
            Text(
              judgeErrorText(l10n, code),
              style: TextStyle(color: theme.colorScheme.error),
            ),
            const SizedBox(height: NysanaSpacing.sm),
          ],
          if (closed != null && _working == true) ...[
            Text(
              judgeErrorText(l10n, closed),
              style: TextStyle(color: theme.colorScheme.error),
            ),
            const SizedBox(height: NysanaSpacing.sm),
          ],
          if (_working == false)
            NysanaCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(l10n.judgeStartHint),
                  const SizedBox(height: NysanaSpacing.md),
                  NysanaButton(
                    label: l10n.judgeStartWork,
                    icon: Icons.play_arrow,
                    loading: _starting,
                    onPressed: hasDesk ? _start : null,
                  ),
                ],
              ),
            ),
          NysanaCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _ScoreRow(label: '', leftText: _m.name1, rightText: _m.name2),
                const Divider(),
                for (var r = 1; r <= _b.rounds; r++)
                  _ScoreRow(
                    label: _roundLabel(l10n, r),
                    left: board.round(r, 1),
                    right: board.round(r, 2),
                    onLeft: canEnter
                        ? () => unawaited(_enterRound(r, 1))
                        : null,
                    onRight: canEnter
                        ? () => unawaited(_enterRound(r, 2))
                        : null,
                  ),
                const Divider(),
                if (_b.isLeague)
                  _ScoreRow(
                    label: l10n.judgeSets,
                    leftText: '${sets.$1}',
                    rightText: '${sets.$2}',
                    bold: true,
                  ),
                _ScoreRow(
                  label: l10n.judgeSum,
                  leftText: '$sum1',
                  rightText: '$sum2',
                  bold: !_b.isLeague,
                ),
                ...shootoffRows,
              ],
            ),
          ),
          for (final (key, end) in problems)
            Padding(
              padding: const EdgeInsets.only(top: NysanaSpacing.xs),
              child: Text(
                '${_problemLabel(l10n, key)}: ${endStatusText(l10n, end.status)}'
                '${end.reason == null ? '' : ' (${end.reason})'}',
                style: theme.textTheme.bodySmall,
              ),
            ),
          const SizedBox(height: NysanaSpacing.md),
          if (winner != null)
            Text(
              l10n.judgeMatchWinner(winner),
              style: theme.textTheme.titleMedium,
            )
          else if (_b.isLeague && board.decided)
            Text(l10n.judgeMatchDraw, style: theme.textTheme.titleMedium),
          if (board.completed)
            Text(l10n.judgeMatchCompleted)
          else if (board.decided && canEnter) ...[
            const SizedBox(height: NysanaSpacing.sm),
            Text(
              _b.isLeague
                  ? l10n.judgeCompleteHintLeague
                  : l10n.judgeCompleteHint,
            ),
            const SizedBox(height: NysanaSpacing.sm),
            NysanaButton(
              key: const Key('judge-complete'),
              label: l10n.judgeCompleteMatch,
              icon: Icons.flag_outlined,
              expanded: true,
              onPressed: () => unawaited(_complete()),
            ),
          ],
        ],
      ),
    );
  }
}

const _problems = {
  ScreenStatus.rejected,
  ScreenStatus.conflict,
  ScreenStatus.quarantined,
  ScreenStatus.needsHeadJudge,
  ScreenStatus.diverged,
};

/// One row of the match card: a label and the two sides' values (cells to
/// tap while input is open) or plain texts.
class _ScoreRow extends StatelessWidget {
  const _ScoreRow({
    required this.label,
    this.left,
    this.right,
    this.onLeft,
    this.onRight,
    this.leftText,
    this.rightText,
    this.bold = false,
  });

  final String label;
  final JudgeEnd? left;
  final JudgeEnd? right;
  final VoidCallback? onLeft;
  final VoidCallback? onRight;
  final String? leftText;
  final String? rightText;
  final bool bold;

  Widget _cell(
    BuildContext context,
    JudgeEnd? end,
    VoidCallback? onTap,
    String? text,
    int side,
  ) {
    final l10n = NysanaAppLocalizations.of(context);
    final style = bold
        ? Theme.of(context).textTheme.titleMedium
        : Theme.of(context).textTheme.bodyMedium;
    if (text != null) {
      return Expanded(
        child: Text(text, style: style, textAlign: TextAlign.center),
      );
    }
    final chip = end == null
        ? StatusChip(
            label: onTap != null ? '…' : '—',
            kind: onTap != null ? StatusKind.info : StatusKind.neutral,
          )
        : Tooltip(
            message: endStatusText(l10n, end.status),
            child: StatusChip(
              label: '${end.total ?? '—'}',
              kind: endStatusKind(end.status),
            ),
          );
    return Expanded(
      child: Center(
        child: Semantics(
          button: onTap != null,
          label: '$label · $side',
          child: InkWell(
            onTap: onTap,
            child: onTap == null
                ? chip
                : ConstrainedBox(
                    constraints: const BoxConstraints(
                      minWidth: NysanaSizes.buttonHeight,
                      minHeight: NysanaSizes.buttonHeight,
                    ),
                    child: Center(child: chip),
                  ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: NysanaSpacing.xs),
    child: LayoutBuilder(
      builder: (context, constraints) => Row(
        children: [
          SizedBox(
            width: (constraints.maxWidth * .34).clamp(0.0, 110.0).toDouble(),
            child: Text(label),
          ),
          _cell(context, left, onLeft, leftText, 1),
          _cell(context, right, onRight, rightText, 2),
        ],
      ),
    ),
  );
}

class _MmDialog extends StatefulWidget {
  const _MmDialog({required this.name});

  final String name;

  @override
  State<_MmDialog> createState() => _MmDialogState();
}

class _MmDialogState extends State<_MmDialog> {
  final _mm = TextEditingController();

  @override
  void dispose() {
    _mm.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = NysanaAppLocalizations.of(context);
    final value = int.tryParse(_mm.text);
    return AlertDialog(
      title: Text(widget.name),
      content: TextField(
        key: const Key('judge-mm-field'),
        controller: _mm,
        autofocus: true,
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        decoration: InputDecoration(labelText: l10n.judgeMmLabel),
        onChanged: (_) => setState(() {}),
      ),
      actions: [
        TextButton(
          key: const Key('judge-mm-save'),
          onPressed: value == null || value > 100000
              ? null
              : () => Navigator.of(context).pop(value),
          child: Text(l10n.judgeSave),
        ),
      ],
    );
  }
}
